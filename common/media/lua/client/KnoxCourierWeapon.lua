-- Versioned, fixed configurations resolved against installed Guns of Marz scripts.
-- Requests select data, never Lua function names or executable expressions.
local W = {}
local configurations = {
    marz_ak74 = {item="MarzGuns.AK74", bullet="SWMG.545x39_Bullet", rounds=0, magazine="MarzGuns.545x39Magazine30_Bakelite", parts={
        {"RailUp", "MarzGuns.AK_Mount"}, {"Scope", "MarzGuns.ElcanX2_Scope"},
        {"CanonMount", "MarzGuns.AK_Muzzle_Mount_Device"}, {"Canon", "MarzGuns.PBS-1_Suppressor"},
        {"Clip", "MarzGuns.545x39Magazine30_Bakelite"}, {"Bolt", "MarzGuns.Bolt_Lock"}
    }},
    marz_car15 = {item="MarzGuns.CAR15", bullet="SWMG.556x45_Bullet", rounds=0, magazine="MarzGuns.556x45Magazine30_STANAG", parts={
        {"RailUp", "MarzGuns.Picatinny_Rail_Up"}, {"RailDown", "MarzGuns.Picatinny_Rail_Down"},
        {"RailLeft", "MarzGuns.Picatinny_Rail_Left"}, {"RailRight", "MarzGuns.Picatinny_Rail_Right"},
        {"Scope", "MarzGuns.ElcanX2_Scope"}, {"Foregrip", "MarzGuns.MK2_Foregrip"},
        {"LightRifle", "MarzGuns.SR7_Light"}, {"LaserRifle", "MarzGuns.AimRight_Laser"},
        {"CanonMount", "MarzGuns.AR_Muzzle_Mount_Device"}, {"Canon", "MarzGuns.NDR_Suppressor"},
        {"Clip", "MarzGuns.556x45Magazine30_STANAG"}, {"Bolt", "MarzGuns.Bolt_Lock"},
        {"StockIntegrated", "MarzGuns.CAR15_Integrated_Stock_Deployed"},
        {"UnderbarrelChamber", "MarzGuns.Underbarrel_Close"}, {"Underbarrel", "MarzGuns.CAR15_M203_Integrated"}
    }},
    marz_545_drum = {item="MarzGuns.545x39Magazine100_Drum", bullet="SWMG.545x39_Bullet", rounds=100},
    marz_556_150 = {item="MarzGuns.556x45Magazine150_STANAG", bullet="SWMG.556x45_Bullet", rounds=150}
}
local gear = {"Base.Bag_ALICEpack_Army", "Base.Vest_BulletArmy", "Base.Vest_BulletPolice",
    "Base.Hat_Army", "Base.Gloves_LeatherGlovesBlack", "Base.Shoes_ArmyBoots", "Base.Crowbar", "Base.BaseballBat_Can"}
local kit = {
    {item="MarzGuns.AK74", configuration="marz_ak74", count=1},
    {item="MarzGuns.545x39Magazine100_Drum", configuration="marz_545_drum", count=5},
    {item="MarzGuns.CAR15", configuration="marz_car15", count=1},
    {item="MarzGuns.556x45Magazine150_STANAG", configuration="marz_556_150", count=5}
}
function W.count(r) return r.configuration == "viewpoint_starter" and 20 or 1 end
function W.rounds(r) return r.configuration == "viewpoint_starter" and 1250 or assert(configurations[r.configuration]).rounds end
function W.preflight(r)
    if r.configuration == "viewpoint_starter" then
        if r.item ~= gear[1] or tonumber(r.quantity) ~= 1 then return "starter_requires_one_pack" end
        for _, child in ipairs(kit) do
            local reason = W.preflight(child)
            if reason then return reason end
        end
        for _, fullType in ipairs(gear) do
            if not getScriptManager():FindItem(fullType) then return "starter_gear_not_loaded" end
        end
        return
    end
    local cfg = configurations[r.configuration]
    if not cfg or r.item ~= cfg.item then return "configuration_item_mismatch" end
    local manager = getScriptManager()
    if not manager:FindItem(cfg.item) or not manager:FindItem(cfg.bullet) then return "configuration_item_not_loaded" end
    for _, pair in ipairs(cfg.parts or {}) do
        if not manager:FindItem(pair[2]) then return "configuration_part_not_loaded" end
    end
