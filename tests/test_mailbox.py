import importlib.util
from pathlib import Path
import tempfile
import subprocess
import time
import unittest
import uuid

spec = importlib.util.spec_from_file_location('mailbox', Path(__file__).resolve().parents[1] / 'scripts/deck_mailbox.py')
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)


class MailboxTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(); self.addCleanup(self.tmp.cleanup)
        m.STEAM = Path(self.tmp.name).resolve() / 'Steam'
        m.ROOT = m.STEAM / 'steamapps/compatdata/108600/pfx/drive_c/users/steamuser/Zomboid'
        m.BOX = m.ROOT / 'Lua/KnoxCourier'; m.MOD = m.ROOT / 'mods/KnoxCourier'
        (m.ROOT / 'mods').mkdir(parents=True)
        (m.STEAM / 'steamapps/libraryfolders.vdf').write_text('libraryfolders')
        (m.STEAM / 'steamapps/appmanifest_108600.acf').write_text('"appid" "108600"')
        (m.ROOT / 'mods/default.txt').write_text('VERSION = 1,\nmods\n{\n    mod = Existing,\n}\nmaps\n{\n}\n')
        m.handle({'op': 'prepare'}); m.handle({'op': 'enable'})
        self.status = dict(version='1', state='ready', save='Sandbox/NewSave', player='Test Survivor', slot='0', session='s', timestamp=int(time.time()*1000))
        m.atomic(m.BOX / 'status.txt', m.encode(self.status))
        self.intent = dict(op='give', id=str(uuid.uuid4()), item='Base.Pillow', quantity=1, save='Sandbox/NewSave', player='Test Survivor')

    def configured_intent(self, configuration='viewpoint_starter', item='Base.Bag_ALICEpack_Army'):
        self.status['capabilities'] = 'give,give_configured'
        m.atomic(m.BOX / 'status.txt', m.encode(self.status))
        return self.intent | dict(configuration=configuration, item=item)

    def test_configured_capability_and_type_validation(self):
        a = self.configured_intent()
        self.status['capabilities'] = 'give'
        m.atomic(m.BOX / 'status.txt', m.encode(self.status))
        with self.assertRaisesRegex(ValueError, 'configured-item capability'): m.handle(a)
        self.assertFalse((m.BOX / 'request.txt').exists())
        self.configured_intent()
        for change in [dict(quantity=2), dict(item='Base.Pillow'), dict(configuration='arbitrary')]:
            with self.subTest(change=change), self.assertRaises(ValueError): m.handle(a | change)
        self.assertFalse((m.BOX / 'request.txt').exists())

    def test_configured_receipt_requires_manifest_count_and_rounds(self):
        a = self.configured_intent(); m.handle(a)
        receipt = m.read(m.BOX / 'request.txt');receipt.pop('end')
        receipt.update(state='success', reason='added_to_live_inventory', added='20', configured='20', rounds='1250')
        path = m.BOX / 'receipts' / (a['id']+'.txt')
        for change in [dict(added='1'), dict(configured='19'), dict(rounds='0'), dict(configuration='marz_ak74'), dict(version='1'), dict(action='wrong'), dict(reason='unverified')]:
            with self.subTest(change=change):
                m.atomic(path, m.encode(receipt | change))
                with self.assertRaises(ValueError): m.result(a['id'])
        m.atomic(path, m.encode(receipt))
        self.assertEqual(m.result(a['id'])['state'], 'success')
        with self.assertRaisesRegex(ValueError, 'configuration'):
            m.handle(a | dict(configuration=None))

    def test_configured_real_file_roundtrip_and_restart_no_duplicate(self):
        a=self.configured_intent();m.handle(a)
        repo=Path(__file__).resolve().parents[1]
        args=['/opt/homebrew/bin/lua', 'tests/configured_file_runtime.lua', str(m.BOX.parent), str(int(time.time()*1000)), 's']
        first=subprocess.run(args,cwd=repo,check=True,capture_output=True,text=True)
        self.assertEqual(first.stdout.strip(),'20')
        self.assertEqual(m.result(a['id'])['state'],'success')
        second=subprocess.run(args,cwd=repo,check=True,capture_output=True,text=True)
        self.assertEqual(second.stdout.strip(),'0')

    def failed_configuration(self, **changes):
        a=self.configured_intent();m.handle(a)
        receipt=m.read(m.BOX/'request.txt');receipt.pop('end')
        receipt.update(state='uncertain',reason='configuration_exception_do_not_replay',added='0')
        receipt.update(changes)
        m.atomic(m.BOX/'receipts'/(a['id']+'.txt'),m.encode(receipt))
        return a

    def test_explicit_empty_resolution_preserves_evidence_and_never_replays(self):
        a=self.failed_configuration()
        paths=[m.BOX/'request.txt',m.BOX/'requests'/(a['id']+'.txt'),m.BOX/'receipts'/(a['id']+'.txt')]
        (m.BOX/'claims'/(a['id']+'.txt')).write_text('id='+a['id']+'\nend=1\n')
        paths.append(m.BOX/'claims'/(a['id']+'.txt'))
        original={p:p.read_bytes() for p in paths}
        fresh=a | dict(id=str(uuid.uuid4()))
        with self.assertRaisesRegex(ValueError,'unresolved'):m.handle(fresh)
        resolve=dict(op='resolve-empty',id=a['id'],save=a['save'],player=a['player'])
        self.assertEqual(m.handle(resolve)['state'],'reconciled')
        resolution=(m.BOX/'resolutions'/(a['id']+'.txt')).read_bytes()
        self.assertEqual(m.handle(resolve)['state'],'reconciled')
        self.assertEqual((m.BOX/'resolutions'/(a['id']+'.txt')).read_bytes(),resolution)
        self.assertEqual({p:p.read_bytes() for p in paths},original)
        self.assertEqual(m.handle(a)['state'],'uncertain')
        self.assertEqual(m.handle(fresh)['state'],'pending')
        for p in paths[1:]:self.assertEqual(p.read_bytes(),original[p])

    def test_resolution_rejects_partial_or_unrelated_outcomes(self):
        a=self.failed_configuration()
        resolve=dict(op='resolve-empty',id=a['id'],save=a['save'],player=a['player'])
        with self.assertRaises(ValueError):m.handle(resolve | dict(player='Other'))
        path=m.BOX/'receipts'/(a['id']+'.txt');receipt=m.read(path);receipt.pop('end')
        for change in [dict(added='1'),dict(reason='inventory_exception_do_not_replay'),dict(state='error')]:
            m.atomic(path,m.encode(receipt | change))
            with self.subTest(change=change),self.assertRaises(ValueError):m.handle(resolve)
        self.assertFalse((m.BOX/'resolutions'/(a['id']+'.txt')).exists())

    def test_enable_backed_up_and_idempotent(self):
        m.handle({'op': 'enable'})
        self.assertEqual(len(list((m.ROOT / 'mods').glob('*.bak'))), 1)
        text = (m.ROOT / 'mods/default.txt').read_text()
        self.assertEqual(text.count('mod = KnoxCourier,'), 1)
        self.assertIn('mod = Existing,', text)

    def test_readiness_stale_disabled_missing(self):
        self.assertEqual(m.readiness()['state'], 'ready')
        self.status['timestamp'] -= 20000
        m.atomic(m.BOX / 'status.txt', m.encode(self.status))
        self.assertEqual(m.readiness()['state'], 'unready')
        (m.BOX / 'status.txt').unlink()
        self.assertIn('manual_load', m.readiness()['reason'])
        (m.BOX / 'config.txt').unlink()
        self.assertEqual(m.readiness()['reason'], 'disabled')

    def test_submission_and_duplicate_never_republishes(self):
        self.assertEqual(m.handle(self.intent)['state'], 'pending')
        p = m.BOX / 'request.txt'; original = p.read_bytes(); p.unlink()
        self.assertEqual(m.handle(self.intent)['state'], 'pending')
        self.assertFalse(p.exists())
        self.intent['quantity'] = 2
        with self.assertRaises(ValueError): m.handle(self.intent)
        self.assertIn(b'item=Base.Pillow', original)

    def test_pending_slot_blocks_next_request(self):
        m.handle(self.intent); self.intent['id'] = str(uuid.uuid4())
        with self.assertRaisesRegex(ValueError, 'unresolved'): m.handle(self.intent)

    def test_claim_without_receipt_is_uncertain(self):
        m.handle(self.intent)
        (m.BOX / 'claims' / (self.intent['id']+'.txt')).write_text('torn')
        self.assertEqual(m.result(self.intent['id'])['state'], 'uncertain')

    def test_success_allows_next_intent(self):
        m.handle(self.intent)
        m.atomic(m.BOX / 'receipts' / (self.intent['id']+'.txt'), m.encode({k:v for k,v in m.read(m.BOX / 'requests' / (self.intent['id']+'.txt')).items() if k != 'end'} | dict(state='success',added=1)))
        self.intent['id'] = str(uuid.uuid4()); self.intent['item']='ExampleMod.Item'
        self.assertEqual(m.handle(self.intent)['state'], 'pending')

    def test_wrong_target_and_invalid_input(self):
        for field, value in [('save','Sandbox/Other'), ('player','Other'), ('item','../../oops'), ('quantity',21), ('id','../bad')]:
            a = dict(self.intent);a[field]=value
            with self.assertRaises(ValueError): m.handle(a)
        self.assertFalse((m.BOX / 'request.txt').exists())

    def test_mismatched_receipt_cannot_confirm_success(self):
        m.handle(self.intent)
        receipt = {k:v for k,v in m.read(m.BOX / 'requests' / (self.intent['id']+'.txt')).items() if k != 'end'}
        receipt.update(state='success', added=1, player='Other Character')
        m.atomic(m.BOX / 'receipts' / (self.intent['id']+'.txt'), m.encode(receipt))
        with self.assertRaisesRegex(ValueError, 'archived intent'): m.result(self.intent['id'])

    def test_symlink_preflight_rejected(self):
        p=m.ROOT / 'mods/default.txt';p.unlink();p.symlink_to('/tmp/knox-no-write')
        with self.assertRaisesRegex(ValueError,'symlink'):m.preflight()

    def test_torn_heartbeat_fails_closed(self):
        (m.BOX / 'status.txt').write_text('state=ready\n')
        with self.assertRaises(ValueError):m.handle(self.intent)

    def test_real_file_roundtrip_and_runtime_restart(self):
        m.handle(self.intent | {'item': 'ExampleMod.AnyItem', 'quantity': 3})
        repo = Path(__file__).resolve().parents[1]
        args = ['/opt/homebrew/bin/lua', 'tests/file_runtime.lua', str(m.BOX.parent), str(int(time.time()*1000)), 's']
        first = subprocess.run(args, cwd=repo, check=True, capture_output=True, text=True)
        self.assertEqual(first.stdout.strip(), '3')
        receipt = m.result(self.intent['id'])
        self.assertEqual(receipt['state'], 'success')
        self.assertEqual(receipt['added'], '3')
        second = subprocess.run(args, cwd=repo, check=True, capture_output=True, text=True)
        self.assertEqual(second.stdout.strip(), '0')

    def test_checksum_mismatch(self):
        (m.MOD / '42/mod.info').write_text('payload')
        with self.assertRaisesRegex(ValueError,'SHA-256'):m.handle({'op':'verify','checksums':{}})

    def vehicle_intent(self):
        self.status['capabilities'] = 'give,spawn_vehicle,spawn_vehicle_key,vehicle_key'
        m.atomic(m.BOX / 'status.txt', m.encode(self.status))
        return {k: v for k, v in self.intent.items() if k != 'item'} | dict(op='vehicle', vehicle='ExampleMod.TestVehicle')

    def test_vehicle_requires_running_capability_before_publication(self):
        a = self.vehicle_intent()
        self.status.pop('capabilities')
        m.atomic(m.BOX / 'status.txt', m.encode(self.status))
        with self.assertRaisesRegex(ValueError, 'manually restart'): m.handle(a)
        self.assertFalse((m.BOX / 'requests' / (a['id']+'.txt')).exists())

    def test_vehicle_duplicate_and_cross_action_never_republish(self):
        a = self.vehicle_intent()
        self.assertEqual(m.handle(a)['state'], 'pending')
        request = m.read(m.BOX / 'request.txt')
        self.assertEqual(request['version'], '3')
        self.assertEqual(request['action'], 'spawn_vehicle')
        self.assertNotIn('item', request)
        (m.BOX / 'request.txt').unlink()
        self.assertEqual(m.handle(a)['state'], 'pending')
        self.assertFalse((m.BOX / 'request.txt').exists())
        with self.assertRaisesRegex(ValueError, 'different intent'): m.handle(self.intent)
        with self.assertRaisesRegex(ValueError, 'different intent'): m.handle(a | dict(vehicle='Base.Other'))

    def test_vehicle_validation_and_target_gates(self):
        a = self.vehicle_intent()
        for change in [dict(quantity=2), dict(quantity=True), dict(vehicle='../../vehicle'), dict(player='Other')]:
            with self.subTest(change=change), self.assertRaises(ValueError): m.handle(a | change)
        self.assertFalse((m.BOX / 'request.txt').exists())

    def test_vehicle_success_requires_identity_location_and_count(self):
        a = self.vehicle_intent(); m.handle(a)
        receipt = m.read(m.BOX / 'request.txt')
        receipt.pop('end')
        receipt.update(state='success', spawned='1', reason='spawned_in_live_world_with_key', vehicleid='12', sqlid='34', x='7', y='100', z='0', keyadded='1', keyid='5678', keytype='Base.CarKey')
        path = m.BOX / 'receipts' / (a['id']+'.txt')
        for change in [dict(spawned='0'), dict(vehicle='Base.Other'), dict(action='give'), dict(x='nan'), dict(sqlid='bad'), dict(vehicleid=''), dict(keyadded='0'), dict(keyid='-1'), dict(keytype='bad')]:
            with self.subTest(change=change):
                m.atomic(path, m.encode(receipt | change))
                with self.assertRaises(ValueError): m.result(a['id'])
        m.atomic(path, m.encode(receipt))
        self.assertEqual(m.result(a['id'])['state'], 'success')
        self.assertEqual(m.handle(self.intent | dict(id=str(uuid.uuid4())))['state'], 'pending')

    def test_uncertain_vehicle_blocks_item_request(self):
        a = self.vehicle_intent(); m.handle(a)
        (m.BOX / 'claims' / (a['id']+'.txt')).write_text('id='+a['id']+'\n')
        self.assertEqual(m.result(a['id'])['state'], 'uncertain')
        with self.assertRaisesRegex(ValueError, 'unresolved'):
            m.handle(self.intent | dict(id=str(uuid.uuid4())))

    def test_vehicle_real_file_roundtrip_and_process_restart_no_duplicate(self):
        a = self.vehicle_intent(); m.handle(a)
        repo = Path(__file__).resolve().parents[1]
        args = ['/opt/homebrew/bin/lua', 'tests/file_runtime.lua', str(m.BOX.parent), str(int(time.time()*1000)), 's']
        first = subprocess.run(args, cwd=repo, check=True, capture_output=True, text=True)
        self.assertEqual(first.stdout.strip(), '1')
        receipt = m.result(a['id'])
        self.assertEqual(receipt['state'], 'success')
        self.assertEqual(receipt['spawned'], '1')
        self.assertEqual(receipt['vehicle'], a['vehicle'])
        self.assertEqual(receipt['sqlid'], '34')
        self.assertEqual(receipt['keyadded'], '1')
        second = subprocess.run(args, cwd=repo, check=True, capture_output=True, text=True)
        self.assertEqual(second.stdout.strip(), '0')

    def key_intent(self):
        self.vehicle_intent()
        source_id = str(uuid.uuid4())
        source = dict(version='2', id=source_id, action='spawn_vehicle', vehicle='ExampleMod.TestVehicle',
                      quantity='1', save=self.intent['save'], player=self.intent['player'], session='old-session',
                      slot='0', expires='1')
        m.atomic(m.BOX / 'requests' / (source_id+'.txt'), m.encode(source))
        m.atomic(m.BOX / 'receipts' / (source_id+'.txt'), m.encode(source | dict(state='success',
                 reason='spawned_in_live_world', spawned='1', vehicleid='12', sqlid='34', x='107', y='100', z='0')))
        return {k: v for k, v in self.intent.items() if k != 'item'} | dict(op='key', source=source_id)

    def test_old_vehicle_payload_cannot_silently_omit_bundled_key(self):
        a = self.vehicle_intent()
        self.status['capabilities'] = 'give,spawn_vehicle'
        m.atomic(m.BOX / 'status.txt', m.encode(self.status))
        with self.assertRaisesRegex(ValueError, 'matching-key capability'): m.handle(a)
        self.assertFalse((m.BOX / 'requests' / (a['id']+'.txt')).exists())

    def test_key_only_derives_exact_persistent_identity_from_legacy_receipt(self):
        a = self.key_intent(); self.assertEqual(m.handle(a)['state'], 'pending')
        request = m.read(m.BOX / 'request.txt')
        self.assertEqual((request['version'], request['action'], request['vehicle'], request['sqlid']),
                         ('3', 'vehicle_key', 'ExampleMod.TestVehicle', '34'))
        (m.BOX / 'request.txt').unlink()
        self.assertEqual(m.handle(a)['state'], 'pending')
        self.assertFalse((m.BOX / 'request.txt').exists())
        with self.assertRaisesRegex(ValueError, 'different intent'):
            m.handle(self.vehicle_intent())

    def test_key_only_refuses_unknown_uncertain_or_foreign_source(self):
        a = self.key_intent()
        for change in [dict(source=str(uuid.uuid4())), dict(save='Sandbox/Other'), dict(player='Other')]:
            with self.subTest(change=change), self.assertRaises(ValueError): m.handle(a | change)
        receipt_path = m.BOX / 'receipts' / (a['source']+'.txt')
        receipt = m.read(receipt_path); receipt.pop('end'); receipt['state']='uncertain'
        m.atomic(receipt_path, m.encode(receipt))
        with self.assertRaisesRegex(ValueError, 'successful vehicle'): m.handle(a)
        self.assertFalse((m.BOX / 'request.txt').exists())

    def test_key_only_requires_new_running_capability(self):
        a = self.key_intent()
        self.status['capabilities']='give,spawn_vehicle'
        m.atomic(m.BOX / 'status.txt', m.encode(self.status))
        with self.assertRaisesRegex(ValueError, 'manually restart'): m.handle(a)
        self.assertFalse((m.BOX / 'requests' / (a['id']+'.txt')).exists())

    def test_key_only_file_roundtrip_and_restart_cannot_spawn_or_duplicate(self):
        a = self.key_intent(); m.handle(a)
        repo = Path(__file__).resolve().parents[1]
        args = ['/opt/homebrew/bin/lua', 'tests/file_runtime.lua', str(m.BOX.parent), str(int(time.time()*1000)), 's']
        first = subprocess.run(args, cwd=repo, check=True, capture_output=True, text=True)
        self.assertEqual(first.stdout.strip(), '0')
        receipt = m.result(a['id'])
        self.assertEqual((receipt['state'], receipt['spawned'], receipt['keyadded'], receipt['keyid']), ('success','0','1','5678'))
        self.assertEqual(receipt['source'], a['source'])
        second = subprocess.run(args, cwd=repo, check=True, capture_output=True, text=True)
        self.assertEqual(second.stdout.strip(), '0')

    def test_key_only_success_receipt_cannot_claim_spawn_or_wrong_identity(self):
        a=self.key_intent();m.handle(a)
        receipt=m.read(m.BOX/'request.txt');receipt.pop('end')
        receipt.update(state='success',reason='matching_key_added_to_inventory',spawned='0',keyadded='1',
                       keyid='5678',keytype='Base.CarKey',vehicleid='12',x='107',y='100',z='0')
        path=m.BOX/'receipts'/(a['id']+'.txt')
        for change in [dict(spawned='1'),dict(keyadded='0'),dict(keyid='-1'),dict(sqlid='999'),dict(source=str(uuid.uuid4()))]:
            with self.subTest(change=change):
                m.atomic(path,m.encode(receipt|change))
                with self.assertRaises(ValueError):m.result(a['id'])
        m.atomic(path,m.encode(receipt));self.assertEqual(m.result(a['id'])['state'],'success')


if __name__ == '__main__': unittest.main()
