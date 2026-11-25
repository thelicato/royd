#!/usr/bin/env python3
"""Exercise producer-aware SurfaceFlinger barriers from the repository AOSP patch."""
import importlib.util
import os
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
PATCH = ROOT / 'android/patches/android-15.0.0_r36/0097-surfaceflinger-producer-aware-buffer-barriers.patch'
BASE = Path('frameworks/native/services/surfaceflinger')
EXPECTED = {BASE / path for path in (
    'FrontEnd/BufferBarrier.h',
    'FrontEnd/RequestedLayerState.cpp',
    'FrontEnd/TransactionHandler.cpp',
    'FrontEnd/TransactionHandler.h',
    'SurfaceFlinger.cpp',
)}

HARNESS = r'''
#include "BufferBarrier.h"
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <tuple>
using namespace android::surfaceflinger::frontend;
constexpr auto handoff = latestBufferSequence({3, 16}, {4, 1});
static_assert(handoff.producerId == 4 && handoff.frameNumber == 1);
static_assert(!satisfiesBufferBarrier({3, 16}, {4, 1}));
static_assert(satisfiesBufferBarrier({4, 1}, {4, 1}));
static_assert(!satisfiesBufferBarrier({4, 1}, {4, 2}));
static_assert(!satisfiesBufferBarrier({5, 100}, {4, 1}));
static_assert(BufferReadyToPresent{{4, 1}, true}.satisfies({4, 1}));
static_assert(!BufferReadyToPresent{{3, 16}, true}.satisfies({4, 1}));
static_assert(BufferReadyToPresent{{3, 16}, false}.satisfies({4, 1}));
int main() {
    int cases = 0;
    for (uint32_t cp = 0; cp < 6; ++cp) for (uint64_t cf = 0; cf < 20; ++cf)
    for (uint32_t np = 0; np < 6; ++np) for (uint64_t nf = 0; nf < 20; ++nf) {
        BufferSequence current{cp, cf}, next{np, nf};
        auto latest = latestBufferSequence(current, next);
        auto expected = std::tie(np, nf) > std::tie(cp, cf) ? next : current;
        assert(latest.producerId == expected.producerId);
        assert(latest.frameNumber == expected.frameNumber);
        bool sameProducerAtOrBeyond = cp == np && cf >= nf;
        assert(satisfiesBufferBarrier(current, next) == sameProducerAtOrBeyond);
        assert((BufferReadyToPresent{current, true}.satisfies(next) == sameProducerAtOrBeyond));
        assert((BufferReadyToPresent{current, false}.satisfies(next)));
        ++cases;
    }
    auto afterHandoff = latestBufferSequence(handoff, {4, 2});
    assert(afterHandoff.producerId == 4 && afterHandoff.frameNumber == 2);
    auto afterStale = latestBufferSequence(afterHandoff, {3, 99});
    assert(afterStale.producerId == 4 && afterStale.frameNumber == 2);
    std::printf("SurfaceFlinger producer barriers: %d sequence cases passed\n", cases);
}
'''


def verify_wiring(tree):
    header = (tree / BASE / 'FrontEnd/BufferBarrier.h').read_text()
    requested = (tree / BASE / 'FrontEnd/RequestedLayerState.cpp').read_text()
    handler_header = (tree / BASE / 'FrontEnd/TransactionHandler.h').read_text()
    handler = (tree / BASE / 'FrontEnd/TransactionHandler.cpp').read_text()
    flinger = (tree / BASE / 'SurfaceFlinger.cpp').read_text()
    assert 'constexpr BufferSequence latestBufferSequence(' in header
    assert 'constexpr bool satisfiesBufferBarrier(' in header
    assert 'BufferReadyToPresent' in header
    assert 'latestBufferSequence({barrierProducerId, barrierFrameNumber}' in requested
    assert 'barrierProducerId = latest.producerId;' in requested
    assert 'barrierFrameNumber = latest.frameNumber;' in requested
    assert 'std::max(bufferData->frameNumber, barrierFrameNumber)' not in requested
    assert 'SmallMap<IBinder* /* binder address */, BufferReadyToPresent, 15>' in handler_header
    assert 'BufferReadyToPresent{{state.bufferData->producerId, state.bufferData->frameNumber}' in handler
    assert 'frameNumberChanged});' in handler
    assert 'frontend::satisfiesBufferBarrier(applied, required)' in flinger
    assert 'buffer.satisfies(required)' in flinger
    assert 'return TraverseBuffersReturnValues::STOP_TRAVERSAL;' in flinger
    return header


def main(applied=None):
    spec = importlib.util.spec_from_file_location(
        'patch_fixture', ROOT / 'android/tests/fixtures/android15/SettingsSearchPatchFixture.py')
    fixture = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(fixture)
    before = fixture.sources(PATCH, prefixes=('frameworks/native/services/surfaceflinger/',))
    assert set(map(Path, before)) == EXPECTED - {BASE / 'FrontEnd/BufferBarrier.h'}
    with tempfile.TemporaryDirectory() as directory:
        tmp = Path(directory)
        for relative, text in before.items():
            path = tmp / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text)
        subprocess.run(['patch', '--batch', '--fuzz=0', '-p1', '-i', str(PATCH)], cwd=tmp,
                       check=True, stdout=subprocess.DEVNULL)
        assert {Path(x) for x in fixture.sources(PATCH, after=True,
                    prefixes=('frameworks/native/services/surfaceflinger/',))} == EXPECTED
        verify_wiring(tmp)
        if applied:
            assert verify_wiring(applied) == (tmp / BASE / 'FrontEnd/BufferBarrier.h').read_text()
            flinger = (applied / BASE / 'SurfaceFlinger.cpp').read_text()
            assert 'if (layer->barrierProducerId > s.bufferData->producerId)' in flinger
            assert 'DELETE_AND_CONTINUE_TRAVERSAL' in flinger
            assert 'const bool hasPendingBuffer =' in flinger
            assert 'const bool fenceSignaled =' in flinger
        source = tmp / 'barrier-test.cpp'
        source.write_text(HARNESS)
        binary = tmp / 'barrier-test'
        subprocess.run([os.environ.get('CXX', 'c++'), '-std=c++17', '-O2', '-Wall', '-Wextra',
                        '-Werror', '-I', str(tmp / BASE / 'FrontEnd'), str(source), '-o', str(binary)],
                       check=True)
        subprocess.run([str(binary)], check=True)
    print('Android 15 SurfaceFlinger barrier patch and wiring passed')


if __name__ == '__main__':
    assert len(sys.argv) in (2, 3) and sys.argv[1] == '--self-test', \
        'usage: checker --self-test [APPLIED_AOSP_TREE]'
    main(Path(sys.argv[2]) if len(sys.argv) == 3 else None)
