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
function getScriptManager() return {FindItem=function() return {} end} end
dofile('tests/weapon_fixture.lua')
Events={OnTick={Add=function() end}}
local C=require 'KnoxCourier'
local lines={}; for l in io.lines(base..'/KnoxCourier/request.txt') do lines[#lines+1]=l end
local r=require('KnoxCourierProtocol').parse(lines)
local added=0
local player={getInventory=function() return {AddItem=function(_,item) added=added+1;return item end} end}
local target={save='Sandbox/NewSave',player='Test Survivor',slot='0',session=session}
C.process(r,target,player,now)
if C.pending then C.process(r,target,player,now+2000) end
print(added)
