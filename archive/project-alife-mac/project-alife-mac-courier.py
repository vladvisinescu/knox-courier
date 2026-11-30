#!/usr/bin/env python3
"""Knox Courier 0.4.1, bound exclusively to Project A-Life Mac; no SSH or deployment."""
from pathlib import Path
import importlib.util,json,plistlib,sys
sys.dont_write_bytecode=True
SCRIPTS=Path(__file__).resolve().parents[2]/'scripts'
INSTANCE=Path('/Users/visinescu/PZ-Instances/Project-ALife-Mac')
IDENTITY='ro.vladvisinescu.project-alife.game'
def module(name,file):
 spec=importlib.util.spec_from_file_location(name,SCRIPTS/file)
 result=importlib.util.module_from_spec(spec);spec.loader.exec_module(result);return result
mailbox=module('alife_mailbox','deck_mailbox.py')
cli=module('alife_cli','knox-courier.py')
mailbox.ROOT=INSTANCE/'UserData';mailbox.BOX=mailbox.ROOT/'Lua/KnoxCourier';mailbox.MOD=mailbox.ROOT/'mods/KnoxCourier'
def preflight():
 app=INSTANCE/'Game/ProjectZomboid/Project Zomboid.app'
 for path in [INSTANCE,mailbox.ROOT,mailbox.BOX,mailbox.MOD,app/'Contents/Info.plist',INSTANCE/'instance-binding.json',mailbox.ROOT/'mods/default.txt']:
  mailbox.safe(path)
  if not path.exists():raise ValueError('missing A-Life instance binding: '+str(path))
 binding=json.loads((INSTANCE/'instance-binding.json').read_text())
 if binding!={'instance':'Project-ALife-Mac','userdata':str(mailbox.ROOT),'bundle_id':IDENTITY}:raise ValueError('wrong A-Life binding')
 plist=plistlib.loads((app/'Contents/Info.plist').read_bytes())
 if plist.get('CFBundleIdentifier')!=IDENTITY or plist.get('JVMArguments')!=['-nosteam','-cachedir='+str(mailbox.ROOT)] or '-Dzomboid.steam=0' not in plist.get('JVMOptions',[]):raise ValueError('A-Life launch isolation changed')
 if 'KnoxCourier' not in __import__('re').findall(r'^\s*mod\s*=\s*([^,]+),',(mailbox.ROOT/'mods/default.txt').read_text(),__import__('re').M):raise ValueError('Courier not enabled for A-Life')
mailbox.preflight=preflight
original_readiness=mailbox.readiness
def readiness():
 s=original_readiness()
 if s.get('state')=='ready' and (s.get('slot')!='0' or any(not s.get(k) for k in ['save','player','session']) or 'give' not in s.get('capabilities','').split(',')):
  return {'state':'unready','reason':'incomplete_target_identity_or_give_capability'}
 return s
mailbox.readiness=readiness
ALLOWED={'ready','result','give','vehicle','key','resolve-empty'}
def local(args):
 if args.get('op') not in ALLOWED:raise ValueError('local A-Life client does not deploy or retarget profiles')
 return mailbox.handle(args)
cli.remote=local
if __name__=='__main__':
 if len(sys.argv)<2 or sys.argv[1] not in ALLOWED:
  print('Project A-Life Mac only: ready | result UUID | give TYPE | vehicle TYPE | key UUID | resolve-empty UUID',file=sys.stderr);sys.exit(1)
 try:sys.exit(cli.main())
 except (RuntimeError,ValueError,OSError) as e:print(str(e),file=sys.stderr);sys.exit(1)
