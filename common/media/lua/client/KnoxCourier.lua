local P = require "KnoxCourierProtocol"
local V = require "KnoxCourierVehicle"
local W = require "KnoxCourierWeapon"
local C = {last = 0, counter = 0}
local root = "KnoxCourier/"
local function read(path)
    local f = getFileReader(root .. path, false)
    if not f then return nil, false end
    local lines = {}
    for i = 1, 32 do
        local s = f:readLine()
        if s == nil then f:close(); return P.parse(lines), true end
        lines[#lines + 1] = s
    end
    f:close()
    return nil, true
end
local function write(path, fields)
    local f = getFileWriter(root .. path, true, false)
    if not f then error("mailbox writer unavailable") end
    for _, pair in ipairs(fields) do
        local value = tostring(pair[2])
        if value:find("[\r\n]") or #value > 480 then f:close(); error("invalid output field") end
        f:write(pair[1] .. "=" .. value .. "\n")
    end
    f:write("end=1\n"); f:close()
    -- LuaFileWriter wraps PrintWriter, which may suppress an underlying I/O error.
    local check = read(path)
    if not check then error("write verification failed") end
    for _, pair in ipairs(fields) do
        if check[pair[1]] ~= tostring(pair[2]) then error("write verification mismatch") end
    end
end
local function receipt(r, state, reason, added, extra)
    local fields = {
        {"version", r.version or "1"}, {"id", r.id}, {"state", state}, {"reason", reason},
        {"quantity", r.quantity or ""},
        {"save", r.save or ""}, {"player", r.player or ""},
        {"session", r.session or ""}, {"timestamp", getTimestampMs()}
    }
    if r.version == "2" or r.version == "3" then
        fields[#fields+1] = {"action", r.action or ""}
        fields[#fields+1] = {"vehicle", r.vehicle or ""}
        fields[#fields+1] = {"spawned", added or 0}
        if r.action == "vehicle_key" then
            fields[#fields+1] = {"source", r.source or ""}
            fields[#fields+1] = {"sqlid", r.sqlid or ""}
        end
    else
        fields[#fields+1] = {"item", r.item or ""}
        fields[#fields+1] = {"added", added or 0}
    end
    if r.version == "4" then
        fields[#fields+1] = {"action", r.action or ""}
        fields[#fields+1] = {"configuration", r.configuration or ""}
    end
    for _, pair in ipairs(extra or {}) do
        if not (r.action == "vehicle_key" and pair[1] == "sqlid") then fields[#fields+1] = pair end
    end
    write("receipts/" .. r.id .. ".txt", fields)
end
function C.process(r, target, player, now)
    if not r or not P.id(r.id) or C.seen == r.id then return end
    local prior, exists = read("receipts/" .. r.id .. ".txt")
    if exists then
        -- Even an incomplete receipt is evidence of an attempt. Never replay.
        C.seen = r.id
        if not prior then C.fault = "incomplete_receipt" end
        return
    end
    if C.pending and C.pending.request.id == r.id then
        -- Vehicle registration is deferred by the engine until the next tick.
        -- Keep only this in-memory object; never call spawn again after a claim.
        local pending = C.pending
        if not pending.outcome then
            local valid = P.validate(pending.request, target, now)
            local ok, extra = pcall(V.confirm, pending.vehicle, pending.request.vehicle, pending.plan)
            pending.outcome = {state="uncertain", reason="vehicle_not_confirmed_do_not_replay", spawned=0}
            if not valid and ok and extra then
                -- Mark the key step attempted BEFORE calling the factory or
                -- inventory. A receipt-write failure cannot repeat either.
                local outcome = {state="success", reason="spawned_in_live_world", spawned=1, extra=extra}
                pending.outcome = outcome
                if pending.request.version == "3" then
                    outcome.state="uncertain"; outcome.reason="vehicle_spawned_key_uncertain_do_not_replay"
                    local keyOK, keyExtra = pcall(V.giveKey, pending.vehicle, player)
                    if keyOK then
                        for _, pair in ipairs(keyExtra) do extra[#extra+1]=pair end
                        outcome.state="success"; outcome.reason="spawned_in_live_world_with_key"
                    else extra[#extra+1]={"keyadded", 0} end
                end
            end
        end
        local outcome = pending.outcome
        receipt(pending.request, outcome.state, outcome.reason, outcome.spawned, outcome.extra)
        C.pending = nil; C.seen = r.id; return
    end
    local _, claimed = read("claims/" .. r.id .. ".txt")
    if claimed then receipt(r, "uncertain", "previous_attempt_do_not_replay"); C.seen = r.id; return end
    local reason, quantity = P.validate(r, target, now)
    if reason then receipt(r, "error", reason); C.seen = r.id; return end
    local plan, keyVehicle, keyExtra
    if r.action == "spawn_vehicle" then
        local ok, result, problem = pcall(V.plan, r.vehicle, player)
        if not ok then receipt(r, "error", "vehicle_preflight_failed"); C.seen = r.id; return end
        plan = result
        if not plan then receipt(r, "error", problem); C.seen = r.id; return end
    elseif r.action == "vehicle_key" then
        local source = read("receipts/" .. r.source .. ".txt")
        if not source or source.id ~= r.source or source.state ~= "success" or source.action ~= "spawn_vehicle" or
            source.spawned ~= "1" or source.save ~= target.save or source.player ~= target.player or
            source.vehicle ~= r.vehicle or source.sqlid ~= r.sqlid then
            receipt(r, "error", "confirmed_vehicle_source_required"); C.seen = r.id; return
        end
        local ok, found = pcall(V.find, source)
        if not ok or not found then receipt(r, "error", "referenced_vehicle_not_loaded"); C.seen = r.id; return end
        keyVehicle = found
        keyExtra = V.confirm(found, r.vehicle, {x=found:getX(), y=found:getY()})
        if not keyExtra then receipt(r, "error", "referenced_vehicle_not_confirmed"); C.seen = r.id; return end
    elseif not getScriptManager():FindItem(r.item) then receipt(r, "error", "unknown_item"); C.seen = r.id; return end
    if r.version == "4" then
        local ok, problem = pcall(W.preflight, r)
        if not ok or problem then receipt(r, "error", ok and problem or "configuration_preflight_failed"); C.seen = r.id; return end
    end
    -- Close and read back the claim BEFORE invoking any inventory/world mutation.
    local claimFields = {{"id", r.id}, {"session", target.session}}
    if plan then
        claimFields[#claimFields+1] = {"vehicle", r.vehicle}
        claimFields[#claimFields+1] = {"x", plan.x}
        claimFields[#claimFields+1] = {"y", plan.y}
        claimFields[#claimFields+1] = {"z", 0}
    elseif keyVehicle then
        claimFields[#claimFields+1] = {"vehicle", r.vehicle}
        claimFields[#claimFields+1] = {"sqlid", r.sqlid}
        claimFields[#claimFields+1] = {"source", r.source}
    end
    write("claims/" .. r.id .. ".txt", claimFields)
    local claim = read("claims/" .. r.id .. ".txt")
    if not claim or claim.id ~= r.id or claim.session ~= target.session then error("claim verification failed") end
    if keyVehicle then
        local ok, extra = pcall(V.giveKey, keyVehicle, player)
        if ok then
            for _, pair in ipairs(extra) do keyExtra[#keyExtra+1]=pair end
            receipt(r, "success", "matching_key_added_to_inventory", 0, keyExtra)
        else
            keyExtra[#keyExtra+1]={"keyadded", 0}
            receipt(r, "uncertain", "key_delivery_uncertain_do_not_replay", 0, keyExtra)
        end
        C.seen = r.id; return
    end
    if plan then
        local ok, vehicle = pcall(V.spawn, r.vehicle, plan)
        if not ok or not vehicle then
            receipt(r, "uncertain", "vehicle_spawn_exception_or_nil_do_not_replay", 0); C.seen = r.id; return
        end
        C.pending = {request = r, vehicle = vehicle, plan = plan}
        return
    end
    local added = 0
    for _ = 1, quantity do
        local batch
        if r.version == "4" then
            local ok, prepared = pcall(W.prepareBatch, r)
            if not ok then
                print("[KnoxCourier] Configuration failed; do not replay: " .. tostring(prepared))
                receipt(r, "uncertain", "configuration_exception_do_not_replay", added); C.seen=r.id; return
            end
            batch = prepared
        else batch = {{item=r.item}} end
        for _, entry in ipairs(batch) do
            local ok, item = pcall(function()
                local delivered = player:getInventory():AddItem(entry.item)
                if r.version == "4" then
                    if delivered ~= entry.item then error("configured inventory item identity mismatch") end
                    if entry.request then W.verify(delivered, entry.request) end
                end
                return delivered
            end)
            if not ok then receipt(r, "uncertain", "inventory_exception_do_not_replay", added); C.seen = r.id; return end
            if not item then receipt(r, "error", "partial_delivery_do_not_replay", added); C.seen = r.id; return end
            added = added + 1
        end
    end
    receipt(r, "success", "added_to_live_inventory", added, r.version == "4" and {{"configured", added}, {"rounds", W.rounds(r)}} or nil)
    C.seen = r.id
end
function C.tick()
    local now = getTimestampMs()
    if now - C.last < 2000 then return end
    C.last = now
    if isClient() or isServer() then C.player = nil; return end
    local player = getSpecificPlayer(0)
    if not player or player:isDead() or getNumActivePlayers() ~= 1 then C.player = nil; return end
    local cfg = read("config.txt")
    if not cfg or cfg.version ~= "1" or cfg.enabled ~= "true" then return end
    local desc = player:getDescriptor()
    local save = getCore():getGameMode() .. "/" .. getWorld():getWorld()
    local name = desc:getForename() .. " " .. desc:getSurname()
    if C.player ~= player or C.save ~= save or C.name ~= name then
        C.counter = C.counter + 1
        C.session = tostring(now) .. "-" .. tostring(C.counter) .. "-" .. tostring(ZombRand(1000000000))
        C.player = player; C.save = save; C.name = name; C.fault = nil; C.seen = nil; C.pending = nil
    end
    local target = {save = save, player = name, slot = "0", session = C.session}
    if not C.fault then
        local ok, problem = pcall(function() C.process(read("request.txt"), target, player, now) end)
        if not ok then C.fault = "mailbox_io_failure_do_not_replay"; print("[KnoxCourier] Mailbox fault; inspect claims/receipts before retrying: " .. tostring(problem)) end
    end
    write("status.txt", {{"version", "1"}, {"state", C.fault and "fault" or "ready"},
        {"reason", C.fault or "eligible_single_player"}, {"save", save}, {"player", name},
        {"slot", "0"}, {"session", C.session}, {"timestamp", now}, {"capabilities", "give,give_configured,spawn_vehicle,spawn_vehicle_key,vehicle_key"}})
end
Events.OnTick.Add(function()
    local ok, problem = pcall(C.tick)
    if not ok then
        if C.fault ~= "runtime_failure" then print("[KnoxCourier] Runtime failure: " .. tostring(problem)) end
        C.fault = "runtime_failure"
    end
end)
return C
