"""MeshVault 1.3.1 portable engine. Uses locally bundled yt-dlp/ffmpeg tools."""
import json, os, re, subprocess, threading
from pathlib import Path

def _no_window_kwargs():
 """Hide console windows for subprocesses on Windows without breaking pipes."""
 return {'creationflags':subprocess.CREATE_NO_WINDOW} if os.name=='nt' else {}

class Cancelled(Exception):pass
class Control:
 def __init__(self):self.cancelled=threading.Event();self.proc=None
 def stop(self):
  self.cancelled.set()
  if self.proc and self.proc.poll() is None:
   try:
    if os.name=='nt':subprocess.run(['taskkill','/PID',str(self.proc.pid),'/T','/F'],capture_output=True,timeout=10,**_no_window_kwargs())
    else:self.proc.terminate()
   except (OSError,subprocess.SubprocessError):pass

def tools(root):
 root=Path(root);b=root/'bin'
 def find(name):
  p=b/(name+'.exe' if os.name=='nt' else name)
  if p.is_file():return str(p)
  import shutil
  return shutil.which(name)
 return {x:find(x) for x in ('yt-dlp','ffmpeg','ffprobe')}

def run(args,control,update,stage):
 proc=subprocess.Popen(args,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,encoding='utf-8',errors='replace',bufsize=1,**_no_window_kwargs())
 control.proc=proc;lines=[];last=''
 try:
  for raw in proc.stdout:
   if control.cancelled.is_set():raise Cancelled()
   line=raw.strip();last=line or last
   if line:lines.append(line)
   if len(lines)>80:lines.pop(0)
   if stage=='Downloading':
    match=re.search(r'\[download\]\s+(\d+(?:\.\d+)?)%',line)
    if match:update('Downloading',min(99,float(match.group(1))),line[-140:])
    elif '[Merger]' in line or '[ExtractAudio]' in line:update('Processing',None,line[-140:])
   elif stage=='Converting' and line.startswith('out_time='):
    update('Converting',None,line)
  code=proc.wait()
  if control.cancelled.is_set():raise Cancelled()
  if code:raise RuntimeError((last or 'Process failed')[-240:])
  return lines
 finally:
  if proc.poll() is None:
   try:proc.terminate();proc.wait(timeout=3)
   except (OSError,subprocess.TimeoutExpired):proc.kill()
  control.proc=None

def probe(path,tool):
 p=subprocess.run([tool,'-v','error','-show_entries','stream=codec_type,codec_name','-of','json',str(path)],capture_output=True,text=True,timeout=60,encoding='utf-8',errors='replace',**_no_window_kwargs())
 if p.returncode:raise RuntimeError('Media verification failed: '+p.stderr[-160:])
 return {s['codec_type']:s.get('codec_name') for s in json.loads(p.stdout).get('streams',[]) if 'codec_type' in s}

def duration(path,tool):
 p=subprocess.run([tool,'-v','error','-show_entries','format=duration','-of','default=noprint_wrappers=1:nokey=1',str(path)],capture_output=True,text=True,timeout=60,**_no_window_kwargs())
 try:return float(p.stdout.strip()) if p.returncode==0 else 0
 except ValueError:return 0

