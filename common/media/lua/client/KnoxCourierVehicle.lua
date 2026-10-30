-- One bounded, data-only vehicle spawn. Never load chunks, move the player,
-- repair/refuel a vehicle or retry an engine call. Keys come from the exact vehicle.
local V = {}
local function finite(n)
    return type(n) == "number" and n == n and math.abs(n) < 10000000
end
local function length2(v)
    local x, z = v:x(), v:z()
    if not finite(x) or not finite(z) then error("invalid vehicle geometry") end
    return math.sqrt(x*x + z*z)
end
local function diagonal(v)
    local x, y, z = v:x(), v:y(), v:z()
    if not finite(x) or not finite(y) or not finite(z) or x < 0 or y < 0 or z < 0 then error("invalid vehicle geometry") end
    return math.sqrt(x*x + y*y + z*z) / 2
end
function V.radius(script)
    -- VehicleScript.Loaded already applies model scale. Include additional
    -- collision shapes and offsets; a bounding circle covers the spawn API's
    -- small random heading variation. One extra tile provides clearance.
    local e, o = script:getExtents(), script:getExtentsOffset()
    if not finite(o:x()) or not finite(o:y()) then error("invalid vehicle geometry") end
    if e:x() <= 0 or e:z() <= 0 then error("invalid vehicle geometry") end
    local radius = length2(e) / 2 + math.sqrt(o:x()*o:x() + o:y()*o:y())
    radius = math.max(radius, diagonal(script:getPhysicsChassisShape()) + length2(script:getCenterOfMassOffset()))
    local count = script:getPhysicsShapeCount()
    if count > 32 then error("too many vehicle collision shapes") end
    for i = 0, count - 1 do
        local shape = script:getPhysicsShape(i)
        local kind = string.lower(shape:getTypeString())
        local size
        if kind == "box" then size = diagonal(shape:getExtents())
        elseif kind == "sphere" then
            size = shape:getRadius()
            if not finite(size) or size <= 0 then error("invalid sphere geometry") end
        else error("unsupported vehicle collision shape") end
        radius = math.max(radius, length2(shape:getOffset()) + size)
    end
    radius = math.ceil(radius + 1)
    if radius < 2 or radius > 8 then error("vehicle exceeds placement bounds") end
    return radius
end
local barriers = {"water", "collideN", "collideW", "cutN", "cutW", "doorN", "doorW"}
local function clear(cell, x, y, radius)
    -- Check every tile of the conservative footprint, including the ground,
    -- walls/fences/doors, moving characters and vehicle intersections.
    for dx = -radius, radius do
        for dy = -radius, radius do
            local square = cell:getGridSquare(x + dx, y + dy, 0)
            if not square or not square:getChunk() or not square:isOutside() or
                not square:TreatAsSolidFloor() or not square:isFree(false) or
                square:getMovingObjects():size() > 0 or square:getVehicleContainer() then return false end
            local props = square:getProperties()
            for _, flag in ipairs(barriers) do
                if props:has(IsoFlagType[flag]) then return false end
            end
        end
    end
    return true
end
function V.plan(fullType, player)
    if type(addVehicleDebug) ~= "function" then return nil, "vehicle_api_unavailable" end
    local script = getScriptManager():getVehicle(fullType)
    if not script then return nil, "unknown_vehicle" end
    local origin = player:getSquare()
    if not origin or player:getZ() ~= 0 or not origin:isOutside() or player:getVehicle() then
        return nil, "stand_outdoors_on_ground_outside_vehicle"
    end
    local ok, radius = pcall(V.radius, script)
    if not ok then return nil, "unsupported_vehicle_geometry" end
    local cell = getCell()
    local px, py = math.floor(player:getX()), math.floor(player:getY())
    -- At most 80 candidates, no farther than 16 tiles on either axis.
    for distance = radius + 3, 16, 2 do
        for _, offset in ipairs({{distance,0},{0,distance},{-distance,0},{0,-distance},
            {distance,distance},{-distance,distance},{-distance,-distance},{distance,-distance}}) do
            local x, y = px + offset[1], py + offset[2]
            if clear(cell, x, y, radius) then
                return {square = cell:getGridSquare(x, y, 0), x = x, y = y, radius = radius}
            end
        end
    end
    return nil, "no_clear_loaded_vehicle_space_near_player"
end
function V.spawn(fullType, plan)
    -- Engine API used by vanilla profession spawns. It can return a vehicle
    -- even when placement fails; a returned object alone is NOT success.
    return addVehicleDebug(fullType, IsoDirections.N, nil, plan.square)
end
function V.confirm(vehicle, fullType, plan)
    if not vehicle or not getCell():getVehicles():contains(vehicle) or
        vehicle:getScriptName() ~= fullType then return nil end
    local x, y, z = vehicle:getX(), vehicle:getY(), vehicle:getZ()
    if not finite(x) or not finite(y) or not finite(z) or
        math.abs(x-plan.x) > 1 or math.abs(y-plan.y) > 1 or math.abs(z) > 0.5 then return nil end
    return {{"vehicleid", vehicle:getId()}, {"sqlid", vehicle:getSqlId()},
        {"x", x}, {"y", y}, {"z", z}, {"direction", "N"}, {"defaults", "engine"}}
end
function V.giveKey(vehicle, player)
    local key = vehicle:createVehicleKey()
    if not key or key:getKeyId() < 0 or key:getKeyId() ~= vehicle:getKeyId() then
        error("matching vehicle key unavailable")
    end
    local added = player:getInventory():AddItem(key)
    if not added or added:getKeyId() ~= vehicle:getKeyId() then error("key inventory addition not confirmed") end
    return {{"keyadded", 1}, {"keyid", added:getKeyId()}, {"keytype", added:getFullType()}}
end
function V.find(source)
    -- The SQL ID survives reloads; the short runtime ID may change. Only use
    -- a confirmed receipt from the same save, never select by model alone.
    local function matches(vehicle)
        return vehicle and getCell():getVehicles():contains(vehicle) and
            tostring(vehicle:getSqlId()) == source.sqlid and vehicle:getScriptName() == source.vehicle
    end
    local vehicle = getVehicleById(tonumber(source.vehicleid))
    if matches(vehicle) then return vehicle end
    local x, y, z = tonumber(source.x), tonumber(source.y), tonumber(source.z)
    if not finite(x) or not finite(y) or not finite(z) then return nil end
    -- Bounded fallback for an ID changed by a manual reload: search only
    -- loaded squares near the recorded spawn. Never load/teleport or respawn.
    x, y, z = math.floor(x), math.floor(y), math.floor(z)
    for dx = -32, 32 do
        for dy = -32, 32 do
            local square = getCell():getGridSquare(x+dx, y+dy, z)
            if square then
                vehicle = square:getVehicleContainer()
                if matches(vehicle) then return vehicle end
            end
        end
    end
    return nil
end
return V
