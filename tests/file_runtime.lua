-- Real local files; only game objects are fake. Driven by test_mailbox.py.
package.path = 'common/media/lua/shared/?.lua;common/media/lua/client/?.lua;' .. package.path
local base, now, session = arg[1], tonumber(arg[2]), arg[3]
function getTimestampMs() return now end
function getFileReader(name)
 local f=io.open(base..'/'..name,'r');if not f then return nil end
 return {readLine=function() return f:read('*l') end,close=function() f:close() end}
end
function getFileWriter(name)
 local f=assert(io.open(base..'/'..name,'w'))
 return {write=function(_, s) f:write(s) end,close=function() f:close() end}
end
local function vector(x,y,z) return {x=function() return x end,y=function() return y end,z=function() return z end} end
local script={getExtents=function() return vector(2,1,4) end,
 getExtentsOffset=function() return {x=function() return 0 end,y=function() return 0 end} end,
 getPhysicsChassisShape=function() return vector(2,1,4) end,getCenterOfMassOffset=function() return vector(0,0,0) end,
 getPhysicsShapeCount=function() return 0 end}
function getScriptManager() return {
 FindItem=function(_, item) return item=='ExampleMod.AnyItem' and {} or nil end,
 getVehicle=function(_,name) return name=='ExampleMod.TestVehicle' and script or nil end} end
Events={OnTick={Add=function() end}}
local C=require 'KnoxCourier'
local lines={}; for l in io.lines(base..'/KnoxCourier/request.txt') do lines[#lines+1]=l end
local r=require('KnoxCourierProtocol').parse(lines)
local added=0
local spawned
local function square(x,y) return {x=x,y=y,getChunk=function() return {} end,isOutside=function() return true end,
 TreatAsSolidFloor=function() return true end,isFree=function() return true end,
 getMovingObjects=function() return {size=function() return 0 end} end,getVehicleContainer=function() return nil end,
 getProperties=function() return {has=function() return false end} end} end
function getCell() return {getGridSquare=function(_,x,y) return square(x,y) end,
 getVehicles=function() return {contains=function(_,v) return spawned==v end} end} end
IsoFlagType={};IsoDirections={N='N'}
function addVehicleDebug(name,dir,skin,sq)
 added=added+1
 spawned={getScriptName=function() return name end,getX=function() return sq.x end,getY=function() return sq.y end,
 getZ=function() return 0 end,getId=function() return 12 end,getSqlId=function() return 34 end,
 getKeyId=function() return 5678 end,createVehicleKey=function() return {
  getKeyId=function() return 5678 end,getFullType=function() return 'Base.CarKey' end} end}
 return spawned
end
function getVehicleById() return spawned end
if r.action=='vehicle_key' then addVehicleDebug(r.vehicle,'N',nil,{x=107,y=100});added=0 end
local player={getInventory=function() return {AddItem=function(_,item)
 if type(item)=='table' then return item end
 added=added+1;return {}
 end} end,
 getSquare=function() return square(100,100) end,getX=function() return 100 end,getY=function() return 100 end,
 getZ=function() return 0 end,getVehicle=function() return nil end}
local target={save='Sandbox/NewSave',player='Test Survivor',slot='0',session=session}
C.process(r,target,player,now)
if C.pending then C.process(r,target,player,now+2000) end
print(added)
