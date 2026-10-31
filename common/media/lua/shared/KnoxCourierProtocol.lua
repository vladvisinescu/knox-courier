-- Plain data only. No loadstring, console commands or executable requests.
local P = {}
P.fields = {"version", "id", "action", "save", "player", "slot", "session", "item", "quantity", "expires", "end"}
P.configuredFields = {"version", "id", "action", "save", "player", "slot", "session", "item", "quantity", "configuration", "expires", "end"}
P.vehicleFields = {"version", "id", "action", "save", "player", "slot", "session", "vehicle", "quantity", "expires", "end"}
P.keyFields = {"version", "id", "action", "save", "player", "slot", "session", "vehicle", "quantity", "expires", "source", "sqlid", "end"}
function P.parse(lines)
    if not lines then return nil end
    local t = {}
    for _, line in ipairs(lines) do
        local k, v = string.match(line, "^([a-z]+)=(.*)$")
        if not k or t[k] or #line > 512 then return nil end
        t[k] = v
    end
    if t["end"] ~= "1" then return nil end
    return t
end
function P.id(id)
    return type(id) == "string" and #id == 36 and id:match("^[a-f0-9%-]+$") ~= nil
end
function P.validate(r, target, now)
    if not r or not P.id(r.id) then return "malformed" end
    local allowed = {}
    local key = r.version == "3" and r.action == "vehicle_key"
    local vehicle = key or ((r.version == "2" or r.version == "3") and r.action == "spawn_vehicle")
    local configured = r.version == "4" and r.action == "give"
    local fields = configured and P.configuredFields or key and P.keyFields or (vehicle and P.vehicleFields or P.fields)
    for _, k in ipairs(fields) do allowed[k] = true; if not r[k] then return "malformed" end end
    for k in pairs(r) do if not allowed[k] then return "malformed" end end
    if not vehicle and not configured and (r.version ~= "1" or r.action ~= "give") then return "unsupported" end
    if r.save ~= target.save or r.player ~= target.player or r.slot ~= target.slot or r.session ~= target.session then return "wrong_target" end
    local expires = tonumber(r.expires)
    if not expires or expires < now or expires > now + 60000 then return "expired" end
    local fullType = vehicle and r.vehicle or r.item
    if not fullType:match("^[%w_]+%.[%w_]+$") or #fullType > 160 then return vehicle and "invalid_vehicle_type" or "invalid_item_type" end
    if not r.quantity:match("^%d+$") then return "invalid_quantity" end
    local n = tonumber(r.quantity)
    if not n or n < 1 or n > 20 then return "invalid_quantity" end
    if vehicle and n ~= 1 then return "vehicle_quantity_must_be_one" end
    if key and (not P.id(r.source) or not r.sqlid:match("^%d+$") or tonumber(r.sqlid) < 1 or tonumber(r.sqlid) > 2147483647) then return "invalid_vehicle_reference" end
    if configured and r.configuration ~= "marz_ak74" and r.configuration ~= "marz_545_drum" and r.configuration ~= "marz_car15" and r.configuration ~= "marz_556_150" and r.configuration ~= "viewpoint_starter" then return "unknown_configuration" end
    return nil, n
end
return P
