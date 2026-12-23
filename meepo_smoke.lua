
local qLocalization = (function()
	local lib = {}

	local a = function(...)
		return ...
	end

	local state = {
		lang = Menu.Find("SettingsHidden", "", "", "", "Main", "Language"),
		instances = {},
	}

	local setters = {
		ToolTip = "tooltip",
	}

	local helpers
	do
		helpers = {
			resolve = a(function(root, path)
				for key in path:gmatch("[^.]+") do
					if type(root) ~= "table" then
						return
					end

					root = root[key]
				end

				return root
			end),

			is_object = a(function(value)
				return type(value) == "table" or type(value) == "userdata"
			end),

			has_method = a(function(object, name)
				return helpers.is_object(object) and type(object[name]) == "function"
			end),

			is_menu_object = a(function(value)
				return helpers.has_method(value, "Name") and helpers.has_method(value, "Type")
			end),

			is_list = a(function(value)
				if type(value) ~= "table" or #value == 0 then
					return false
				end

				for i = 1, #value do
					if type(value[i]) ~= "string" then
						return false
					end
				end

				return true
			end),

			is_indexed_list = a(function(object)
				return helpers.has_method(object, "List") and not helpers.has_method(object, "ListEnabled")
			end),
		}
	end

	function lib.new(translations)
		local languages = {}

		for i, name in ipairs(state.lang and state.lang:List() or {}) do
			local code = name:match("%a+")

			if code and translations[code] then
				languages[i - 1] = code
			end
		end

		local localization = {
			translations = translations,
			languages = languages,
			objects = {},
		}

		local methods
		do
			methods = {
				get_language = a(function(language_index)
					if language_index == nil and state.lang then
						language_index = state.lang:Get()
					end

					return localization.languages[language_index] or "en"
				end),

				localize = a(function(path, language_index)
					if type(path) ~= "string" then
						return path
					end

					local language = methods.get_language(language_index)

					return helpers.resolve(localization.translations[language], path)
						or helpers.resolve(localization.translations.en, path)
						or path
				end),

				has = a(function(path)
					if type(path) ~= "string" then
						return false
					end

					return helpers.resolve(localization.translations.en, path) ~= nil
						or helpers.resolve(localization.translations[methods.get_language()], path) ~= nil
				end),

				localize_items = a(function(items, language_index)
					local result, localized = {}, false

					for i = 1, #items do
						local value = items[i]

						if methods.has(value) then
							result[i] = methods.localize(value, language_index)
							localized = true
						else
							result[i] = value
						end
					end

					return result, localized
				end),

				apply = a(function(object, kind, path, language_index)
					if kind == "label" then
						object:ForceLocalization(methods.localize(path, language_index))
					elseif kind == "tooltip" then
						object:ToolTip(methods.localize(path, language_index))
					elseif kind == "items" then
						local value = object:Get()

						object:Update((methods.localize_items(path, language_index)))
						object:Set(value)
					end
				end),

				track = a(function(object, kind, path, apply_now)
					local record = localization.objects[object]

					if record == nil then
						record = {}
						localization.objects[object] = record
					end

					record[kind] = path

					if apply_now then
						methods.apply(object, kind, path)
					end
				end),

				register = a(function(object, path)
					if not methods.has(path) or not helpers.has_method(object, "ForceLocalization") then
						return
					end

					methods.track(object, "label", path, true)
				end),

				update = a(function(language_index)
					for object, record in pairs(localization.objects) do
						for kind, path in pairs(record) do
							methods.apply(object, kind, path, language_index)
						end
					end
				end),

				wrap = a(function(target, bind_self)
					if not helpers.is_object(target) then
						return target
					end

					local proxy

					proxy = setmetatable({}, {
						__index = function(_, key)
							local member = target[key]

							if type(member) ~= "function" then
								return member
							end

							return function(...)
								local args = table.pack(...)

								if bind_self and args[1] == proxy then
									table.remove(args, 1)
									args.n = args.n - 1
								end

								if key == "Switch" and args.n < 2 then
									args[2] = false
									args.n = 2
								end

								local name_path, item_paths

								if setters[key] then
									if methods.has(args[1]) then
										methods.track(target, setters[key], args[1], false)

										args[1] = methods.localize(args[1])
									end
								else
									local name_index = bind_self and 1 or args.n

									if methods.has(args[name_index]) then
										name_path = args[name_index]
									end

									local items_index

									if key == "Combo" then
										items_index = 2
									elseif key == "Update" and helpers.is_indexed_list(target) then
										items_index = 1
									end

									if items_index ~= nil and helpers.is_list(args[items_index]) then
										local items, localized = methods.localize_items(args[items_index])

										if localized then
											item_paths = args[items_index]
											args[items_index] = items
										end
									end
								end

								local results

								if bind_self then
									results = table.pack(member(target, table.unpack(args, 1, args.n)))
								else
									results = table.pack(member(table.unpack(args, 1, args.n)))
								end

								for i = 1, results.n do
									local result = results[i]

									if helpers.is_menu_object(result) then
										if name_path then
											methods.register(result, name_path)
										end

										if item_paths then
											methods.track(result, "items", item_paths, false)
											item_paths = nil
										end

										results[i] = methods.wrap(result, true)
									end
								end

								if item_paths then
									methods.track(target, "items", item_paths, false)
								end

								return table.unpack(results, 1, results.n)
							end
						end,

						__newindex = function(_, key, value)
							target[key] = value
						end,
					})

					return proxy
				end),
			}
		end

		state.instances[methods] = true

		return {
			GetLanguage = methods.get_language,

			Get = methods.localize,
			Localize = methods.localize,

			Update = methods.update,
			Register = methods.register,

			Wrap = methods.wrap,

			WrapLibrary = function(library)
				return methods.wrap(library, false)
			end,
		}
	end

	if state.lang then
		state.lang:SetCallback(function(this)
			local language_index = this:Get()

			for methods in pairs(state.instances) do
				methods.update(language_index)
			end
		end, true)
	else
		Log.Write("[qLocalization] Language widget not found, using English fallback")
	end

	return lib
end)()

