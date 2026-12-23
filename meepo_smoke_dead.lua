local script = {}

local tab = Menu.Create("Scripts", "User Scripts", "тёлки сосут мой член")
tab:Icon("\u{f1e3}")
local group = tab:Create("Main"):Create("Settings")
local enabled = group:Switch("газ", false, "\u{f1e3}")
local dbg = group:Switch("дебаг", true)

local pending, refresh, next_order, deadline, picking, expected = nil, false, 0, 0, false, 0

local function log(text)
    if dbg:Get() then Log.Write("[MSD] " .. tostring(text)) end
end

local function order(unit, kind, item, target, hero)
    Player.PrepareUnitOrders(Players.GetLocal(), kind, target, Entity.GetAbsOrigin(hero), item, Enum.PlayerOrderIssuer.DOTA_ORDER_ISSUER_PASSED_UNIT_ONLY, unit, false, false, false, true)
end

function script.OnUpdate()
    if not enabled:Get() then return end
    local hero, courier, now = Heroes.GetLocal(), Couriers.GetLocal(), GameRules.GetGameTime()
    if not hero or Entity.GetUnitName(hero) ~= "npc_dota_hero_meepo" or not Entity.IsAlive(hero) or now < next_order then return end
    local smoke = NPC.GetItem(hero, "item_smoke_of_deceit")
    if pending then
        if now > deadline then
            log("таймаут, ждали " .. tostring(expected))
            pending, picking, refresh = nil, false, false
            next_order = now + 1
            return
        end
        local ground
        for _, item in ipairs(PhysicalItems.GetAll()) do
            if PhysicalItem.GetItem(item) == pending then ground = item; break end
        end
        if ground then
            order(hero, Enum.UnitOrder.DOTA_UNIT_ORDER_PICKUP_ITEM, nil, ground, hero)
            picking, next_order = true, now + 0.3
        elseif picking and smoke and Item.GetCurrentCharges(smoke) >= expected then
            log("пикап ок, зарядов " .. tostring(Item.GetCurrentCharges(smoke)) .. " из " .. tostring(expected))
            pending, picking, next_order = nil, false, now + 0.2
        end
        return
    end
    if not smoke or not courier then return end
    if Entity.IsAlive(courier) then return end
    if Item.GetCurrentCharges(smoke) >= 1073741824 then enabled:Set(false); return end
    local clone, copy
    for _, unit in ipairs(Heroes.GetAll()) do
        if NPC.IsMeepoClone(unit) and Hero.GetPlayerID(unit) == Hero.GetPlayerID(hero) and Entity.IsAlive(unit) then
            clone, copy = unit, NPC.GetItem(unit, "item_smoke_of_deceit")
            if copy then break end
        end
    end
    if not clone then return end
    if copy and not refresh then
        expected = Item.GetCurrentCharges(smoke) + Item.GetCurrentCharges(copy)
        pending, refresh = copy, true
        order(courier, Enum.UnitOrder.DOTA_UNIT_ORDER_DROP_ITEM_AT_FOUNTAIN, copy, nil, hero)
        log("ордер 37 по клону: ждём " .. tostring(expected))
    else
        expected = Item.GetCurrentCharges(smoke)
        pending, refresh = smoke, false
        order(hero, Enum.UnitOrder.DOTA_UNIT_ORDER_DROP_ITEM, smoke, nil, hero)
    end
    picking, next_order, deadline = false, now + 0.15, now + 15
end

function script.OnGameEnd()
    pending, refresh, next_order, deadline, picking, expected = nil, false, 0, 0, false, 0
    enabled:Set(false)
end

return script
