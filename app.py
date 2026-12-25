import datetime,json,os,queue,sys,threading,tkinter as tk
from tkinter import ttk,messagebox,filedialog
from pathlib import Path
from urllib.parse import parse_qsl,urlencode,urlsplit,urlunsplit
import core
try:import migration
except ImportError:migration=None
ROOT=Path(sys.executable).resolve().parent if getattr(sys,'frozen',False) else Path(__file__).resolve().parent
DATA=ROOT/'Data';DATA.mkdir(parents=True,exist_ok=True)
BG='#0c1524';SIDE='#111e31';CARD='#19283d';TEXT='#f0f5ff';MUTED='#a4b6ce';TEAL='#48d7c2';WARN='#ffce7a'
MODES=['Compatible MP4','Best quality MP4','Convert to H.264/AAC MP4','Audio MP3','Save link only']
_TRACKING_PARAMS={'si','pp','feature','utm_source','utm_medium','utm_campaign','utm_term','utm_content','fbclid','gclid','igshid','ref','ref_src','ref_url'}

def normalize_url(url):
 if migration and hasattr(migration,'normalize_url'):return migration.normalize_url(url)
 if not isinstance(url,str):return url
 raw=url.strip()
 if not raw:return raw
 p=urlsplit(raw)
 scheme=p.scheme.lower()
 if scheme not in ('http','https') or not p.hostname:return raw
 path=p.path.rstrip('/') if len(p.path)>1 and p.path.endswith('/') else p.path
 filtered=[(k,v) for k,v in parse_qsl(p.query,keep_blank_values=True) if k.lower() not in _TRACKING_PARAMS]
 return urlunsplit((scheme,p.netloc.lower(),path,urlencode(filtered,doseq=True),''))

def _folder_for_settings(path,root):
 target=Path(path).resolve();base=Path(root).resolve()
 try:return str(target.relative_to(base))
 except ValueError:return str(target)

def _resolve_folder(raw,root):
 default=Path(root)/'Downloads'
 if not raw or not isinstance(raw,str):return default
 candidate=Path(raw)
 if not candidate.is_absolute():candidate=(Path(root)/candidate)
 try:resolved=candidate.resolve()
 except OSError:return default
 return resolved if resolved.is_dir() else default

def _portable_media_ref(path,folder,root):
 """Return a relative path or filename instead of leaking full user directories."""
 target=Path(path)
 try:resolved=target.resolve()
 except OSError:return target.name
 for base in (folder,root):
  try:return str(resolved.relative_to(Path(base).resolve()))
  except (OSError,ValueError):continue
 return target.name

def read(name,default):
 try:return json.loads((DATA/name).read_text(encoding='utf-8'))
 except (OSError,ValueError):return default
def save(name,value):
 p=DATA/name;tmp=p.with_suffix('.tmp');tmp.write_text(json.dumps(value,indent=2,ensure_ascii=False),encoding='utf-8');tmp.replace(p)
