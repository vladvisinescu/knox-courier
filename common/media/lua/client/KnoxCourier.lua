local P = require "KnoxCourierProtocol"
local V = require "KnoxCourierVehicle"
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
    if r.version == "2" then
        fields[#fields+1] = {"action", r.action or ""}
        fields[#fields+1] = {"vehicle", r.vehicle or ""}
        fields[#fields+1] = {"spawned", added or 0}
    else
        fields[#fields+1] = {"item", r.item or ""}
        fields[#fields+1] = {"added", added or 0}
    end
    for _, pair in ipairs(extra or {}) do fields[#fields+1] = pair end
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
        local valid = P.validate(pending.request, target, now)
        local ok, extra = pcall(V.confirm, pending.vehicle, pending.request.vehicle, pending.plan)
        if not valid and ok and extra then
            receipt(pending.request, "success", "spawned_in_live_world", 1, extra)
        else
            receipt(pending.request, "uncertain", "vehicle_not_confirmed_do_not_replay", 0)
        end
        C.pending = nil; C.seen = r.id; return
    end
    local _, claimed = read("claims/" .. r.id .. ".txt")
    if claimed then receipt(r, "uncertain", "previous_attempt_do_not_replay"); C.seen = r.id; return end
    local reason, quantity = P.validate(r, target, now)
    if reason then receipt(r, "error", reason); C.seen = r.id; return end
    local plan
    if r.action == "spawn_vehicle" then
        local ok, result, problem = pcall(V.plan, r.vehicle, player)
        if not ok then receipt(r, "error", "vehicle_preflight_failed"); C.seen = r.id; return end
        plan = result
        if not plan then receipt(r, "error", problem); C.seen = r.id; return end
    elseif not getScriptManager():FindItem(r.item) then receipt(r, "error", "unknown_item"); C.seen = r.id; return end
    -- Close and read back the claim BEFORE invoking any inventory/world mutation.
    local claimFields = {{"id", r.id}, {"session", target.session}}
    if plan then
        claimFields[#claimFields+1] = {"vehicle", r.vehicle}
        claimFields[#claimFields+1] = {"x", plan.x}
        claimFields[#claimFields+1] = {"y", plan.y}
        claimFields[#claimFields+1] = {"z", 0}
    end
    write("claims/" .. r.id .. ".txt", claimFields)
    local claim = read("claims/" .. r.id .. ".txt")
    if not claim or claim.id ~= r.id or claim.session ~= target.session then error("claim verification failed") end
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
        local ok, item = pcall(function() return player:getInventory():AddItem(r.item) end)
        if not ok then receipt(r, "uncertain", "inventory_exception_do_not_replay", added); C.seen = r.id; return end
        if not item then receipt(r, "error", "partial_delivery_do_not_replay", added); C.seen = r.id; return end
        added = added + 1
    end
    receipt(r, "success", "added_to_live_inventory", added)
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
        {"slot", "0"}, {"session", C.session}, {"timestamp", now}, {"capabilities", "give,spawn_vehicle"}})
end
Events.OnTick.Add(function()
    local ok, problem = pcall(C.tick)
    if not ok then
        if C.fault ~= "runtime_failure" then print("[KnoxCourier] Runtime failure: " .. tostring(problem)) end
        C.fault = "runtime_failure"
    end
end)
return C
