#!/usr/bin/env python3
"""Run the native SurfaceFlinger barrier and pixel regression on a fresh instance."""
from pathlib import Path
import argparse,hashlib,json,os,re,secrets,select,shlex,shutil,subprocess,threading,traceback
r=Path(__file__).resolve().parents[2]
parser=argparse.ArgumentParser(description='Validate producer-aware SurfaceFlinger barriers on a disposable Android 15 container')
parser.add_argument('output',help='new evidence directory')
parser.add_argument('--probe',required=True,help='native probe built by surface-barrier-build.py')
parser.add_argument('--image',default='royd:dev',help='Android 15 image tag or immutable ID')
parser.add_argument('--ffmpeg',default=shutil.which('ffmpeg'),help='FFmpeg binary for PNG pixel decode')
arguments=parser.parse_args()
out=Path(arguments.output).resolve();out.mkdir();e=out/'evidence';e.mkdir()
probe=Path(arguments.probe).resolve();assert probe.is_file()
ffmpeg=Path(arguments.ffmpeg).resolve() if arguments.ffmpeg else None
assert ffmpeg and ffmpeg.is_file(), 'FFmpeg is required for PNG pixel decode'
image=json.loads(subprocess.check_output(['docker','image','inspect',arguments.image]))[0]['Id']

owner=secrets.token_hex(16);name='royd-barrier-'+owner[:12];volume=name+'-data';cid=None;health=None;native=None;stages={};observations=[]
env={k:v for k,v in os.environ.items() if not k.startswith('ROYD_')};env.update(ROYD_ANDROID_VERSION='15',ROYD_ANDROID_PROFILE='standard',ROYD_HAL_PROFILE='graphical',ROYD_GRAPHICS_BACKEND='software',ROYD_RESOURCE_PROFILE='low-memory',ROYD_SECURITY_MODE='privileged')
def save(name,obj):
 with (out/name).open('x') as f:json.dump(obj,f,indent=2);f.write('\n')
def run(args,timeout=30):return subprocess.check_output(args,cwd=r,env=env,timeout=timeout)
def owned():
 d=json.loads(run(['docker','inspect',cid]))[0];v=json.loads(run(['docker','volume','inspect',volume]))[0]
 assert (d['Id'],d['Name'],d['Image'],d['Config']['Labels']['org.royd.test.owner'])==(cid,'/'+name,image,owner)
 assert v['Labels']['org.royd.test.owner']==owner
 return d
def dexec(*args):owned();return ['docker','exec',cid,*args]
def stage(name,args,timeout=None):
 with (out/(name+'.log')).open('xb') as f:code=subprocess.run(args,cwd=r,env=env,stdout=f,stderr=subprocess.STDOUT,timeout=timeout).returncode
 stages[name]=code;print(name,code,flush=True);return code
def line():
 ready,_,_=select.select([native.stdout],[],[],30);assert ready,'Native protocol timeout'
 text=native.stdout.readline().decode()
 with (out/'native-stdout.log').open('a') as f:f.write(text)
 print(text.strip(),flush=True);return text
