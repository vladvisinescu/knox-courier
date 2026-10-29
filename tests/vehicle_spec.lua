package.path = 'common/media/lua/shared/?.lua;common/media/lua/client/?.lua;' .. package.path
local files, failWrite, calls, registered, spawnMode, blocked, geometry, playerZ, indoors, inVehicle
local now = 1800000000000
local function vector(x,y,z) return {x=function() return x end,y=function() return y end,z=function() return z end} end
local script = {
 getExtents=function() return vector(2,1.5,4) end,
 getExtentsOffset=function() return {x=function() return 0 end,y=function() return 0 end} end,
 getPhysicsChassisShape=function() return vector(2,1,4) end,
 getCenterOfMassOffset=function() return vector(0,0,0) end,
 getPhysicsShapeCount=function() return 0 end
}
local function square(x,y)
 if blocked=='unloaded' then return nil end
 local obstacle = blocked == 'first' and x >= 3 and x <= 12 and y >= 96 and y <= 104
 return {getChunk=function() return blocked~='chunk' and {} or nil end,
  isOutside=function() return not indoors and blocked~='building' end,
  TreatAsSolidFloor=function() return blocked~='floor' end,
  isFree=function() return blocked~='solid' and not obstacle end,
  getMovingObjects=function() return {size=function() return blocked=='person' and 1 or 0 end} end,
  getVehicleContainer=function() return blocked=='vehicle' and {} or nil end,
  getProperties=function() return {has=function(_, flag) return blocked==flag end} end,
  x=x,y=y}
end
local cell={getGridSquare=function(_,x,y) return square(x,y) end,
 getVehicles=function() return {contains=function(_,v) return registered==v end} end}
local player={getSquare=function() return square(0,100) end,getX=function() return 0 end,
 getY=function() return 100 end,getZ=function() return playerZ end,getVehicle=function() return inVehicle end}
