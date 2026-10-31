"""Fixed SSH file operations. This module is sent to python3 on the Deck, never to Lua."""
import base64
import fcntl
import hashlib
import json
import math
import os
from pathlib import Path
import re
import sys
import time

STEAM = Path('/home/deck/.local/share/Steam')
ROOT = STEAM / 'steamapps/compatdata/108600/pfx/drive_c/users/steamuser/Zomboid'
BOX = ROOT / 'Lua/KnoxCourier'
MOD = ROOT / 'mods/KnoxCourier'


def safe(path):
    # Refuse symlink redirection, including any parent of the destination.
    for p in (path, *path.parents):
        if p.is_symlink():
            raise ValueError('symlink destination: ' + str(p))
    return path


def preflight():
    for p in [STEAM / 'steamapps/libraryfolders.vdf', STEAM / 'steamapps/appmanifest_108600.acf', ROOT / 'mods/default.txt']:
        if not safe(p).is_file():
            raise ValueError('missing expected Proton installation: ' + str(p))
    manifest = (STEAM / 'steamapps/appmanifest_108600.acf').read_text()
    if not re.search(r'"appid"\s+"108600"', manifest):
        raise ValueError('wrong Steam app manifest')
    safe(MOD); safe(BOX)


def read(path):
    if not safe(path).exists():
        return None
    text = path.read_text(encoding='utf-8')
    if len(text) > 8192:
        raise ValueError('oversized mailbox file')
    result = {}
    for line in text.splitlines():
        k, sep, v = line.partition('=')
        if not sep or k in result or len(line) > 512:
            raise ValueError('incomplete or malformed mailbox file: ' + str(path))
        result[k] = v
    if result.get('end') != '1':
        raise ValueError('unsealed mailbox file: ' + str(path))
    return result


def encode(fields):
    lines = []
    for k, v in fields.items():
        v = str(v)
        if '\n' in v or '\r' in v or len(v) > 480:
            raise ValueError('invalid field')
        lines.append(k + '=' + v)
    return '\n'.join(lines) + '\nend=1\n'


def atomic(path, text):
    safe(path)
    tmp = safe(path.with_name(path.name + '.tmp'))
    with tmp.open('w', encoding='utf-8') as f:
        f.write(text); f.flush(); os.fsync(f.fileno())
    os.replace(tmp, path)


def valid_id(value):
    if not re.fullmatch(r'[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}', value):
        raise ValueError('invalid UUID')
    return value


def result(request_id):
    request_id = valid_id(request_id)
    receipt = read(BOX / 'receipts' / (request_id + '.txt'))
    if receipt:
        intent = read(BOX / 'requests' / (request_id + '.txt'))
        if receipt.get('id') != request_id or receipt.get('state') not in ['success', 'error', 'uncertain']:
            raise ValueError('receipt identity/state mismatch; do not replay')
        vehicle = intent and intent.get('version') in ['2', '3'] and intent.get('action') in ['spawn_vehicle', 'vehicle_key']
        key_only = vehicle and intent['action'] == 'vehicle_key'
        with_key = vehicle and intent['version'] == '3'
        keys = ['id', 'save', 'player', 'quantity', 'session']
        keys += ['version', 'action', 'vehicle'] if vehicle else ['item']
        if intent and intent.get('version') == '4':
            keys += ['version', 'action', 'configuration']
            if receipt['state'] == 'success' and (receipt.get('reason') != 'added_to_live_inventory' or receipt.get('configured') != str(int(intent['quantity']) * (20 if intent['configuration'] == 'viewpoint_starter' else 1)) or receipt.get('rounds') != {'marz_545_drum': '100', 'marz_556_150': '150', 'marz_ak74': '0', 'marz_car15': '0', 'viewpoint_starter': '1250'}.get(intent['configuration'])):
                raise ValueError('configured success missing verified configuration; do not replay')
        if key_only:
            keys += ['source', 'sqlid']
        if not intent or any(receipt.get(k) != intent.get(k) for k in keys):
            raise ValueError('receipt does not match archived intent; do not replay')
        count_field = 'keyadded' if key_only else ('spawned' if vehicle else 'added')
        if receipt['state'] == 'success' and receipt.get(count_field) != str(int(intent['quantity']) * (20 if intent.get('configuration') == 'viewpoint_starter' else 1)):
            raise ValueError('inconsistent success count; do not replay')
        if vehicle and receipt['state'] == 'success':
            reason = 'matching_key_added_to_inventory' if key_only else ('spawned_in_live_world_with_key' if with_key else 'spawned_in_live_world')
            if receipt.get('reason') != reason:
                raise ValueError('vehicle success missing world confirmation; do not replay')
            if key_only and receipt.get('spawned') != '0':
                raise ValueError('key-only receipt reports unexpected spawn; do not replay')
            if with_key:
                try:
                    if receipt.get('keyadded') != '1' or int(receipt['keyid']) < 0 or not re.fullmatch(r'[A-Za-z0-9_]+\.[A-Za-z0-9_]+', receipt['keytype']):
                        raise ValueError('matching key not confirmed')
                except (KeyError, ValueError) as e:
                    raise ValueError('vehicle success missing matching key evidence; do not replay') from e
            try:
                int(receipt['vehicleid']); int(receipt['sqlid'])
                coordinates = [float(receipt[k]) for k in ['x', 'y', 'z']]
                if not all(math.isfinite(v) and abs(v) < 10000000 for v in coordinates):
                    raise ValueError('invalid coordinates')
            except (KeyError, ValueError) as e:
                raise ValueError('vehicle success missing valid identity/location; do not replay') from e
        return receipt
    if safe(BOX / 'claims' / (request_id + '.txt')).exists():
        return {'id': request_id, 'state': 'uncertain', 'reason': 'claim_without_receipt_do_not_replay'}
    if safe(BOX / 'requests' / (request_id + '.txt')).exists():
        return {'id': request_id, 'state': 'pending', 'reason': 'submitted_no_game_receipt'}
    return {'id': request_id, 'state': 'unknown', 'reason': 'no_mailbox_evidence_do_not_blindly_retry'}


