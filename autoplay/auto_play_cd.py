#!/usr/bin/env python3
"""Per-user audio CD automation. Track data is never written by this program."""
import argparse, contextlib, fcntl, json, os, plistlib, re
import subprocess as sp, sys, time
from pathlib import Path
os.umask(0o077)
HOME = Path.home()
BASE = HOME/'Library/Application Support/CD-Autoplay'
APP = Path('/Applications/NeteaseMusic.app')
BUNDLE = 'com.netease.163music'
PLAYERS = ['tingdisc','manual','netease','afplay','mpv','iina']
def run(argv, timeout=12):
    return sp.run(argv, stdout=sp.PIPE, stderr=sp.PIPE, text=True, errors='replace',timeout=timeout)
def read(name, default=None):
    try: return json.loads((BASE/name).read_text())
    except FileNotFoundError: return default
def save(name, data):
    tmp=BASE/(name+'.new')
    tmp.write_text(json.dumps(data, ensure_ascii=False)+'\n')
    tmp.replace(BASE/name)
def note(msg):
    print(time.strftime('%F %T'),msg,flush=True)
    log=BASE/'events.log'
    if log.exists() and log.stat().st_size>65536: log.replace(BASE/'events.previous.log')
    with log.open('a') as f: print(time.strftime('%F %T'),msg,file=f)
@contextlib.contextmanager
def lock(name):
    with (BASE/name).open('a') as f:
        fcntl.flock(f, fcntl.LOCK_EX)
        yield
def mount_rows(text):
    for line in text.splitlines():
        m=re.fullmatch(r'(/dev/disk\d+(?:s\d+)?) on (/Volumes/[^/]+) \(cddafs(?:, [^)]*)?\)',line)
        if m: yield m.groups()
def mounts():
    p=run(['/sbin/mount'])
    if p.returncode: raise RuntimeError('无法读取挂载列表')
    return dict(mount_rows(p.stdout))
def token(dev, root):
    # The registry entry persists for one physical insertion only.
    reg=run(['/usr/sbin/ioreg','-r','-c','IOCDMedia','-d','1','-l','-w0']).stdout
    for block in reg.split('+-o '):
        if '"BSD Name" = "'+dev.split('/')[-1]+'"' in block:
            m=re.search(r'\bid (0x[0-9a-fA-F]+),',block)
            if m: return dev+':'+m[1]
    st=os.stat(root)
    return dev+':'+str(st.st_dev)+':'+str(st.st_ctime_ns)
def sortkey(path):
    return tuple(int(x) if x.isdecimal() else x.casefold()
                 for x in re.split(r'(\d+)',path.name))
def tracks(root):
    return sorted((p for p in Path(root).iterdir() if p.suffix.casefold()=='.aiff'
                   and not p.is_symlink() and p.is_file()),key=sortkey)
def valid(dev,root,key):
    return mounts().get(dev)==root and token(dev,root)==key
def command(player, paths):
    if player=='netease':
        if not APP.is_dir():return None
        with (APP/'Contents/Info.plist').open('rb') as fp:
            if plistlib.load(fp).get('CFBundleIdentifier')!=BUNDLE:return None
        return ['/usr/bin/open','-a',str(APP),*map(str, paths)]
    if player=='iina' and Path('/Applications/IINA.app').is_dir():
        return ['/usr/bin/open','-a','/Applications/IINA.app',*map(str,paths)]
    if player=='mpv' and Path('/opt/homebrew/bin/mpv').is_file():
        return ['/opt/homebrew/bin/mpv','--no-config','--no-video','--cache-on-disk=no','--',*map(str,paths)]
    return None
def stopping(key):
    return read('stop.json')==key
def external(cmd, key):
    child=sp.Popen(cmd,stdin=sp.DEVNULL,stdout=sp.DEVNULL,stderr=sp.DEVNULL)
    try:
        while child.poll() is None:
            if stopping(key): return False
            time.sleep(.25)
        if child.returncode: raise RuntimeError('播放进程退出，返回码 '+str(child.returncode))
        return True
    finally:
        if child.poll() is None:
            child.terminate()
            child.wait(timeout=5)
def play(dev,root,key,player,paths):
    cmd=command(player,paths)
    if stopping(key) or not valid(dev,root,key): return
    if cmd and player in ('netease','iina'):
        p=run(cmd,timeout=25)
        if p.returncode==0:
            note(f'已将 {len(paths)} 轨按顺序交给 {player}，未假定持续播放成功')
            return
        note(f'{player} 打开失败，改用 afplay')
    elif cmd and player=='mpv':
        external(cmd,key)
        return
    elif player!='afplay':note(f'{player} 不可用，改用 afplay')
    for path in paths:
        if stopping(key) or not valid(dev,root,key):return
        if not external(['/usr/bin/afplay',str(path)],key):return
    note('afplay 已播放完毕')