class App:
 def __init__(self,root):
  self.root=root;root.title('MeshVault 1.3.1 | Portable Beta');root.geometry('1130x750');root.minsize(890,590);root.configure(bg=BG)
  self.settings=read('settings.json',{});self.library=read('library.json',[]);self.history=read('history.json',[])
  self.folder=_resolve_folder(self.settings.get('folder'),ROOT);self.folder.mkdir(parents=True,exist_ok=True)
  self.jobs={};self.job_widgets={};self.pending=[];self.active=None;self.events=queue.Queue();self.seq=0
  self.url=tk.StringVar();self.mode=tk.StringVar(value=self.settings.get('mode','Compatible MP4'));self.quality=tk.StringVar(value=self.settings.get('quality','1080p'))
  if self.mode.get() not in MODES:self.mode.set(MODES[0])
  if self.quality.get() not in ('Best','1080p','720p','480p'):self.quality.set('1080p')
  self.mode.trace_add('write',self.changed);self.quality.trace_add('write',self.changed)
  style=ttk.Style();style.theme_use('clam');style.configure('MV.Horizontal.TProgressbar',background=TEAL,troughcolor=SIDE,thickness=10)
  shell=tk.Frame(root,bg=BG);shell.pack(fill='both',expand=True)
  side=tk.Frame(shell,bg=SIDE,width=220);side.pack(side='left',fill='y');side.pack_propagate(False)
  tk.Label(side,text='◆ MeshVault',font=('Segoe UI',20,'bold'),bg=SIDE,fg=TEXT).pack(anchor='w',padx=23,pady=(32,3))
  tk.Label(side,text='PORTABLE MEDIA WORKSPACE',font=('Segoe UI',9,'bold'),bg=SIDE,fg=TEAL).pack(anchor='w',padx=23,pady=(0,34))
  self.nav={}
  for name in ('Dashboard','Downloads','Library','History','Settings'):
   b=tk.Button(side,text='  '+name,anchor='w',bg=SIDE,fg=MUTED,relief='flat',bd=0,font=('Segoe UI',12),command=lambda n=name:self.show(n));b.pack(fill='x',padx=12,pady=3,ipady=10);self.nav[name]=b
  tk.Label(side,text='v1.3.1 • portable beta',font=('Segoe UI',9),bg=SIDE,fg=MUTED).pack(side='bottom',anchor='w',padx=23,pady=25)
  self.content=tk.Frame(shell,bg=BG);self.content.pack(side='left',fill='both',expand=True)
  self.root.protocol('WM_DELETE_WINDOW',self.close);root.after(100,self.poll);self.show('Dashboard')
 def text(self,p,v,size=11,color=TEXT,bold=False,**kw):return tk.Label(p,text=v,bg=kw.pop('bg',BG),fg=color,font=('Segoe UI',size,'bold' if bold else 'normal'),anchor='w',**kw)
 def button(self,p,v,fn,accent=False):return tk.Button(p,text=v,command=fn,bg=TEAL if accent else SIDE,fg=BG if accent else TEXT,relief='flat',padx=13,pady=8,font=('Segoe UI',10,'bold'))
 def card(self,p):return tk.Frame(p,bg=CARD,padx=18,pady=15,highlightbackground='#31455f',highlightthickness=1)
 def menu(self,p,var,choices,width):
  w=tk.OptionMenu(p,var,*choices);w.configure(bg='white',fg='#14263c',activebackground='#d5eef4',font=('Segoe UI',12),width=width,anchor='w',relief='flat',highlightthickness=1,highlightbackground=TEAL)
  w['menu'].configure(bg='white',fg='#14263c',activebackground='#215a79',activeforeground='white',font=('Segoe UI',12),tearoff=False);w.pack(anchor='w');return w
 def changed(self,*_):
  self.settings.update(mode=self.mode.get(),quality=self.quality.get());save('settings.json',self.settings)
  if hasattr(self,'quality_menu') and self.quality_menu.winfo_exists():self.quality_menu.config(state='disabled' if self.mode.get() in ('Audio MP3','Save link only') else 'normal')
 def show(self,page):
  self.page=page;self.job_widgets={};self.root.unbind_all('<MouseWheel>')
  for child in self.content.winfo_children():child.destroy()
  for name,b in self.nav.items():b.config(bg=CARD if name==page else SIDE,fg=TEXT if name==page else MUTED)
  getattr(self,'page_'+page.lower())()
 def header(self,title,subtitle):self.text(self.content,title,23,bold=True).pack(anchor='w',padx=30,pady=(28,2));self.text(self.content,subtitle,10,color=MUTED).pack(anchor='w',padx=30,pady=(0,20))
 def page_dashboard(self):
  self.header('Download dashboard','Save, convert and organize media you are authorized to use.')
  c=self.card(self.content);c.pack(fill='x',padx=30)
  self.text(c,'Add media',14,bold=True,bg=CARD).pack(anchor='w')
  row=tk.Frame(c,bg=CARD);row.pack(fill='x',pady=(12,15))
  self.entry=tk.Entry(row,textvariable=self.url,bg=SIDE,fg=TEXT,insertbackground=TEXT,relief='flat',font=('Segoe UI',12));self.entry.pack(side='left',fill='x',expand=True,ipady=10)
  self.entry.bind('<Button-3>',self.context_menu);self.button(row,'Paste Link',self.paste).pack(side='left',padx=(8,0))
  row=tk.Frame(c,bg=CARD);row.pack(anchor='w',pady=(0,15))
  a=tk.Frame(row,bg=CARD);a.pack(side='left');b=tk.Frame(row,bg=CARD);b.pack(side='left',padx=20)
  self.text(a,'Download Format',11,bold=True,bg=CARD).pack(anchor='w',pady=(0,6));self.text(b,'Video Quality',11,bold=True,bg=CARD).pack(anchor='w',pady=(0,6))
  self.menu(a,self.mode,MODES,29);self.quality_menu=self.menu(b,self.quality,['Best','1080p','720p','480p'],13);self.changed()
  self.button(c,'Add to queue',self.add,True).pack(anchor='w')
  self.text(self.content,f'{len(self.jobs)} jobs this session • {len(self.library)} library entries',11,color=MUTED).pack(anchor='w',padx=30,pady=25)
 def context_menu(self,event):
  menu=tk.Menu(self.root,tearoff=False)
  for name in ('Cut','Copy','Paste'):menu.add_command(label=name,command=lambda n=name:self.entry.event_generate('<<'+n+'>>'))
  menu.add_separator();menu.add_command(label='Select All',command=lambda:self.entry.select_range(0,'end'))
  try:menu.tk_popup(event.x_root,event.y_root)
  finally:menu.grab_release()
 def paste(self):
  try:self.url.set(self.root.clipboard_get().strip())
  except tk.TclError:messagebox.showinfo('Clipboard','No text available to paste')
 def scroller(self):
  outer=tk.Frame(self.content,bg=BG);outer.pack(fill='both',expand=True,padx=30,pady=(0,15))
  canvas=tk.Canvas(outer,bg=BG,highlightthickness=0);bar=ttk.Scrollbar(outer,command=canvas.yview);canvas.configure(yscrollcommand=bar.set)
  bar.pack(side='right',fill='y');canvas.pack(side='left',fill='both',expand=True)
  holder=tk.Frame(canvas,bg=BG);wid=canvas.create_window((0,0),window=holder,anchor='nw')
  holder.bind('<Configure>',lambda e:canvas.configure(scrollregion=canvas.bbox('all')));canvas.bind('<Configure>',lambda e:canvas.itemconfigure(wid,width=e.width))
  def wheel(e):canvas.yview_scroll(-1 if e.delta>0 else 1,'units')
  for w in (canvas,holder):w.bind('<Enter>',lambda e:self.root.bind_all('<MouseWheel>',wheel));w.bind('<Leave>',lambda e:self.root.unbind_all('<MouseWheel>'))
  return holder
 def _job_status_color(self,status):
  return TEAL if status=='VERIFIED' else WARN if status in ('FAILED','Canceled') else TEXT
 def _job_action_state(self,d):
  active=d['status'] in ('Queued','Connecting','Downloading','Processing','Converting','Verifying','Retrying')
  file_path=d.get('file') or ''
  has_file=bool(file_path and Path(file_path).is_file())
  can_convert=bool(has_file and d['kind']=='download' and Path(file_path).suffix.lower() in ('.mp4','.mkv','.webm','.mov'))
  return (active,has_file,file_path if has_file else '',can_convert)
 def _render_job_buttons(self,buttons,jid,d):
  for child in buttons.winfo_children():child.destroy()
  active,has_file,file_path,can_convert=self._job_action_state(d)
  if active:
   self.button(buttons,'Cancel',lambda j=jid:self.cancel(j)).pack(side='left')
  if has_file:
   self.button(buttons,'Open File',lambda p=file_path:os.startfile(p)).pack(side='left',padx=5)
   if can_convert:
    self.button(buttons,'Convert to Compatible MP4',lambda p=file_path:self.add_conversion(p)).pack(side='left')
 def page_downloads(self):
  self.header('Downloads','Live progress, cancellation and compatible video conversion.')
  holder=self.scroller()
  self.job_widgets={}
  if not self.jobs:self.text(holder,'No jobs this session yet.',12,color=MUTED).pack(anchor='w');return
  for jid,d in self.jobs.items():
   c=self.card(holder);c.pack(fill='x',pady=6)
   self.text(c,d['mode'],11,bold=True,bg=CARD).pack(anchor='w')
   display_url=d.get('display_url') or d['url']
   self.text(c,display_url[:200],9,color=MUTED,bg=CARD,wraplength=710,justify='left').pack(anchor='w',pady=4)
   status_label=self.text(c,d['status']+'  '+d['detail'][:140],10,color=self._job_status_color(d['status']),bg=CARD,wraplength=710,justify='left');status_label.pack(anchor='w')
   bar=ttk.Progressbar(c,style='MV.Horizontal.TProgressbar',maximum=100,value=d['pct']);bar.pack(fill='x',pady=(9,6))
   buttons=tk.Frame(c,bg=CARD);buttons.pack(anchor='w')
   self._render_job_buttons(buttons,jid,d)
   self.job_widgets[jid]={'status':status_label,'bar':bar,'buttons':buttons,'state':self._job_action_state(d)}
 def refresh_downloads(self):
  if set(self.job_widgets.keys())!=set(self.jobs.keys()):
   self.show('Downloads');return
  for jid,d in self.jobs.items():
   w=self.job_widgets.get(jid)
   if not w:continue
   if not w['status'].winfo_exists():
    self.show('Downloads');return
   w['status'].config(text=d['status']+'  '+d['detail'][:140],fg=self._job_status_color(d['status']))
   w['bar']['value']=d['pct']
   new_state=self._job_action_state(d)
   if new_state!=w['state']:
    self._render_job_buttons(w['buttons'],jid,d)
    w['state']=new_state
 def page_library(self):
  self.header('Library','Saved links and completed media records.')
  holder=self.scroller()
  for item in reversed(self.library[-150:]):
   c=self.card(holder);c.pack(fill='x',pady=5)
   self.text(c,item.get('type','Link')+' • '+item.get('date',''),9,color=TEAL,bg=CARD).pack(anchor='w')
   self.text(c,item.get('title') or item.get('url',''),10,bg=CARD,wraplength=710,justify='left').pack(anchor='w')
 def page_history(self):
  self.header('History','Persistent records across application restarts.')
  holder=self.scroller()
  for item in reversed(self.history[-150:]):
   c=self.card(holder);c.pack(fill='x',pady=5)
   self.text(c,item.get('date','')+' • '+item.get('status',''),10,color=TEAL if item.get('status')=='VERIFIED' else WARN,bg=CARD).pack(anchor='w')
   self.text(c,item.get('name') or item.get('error',''),10,bg=CARD,wraplength=710,justify='left').pack(anchor='w')
 def page_settings(self):
  self.header('Settings','Portable data, media tools and backups.')
  c=self.card(self.content);c.pack(fill='x',padx=30)
  self.text(c,'Downloads: '+str(self.folder),10,bg=CARD,wraplength=710).pack(anchor='w')
  row=tk.Frame(c,bg=CARD);row.pack(anchor='w',pady=9)
  self.button(row,'Change folder',self.choose_folder).pack(side='left');self.button(row,'Open folder',lambda:os.startfile(str(self.folder))).pack(side='left',padx=8)
  self.text(c,'Move your saved data',12,bold=True,bg=CARD).pack(anchor='w',pady=(16,6))
  row=tk.Frame(c,bg=CARD);row.pack(anchor='w')
  self.button(row,'Import old version',self.import_old).pack(side='left');self.button(row,'Export data backup',self.backup).pack(side='left',padx=7);self.button(row,'Restore backup',self.restore).pack(side='left')
  self.button(c,'Convert existing video',self.choose_conversion).pack(anchor='w',pady=(14,8))
  t=core.tools(ROOT);self.text(c,'Tools: '+', '.join(k+': '+('Ready' if v else 'Missing') for k,v in t.items()),10,color=MUTED,bg=CARD,wraplength=710).pack(anchor='w',pady=8)
  self.text(c,'Portable data folder: '+str(DATA),9,color=MUTED,bg=CARD,wraplength=710).pack(anchor='w')
 def choose_folder(self):
  name=filedialog.askdirectory(initialdir=str(self.folder))
  if name:
   self.folder=Path(name).resolve()
   self.settings['folder']=_folder_for_settings(self.folder,ROOT)
   save('settings.json',self.settings);self.show('Settings')
 def import_old(self):
  if not migration:messagebox.showerror('Import','Migration module unavailable');return
  source=filedialog.askdirectory(title='Select previous MeshVault version folder')
  if not source:return
  if not messagebox.askyesno('Import','Copy media and merge saved links/history? Originals will remain.'):return
  win=tk.Toplevel(self.root);win.title('Importing');win.geometry('500x150');win.configure(bg=CARD)
  label=tk.StringVar(value='Preparing import...');tk.Label(win,textvariable=label,bg=CARD,fg=TEXT,wraplength=460).pack(pady=12)
  bar=ttk.Progressbar(win,maximum=100,style='MV.Horizontal.TProgressbar');bar.pack(fill='x',padx=25,pady=10)
  win.protocol('WM_DELETE_WINDOW',lambda:None)
  def work():
   try:
    result=migration.import_folder(source,DATA,self.folder,lambda done,total,name,copied,skipped:self.events.put(('import_progress',label,bar,done,total,name,copied,skipped)))
    self.events.put(('import_done',win,result))
   except Exception as exc:self.events.put(('import_error',win,str(exc)))
  threading.Thread(target=work,daemon=True).start()
 def backup(self):
  if not migration:return
  name=filedialog.asksaveasfilename(defaultextension='.zip',initialfile='MeshVault_Data_Backup.zip',filetypes=[('ZIP','*.zip')])
  if name:
   try:migration.export_backup(DATA,name);messagebox.showinfo('Backup','Saved records only. Media is not included.')
   except Exception as exc:messagebox.showerror('Backup',str(exc))
 def restore(self):
  if not migration:return
  name=filedialog.askopenfilename(filetypes=[('ZIP','*.zip')])
  if name and messagebox.askyesno('Restore','Merge saved links and history?'):
   try:migration.restore_backup(name,DATA);self.library=read('library.json',[]);self.history=read('history.json',[]);messagebox.showinfo('Restore','Completed')
   except Exception as exc:messagebox.showerror('Restore',str(exc))
 def choose_conversion(self):
  name=filedialog.askopenfilename(filetypes=[('Video','*.mp4 *.mkv *.webm *.mov')])
  if name:self.add_conversion(name)
 def add(self):
  raw_url=self.url.get().strip();p=urlsplit(raw_url)
  if p.scheme!='https' or not p.hostname or p.username or p.password:messagebox.showwarning('Link','Enter a valid HTTPS URL');return
  url=normalize_url(raw_url)
  if self.mode.get()=='Save link only':
   if any(normalize_url(x.get('url',''))==url for x in self.library):messagebox.showinfo('Library','Already saved');return
   self.library.append({'type':'Link','url':url,'date':datetime.date.today().isoformat()});save('library.json',self.library);self.url.set('');self.show('Library');return
  self.new_job('download',url,self.mode.get(),self.quality.get());self.url.set('')
 def add_conversion(self,path):self.new_job('conversion',str(path),'Convert existing file','')
 def new_job(self,kind,url,mode,quality):
  display_url=_portable_media_ref(url,self.folder,ROOT) if kind=='conversion' else url
  self.seq+=1;jid=self.seq;self.jobs[jid]={'kind':kind,'url':url,'display_url':display_url,'mode':mode,'quality':quality,'status':'Queued','detail':'Waiting','pct':0,'control':core.Control()}
  self.pending.append(jid);self.start_next();self.show('Downloads')
 def start_next(self):
  if self.active is not None or not self.pending:return
  jid=self.pending.pop(0);self.active=jid;d=self.jobs[jid]
  def update(stage,pct,detail):self.events.put(('progress',jid,stage,pct,detail))
  def work():
   try:
    t=core.tools(ROOT)
    if d['kind']=='conversion':path=core.convert(d['url'],t,d['control'],update)
    else:path=core.download(d['url'],d['mode'],d['quality'],self.folder,t,d['control'],update)
    if d['control'].cancelled.is_set():raise core.Cancelled()
    self.events.put(('done',jid,str(path)))
   except core.Cancelled:self.events.put(('canceled',jid))
   except Exception as exc:self.events.put(('canceled',jid) if d['control'].cancelled.is_set() else ('fail',jid,str(exc)))
   finally:self.events.put(('next',jid))
  threading.Thread(target=work,daemon=True).start()
 def cancel(self,jid):
  if not messagebox.askyesno('Cancel job','Stop this job? The original file will remain. Incomplete files may remain.'):return
  d=self.jobs[jid];d['control'].stop()
  if jid in self.pending:self.pending.remove(jid);d['status']='Canceled';self.record(d,'CANCELED')
  else:d['status']='Canceling'
  self.show('Downloads')
 def record(self,d,status,name='',error=''):
  saved_ref=d.get('display_url') or d['url']
  self.history.append({'date':datetime.datetime.now().isoformat(timespec='minutes'),'status':status,'mode':d['mode'],'url':saved_ref,'name':name,'error':error});save('history.json',self.history)
 def poll(self):
  dirty=False
  try:
   while True:
    e=self.events.get_nowait();typ=e[0]
    if typ=='progress':
     _,jid,stage,pct,detail=e;d=self.jobs[jid]
     if not d['control'].cancelled.is_set():d['status']=stage;d['detail']=detail;d['pct']=pct if pct is not None else d['pct'];dirty=True
    elif typ=='done':
     _,jid,path=e;d=self.jobs[jid];d.update(status='VERIFIED',detail=Path(path).name,pct=100,file=path);self.record(d,'VERIFIED',name=Path(path).name)
     saved_ref=d.get('display_url') or d['url']
     self.library.append({'type':'Download','url':saved_ref,'title':Path(path).name,'date':datetime.date.today().isoformat()});save('library.json',self.library);dirty=True
    elif typ=='fail':
     _,jid,error=e;d=self.jobs[jid];d.update(status='FAILED',detail=error);self.record(d,'FAILED',error=error);dirty=True
    elif typ=='canceled':
     d=self.jobs[e[1]];d['status']='Canceled';self.record(d,'CANCELED');dirty=True
    elif typ=='next':self.active=None;self.start_next()
    elif typ=='import_progress':
     _,label,bar,done,total,name,copied,skipped=e;bar['value']=min(100,done*100/total) if total else 100;label.set(f'{name}\n{copied} copied, {skipped} skipped')
    elif typ=='import_done':
     _,win,result=e;win.destroy();self.library=read('library.json',[]);self.history=read('history.json',[])
     summary=(
      f"Media copied: {result.get('copied',0)}\n"
      f"Skipped (already present): {result.get('skipped',0)}\n"
      f"Library entries: {result.get('library',0)}\n"
      f"History entries: {result.get('history',0)}"
     )
     messagebox.showinfo('Import Complete',summary)
    elif typ=='import_error':
     _,win,error=e;win.destroy();messagebox.showerror('Import',error)
  except queue.Empty:pass
  if dirty and self.page=='Downloads':self.refresh_downloads()
  self.root.after(180,self.poll)
 def close(self):
  if self.active is not None and not messagebox.askyesno('Exit','A job is active. Cancel it and exit?'):return
  if self.active is not None:self.jobs[self.active]['control'].stop()
  self.root.destroy()
if __name__=='__main__':
 root=tk.Tk();App(root);root.mainloop()
