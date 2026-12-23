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
		drp_group_main = "Main",
		drp_group_extra = "Behavior",
		drp_enable = "Enable",
		drp_enable_tip = "On killing an enemy hero, sends a fake damage report\nto the chat of all players",
		drp_source = "Damage source",
		drp_source_tip = "Which hero is shown as the source of the damage",
		drp_sources_dummy = "Target Dummy",
		drp_sources_me = "Me",
		drp_sources_victim = "Victim",
		drp_broadcast = "Show to everyone",
		drp_broadcast_tip = "On: all players see the report.\nOff: only you see it",
		drp_damage = "Damage amount",
		drp_damage_tip = "Damage number in the report",
		drp_gear_extra = "Extra",
		drp_debug = "Debug log",
		drp_debug_tip = "Writes each sent report to the log",
		drp_credit = "tg: t.me/kkkreley",
	},
	ru = {
		drp_group_main = "Основное",
		drp_group_extra = "Поведение",
		drp_enable = "Включить",
		drp_enable_tip = "При убийстве вражеского героя шлёт фейковый отчёт\nоб уроне в чат всем игрокам",
		drp_source = "Источник урона",
		drp_source_tip = "Какой герой показывается источником урона",
		drp_sources_dummy = "Target Dummy",
		drp_sources_me = "Я",
		drp_sources_victim = "Жертва",
		drp_broadcast = "Показывать всем",
		drp_broadcast_tip = "Вкл: отчёт видят все игроки.\nВыкл: только ты",
		drp_damage = "Количество урона",
		drp_damage_tip = "Число урона в отчёте",
		drp_gear_extra = "Дополнительно",
		drp_debug = "Отладка в лог",
		drp_debug_tip = "Пишет в лог каждый отправленный отчёт",
		drp_credit = "тгк: t.me/kkkreley",
	},
})

local UI = localization.WrapLibrary(Menu)
local L = localization.Get
local JSON = require("assets.JSON")

local DUMMY_HERO_ID = 127

local ui = {}

do
	local tab = UI.Create("Scripts", "Scripts", "Damage Report Prank")
	tab:Icon("\u{f0f3}")

	local page = tab:Create("Settings")
	local g_main = page:Create("drp_group_main", Enum.GroupSide.Left)
	local g_extra = page:Create("drp_group_extra", Enum.GroupSide.Right)

	ui.enable = g_main:Switch("drp_enable", false, "\u{f011}")
	ui.enable:ToolTip("drp_enable_tip")
	local g_gear = ui.enable:Gear("drp_gear_extra")
	ui.debug = g_gear:Switch("drp_debug", false, "\u{f188}")
	ui.debug:ToolTip("drp_debug_tip")

	ui.source = g_main:Combo("drp_source", { "drp_sources_dummy", "drp_sources_me", "drp_sources_victim" }, 0)
	ui.source:Icon("\u{f05b}")
	ui.source:ToolTip("drp_source_tip")

	ui.damage = g_main:Slider("drp_damage", 1000, 100000000, 12000000, "%d")
	ui.damage:Icon("\u{f004}")
	ui.damage:ToolTip("drp_damage_tip")

	ui.broadcast = g_extra:Switch("drp_broadcast", true, "\u{f0f3}")
	ui.broadcast:ToolTip("drp_broadcast_tip")

	g_main:Label("drp_credit", "\u{f1d3}")
end

local function refresh_disabled()
	local on = ui.enable:Get()
	ui.source:Disabled(not on)
	ui.damage:Disabled(not on)
	ui.broadcast:Disabled(not on)
	ui.debug:Disabled(not on)
end

ui.enable:SetCallback(refresh_disabled, true)

local function log(text)
	if ui.debug:Get() then
		Log.Write("[Damage Report Prank] " .. text)
	end
end

local script = {}

local function owned_by_hero(unit, hero)
	if not unit or not Entity.IsEntity(unit) then return false end
	if unit == hero then return true end
	local pid = Hero.GetPlayerID(hero)
	if pid and pid >= 0 and Entity.IsHero(unit) and Hero.GetPlayerID(unit) == pid then return true end
	local owner = Entity.RecursiveGetOwner(unit) or Entity.GetOwner(unit)
	return owner == hero
end

function script.OnEntityKilled(data)
	if not ui.enable:Get() then return end
	if not data then return end
	local target = data.target
	if not target or not Entity.IsEntity(target) then return end
	if not Entity.IsHero(target) or NPC.IsIllusion(target) then return end
	local target_pid = Hero.GetPlayerID(target)
	if not target_pid or target_pid < 0 then return end

	local hero = Heroes.GetLocal()
	if not hero or not Entity.IsEntity(hero) then return end
	if Entity.IsSameTeam(hero, target) then return end
	if not owned_by_hero(data.source, hero) then return end

	local target_id = Engine.GetHeroIDByName(NPC.GetUnitName(target))
	if not target_id then return end

	local mode = ui.source:Get()
	local source_id = DUMMY_HERO_ID
	if mode == 1 then
		source_id = Engine.GetHeroIDByName(NPC.GetUnitName(hero)) or 0
	elseif mode == 2 then
		source_id = target_id
	end

	local payload = {
		target_hero_id = target_id,
		source_hero_id = source_id,
		damage_amount = ui.damage:Get(),
		broadcast = ui.broadcast:Get(),
	}
	local ok = NetChannel.SendNetMessage("CDOTAClientMsg_DamageReport", JSON:encode(payload))
	log("kill " .. NPC.GetUnitName(target) .. " target=" .. tostring(target_id) .. " source=" .. tostring(source_id) .. " damage=" .. tostring(payload.damage_amount) .. " broadcast=" .. tostring(payload.broadcast) .. " sent=" .. tostring(ok))
end

return script
