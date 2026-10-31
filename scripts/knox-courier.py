#!/usr/bin/env python3
"""Mac CLI: fixed file-mailbox operations transported over SSH; standard library only."""
import argparse
import base64
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import time
import uuid

HERE = Path(__file__).resolve().parent
REMOTE_MOD = '/home/deck/.local/share/Steam/steamapps/compatdata/108600/pfx/drive_c/users/steamuser/Zomboid/mods/KnoxCourier'


def remote(args):
    packet = base64.b64encode(json.dumps(args).encode()).decode()
    try:
        p = subprocess.run(['ssh', '-o', 'BatchMode=yes', '-o', 'ConnectTimeout=8', 'steamdeck',
                            'python3 - ' + packet], input=(HERE / 'deck_mailbox.py').read_text(),
                           text=True, capture_output=True, timeout=25)
    except subprocess.TimeoutExpired as e:
        raise RuntimeError('SSH timeout; outcome unknown. Inspect the printed ID; never blindly retry.') from e
    if p.returncode:
        raise RuntimeError(p.stdout.strip() or p.stderr.strip())
    return json.loads(p.stdout)


def deploy():
    print(json.dumps(remote({'op': 'prepare'})), flush=True)
    checksums = {}
    for name in ['common', '42']:
        source = HERE.parent / name
        for p in source.rglob('*'):
            if p.is_symlink():
                raise ValueError('payload symlinks prohibited')
            if p.is_file() and p.name != '.DS_Store':
                checksums[str(p.relative_to(HERE.parent))] = hashlib.sha256(p.read_bytes()).hexdigest()
        subprocess.run(['rsync', '-a', '--delete', '--exclude=.DS_Store', str(source) + '/',
                        'steamdeck:' + REMOTE_MOD + '/' + name + '/'], check=True)
    return remote({'op': 'verify', 'checksums': checksums})


def main():
    p = argparse.ArgumentParser(description=__doc__)
    sub = p.add_subparsers(dest='op', required=True)
    for op in ['ready', 'deploy', 'enable-global']:
        sub.add_parser(op)
    r = sub.add_parser('result'); r.add_argument('id')
    resolve = sub.add_parser('resolve-empty', help='only after user confirms no items from a failed configuration')
    resolve.add_argument('id'); resolve.add_argument('--save', required=True); resolve.add_argument('--player', required=True)
    for action in ['give', 'vehicle', 'key']:
        g = sub.add_parser(action)
        g.add_argument('source' if action == 'key' else ('item' if action == 'give' else 'vehicle'),
                       help='successful spawn UUID' if action == 'key' else 'exact registered Module.Type')
        if action == 'give':
            g.add_argument('--quantity', type=int, default=1, choices=range(1, 21))
            g.add_argument('--configuration', choices=['marz_ak74', 'marz_545_drum', 'marz_car15', 'marz_556_150', 'viewpoint_starter'], default=None)
        else:
            g.set_defaults(quantity=1)
        g.add_argument('--save', required=True, help='exact mode/save from ready')
        g.add_argument('--player', required=True, help='exact character name from ready')
        g.add_argument('--id', default=None, help='existing IDs inspect only, never replay')
        g.add_argument('--wait', type=int, default=12, choices=range(0, 31))
    a = p.parse_args()
    if a.op == 'deploy':
        result = deploy()
    elif a.op == 'enable-global':
        result = remote({'op': 'enable'})
    else:
        packet = vars(a).copy(); packet.pop('wait', None)
        if a.op in ['give', 'vehicle', 'key']:
            packet['id'] = a.id or str(uuid.uuid4())
            print(json.dumps({'id': packet['id'], 'state': 'submitting'}), flush=True)
        result = remote(packet)
        if a.op in ['give', 'vehicle', 'key']:
            deadline = time.monotonic() + a.wait
            while result['state'] == 'pending' and time.monotonic() < deadline:
                time.sleep(2)
                result = remote({'op': 'result', 'id': packet['id']})
    print(json.dumps(result, indent=2, ensure_ascii=False))
    return 0 if result['state'] in ['ready', 'success', 'verified', 'enabled_globally', 'reconciled'] else 2


if __name__ == '__main__':
    try:
        sys.exit(main())
    except (RuntimeError, ValueError, subprocess.SubprocessError) as e:
        print(str(e), file=sys.stderr); sys.exit(1)