local callbacks = {}
local ui = {}
local settings = {
    order_interval = 0.15,
    pickup_interval = 0.3,
    cycle_pause = 0.2,
    cycle_timeout = 15,
    max_charges = 1073741824,
}
local state = {
    pending = nil,
    refresh = false,
    next_order = 0,
    deadline = 0,
    picking = false,
    expected = 0,
    crash = nil,
}

local localization = qLocalization.new({
    en = {
        ms_enabled = "Auto Smoke Duplication",
        ms_hint = "Requires a Meepo clone, a Smoke in the main inventory and your courier. Repeats while enabled; stops before charge overflow.",
        ms_group_main = "Main",
        ms_gear_control = "Control",
        ms_bind = "Toggle key",
        ms_bind_name = "Meepo Smoke",
        ms_bind_tip = "Turns smoke duplication on and off",
        ms_crash = "Crash",
        ms_crash_tip = "The script drops the clone's Smoke and the courier picks it up. Every player crashes.",
        ms_group_credits = "Creator",
        ms_credits_discord = "discord.gg/dark-artistry",
        ms_credits_telegram = "t.me/kkkreley",
    },
    ru = {
        ms_enabled = "Автоудвоение смоков",
        ms_hint = "Нужны клон Мипо, смок в основном инвентаре и свой курьер. Повторяет цикл, пока включено; останавливается перед переполнением количества.",
        ms_group_main = "Основное",
        ms_gear_control = "Управление",
        ms_bind = "Клавиша вкл / выкл",
        ms_bind_name = "Meepo Smoke",
        ms_bind_tip = "Переключает удвоение смоков",
        ms_crash = "Crash",
        ms_crash_tip = "Скрипт дропает у клона смок, курьер его подбирает. У всех вылетает игра.",
        ms_group_credits = "Автор",
        ms_credits_discord = "discord.gg/dark-artistry",
        ms_credits_telegram = "t.me/kkkreley",
    },
})
local UI = localization.WrapLibrary(Menu)
local L = localization.Get

local function reset_state()
    state.pending = nil
    state.refresh = false
    state.next_order = 0
    state.deadline = 0
    state.picking = false
    state.expected = 0
end

do
    local root = UI.Create("Scripts", "Scripts", "Meepo Smoke")
    root:Icon("\u{f0c5}")

    local page = root:Create("Settings")
    local group = page:Create("ms_group_main", Enum.GroupSide.Left)
    ui.enabled = group:Switch("ms_enabled", false, "\u{f0c5}")
    ui.enabled:ToolTip("ms_hint")
    local gear = ui.enabled:Gear("ms_gear_control")
    ui.bind = gear:Bind("ms_bind", Enum.ButtonCode.KEY_NONE, "\u{f11c}")
    ui.bind:ToolTip("ms_bind_tip")
    ui.bind:Properties(L("ms_bind_name"), nil, true)

    ui.crash = group:Button("ms_crash", function()
        reset_state()
        state.crash = { next = 0, deadline = 0, picking = false }
    end)
    ui.crash:Icon("\u{f071}")
    ui.crash:ToolTip("ms_crash_tip")

    local credits = root:Create("Credits")
    local creator = credits:Create("ms_group_credits", Enum.GroupSide.Left)
    creator:Label("ms_credits_telegram", "\u{f1d8}")
    creator:Label("ms_credits_discord", "\u{f392}")
end