receipt=dict(status='fail',image=image,probe_sha256=hashlib.sha256(probe.read_bytes()).hexdigest(),ffmpeg_sha256=hashlib.sha256(ffmpeg.read_bytes()).hexdigest(),owner=owner,container=name,volume=volume,stages=stages,observations=observations,scope='Focused native barrier and pixel validation on owned root surfaces. This does not replace full runtime or graphical qualification.')
try:
 assert stage('image',[str(r/'runtime/scripts/image-inspect.sh'),'x86_64','standard',image])==0
 for args in [['docker','inspect',name],['docker','volume','inspect',volume]]:assert subprocess.run(args,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL).returncode!=0
 run(['docker','volume','create','--label','org.royd.test.owner='+owner,volume])
 args=['docker','create']
 for helper,selection in [('security-args.sh',['privileged']),('container-args.sh',[])]:args+=shlex.split(run([str(r/'runtime/scripts'/helper),*selection]).decode())
 args+=['--name',name,'--label','org.royd.test=producer-barrier-diagnostic','--label','org.royd.test.owner='+owner,'-v',volume+':/data',image]+run([str(r/'runtime/scripts/profile.sh'),'default']).decode().splitlines()
 cid=run(args).decode().strip();receipt['container_id']=cid;d=owned()
 assert d['Config']['Healthcheck']==json.loads(run(['docker','image','inspect',image]))[0]['Config']['Healthcheck']
 save('configuration.json',dict(argv=args,container_id=cid,health=d['Config']['Healthcheck']))
 run(['docker','start',cid]);health=threading.Thread(target=stage,args=('health',[str(r/'runtime/scripts/wait-for-health.sh'),cid,'240']));health.start()
 assert stage('boot',[str(r/'runtime/scripts/wait-for-boot.sh'),cid,'180'])==0;health.join();assert stages['health']==0
 assert stage('pre-runtime',[str(r/'runtime/scripts/assert-runtime.sh'),cid])==0
 for command in [('settings','put','system','screen_off_timeout','600000'),('input','keyevent','KEYCODE_WAKEUP'),('wm','dismiss-keyguard'),('input','swipe','270','800','270','400','200')]:
  run(dexec(*command),timeout=20)
 (out/'power-after-wake.log').write_bytes(run(dexec('dumpsys','power'),timeout=20))
 assert 'mWakefulness=Awake' in (out/'power-after-wake.log').read_text()
 identity='p=$(pidof system_server); printf "system_server=%s\\n" "$p"; cat /proc/$p/stat'
 before=run(dexec('sh','-c',identity));(out/'system-server-before.log').write_bytes(before)
 target='/data/local/tmp/royd-producer-barrier-'+owner
 assert stage('copy-probe',['docker','cp',str(probe),cid+':'+target])==0
 run(dexec('chmod','0755',target))
 with (out/'native-stderr.log').open('xb') as stderr:
  native=subprocess.Popen(['docker','exec','-i','-e','ROYD_CONTAINER=1',cid,target],env=env,stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=stderr,bufsize=0)
  for index in range(4):
   text=line();assert text.startswith('BASIC ' if index==0 else 'BARRIER '),text
   values=dict(item.split('=',1) for item in text.split()[1:]);values={k:int(v) for k,v in values.items()}
   if index:assert values['round']==index
   filename='basic.png' if index==0 else 'barrier-'+str(index)+'.png'
   with (out/filename).open('xb') as f:subprocess.run(dexec('screencap','-p'),stdout=f,env=env,timeout=20,check=True)
   pngdata=(out/filename).read_bytes()
   assert pngdata[:8]==b'\x89PNG\r\n\x1a\n'
   size=(int.from_bytes(pngdata[16:20],'big'),int.from_bytes(pngdata[20:24],'big'))
   raw=subprocess.check_output([str(ffmpeg),'-nostdin','-v','error','-xerror','-i',str(out/filename),'-vf','crop=1:1:96:192','-frames:v','1','-f','rawvideo','-pix_fmt','rgb24','-'],timeout=20)
   assert len(raw)==3,(len(raw),size)
   pixel=tuple(raw)
   observations.append(dict(kind='basic' if index==0 else 'barrier',values=values,screenshot=filename,size=size,pixel_at_96_192=pixel,screenshot_sha256=hashlib.sha256((out/filename).read_bytes()).hexdigest()))
   native.stdin.write(b'x');native.stdin.flush()
  last=line();assert last.strip()=='RESULT barrier_rounds=3 early_commits=0',last
  native.stdin.close();assert native.wait(timeout=10)==0
 assert observations[0]['values']['complete']==1 and observations[0]['pixel_at_96_192']==(0,0,255),observations[0]
 assert all(v['values']['dependent_before_prerequisite']==0 and v['pixel_at_96_192']==(0,0,255) for v in observations[1:]),observations
 after=run(dexec('sh','-c',identity));(out/'system-server-after.log').write_bytes(after)
 def ident(text):
  a=text.decode().splitlines();return a[0],a[1].rsplit(') ',1)[1].split()[19]
 assert ident(before)==ident(after)
 assert stage('post-runtime',[str(r/'runtime/scripts/assert-runtime.sh'),cid])==0
 assert owned()['State']['Health']['Status']=='healthy'
 receipt['status']='pass'
except BaseException as error:
 receipt['error']=repr(error)
 with (out/'error.log').open('x') as f:traceback.print_exc(file=f)
finally:
 if native and native.poll() is None:
  try:native.stdin.close()
  except (ValueError,BrokenPipeError):pass
  try:native.wait(timeout=10)
  except subprocess.TimeoutExpired:native.terminate();native.wait(timeout=10)
 if health:health.join()
 if cid:
  try:
   owned();assert stage('capture',[str(r/'runtime/scripts/container-evidence.sh'),cid,str(e)])==0
   script='set -eu; container=$1; container_id=$2; image_id=$3; owner=$4; volume=$5; evidence_dir=$6; . "$7"; qualification_owner && qualification_volume_owner; qualification_reports; qualification_owner && qualification_volume_owner'
   assert stage('reports',['sh','-c',script,'capture',name,cid,image,owner,volume,str(e),str(r/'runtime/scripts/qualification-owned-lib.sh')])==0
   if subprocess.run(dexec('test','-d','/data/misc/wmtrace'),stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL).returncode==0:
    assert stage('wmtrace',['docker','cp',cid+':/data/misc/wmtrace',str(out/'wmtrace')])==0
   else:receipt['wmtrace']='unavailable; not evidence of absence'
   owned();run(['docker','rm','-f',cid]);assert json.loads(run(['docker','volume','inspect',volume]))[0]['Labels']['org.royd.test.owner']==owner;run(['docker','volume','rm',volume]);receipt['cleanup']='pass'
  except BaseException as error:receipt.update(status='fail',capture_cleanup_error=repr(error),resources_retained=True)
 save('result.json',receipt);print(json.dumps(receipt,indent=2),flush=True)
if receipt['status']!='pass':raise SystemExit(1)
