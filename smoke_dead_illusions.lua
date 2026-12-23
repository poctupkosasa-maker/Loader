--[[
     ~ qLocalization
     ~ automatic localization wrapper for Lua menu interfaces

     ~ author: qfun (qfun_g9s)
]]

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

local localization = qLocalization.new({
	en = {
		sdi_group_main = "Main",
		sdi_enable = "Enable",
		sdi_enable_tip = "Drops copies from illusions and Meepo clones to the fountain\nwhile your courier is dead, your own Smoke stays in place",
		sdi_gear_extra = "Extra",
		sdi_debug = "Debug log",
		sdi_debug_tip = "Writes what the script is doing\nto the log",
	},
	ru = {
		sdi_group_main = "Основное",
		sdi_enable = "Включить",
		sdi_enable_tip = "Сбрасывает копии смока с иллюзий и клонов Мипо на фонтан,\nпока курьер мёртв. Свой смок героя не трогает",
		sdi_gear_extra = "Дополнительно",
		sdi_debug = "Отладка в лог",
		sdi_debug_tip = "Пишет в лог, что сейчас делает скрипт",
	},
})

local UI = localization.WrapLibrary(Menu)
local L = localization.Get

local ui = {}

do
	local tab = UI.Create("Scripts", "Scripts", "Smoke Illusions")
	tab:Icon("\u{f0c5}")

	local page = tab:Create("Settings")
	local g_main = page:Create("sdi_group_main", Enum.GroupSide.Left)

	ui.enable = g_main:Switch("sdi_enable", false, "\u{f011}")
	ui.enable:ToolTip("sdi_enable_tip")
	local g_gear = ui.enable:Gear("sdi_gear_extra")
	ui.debug = g_gear:Switch("sdi_debug", false, "\u{f188}")
	ui.debug:ToolTip("sdi_debug_tip")
end

local function refresh_disabled()
	ui.debug:Disabled(not ui.enable:Get())
end

ui.enable:SetCallback(refresh_disabled, true)

local K = {
	SMOKE = "item_smoke_of_deceit",
	CHARGE_LIMIT = 1073741824,
	THINK = 0.1,
	DROP_DELAY = 0.15,
	PICKUP_RETRY = 0.3,
	AFTER_PICKUP = 0.2,
	AFTER_TIMEOUT = 1,
	TIMEOUT = 15,
}

local state = {
	pending = nil,
	next_order = 0,
	deadline = 0,
	picking = false,
	expected = 0,
}

local function log(text)
	if ui.debug:Get() then
		Log.Write("[Smoke Illusions v2] " .. tostring(text))
	end
end

local function order(unit, kind, item, target, hero)
	Player.PrepareUnitOrders(Players.GetLocal(), kind, target, Entity.GetAbsOrigin(hero), item, Enum.PlayerOrderIssuer.DOTA_ORDER_ISSUER_PASSED_UNIT_ONLY, unit, false, false, false, true)
end

local function find_smoke_copy(hero, player_id, smoke)
	for _, unit in ipairs(NPCs.GetAll()) do
		if unit ~= hero
			and Entity.IsHero(unit)
			and (NPC.IsIllusion(unit) or NPC.IsMeepoClone(unit))
			and Hero.GetPlayerID(unit) == player_id
			and NPC.IsControllableByPlayer(unit, player_id)
			and Entity.IsAlive(unit) then
			local copy = NPC.GetItem(unit, K.SMOKE)
			if copy and copy ~= smoke and Entity.GetIndex(copy) ~= Entity.GetIndex(smoke) then
				return copy
			end
		end
	end
end

local script = {}

function script.OnUpdate()
	if not ui.enable:Get() then return end
	local hero, courier, now = Heroes.GetLocal(), Couriers.GetLocal(), GameRules.GetGameTime()
	if not hero or not Entity.IsAlive(hero) or now < state.next_order then return end
	state.next_order = now + K.THINK
	local smoke = NPC.GetItem(hero, K.SMOKE)
	if state.pending then
		if now > state.deadline then
			log("timeout, waited for " .. tostring(state.expected))
			state.pending, state.picking = nil, false
			state.next_order = now + K.AFTER_TIMEOUT
			return
		end
		local ground
		for _, item in ipairs(PhysicalItems.GetAll()) do
			if PhysicalItem.GetItem(item) == state.pending then
				ground = item
				break
			end
		end
		if ground then
			order(hero, Enum.UnitOrder.DOTA_UNIT_ORDER_PICKUP_ITEM, nil, ground, hero)
			state.picking = true
			state.next_order = now + K.PICKUP_RETRY
		elseif state.picking and smoke and Item.GetCurrentCharges(smoke) >= state.expected then
			log("pickup ok, charges " .. tostring(Item.GetCurrentCharges(smoke)) .. " of " .. tostring(state.expected))
			state.pending, state.picking = nil, false
			state.next_order = now + K.AFTER_PICKUP
		end
		return
	end
	if not smoke or not courier then return end
	if Entity.IsAlive(courier) then return end
	if Item.GetCurrentCharges(smoke) >= K.CHARGE_LIMIT then
		ui.enable:Set(false)
		return
	end
	local player_id = Hero.GetPlayerID(hero)
	local copy = find_smoke_copy(hero, player_id, smoke)
	if not copy then return end
	state.expected = Item.GetCurrentCharges(smoke) + Item.GetCurrentCharges(copy)
	state.pending = copy
	order(courier, Enum.UnitOrder.DOTA_UNIT_ORDER_DROP_ITEM_AT_FOUNTAIN, copy, nil, hero)
	log("fountain drop for copy, expect " .. tostring(state.expected))
	state.picking, state.next_order, state.deadline = false, now + K.DROP_DELAY, now + K.TIMEOUT
end

function script.OnGameEnd()
	state.pending, state.next_order, state.deadline, state.picking, state.expected = nil, 0, 0, false, 0
	ui.enable:Set(false)
end

return script