def convert(path,t,control,update):
 path=Path(path);dest=path.with_name(path.stem+' - Compatible.mp4')
 if dest.exists():
  check=probe(dest,t['ffprobe'])
  if check.get('video')=='h264' and check.get('audio')=='aac':return dest
  raise RuntimeError('Compatible output already exists and will not be overwritten')
 total=duration(path,t['ffprobe']);update('Converting',0,'Starting conversion')
 cmd=[t['ffmpeg'],'-nostdin','-n','-hide_banner','-loglevel','error','-stats_period','0.5','-progress','pipe:1','-i',str(path),'-c:v','libx264','-preset','fast','-crf','21','-pix_fmt','yuv420p','-c:a','aac','-b:a','192k','-movflags','+faststart',str(dest)]
 proc=subprocess.Popen(cmd,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,encoding='utf-8',errors='replace',bufsize=1,**_no_window_kwargs());control.proc=proc;fields={};last=''
 try:
  for raw in proc.stdout:
   if control.cancelled.is_set():raise Cancelled()
   line=raw.strip();last=line or last
   if '=' not in line:continue
   k,v=line.split('=',1);fields[k]=v
   if k=='progress':
    stamp=fields.get('out_time','');speed=fields.get('speed','')
    try:
     parts=stamp.split(':');elapsed=float(parts[0])*3600+float(parts[1])*60+float(parts[2]);pct=min(99,elapsed*100/total) if total>0 else None
    except (ValueError,IndexError):pct=None
    update('Converting' if v!='end' else 'Verifying',pct,stamp+'  '+speed)
    fields={}
  rc=proc.wait()
  if control.cancelled.is_set():raise Cancelled()
  if rc:raise RuntimeError('Conversion failed: '+last[-180:])
 finally:
  if proc.poll() is None:
   try:proc.terminate();proc.wait(timeout=3)
   except (OSError,subprocess.TimeoutExpired):proc.kill()
  control.proc=None
 update('Verifying',99,'Checking H.264/AAC streams')
 check=probe(dest,t['ffprobe'])
 if check.get('video')!='h264' or check.get('audio')!='aac':raise RuntimeError('Converted codecs did not verify')
 return dest

def download(url,mode,quality,folder,t,control,update):
 folder=Path(folder);folder.mkdir(parents=True,exist_ok=True)
 if not all(t.values()):raise RuntimeError('Missing yt-dlp, FFmpeg or FFprobe. See Settings.')
 cap={'Best':'','1080p':'[height<=1080]','720p':'[height<=720]','480p':'[height<=480]'}[quality]
 base=[t['yt-dlp'],'--no-playlist','--newline','--progress','--print','before_dl:MVID:%(id)s','--print','after_move:MVPATH:%(filepath)s','-P',str(folder),'-o','%(title).140B [%(id)s].%(ext)s']
 if mode=='Audio MP3':fmt=['-f','bestaudio','-x','--audio-format','mp3','--ffmpeg-location',str(Path(t['ffmpeg']).parent)]
 elif mode=='Compatible MP4':fmt=['-f',f'bestvideo[vcodec^=avc1]{cap}+bestaudio[acodec^=mp4a]/best[vcodec^=avc1][acodec^=mp4a]{cap}/bestvideo*{cap}+bestaudio/best{cap}/bestvideo*+bestaudio/best','--merge-output-format','mp4','--ffmpeg-location',str(Path(t['ffmpeg']).parent)]
 else:fmt=['-f',f'bestvideo*{cap}+bestaudio/best{cap}/bestvideo*+bestaudio/best','--merge-output-format','mp4','--ffmpeg-location',str(Path(t['ffmpeg']).parent)]
 update('Connecting',None,'Selecting source formats')
 try:lines=run(base+fmt+[url],control,update,'Downloading')
 except RuntimeError as exc:
  if 'Requested format is not available' not in str(exc):raise
  update('Retrying',None,'Trying source best format')
  lines=run(base+['-f','bestvideo*+bestaudio/best','--merge-output-format','mp4','--ffmpeg-location',str(Path(t['ffmpeg']).parent),url],control,update,'Downloading')
 paths=[line.split('MVPATH:',1)[1].strip() for line in lines if 'MVPATH:' in line]
 ids=[line.split('MVID:',1)[1].strip() for line in lines if 'MVID:' in line]
 path=None
 for name in reversed(paths):
  p=Path(name)
  if p.is_file() and p.parent.resolve()==folder.resolve():path=p;break
 if path is None and ids and re.fullmatch(r'[A-Za-z0-9_-]{3,128}',ids[-1]):
  matches=[p for p in folder.iterdir() if p.is_file() and p.stem.endswith(' ['+ids[-1]+']')]
  if len(matches)==1:path=matches[0]
 if path is None:raise RuntimeError('Output not found by reported path or media ID')
 update('Verifying',99,'Checking saved media')
 info=probe(path,t['ffprobe'])
 if mode=='Audio MP3':
  if not info.get('audio'):raise RuntimeError('No audio stream')
 elif not info.get('video') or not info.get('audio'):raise RuntimeError('Missing video or audio')
 if mode=='Convert to H.264/AAC MP4' or (mode=='Compatible MP4' and (info.get('video')!='h264' or info.get('audio')!='aac')):path=convert(path,t,control,update)
 return path
