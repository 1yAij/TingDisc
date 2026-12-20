"""Use a temporary home and simulated volumes, with no real mount or launch."""
import plistlib
import runpy
import sys
import tempfile
from pathlib import Path
from types import SimpleNamespace

here = Path(__file__).resolve().parent
prepare = runpy.run_path(str(here / 'setup.py'))['prepare']
with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    (root / 'Applications/听碟.app').mkdir(parents=True)
    plist = prepare(root, Path(sys.executable))
    args = plistlib.loads(plist.read_bytes())['ProgramArguments']
    assert args[-1] == 'scan'
    try:
        prepare(root, Path(sys.executable))
    except FileExistsError:
        pass
    else:
        raise AssertionError('installer should preserve an existing setup')
    env = runpy.run_path(args[-2])['scan'].__globals__
    calls = []
    env.update(HOME=root, BASE=root / 'Library/Application Support/CD-Autoplay',
               time=SimpleNamespace(sleep=lambda _: None),
               mounts=lambda: {'/dev/disk6': '/Volumes/MOCK'}, token=lambda *a: 'disc',
               run=lambda argv, **kw: calls.append(argv) or SimpleNamespace(returncode=0))
    assert env['read']('config.json') == dict(player='tingdisc', quietMusic=False)
    assert not list(env['mount_rows']('/dev/disk3 on /Volumes/DATA (apfs, local)'))
    env['scan']()
    env['scan']()
    assert len(calls) == 1 and calls[0][-1] == 'tingdisc://play'
    env['scan'](True, 'manual')
    assert len(calls) == 1
    env['mounts'] = lambda: {}
    env['scan']()
    assert env['read']('seen.json') == {}
    print('OK: fresh install, overwrite refusal, CD detection, deduplication, manual mode, removal')