def empty_configuration_failure(request_id, save, player):
    prior = result(request_id)
    if (prior.get('state') != 'uncertain' or prior.get('reason') != 'configuration_exception_do_not_replay'
            or prior.get('added') != '0' or prior.get('version') != '4'
            or prior.get('save') != save or prior.get('player') != player):
        raise ValueError('only a matching pre-insertion configuration failure can be reconciled')
    return prior


def reconciled_empty(prior):
    path = BOX / 'resolutions' / (valid_id(prior['id']) + '.txt')
    resolution = read(path)
    if not resolution:
        return False
    empty_configuration_failure(prior['id'], prior['save'], prior['player'])
    return all(resolution.get(k) == v for k, v in {
        'id': prior['id'], 'save': prior['save'], 'player': prior['player'],
        'resolution': 'user_confirmed_no_items', 'version': '1'
    }.items())


def readiness():
    config = read(BOX / 'config.txt')
    s = read(BOX / 'status.txt')
    if not config or config.get('enabled') != 'true':
        return {'state': 'unready', 'reason': 'disabled'}
    if not s:
        return {'state': 'unready', 'reason': 'no_game_heartbeat_manual_load_needed'}
    age = int(time.time() * 1000) - int(float(s['timestamp']))
    s['age_ms'] = age
    if age < 0 or age > 10000:
        s['state'] = 'unready'; s['reason'] = 'stale_heartbeat_resume_or_load_game'
    return s


