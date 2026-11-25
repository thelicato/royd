#include <binder/Binder.h>
#include <binder/ProcessState.h>
#include <gui/SurfaceComposerClient.h>
#include <gui/SurfaceControl.h>
#include <ui/GraphicBuffer.h>
#include <utils/Timers.h>
#include <chrono>
#include <condition_variable>
#include <cinttypes>
#include <cstdio>
#include <cstdlib>
#include <memory>
#include <mutex>
#include <vector>
#include <unistd.h>
using namespace android;
struct Receipt {
    std::mutex mutex;
    std::condition_variable cv;
    bool done=false;
    int64_t latch=-1, callback=-1;
};
static void committed(void* context,nsecs_t latch,const sp<Fence>&,
                      const std::vector<SurfaceControlStats>&) {
    auto* receipt=static_cast<Receipt*>(context);
    std::lock_guard<std::mutex> lock(receipt->mutex);
    receipt->latch=latch;
    receipt->callback=systemTime(SYSTEM_TIME_MONOTONIC);
    receipt->done=true;
    receipt->cv.notify_all();
}
static void check(bool ok,const char* message) {
    if (!ok) { fprintf(stderr,"FAIL: %s\n",message); exit(80); }
}
static void await(Receipt& receipt) {
    std::unique_lock<std::mutex> lock(receipt.mutex);
    check(receipt.cv.wait_for(lock,std::chrono::seconds(5),[&]{return receipt.done;}),
          "commit callback did not arrive within five seconds");
}
static sp<GraphicBuffer> color(uint8_t r,uint8_t g,uint8_t b) {
    auto buffer=sp<GraphicBuffer>::make(64,64,PIXEL_FORMAT_RGBA_8888,1,
            GRALLOC_USAGE_SW_WRITE_OFTEN|GRALLOC_USAGE_HW_TEXTURE|GRALLOC_USAGE_HW_COMPOSER,
            "royd-producer-barrier-probe");
    check(buffer->initCheck()==NO_ERROR,"GraphicBuffer allocation");
    void* memory=nullptr;
    check(buffer->lock(GRALLOC_USAGE_SW_WRITE_OFTEN,&memory)==NO_ERROR && memory,
          "GraphicBuffer CPU lock");
    auto* bytes=static_cast<uint8_t*>(memory);
    for (uint32_t y=0;y<64;y++) for(uint32_t x=0;x<64;x++) {
        auto* p=bytes+(y*buffer->getStride()+x)*4;
        p[0]=r;p[1]=g;p[2]=b;p[3]=255;
    }
    check(buffer->unlock()==NO_ERROR,"GraphicBuffer unlock");
    return buffer;
}
static void frame(const sp<SurfaceControl>& surface,const sp<GraphicBuffer>& buffer,
                  uint32_t producer,uint64_t number,const sp<IBinder>& token,
                  Receipt& receipt,int64_t desired=0,bool barrier=false) {
    SurfaceComposerClient::Transaction t;
    t.setBuffer(surface,buffer,Fence::NO_FENCE,number,producer)
     .setApplyToken(token).addTransactionCommittedCallback(committed,&receipt);
    if (desired) t.setDesiredPresentTime(desired);
    if (barrier) t.setBufferHasBarrier(surface,1);
    check(t.apply(false,false)==NO_ERROR,"buffer transaction submission");
}
static sp<SurfaceControl> surface(const sp<SurfaceComposerClient>& client,
                                  const char* name,int layer) {
    auto s=client->createSurface(String8(name),64,64,PIXEL_FORMAT_RGBA_8888,
                                 ISurfaceComposerClient::eFXSurfaceBufferState);
    check(s && s->isValid(),"create owned buffer-state surface");
    SurfaceComposerClient::Transaction t;
    check(t.setPosition(s,64,160).setLayer(s,layer).show(s).apply(true,false)==NO_ERROR,
          "show owned surface");
    return s;
}
static void acknowledge() { check(getchar()=='x',"observer acknowledgement"); }
int main() {
    setbuf(stdout,nullptr);
    ProcessState::self()->startThreadPool();
    auto client=sp<SurfaceComposerClient>::make();
    check(client->initCheck()==NO_ERROR,"SurfaceFlinger connection");
    auto red=color(255,0,0),green=color(0,255,0),blue=color(0,0,255);
    auto initial=sp<BBinder>::make(),producer=sp<BBinder>::make(),dependent=sp<BBinder>::make();
    std::vector<sp<SurfaceControl>> surfaces;
    auto basic=surface(client,"royd-generation-basic",1000000);surfaces.push_back(basic);
    Receipt oldFrame,newFirst,newSecond;
    frame(basic,red,3,16,initial,oldFrame);await(oldFrame);
    frame(basic,green,4,1,producer,newFirst);await(newFirst);
    frame(basic,blue,4,2,producer,newSecond);await(newSecond);
    usleep(100000);
    printf("BASIC pid=%d surface=%d complete=1\n",getpid(),basic->getLayerId());
    acknowledge();
    SurfaceComposerClient::Transaction hideBasic;
    check(hideBasic.hide(basic).apply(true,false)==NO_ERROR,"hide basic control surface");
    int early=0;
    for (int round=1;round<=3;round++) {
        char name[96];snprintf(name,sizeof(name),"royd-generation-barrier-%d",round);
        auto s=surface(client,name,1000000+round);surfaces.push_back(s);
        Receipt baseline,prerequisite,delayed;
        frame(s,red,3,16,initial,baseline);await(baseline);
        // A valid already-submitted prerequisite held by the stock (<1s) presentation deadline.
        // The dependent uses another apply token, as required by setBufferHasBarrier's contract.
        int64_t desired=systemTime(SYSTEM_TIME_MONOTONIC)+950000000;
        frame(s,green,4,1,producer,prerequisite,desired);
        frame(s,blue,4,2,dependent,delayed,0,true);
        await(prerequisite);await(delayed);
        fprintf(stderr,"RAW round=%d prerequisite_latch=%" PRId64 " dependent_latch=%" PRId64
                " prerequisite_callback=%" PRId64 " dependent_callback=%" PRId64 "\n",
                round,prerequisite.latch,delayed.latch,prerequisite.callback,delayed.callback);
        check(prerequisite.callback>=0 && delayed.callback>=0 && delayed.latch>=0,
              "valid callback times and dependent latch");
        bool violated=delayed.callback<prerequisite.callback;
        if (violated) early++;
        usleep(100000);
        printf("BARRIER round=%d surface=%d desired_ns=%" PRId64
               " prerequisite_latch_ns=%" PRId64 " dependent_latch_ns=%" PRId64
               " prerequisite_callback_ns=%" PRId64 " dependent_callback_ns=%" PRId64
               " dependent_before_prerequisite=%d\n",round,s->getLayerId(),desired,
               prerequisite.latch,delayed.latch,prerequisite.callback,delayed.callback,violated);
        acknowledge();
        SurfaceComposerClient::Transaction hideRound;
        check(hideRound.hide(s).apply(true,false)==NO_ERROR,"hide completed barrier surface");
    }
    SurfaceComposerClient::Transaction cleanup;
    for (const auto& s:surfaces) cleanup.reparent(s,nullptr);
    check(cleanup.apply(true,false)==NO_ERROR,"remove owned surfaces");
    printf("RESULT barrier_rounds=3 early_commits=%d\n",early);
    return 0;
}
