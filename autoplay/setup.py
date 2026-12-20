"""Prepare an optional launch agent for a fresh install. Never load it automatically."""
import os
import plistlib
import sys
from pathlib import Path

LABEL = 'local.audio-cd.autoplay'


def prepare(home, python):
    if not python.is_absolute() or any(c.isspace() for c in str(python)):
        raise ValueError("Use a Python interpreter with an absolute, space-free path.")
    config = home / 'Library/Application Support/CD-Autoplay/config.json'
    script = home / '.local/bin/auto_play_cd.py'
    plist = home / 'Library/LaunchAgents' / (LABEL + '.plist')
    if not (home / 'Applications/听碟.app').is_dir():
        raise FileNotFoundError('Install 听碟.app in ~/Applications first.')
    for path in [config.parent, script, plist]:
        if os.path.lexists(path):
            raise FileExistsError(f'Existing installation or file kept at {path}')
    source = Path(__file__).with_name('auto_play_cd.py').read_text(encoding='utf8')
    body = f'#!{python} -I\n' + source.split('\n', 1)[1]
    compile(body, str(script), 'exec')
    agent = dict(Label=LABEL, ProgramArguments=[str(python), '-I', '-B', str(script), 'scan'],
                 LimitLoadToSessionType='Aqua', ProcessType='Background',
                 RunAtLoad=True, StartOnMount=True, WatchPaths=['/Volumes'], ThrottleInterval=3)
    plist.parent.mkdir(parents=True, exist_ok=True)
    script.parent.mkdir(parents=True, exist_ok=True)
    config.parent.mkdir(parents=True, mode=0o700)
    with config.open('x') as out:
        out.write('{"player":"tingdisc","quietMusic":false}\n')
    with script.open('x', encoding='utf8') as out:
        out.write(body)
    script.chmod(0o700)
    with plist.open('xb') as out:
        plistlib.dump(agent, out)
    return plist


if __name__ == '__main__':
    os.umask(0o077)
    print(prepare(Path.home(), Path(sys.executable)))