def handle(a):
    preflight()
    op = a['op']
    if op == 'prepare':
        for p in [MOD / 'common', MOD / '42', BOX, BOX / 'claims', BOX / 'receipts', BOX / 'requests']:
            safe(p).mkdir(parents=True, exist_ok=True)
        return {'state': 'prepared', 'root': str(ROOT)}
    if op == 'enable':
        # Back up configuration only; never edit databases, inventory or save files.
        p = ROOT / 'mods/default.txt'
        text = p.read_text()
        if not re.search(r'^\s*mod\s*=\s*KnoxCourier\s*,', text, re.M):
            matches = list(re.finditer(r'\bmods\s*\{', text))
            if len(matches) != 1:
                raise ValueError('unrecognized global mod list')
            backup = safe(p.with_name('default.txt.knoxcourier-' + str(time.time_ns()) + '.bak'))
            backup.write_bytes(p.read_bytes())
            at = matches[0].end()
            atomic(p, text[:at] + '\n    mod = KnoxCourier,' + text[at:])
        p = BOX / 'config.txt'
        if p.exists() and read(p) != {'version': '1', 'enabled': 'true', 'end': '1'}:
            safe(p.with_name('config.' + str(time.time_ns()) + '.bak')).write_bytes(p.read_bytes())
        atomic(p, encode({'version': '1', 'enabled': 'true'}))
        return {'state': 'enabled_globally', 'manual_restart_load_required': True}
    if op == 'verify':
        actual = {}
        for directory in ['common', '42']:
            for p in (MOD / directory).rglob('*'):
                safe(p)
                if p.is_file():
                    actual[str(p.relative_to(MOD))] = hashlib.sha256(p.read_bytes()).hexdigest()
        if actual != a['checksums']:
            raise ValueError('payload SHA-256 manifest differs')
        return {'state': 'verified', 'files': len(actual), 'algorithm': 'SHA-256'}
    if op == 'ready':
        return readiness()
    if op == 'result':
        return result(a['id'])
    if op == 'resolve-empty':
        # Explicit operator action only, after the user has checked inventory.
        # No claim/receipt/request is changed, removed, replayed or republished.
        request_id = valid_id(a['id'])
        with safe(BOX / 'submit.lock').open('a') as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            empty_configuration_failure(request_id, a['save'], a['player'])
            directory = safe(BOX / 'resolutions'); directory.mkdir(exist_ok=True)
            path = directory / (request_id + '.txt')
            old = read(path)
            fields = dict(version='1', id=request_id, save=a['save'], player=a['player'], resolution='user_confirmed_no_items')
            if old and any(old.get(k) != v for k, v in fields.items()):
                raise ValueError('resolution already has different evidence')
            if not old:
                atomic(path, encode(fields | dict(timestamp=int(time.time()*1000))))
            return {'id': request_id, 'state': 'reconciled', 'reason': 'user_confirmed_no_items_original_evidence_preserved'}
    if op not in ['give', 'vehicle', 'key']:
        raise ValueError('unsupported operation')
    key_only = op == 'key'
    vehicle = op in ['vehicle', 'key']
    type_field = 'vehicle' if vehicle else 'item'
    action = 'vehicle_key' if key_only else ('spawn_vehicle' if vehicle else 'give')
    request_id = valid_id(a['id'])
    if key_only:
        source_id = valid_id(a['source'])
        source = result(source_id)
        if source.get('state') != 'success' or source.get('action') != 'spawn_vehicle' or source.get('spawned') != '1' or any(source.get(k) != a[k] for k in ['save', 'player']):
            raise ValueError('successful vehicle spawn receipt for intended save/player required')
        if int(source['sqlid']) < 1:
            raise ValueError('persistent vehicle identity unavailable')
        a = a | {'vehicle': source['vehicle'], 'sqlid': source['sqlid']}
    if not re.fullmatch(r'[A-Za-z0-9_]+\.[A-Za-z0-9_]+', a[type_field]) or len(a[type_field]) > 160:
        raise ValueError('full registered type required')
    if type(a['quantity']) is not int or not 1 <= a['quantity'] <= 20:
        raise ValueError('quantity must be 1..20')
    if vehicle and a['quantity'] != 1:
        raise ValueError('vehicle quantity must be one')
    configuration = a.get('configuration')
    configurations = {'marz_ak74': 'MarzGuns.AK74', 'marz_545_drum': 'MarzGuns.545x39Magazine100_Drum', 'marz_car15': 'MarzGuns.CAR15', 'marz_556_150': 'MarzGuns.556x45Magazine150_STANAG', 'viewpoint_starter': 'Base.Bag_ALICEpack_Army'}
    if configuration is not None and (vehicle or configuration not in configurations or a[type_field] != configurations[configuration]):
        raise ValueError('configuration does not match supported item')
    if configuration == 'viewpoint_starter' and a['quantity'] != 1:
        raise ValueError('starter quantity must be one')
    # Serialize Mac callers; never replace a request whose outcome is unresolved.
    with safe(BOX / 'submit.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        archive = BOX / 'requests' / (request_id + '.txt')
        old = read(archive)
        if old:
            if old.get('action') != action:
                raise ValueError('ID already belongs to different intent')
            for key in ['save', 'player', type_field, 'quantity'] + (['source', 'sqlid'] if key_only else []):
                if old.get(key) != str(a[key]):
                    raise ValueError('ID already belongs to different intent')
            if old.get('configuration') != configuration:
                raise ValueError('ID already belongs to different configuration')
            return result(request_id)  # Inspection only; never resubmit an existing ID.
        if safe(BOX / 'claims' / (request_id + '.txt')).exists() or safe(BOX / 'receipts' / (request_id + '.txt')).exists():
            raise ValueError('ID has prior evidence; inspect result')
        old = read(BOX / 'request.txt')
        if old:
            prior = result(old['id'])
            if (prior['state'] not in ['success', 'error'] or prior.get('reason') == 'partial_delivery_do_not_replay') and not reconciled_empty(prior):
                raise ValueError('mailbox blocked by unresolved prior request ' + old['id'])
        s = readiness()
        if s['state'] != 'ready' or s['save'] != a['save'] or s['player'] != a['player']:
            raise ValueError('not ready for intended save/player; run ready')
        capability = 'vehicle_key' if key_only else ('spawn_vehicle_key' if vehicle else 'give')
        if configuration:
            capability = 'give_configured'
        if (vehicle or configuration) and capability not in s.get('capabilities', '').split(','):
            raise ValueError('running mod lacks ' + ('configured-item capability' if configuration else 'matching-key capability') + '; manually restart/load the updated mod')
        request = {'version': '4' if configuration else ('3' if vehicle else '1'), 'id': request_id, 'action': action, 'save': a['save'], 'player': a['player'],
                   'slot': s['slot'], 'session': s['session'], type_field: a[type_field], 'quantity': a['quantity'],
                   'expires': int(time.time() * 1000) + 30000}
        if configuration:
            request['configuration'] = configuration
        if key_only:
            request.update(source=a['source'], sqlid=a['sqlid'])
        text = encode(request)
        # An interruption between archive and slot publication stays pending, never replayed.
        atomic(archive, text)
        atomic(BOX / 'request.txt', text)
        return {'id': request_id, 'state': 'pending', 'reason': 'await_game_receipt'}


if __name__ == '__main__':
    try:
        print(json.dumps(handle(json.loads(base64.b64decode(sys.argv[1]))), ensure_ascii=False))
    except Exception as e:
        print(json.dumps({'state': 'error', 'reason': str(e)}))
        sys.exit(1)
