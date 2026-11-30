"""Offline real-file checks. All simulated deliveries stay in TemporaryDirectory."""
import importlib.util,json,plistlib,tempfile,time,unittest,uuid
from pathlib import Path
spec=importlib.util.spec_from_file_location('adapter',Path(__file__).with_name('project-alife-mac-courier.py'));a=importlib.util.module_from_spec(spec);spec.loader.exec_module(a);m=a.mailbox
class LocalAdapterTests(unittest.TestCase):
 def setUp(self):
  self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup)
  a.INSTANCE=Path(self.tmp.name).resolve()/'Project-ALife-Mac';m.ROOT=a.INSTANCE/'UserData';m.BOX=m.ROOT/'Lua/KnoxCourier';m.MOD=m.ROOT/'mods/KnoxCourier'
  for p in [m.BOX,m.MOD,m.BOX/'requests',m.BOX/'claims',m.BOX/'receipts',a.INSTANCE/'Game/ProjectZomboid/Project Zomboid.app/Contents']:p.mkdir(parents=True,exist_ok=True)
  self.plist=a.INSTANCE/'Game/ProjectZomboid/Project Zomboid.app/Contents/Info.plist'
  self.plist.write_bytes(plistlib.dumps(dict(CFBundleIdentifier=a.IDENTITY,JVMArguments=['-nosteam','-cachedir='+str(m.ROOT)],JVMOptions=['-Dzomboid.steam=0'])))
  (a.INSTANCE/'instance-binding.json').write_text(json.dumps(dict(instance='Project-ALife-Mac',userdata=str(m.ROOT),bundle_id=a.IDENTITY)))
  (m.ROOT/'mods/default.txt').write_text('mods\n{\n mod = KnoxCourier,\n}\n')
  m.atomic(m.BOX/'config.txt',m.encode(dict(version=1,enabled='true')))
  self.s=dict(version=1,state='ready',save='Sandbox/Offline',player='Fixture Survivor',slot=0,session='fixture-session',timestamp=int(time.time()*1000),capabilities='give,spawn_vehicle_key,vehicle_key,give_configured')
  self.intent=dict(op='give',id=str(uuid.uuid4()),item='Base.Pillow',quantity=1,save=self.s['save'],player=self.s['player'])
 def status(self):m.atomic(m.BOX/'status.txt',m.encode(self.s))
 def test_unloaded_and_stale_do_not_publish(self):
  self.assertEqual(a.local(dict(op='ready'))['state'],'unready')
  self.s['timestamp']-=11000;self.status()
  with self.assertRaises(ValueError):a.local(self.intent)
  self.assertFalse((m.BOX/'requests'/ (self.intent['id']+'.txt')).exists())
 def test_wrong_identity_and_missing_capability_do_not_publish(self):
  self.status()
  with self.assertRaises(ValueError):a.local(self.intent|dict(player='Someone Else'))
  self.s['capabilities']='';self.status()
  with self.assertRaises(ValueError):a.local(self.intent)
  self.assertFalse((m.BOX/'request.txt').exists())
 def test_pending_and_claim_never_republish(self):
  self.status();self.assertEqual(a.local(self.intent)['state'],'pending');p=m.BOX/'request.txt';stamp=p.stat().st_mtime_ns
  self.assertEqual(a.local(self.intent)['state'],'pending');self.assertEqual(stamp,p.stat().st_mtime_ns)
  m.atomic(m.BOX/'claims'/ (self.intent['id']+'.txt'),m.encode(dict(id=self.intent['id'])))
  self.assertEqual(a.local(dict(op='result',id=self.intent['id']))['state'],'uncertain')
  with self.assertRaises(ValueError):a.local(self.intent|dict(id=str(uuid.uuid4())))
 def test_receipt_must_match_archived_identity(self):
  self.status();a.local(self.intent);r=m.read(m.BOX/'request.txt');r.pop('end');r.update(state='success',reason='added_to_live_inventory',added=1,player='Wrong Survivor')
  m.atomic(m.BOX/'receipts'/ (self.intent['id']+'.txt'),m.encode(r))
  with self.assertRaises(ValueError):a.local(dict(op='result',id=self.intent['id']))
 def test_receipt_success_and_duplicate_inspection(self):
  self.status();a.local(self.intent);r=m.read(m.BOX/'request.txt');r.pop('end');r.update(state='success',reason='added_to_live_inventory',added=1)
  m.atomic(m.BOX/'receipts'/ (self.intent['id']+'.txt'),m.encode(r));self.assertEqual(a.local(self.intent)['state'],'success')
  self.assertEqual(len(list((m.BOX/'requests').iterdir())),1)
 def test_wrong_profile_binding_and_plist_rejected(self):
  (a.INSTANCE/'instance-binding.json').write_text('{}')
  with self.assertRaises(ValueError):a.local(dict(op='ready'))
 def test_wrong_cachedir_rejected(self):
  d=plistlib.loads(self.plist.read_bytes());d['JVMArguments']=['-nosteam','-cachedir=/wrong'];self.plist.write_bytes(plistlib.dumps(d))
  with self.assertRaises(ValueError):a.local(dict(op='ready'))
 def test_symlink_mailbox_rejected(self):
  import shutil
  shutil.rmtree(m.BOX);m.BOX.symlink_to(Path(self.tmp.name),target_is_directory=True)
  with self.assertRaises(ValueError):a.local(dict(op='ready'))
 def test_no_deployment_or_remote_operations(self):
  for op in ['deploy','prepare','enable','verify']:
   with self.assertRaises(ValueError):a.local(dict(op=op))
 def test_vehicle_capability_required(self):
  self.s['capabilities']='give';self.status()
  with self.assertRaises(ValueError):a.local(dict(op='vehicle',id=str(uuid.uuid4()),vehicle='Base.CarNormal',quantity=1,save=self.s['save'],player=self.s['player']))
  self.assertFalse((m.BOX/'request.txt').exists())
if __name__=='__main__':unittest.main(verbosity=2)