ui.enabled:SetCallback(function(widget)
    local enabled = widget:Get()
    ui.bind:SetToggled(enabled)
    if not enabled then
        reset_state()
    end
end, true)

local function order(unit, kind, item, ground, hero)
    Player.PrepareUnitOrders(Players.GetLocal(), kind, ground, Entity.GetAbsOrigin(hero), item, Enum.PlayerOrderIssuer.DOTA_ORDER_ISSUER_PASSED_UNIT_ONLY, unit, false, false, false, true)
end

local function find_ground(item)
    for _, physical in ipairs(PhysicalItems.GetAll()) do
        if PhysicalItem.GetItem(physical) == item then
            return physical
        end
    end
end

local function find_clone(hero)
    local clone, copy
    for _, unit in ipairs(Heroes.GetAll()) do
        if NPC.IsMeepoClone(unit) and Hero.GetPlayerID(unit) == Hero.GetPlayerID(hero) and Entity.IsAlive(unit) then
            clone, copy = unit, NPC.GetItem(unit, "item_smoke_of_deceit")
            if copy then break end
        end
    end
    return clone, copy
end

local function process_crash(now)
    local crash = state.crash
    if not crash then return false end
    if crash.deadline == 0 then
        crash.deadline = now + settings.cycle_timeout
    end
    if now >= crash.deadline then
        state.crash = nil
        return false
    end
    if now < crash.next then return true end

    local hero = Heroes.GetLocal()
    if not hero or NPC.GetUnitName(hero) ~= "npc_dota_hero_meepo" or not Entity.IsAlive(hero) then return true end
    local courier = Couriers.GetLocal()
    if not courier or not Entity.IsAlive(courier) then return true end

    if not crash.item then
        local _, copy = find_clone(hero)
        if not copy then return true end
        crash.item = copy
    end

    local ground = find_ground(crash.item)
    if ground then
        order(courier, Enum.UnitOrder.DOTA_UNIT_ORDER_PICKUP_ITEM, nil, ground, hero)
        crash.picking = true
        crash.next = now + settings.pickup_interval
    elseif crash.picking then
        state.crash = nil
        return false
    else
        order(courier, Enum.UnitOrder.DOTA_UNIT_ORDER_DROP_ITEM, crash.item, nil, hero)
        crash.next = now + settings.order_interval
    end
    return true
end

local function process_duplication(now)
    local hero = Heroes.GetLocal()
    if not hero or NPC.GetUnitName(hero) ~= "npc_dota_hero_meepo" or not Entity.IsAlive(hero) then return end
    if now < state.next_order then return end

    local smoke = NPC.GetItem(hero, "item_smoke_of_deceit")
    if state.pending then
        if now > state.deadline then
            state.pending, state.picking = nil, false
            ui.enabled:Set(false)
            return
        end
        local ground = find_ground(state.pending)
        if ground then
            order(hero, Enum.UnitOrder.DOTA_UNIT_ORDER_PICKUP_ITEM, nil, ground, hero)
            state.picking, state.next_order = true, now + settings.pickup_interval
        elseif state.picking and smoke and Item.GetCurrentCharges(smoke) >= state.expected then
            state.pending, state.picking, state.next_order = nil, false, now + settings.cycle_pause
        end
        return
    end

    local courier = Couriers.GetLocal()
    if not smoke or not courier or not Entity.IsAlive(courier) then return end
    if Item.GetCurrentCharges(smoke) >= settings.max_charges then
        ui.enabled:Set(false)
        return
    end

    local clone, copy = find_clone(hero)
    if not clone then return end

    if copy and not state.refresh then
        state.expected = Item.GetCurrentCharges(smoke) + Item.GetCurrentCharges(copy)
        state.pending, state.refresh = copy, true
        order(courier, Enum.UnitOrder.DOTA_UNIT_ORDER_DROP_ITEM, copy, nil, hero)
    else
        state.expected = Item.GetCurrentCharges(smoke)
        state.pending, state.refresh = smoke, false
        order(hero, Enum.UnitOrder.DOTA_UNIT_ORDER_DROP_ITEM, smoke, nil, hero)
    end
    state.picking, state.next_order, state.deadline = false, now + settings.order_interval, now + settings.cycle_timeout
end

function callbacks.OnUpdate()
    if ui.bind:IsPressed() and not Input.IsInputCaptured() then
        ui.enabled:Set(not ui.enabled:Get())
    end

    local enabled = ui.enabled:Get()
    ui.bind:SetToggled(enabled)
    if GameRules.IsPaused() then return end

    local now = GameRules.GetGameTime()
    if process_crash(now) then return end
    if enabled then
        process_duplication(now)
    end
end

function callbacks.OnGameEnd()
    reset_state()
    state.crash = nil
end

return callbacks
