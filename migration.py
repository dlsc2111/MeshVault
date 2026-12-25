"""Copy-only import and data-only backups. Existing filenames never overwritten."""
import json,zipfile
from pathlib import Path
from urllib.parse import parse_qsl,urlencode,urlsplit,urlunsplit

MEDIA={'.mp4','.mkv','.webm','.mov','.mp3','.m4a','.wav','.flac','.opus','.ogg'}
_TRACKING_PARAMS={'si','pp','feature','utm_source','utm_medium','utm_campaign','utm_term','utm_content','fbclid','gclid','igshid','ref','ref_src','ref_url'}

def normalize_url(url):
 """Normalize HTTP(S) URLs by stripping tracking query params, fragments, and trailing slashes."""
 if not isinstance(url,str):return url
 raw=url.strip()
 if not raw:return raw
 p=urlsplit(raw)
 scheme=p.scheme.lower()
 if scheme not in ('http','https') or not p.hostname:return raw
 netloc=p.netloc.lower()
 path=p.path
 if len(path)>1 and path.endswith('/'):path=path.rstrip('/')
 filtered=[(k,v) for k,v in parse_qsl(p.query,keep_blank_values=True) if k.lower() not in _TRACKING_PARAMS]
 query=urlencode(filtered,doseq=True)
 return urlunsplit((scheme,netloc,path,query,''))

def read(p,default):
 try:return json.loads(Path(p).read_text(encoding='utf-8'))
 except (OSError,ValueError):return default

def save(p,obj):
 p=Path(p);tmp=p.with_suffix('.tmp');tmp.write_text(json.dumps(obj,ensure_ascii=False,indent=2),encoding='utf-8');tmp.replace(p)

def merge(old,new):
 out=[];seen=set()
 for x in old+new:
  if not isinstance(x,dict):continue
  item=dict(x)
  if isinstance(item.get('url'),str):
   item['url']=normalize_url(item['url'])
  identity=json.dumps(item,sort_keys=True,ensure_ascii=False)
  if identity not in seen:seen.add(identity);out.append(item)
 return out

def import_folder(source,data,destination,progress=None):
 source=Path(source).resolve();data=Path(data).resolve();destination=Path(destination).resolve()
 if source==data or source in data.parents or data in source.parents:raise ValueError('Choose a different, older folder')
 old=source/'Downloads';files=[p for p in old.iterdir() if p.is_file() and not p.is_symlink() and p.suffix.lower() in MEDIA] if old.is_dir() else []
 total=sum(p.stat().st_size for p in files);done=copied=skipped=0;destination.mkdir(parents=True,exist_ok=True)
 for f in files:
  dest=destination/f.name
  if dest.exists():done+=f.stat().st_size;skipped+=1
  else:
   with f.open('rb') as src,dest.open('xb') as dst:
    while True:
     chunk=src.read(1024*1024)
     if not chunk:break
     dst.write(chunk);done+=len(chunk)
     if progress:progress(done,total,f.name,copied,skipped)
   copied+=1
  if progress:progress(done,total,f.name,copied,skipped)
 oldlibrary=read(source/'library.json',[])
 oldlibrary+=read(source/'Data'/'library.json',[])
 for item in read(source/'bookmarks.json',[]):
  if isinstance(item,dict) and isinstance(item.get('url'),str):oldlibrary.append({'type':'Link','url':normalize_url(item['url'])})
 library=merge(read(data/'library.json',[]),oldlibrary);save(data/'library.json',library)
 history=merge(read(data/'history.json',[]),read(source/'history.json',[])+read(source/'Data'/'history.json',[]));save(data/'history.json',history)
 return {'copied':copied,'skipped':skipped,'library':len(library),'history':len(history)}

def export_backup(data,destination):
 with zipfile.ZipFile(destination,'x',compression=zipfile.ZIP_DEFLATED) as z:
  for name in ('library.json','history.json','settings.json'):
   p=Path(data)/name
   if p.is_file():z.write(p,name)

def restore_backup(archive,data):
 with zipfile.ZipFile(archive) as z:
  for info in z.infolist():
   if info.filename not in ('library.json','history.json','settings.json') or info.file_size>5_000_000:raise ValueError('Unexpected backup content')
  for name in ('library.json','history.json'):
   if name in z.namelist():
    items=json.loads(z.read(name).decode('utf-8'))
    if not isinstance(items,list):raise ValueError('Invalid backup records')
    save(Path(data)/name,merge(read(Path(data)/name,[]),items))