function getCell() return cell end
function getTimestampMs() return now end
function getScriptManager() return {getVehicle=function(_,name) return name~='Base.Missing' and geometry or nil end} end
function getFileReader(path)
 if not files[path] then return nil end
 local lines={};for s in files[path]:gmatch('([^\n]+)\n') do lines[#lines+1]=s end
 local at=0;return {readLine=function() at=at+1;return lines[at] end,close=function() end}
end
function getFileWriter(path)
 local text='';return {write=function(_,s) text=text..s end,close=function() if path~=failWrite then files[path]=text end end}
end
IsoDirections={N='N'}
IsoFlagType={};for _,f in ipairs({'water','collideN','collideW','cutN','cutW','doorN','doorW'}) do IsoFlagType[f]=f end
function addVehicleDebug(fullType, direction, skin, sq)
 calls=calls+1
 assert(direction=='N' and skin==nil and sq)
 if spawnMode=='throw' then error('engine failed after possible mutation') end
 if spawnMode=='nil' then return nil end
 local v={getScriptName=function() return spawnMode=='wrongtype' and 'Base.Other' or fullType end,
  getX=function() return sq.x end,getY=function() return sq.y end,getZ=function() return 0 end,
  getId=function() return 12 end,getSqlId=function() return 34 end}
 if spawnMode~='ghost' then registered=v end
 return v
end
Events={OnTick={Add=function() end}}
local P=require 'KnoxCourierProtocol'
local V=require 'KnoxCourierVehicle'
local C=require 'KnoxCourier'
local id='12345678-1234-1234-1234-123456789abc'
local target={save='Sandbox/fixture',player='Test Survivor',slot='0',session='session'}
local function req()
 return {version='2',id=id,action='spawn_vehicle',save=target.save,player=target.player,slot='0',session='session',vehicle='Base.CarNormal',quantity='1',expires=tostring(now+30000),['end']='1'}
end
local function process(r) C.process(r or req(),target,player,now) end
local function receipt() return files['KnoxCourier/receipts/'..id..'.txt'] or '' end
local tests=0
local function run(name,fn)
 files={};failWrite=nil;calls=0;registered=nil;spawnMode=nil;blocked=nil;geometry=script;playerZ=0;indoors=false;inVehicle=nil
 C.seen=nil;C.pending=nil;C.fault=nil
 fn();tests=tests+1;print('PASS '..name)
end
run('registered vehicle receipt and duplicate protection',function()
 process();assert(calls==1 and C.pending and receipt()=='')
 process();assert(receipt():find('state=success') and receipt():find('spawned=1') and receipt():find('sqlid=34'))
 assert(receipt():find('vehicle=Base.CarNormal') and receipt():find('x='))
 C.seen=nil;process();assert(calls==1)
 assert(files['KnoxCourier/claims/'..id..'.txt']:find('vehicle=Base.CarNormal'))
end)
run('deferred engine registration confirms only on later poll',function()
 spawnMode='ghost';process();assert(C.pending and receipt()=='')
 registered=C.pending.vehicle;process();assert(receipt():find('state=success') and calls==1)
end)
run('object without world registration is uncertain',function()
 spawnMode='ghost';process();process();assert(receipt():find('state=uncertain') and calls==1)
 C.seen=nil;process();assert(calls==1)
end)
for _,mode in ipairs({'nil','throw','wrongtype'}) do
 run('spawn '..mode..' cannot report success or replay',function()
  spawnMode=mode;process();if C.pending then process() end
  assert(receipt():find('state=uncertain') and calls==1)
  C.seen=nil;process();assert(calls==1)
 end)
end
run('claim survives loss of in-memory pending object',function()
 process();C.pending=nil;process();assert(calls==1 and receipt():find('previous_attempt_do_not_replay'))
end)
run('failed claim write cannot spawn',function()
 failWrite='KnoxCourier/claims/'..id..'.txt';assert(not pcall(process));assert(calls==0)
end)
run('failed receipt after creation preserves claim without respawn',function()
 process();failWrite='KnoxCourier/receipts/'..id..'.txt';assert(not pcall(process));assert(calls==1)
 C.pending=nil;failWrite=nil;process();assert(calls==1 and receipt():find('state=uncertain'))
end)
run('identity changes before confirmation cannot report success',function()
 process();local r=req();target.session='new';process(r);target.session='session'
 assert(receipt():find('state=uncertain') and calls==1)
end)
run('unknown vehicle rejected without claim',function()
 local r=req();r.vehicle='Base.Missing';process(r);assert(calls==0 and receipt():find('unknown_vehicle'))
 assert(not files['KnoxCourier/claims/'..id..'.txt'])
end)
run('multiple vehicles rejected',function()
 local r=req();r.quantity='2';process(r);assert(calls==0 and receipt():find('vehicle_quantity_must_be_one'))
end)
for _,field in ipairs({'save','player','slot','session'}) do
 run('vehicle rejects mismatched '..field,function()
  local r=req();r[field]='wrong';process(r);assert(calls==0 and receipt():find('wrong_target'))
 end)
end
run('expired vehicle rejected',function()
 local r=req();r.expires=tostring(now-1);process(r);assert(calls==0 and receipt():find('expired'))
end)
run('cross-action fields and executable fields rejected',function()
 local r=req();r.item='Base.Pillow';assert(P.validate(r,target,now)=='malformed')
 r=req();r.code='run';assert(P.validate(r,target,now)=='malformed')
end)
for _,obstacle in ipairs({'unloaded','chunk','building','floor','solid','person','vehicle','water','collideN','collideW','cutN','cutW','doorN','doorW'}) do
 run('no mutation on '..obstacle..' footprint',function()
  blocked=obstacle;process();assert(calls==0 and receipt():find('state=error'))
  assert(not files['KnoxCourier/claims/'..id..'.txt'])
 end)
end
run('blocked first candidate searches another clear position',function()
 blocked='first';process();assert(calls==1 and (C.pending.plan.x~=7 or C.pending.plan.y~=100))
end)
for _,state in ipairs({'indoors','upstairs','invehicle'}) do
 run('player '..state..' rejected before mutation',function()
  indoors=state=='indoors';playerZ=state=='upstairs' and 1 or 0;inVehicle=state=='invehicle' and {} or nil
  process();assert(calls==0 and receipt():find('stand_outdoors'))
 end)
end
run('oversized and nonfinite geometry rejected',function()
 geometry=setmetatable({getExtents=function() return vector(100,1,100) end},{__index=script})
 process();assert(calls==0 and receipt():find('unsupported_vehicle_geometry'))
 C.seen=nil;files={};geometry=setmetatable({getExtents=function() return vector(0/0,1,4) end},{__index=script})
 process();assert(calls==0 and receipt():find('unsupported_vehicle_geometry'))
end)
run('offset extra collision shapes expand footprint conservatively',function()
 local shape={getTypeString=function() return 'box' end,getExtents=function() return vector(2,2,2) end,
  getOffset=function() return vector(0,0,3) end}
 geometry=setmetatable({getPhysicsShapeCount=function() return 1 end,getPhysicsShape=function() return shape end},{__index=script})
 assert(V.radius(geometry)==6 and V.radius(script)==4)
end)
run('unsupported collision shape rejects without guessing bounds',function()
 geometry=setmetatable({getPhysicsShapeCount=function() return 1 end,
  getPhysicsShape=function() return {getTypeString=function() return 'mesh' end} end},{__index=script})
 process();assert(calls==0 and receipt():find('unsupported_vehicle_geometry'))
end)
print(tests..' vehicle Lua checks passed')
