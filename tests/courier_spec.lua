package.path = 'common/media/lua/shared/?.lua;common/media/lua/client/?.lua;' .. package.path
local files, failWrite, adds, reads, mp, dead, count = {}, nil, 0, 0, false, false, 1
local now = 1800000000000
function getTimestampMs() return now end
function getFileReader(path)
    reads = reads + 1
    if not files[path] then return nil end
    local lines = {}; for s in files[path]:gmatch('([^\n]+)\n') do lines[#lines+1] = s end
    local at = 0
    return {readLine=function() at=at+1; return lines[at] end, close=function() end}
end
function getFileWriter(path)
    local text = ''
    return {write=function(_, s) text=text..s end, close=function() if path ~= failWrite then files[path]=text end end}
end
local inv = {AddItem=function(_, item) adds=adds+1; return {type=item} end}
local player = {getInventory=function() return inv end, isDead=function() return dead end,
 getDescriptor=function() return {getForename=function() return 'Test' end,getSurname=function() return 'Survivor' end} end}
function getSpecificPlayer() return player end
function getNumActivePlayers() return count end
function isClient() return mp end
function isServer() return false end
function getCore() return {getGameMode=function() return 'Sandbox' end} end
function getWorld() return {getWorld=function() return 'fixture' end} end
function ZombRand() return 123 end
function getScriptManager() return {FindItem=function(_, item) if item ~= 'Base.Missing' then return {} end end} end
Events = {OnTick={Add=function() end}}
local P = require 'KnoxCourierProtocol'
local C = require 'KnoxCourier'
local target = {save='Sandbox/fixture',player='Test Survivor',slot='0',session='session'}
local id = '12345678-1234-1234-1234-123456789abc'
local function req()
 return {version='1',id=id,action='give',save=target.save,player=target.player,slot='0',session='session',item='Base.Pillow',quantity='1',expires=tostring(now+30000),['end']='1'}
end
local tests = 0
local function run(name, fn)
 files={}; failWrite=nil;adds=0;reads=0; C.seen=nil;C.fault=nil;C.player=nil;C.last=0;mp=false;dead=false;count=1
 fn(); tests=tests+1; print('PASS '..name)
end
local function has(s) return files['KnoxCourier/receipts/'..id..'.txt']:find(s,1,true) end
run('success and duplicate deliver only once',function()
 C.process(req(),target,player,now); assert(adds==1 and has('state=success'))
 C.seen=nil; C.process(req(),target,player,now); assert(adds==1)
end)
run('any registered mod item, bounded quantity',function()
 local r=req(); r.item='OtherMod.CustomItem';r.quantity='20';C.process(r,target,player,now);assert(adds==20)
end)
for _, field in ipairs({'save','player','slot','session'}) do
 run('reject mismatched '..field,function() local r=req();r[field]='wrong';C.process(r,target,player,now);assert(adds==0 and has('wrong_target')) end)
end
for _, q in ipairs({'0','21','-1','1.5','nan','99999999999999999'}) do
 run('reject quantity '..q,function() local r=req();r.quantity=q;C.process(r,target,player,now);assert(adds==0 and has('invalid_quantity')) end)
end
run('unknown item',function() local r=req();r.item='Base.Missing';C.process(r,target,player,now);assert(adds==0 and has('unknown_item')) end)
run('expired request',function() local r=req();r.expires=tostring(now-1);C.process(r,target,player,now);assert(adds==0 and has('expired')) end)
run('unexpected field rejected',function() local r=req();r.code='execute';C.process(r,target,player,now);assert(adds==0 and has('malformed')) end)
run('partial claim never replays',function() files['KnoxCourier/claims/'..id..'.txt']='partial';C.process(req(),target,player,now);assert(adds==0 and has('state=uncertain')) end)
run('partial receipt never replays',function() files['KnoxCourier/receipts/'..id..'.txt']='partial';C.process(req(),target,player,now);assert(adds==0 and C.fault=='incomplete_receipt') end)
run('failed claim write cannot mutate',function() failWrite='KnoxCourier/claims/'..id..'.txt';assert(not pcall(C.process,req(),target,player,now));assert(adds==0) end)
run('receipt failure leaves claim, restart is uncertain',function()
 failWrite='KnoxCourier/receipts/'..id..'.txt';assert(not pcall(C.process,req(),target,player,now));assert(adds==1)
 failWrite=nil; C.seen=nil;C.process(req(),target,player,now);assert(adds==1 and has('state=uncertain'))
end)
run('partial AddItem nil reports actual count',function()
 local old=inv.AddItem; inv.AddItem=function() adds=adds+1;if adds==1 then return {} end end
 local r=req();r.quantity='3';C.process(r,target,player,now);inv.AddItem=old
 assert(adds==2 and has('added=1') and has('partial_delivery_do_not_replay'))
end)
run('AddItem exception is uncertain',function()
 local old=inv.AddItem;inv.AddItem=function() error('engine failure') end
 C.process(req(),target,player,now);inv.AddItem=old;assert(has('state=uncertain'))
end)
run('multiplayer, death and split screen do no mailbox IO',function()
 mp=true;C.tick();assert(reads==0);mp=false;dead=true;C.last=0;C.tick();assert(reads==0)
 dead=false;count=2;C.last=0;C.tick();assert(reads==0)
end)
run('disabled helper does not process request',function() C.tick();assert(adds==0 and not files['KnoxCourier/status.txt']) end)
run('eligible game heartbeat and poll throttling',function()
 files['KnoxCourier/config.txt']='version=1\nenabled=true\nend=1\n';C.tick();assert(files['KnoxCourier/status.txt']:find('state=ready'))
 local n=reads; C.tick();assert(reads==n)
end)
run('tick delivers session-bound request exactly once',function()
 files['KnoxCourier/config.txt']='version=1\nenabled=true\nend=1\n';C.tick()
 local r=req();r.session=C.session
 local text='';for k,v in pairs(r) do if k~='end' then text=text..k..'='..v..'\n' end end
 files['KnoxCourier/request.txt']=text..'end=1\n';C.last=0;C.tick()
 assert(adds==1 and has('state=success'));C.last=0;C.tick();assert(adds==1)
end)
run('parser rejects unsealed and duplicate fields',function() assert(not P.parse({'id=x','id=y','end=1'}));assert(not P.parse({'id=x'})) end)
local F = dofile('tests/weapon_fixture.lua')
local originalAdd=inv.AddItem
local function configured(name, item)
 local r=req(); r.version='4';r.configuration=name;r.item=item;return r
end
local function setupConfigured()
 F.throwType=nil;F.badAmmo=nil;F.incompatible=nil;F.ignoreAttach=nil;F.created=0
 F.guard=function() assert(files['KnoxCourier/claims/'..id..'.txt'], 'factory before claim') end
 inv.AddItem=function(_, item) adds=adds+1;return item end
end
local function configRun(name, fn)
 run(name,function() setupConfigured();fn();inv.AddItem=originalAdd end)
end
configRun('AK assembled and empty chamber with required mounts', function()
 local delivered;inv.AddItem=function(_,item) adds=adds+1;delivered=item;return item end
 C.process(configured('marz_ak74','MarzGuns.AK74'),target,player,now)
 assert(adds==1 and has('state=success') and delivered:getWeaponPart('Canon'):getFullType()=='MarzGuns.PBS-1_Suppressor')
 assert(delivered:getWeaponPart('RailUp'):getFullType()=='MarzGuns.AK_Mount' and not delivered:isRoundChambered())
end)
configRun('CAR assembled with light laser grip and mounts', function()
 local delivered;inv.AddItem=function(_,item) adds=adds+1;delivered=item;return item end
 C.process(configured('marz_car15','MarzGuns.CAR15'),target,player,now)
 assert(adds==1 and has('state=success'))
 for _, slot in ipairs({'LightRifle','LaserRifle','Foregrip','RailUp','RailDown','RailLeft','RailRight','CanonMount','Canon','StockIntegrated','UnderbarrelChamber','Underbarrel'}) do assert(delivered:getWeaponPart(slot)) end
end)
for _, row in ipairs({{'marz_545_drum','MarzGuns.545x39Magazine100_Drum',100}, {'marz_556_150','MarzGuns.556x45Magazine150_STANAG',150}}) do
 configRun('five loaded magazines '..row[1],function()
  local unique={};inv.AddItem=function(_,item) adds=adds+1;assert(not unique[item]);unique[item]=true
   assert(item:getCurrentAmmoCount()==row[3] and #item:getModData().AmmoList==row[3]);return item end
  local r=configured(row[1],row[2]);r.quantity='5';C.process(r,target,player,now)
  assert(adds==5 and has('configured=5') and has('rounds='..row[3]))
 end)
end
configRun('starter one request has both guns ten loaded magazines and eight gear items',function()
 local totalRounds, types=0,{}
 inv.AddItem=function(_,item) adds=adds+1;types[item:getFullType()]=(types[item:getFullType()] or 0)+1
  if item:getPartType()=='Clip' then totalRounds=totalRounds+item:getCurrentAmmoCount() end;return item end
 C.process(configured('viewpoint_starter','Base.Bag_ALICEpack_Army'),target,player,now)
 assert(adds==20 and totalRounds==1250 and has('added=20') and has('rounds=1250') and has('state=success'))
 assert(types['MarzGuns.AK74']==1 and types['MarzGuns.CAR15']==1 and types['Base.Crowbar']==1 and types['Base.BaseballBat_Can']==1)
 C.seen=nil;C.process(configured('viewpoint_starter','Base.Bag_ALICEpack_Army'),target,player,now);assert(adds==20)
end)
configRun('wrong configuration type fails before factory claim or addition',function()
 C.process(configured('marz_ak74','Base.Pillow'),target,player,now)
 assert(adds==0 and F.created==0 and has('configuration_item_mismatch') and not files['KnoxCourier/claims/'..id..'.txt'])
end)
configRun('starter rejects multiple packs',function()
 local r=configured('viewpoint_starter','Base.Bag_ALICEpack_Army');r.quantity='2';C.process(r,target,player,now)
 assert(adds==0 and F.created==0 and has('starter_requires_one_pack'))
end)
for _, failure in ipairs({'throwType','badAmmo','incompatible','ignoreAttach'}) do
 configRun('configuration failure never adds or replays '..failure,function()
  if failure=='throwType' then F.throwType='Base.Crowbar' else F[failure]=true end
  local r=configured('viewpoint_starter','Base.Bag_ALICEpack_Army');C.process(r,target,player,now)
  assert(adds==0 and has('state=uncertain'));local created=F.created;C.seen=nil;C.process(r,target,player,now);assert(F.created==created)
 end)
end
configRun('starter partial insertion is uncertain and never retried',function()
 inv.AddItem=function(_,item) adds=adds+1;if adds==3 then error('insertion failed') end;return item end
 local r=configured('viewpoint_starter','Base.Bag_ALICEpack_Army');C.process(r,target,player,now)
 assert(adds==3 and has('added=2') and has('state=uncertain'))
 C.seen=nil;C.process(r,target,player,now);assert(adds==3)
end)
configRun('configured claim write failure prevents factories',function()
 failWrite='KnoxCourier/claims/'..id..'.txt'
 assert(not pcall(C.process,configured('marz_ak74','MarzGuns.AK74'),target,player,now));assert(F.created==0 and adds==0)
end)
print(tests..' Lua checks passed')