end
local function ammo(item, rounds, bullet)
    assert(item:getAmmoType():getItemKey() == bullet, "configuration ammunition mismatch")
    local list = {}
    for i=1,rounds do list[i]=bullet end
    item:getModData().AmmoList = list
    item:setCurrentAmmoCount(rounds)
end
function W.verify(item, r)
    assert(item and item:getFullType() == r.item, "configuration item mismatch")
    local cfg = assert(configurations[r.configuration])
    local n, bullet, parts = cfg.rounds, cfg.bullet, cfg.parts
    assert(item:getCurrentAmmoCount() == n, "configuration ammo count mismatch")
    local list = item:getModData().AmmoList
    assert(type(list) == "table" and #list == n, "configuration ammo list mismatch")
    for i=1,n do assert(list[i] == bullet, "configuration ammo type mismatch") end
    if cfg.parts then
        assert(instanceof(item, "HandWeapon"), "configuration requires firearm")
        for _, pair in ipairs(parts) do
            local part = item:getWeaponPart(pair[1])
            assert(part and part:getFullType() == pair[2], "configuration attachment mismatch")
        end
        assert(item:isContainsClip() and item:getMagazineType() == cfg.magazine and item:getMaxAmmo() == 30,
            "configuration magazine mismatch")
        assert(not item:isRoundChambered(), "configuration chamber must be empty")
    else
        assert(instanceof(item, "WeaponPart") and item:getPartType() == "Clip" and item:getMaxAmmo() == cfg.rounds,
            "configuration requires matching magazine")
    end
end
function W.prepare(r)
    assert(not W.preflight(r), "configuration unavailable")
    local cfg = assert(configurations[r.configuration])
    local parts = cfg.parts
    local item = assert(instanceItem(r.item), "configuration factory returned nil")
    if cfg.parts then
        assert(instanceof(item, "HandWeapon"), "configuration requires firearm")
        for _, pair in ipairs(parts) do
            local part = assert(instanceItem(pair[2]), "configuration part factory returned nil")
            assert(instanceof(part, "WeaponPart") and part:getFullType() == pair[2] and part:getPartType() == pair[1],
                "configuration part type/slot mismatch: " .. pair[2])
            -- Compatibility is the fixed, source-checked configuration above,
            -- including its required mounts, not a caller-provided part list.
            -- The native MountOn list rejected a registered AK combination in
            -- the live GoM session; do not use it as an assembly gate. Integral
            -- parts are also deliberately registered on FakeItem by GoM.

            local old = item:getWeaponPart(pair[1])
            if old then item:detachWeaponPart(old) end
            item:attachWeaponPart(part)
        end
        item:setCondition(item:getConditionMax())
        item:setMaxAmmo(30)
        item:setMagazineType(cfg.magazine)
        item:setContainsClip(true)
        item:getModData().MagazineType = cfg.magazine
        item:setRoundChambered(false)
        ammo(item:getWeaponPart("Clip"), 0, cfg.bullet)
    else
        assert(instanceof(item, "WeaponPart") and item:getPartType() == "Clip" and item:getMaxAmmo() == cfg.rounds,
            "configuration requires matching magazine")
    end
    ammo(item, cfg.rounds, cfg.bullet)
    W.verify(item, r)
    return item
end
-- Prepare the entire manifest before inserting any item into live inventory.
-- Gear is separate inventory items: this kit exceeds the backpack's capacity.
function W.prepareBatch(r)
    if r.configuration ~= "viewpoint_starter" then return {{item=W.prepare(r), request=r}} end
    assert(not W.preflight(r), "starter configuration unavailable")
    local batch = {}
    for _, child in ipairs(kit) do
        for _=1,child.count do batch[#batch+1]={item=W.prepare(child), request=child} end
    end
    for _, fullType in ipairs(gear) do
        local item = assert(instanceItem(fullType), "starter gear factory returned nil")
        assert(item:getFullType() == fullType, "starter gear type mismatch")
        batch[#batch+1]={item=item}
    end
    assert(#batch == W.count(r), "starter manifest count mismatch")
    return batch
end
return W