def scan(force=False, override=None):
    with lock('scan.lock'):
        volumes=mounts()
        prev=read('seen.json',{})
        if not volumes:
            if prev:save('seen.json',{})
            if force: print('未发现已挂载的音乐 CD。')
            return
        if len(volumes)!=1:
            note('检测到多个音乐 CD，跳过自动播放以避免抢占。')
            return
        dev,root=next(iter(volumes.items()))
        key=token(dev,root)
        if not force and prev.get(dev)==key:return
        if stopping(key) and not force:return
        if force: save('stop.json',None)
        # Only for a newly detected disc; manual play and duplicate events never quit Music.
        helper=BASE/'music-on-insert'
        if not force and helper.is_file() and read('config.json',{}).get('quietMusic',False):
            start=time.monotonic()
            try:
                result=run([str(helper),dev],timeout=4)
                if result.stdout.strip():note(result.stdout.strip())
            except (OSError,sp.TimeoutExpired):
                note('插盘时无法核对音乐启动状态，继续处理。')
            time.sleep(max(0,1.7-(time.monotonic()-start)))
        else:
            time.sleep(1.7)
        player=override or read('config.json',{}).get('player','tingdisc')
        if player not in PLAYERS: raise ValueError('未知播放器')
        if player in ('tingdisc','manual'):
            if not valid(dev,root,key) or stopping(key):return
            if player=='tingdisc':
                app=HOME/'Applications/听碟.app'
                if not app.is_dir() or run(['/usr/bin/open','-a',str(app),'tingdisc://play'],timeout=25).returncode:
                    note('无法打开听碟，请检查应用是否仍在用户应用程序目录中。')
                    return
            save('seen.json',{dev:key})
            return
        for _ in range(5):
            if not valid(dev,root,key) or stopping(key):return
            paths=tracks(root)
            if paths: break
            time.sleep(.75)
        else:
            note('未找到可读的 AIFF 音轨。请检查可移动卷访问权限。')
            return
        if stopping(key) or not valid(dev,root,key):return
        save('seen.json',{dev:key})
        play(dev,root,key,player,paths)
def holders(dev,root):
    p=run(['/usr/sbin/lsof','-nP','+c','0','-Fpcn'],timeout=25)
    if p.returncode!=0 or not p.stdout:
        raise RuntimeError('无法确认占用状态，请关闭播放器并重试。')
    owners={}
    pid=None
    for line in p.stdout.splitlines():
        if line.startswith('p'):pid=int(line[1:]);name='未知程序'
        elif line.startswith('c'):name=line[1:]
        elif line.startswith('n') and pid:
            file=line[1:]
            if (file==root or file.startswith(root+'/') or
                re.fullmatch(r'/dev/r?'+re.escape(Path(dev).name)+r'(s\d+)?',file)):
                owners[pid]=name
    return owners
def quit_netease():
    # NSRunningApplication.terminate sends a normal quit request, not a force quit.
    js='ObjC.import("AppKit"); var a=$.NSRunningApplication.runningApplicationsWithBundleIdentifier("com.netease.163music"); for(var i=0;i<a.count;i++){a.objectAtIndex(i).terminate;}'
    run(['/usr/bin/osascript','-l','JavaScript','-e',js])
def eject():
    with lock('eject.lock'):
        volumes=mounts()
        if not volumes:print('当前没有挂载的音乐 CD，未执行退盘。');return
        if len(volumes)!=1:raise RuntimeError('有多张音乐 CD，请用访达选择要弹出的光盘。')
        dev,root=next(iter(volumes.items()))
        key=token(dev,root)
        save('stop.json',key)
        time.sleep(.55)
        who=holders(dev,root)
        if any(n.startswith('NeteaseMu') for n in who.values()):
            print('网易云音乐正占用光盘，正在请求正常退出。',flush=True)
            quit_netease()
        for _ in range(8):
            if not who:break
            time.sleep(.65)
            who=holders(dev,root)
        if who:raise RuntimeError('仍在占用，请先关闭后重试：'+', '.join(sorted(set(who.values()))))
        drives=run(['/usr/bin/drutil','list'])
        indices=re.findall(r'^\s*(\d+)\s+\S',drives.stdout,re.M)
        if indices!=['1']:raise RuntimeError('无法唯一定位光驱，请通过访达弹出。')
        if not valid(dev,root,key):raise RuntimeError('光盘已发生变化，已取消退盘。')
        p=run(['/usr/bin/drutil','-drive','1','tray','eject'],timeout=40)
        if p.returncode:raise RuntimeError('退盘失败，未强制卸载。'+p.stderr.strip())
        for _ in range(12):
            if mounts().get(dev)!=root:
                note('光盘已卸载，已发送弹出指令。')
                return
            time.sleep(.5)
        raise RuntimeError('仍检测到挂载的音乐 CD，请检查光驱。')
def main():
    ap=argparse.ArgumentParser()
    ap.add_argument('mode',choices=['scan','play','eject','status'],nargs='?',default='scan')
    ap.add_argument('--player',choices=PLAYERS)
    args=ap.parse_args()
    if args.mode=='eject': eject()
    elif args.mode=='status':
        print('播放器',read('config.json'),'音乐 CD 卷',mounts())
    else: scan(args.mode=='play',args.player)
if __name__=='__main__':
    try:main()
    except Exception as exc:
        if BASE.is_dir():note('错误 '+str(exc))
        print(str(exc),file=sys.stderr)
        sys.exit(1)
