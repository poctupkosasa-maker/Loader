local callbacks = {}
local ui = {}
local settings = {
    update_interval = 0.05,
    retry_interval = 0.3,
    pending_lifetime = 10,
}
local state = {
    pending = {},
    next_update = -math.huge,
}

local function reset_state()
    state.pending = {}
    state.next_update = -math.huge
end

do
    local root = Menu.Create("Scripts", "Scripts", "Gold Abuse")
    root:Icon("")
    local settings = root:Create("Настройки")
    local group = settings:Create("Основное", Enum.GroupSide.Left)
    local credits = root:Create("Credits")
    local creator = credits:Create("Creator", Enum.GroupSide.Left)
    local telegram = creator:Label("credits_telegram", "\u{f1d8}")
    telegram:ForceLocalization("t.me/kkkreley")
    local discord = creator:Label("credits_discord", "\u{f392}")
    discord:ForceLocalization("discord.gg/dark-artistry")
    ui.enabled = group:Switch("Включить", false, "")
    local gear = ui.enabled:Gear("Управление")
    ui.bind = gear:Bind("Вкл / выкл", Enum.ButtonCode.KEY_NONE, "")
    ui.bind:Properties("Gold Abuse", nil, true)
    ui.enabled:SetCallback(function(widget)
        local enabled = widget:Get()
        ui.bind:SetToggled(enabled)
        if not enabled then
            reset_state()
        end
    end, true)
end

local function get_local_player()
    local player = Players.GetLocal()
    if not player then
        return
    end
    local player_id = Player.GetPlayerID(player)
    if player_id >= 0 then
        return player, player_id
    end
end

local function is_owned_illusion(npc, player_id)
    return Entity.IsEntity(npc)
        and Entity.IsHero(npc)
        and Entity.IsAlive(npc)
        and NPC.IsIllusion(npc)
        and Hero.GetPlayerID(npc) == player_id
        and NPC.IsControllableByPlayer(npc, player_id)
end

local function find_sellable_item(player_id, now, courier_ready)
    local selected_item
    local selected_pending
    local oldest_attempt = math.huge

    for illusion, pending in pairs(state.pending) do
        if now >= pending.expires_at or not is_owned_illusion(illusion, player_id) then
            state.pending[illusion] = nil
        elseif courier_ready then
            for slot = 0, 8 do
                local item = NPC.GetItemByIndex(illusion, slot)
                if item and Ability.GetOwner(item) == illusion and Item.IsSellable(item) then
                    local last_attempt = pending.last_attempt[item] or -math.huge
                    if now >= last_attempt + settings.retry_interval and last_attempt < oldest_attempt then
                        oldest_attempt = last_attempt
                        selected_item = item
                        selected_pending = pending
                    end
                end
            end
        end
    end

    return selected_item, selected_pending
end

function callbacks.OnNpcSpawned(npc)
    if not ui.enabled:Get() then
        return
    end

    local player, player_id = get_local_player()
    if not player or not is_owned_illusion(npc, player_id) then
        return
    end

    state.pending[npc] = {
        expires_at = GameRules.GetGameTime() + settings.pending_lifetime,
        last_attempt = {},
    }
end

function callbacks.OnUpdate()
    if ui.bind:IsPressed() and not Input.IsInputCaptured() then
        ui.enabled:Set(not ui.enabled:Get())
    end

    local enabled = ui.enabled:Get()
    ui.bind:SetToggled(enabled)
    if not enabled or GameRules.IsPaused() or not next(state.pending) then
        return
    end

    local now = GameRules.GetGameTime()
    if now < state.next_update then
        return
    end
    state.next_update = now + settings.update_interval

    local player, player_id = get_local_player()
    if not player then
        return
    end

    local courier = Couriers.GetLocal()
    local courier_ready = courier
        and Entity.IsEntity(courier)
        and Entity.IsAlive(courier)
        and Courier.GetPlayerID(courier) == player_id

    local item, pending = find_sellable_item(player_id, now, courier_ready)
    if not item then
        return
    end

    pending.last_attempt[item] = now
    Player.PrepareUnitOrders(
        player,
        Enum.UnitOrder.DOTA_UNIT_ORDER_SELL_ITEM,
        nil,
        Vector(0, 0, 0),
        item,
        Enum.PlayerOrderIssuer.DOTA_ORDER_ISSUER_PASSED_UNIT_ONLY,
        courier
    )
end

function callbacks.OnGameEnd()
    reset_state()
end

return callbacks
