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
		ne_group_craft = "Craft",
		ne_group_info = "Info",
		ne_override = "Override enchant",
		ne_override_tip = "On: the craft picker is resent with the selected\nenchant from the available T3 and T4 options",
		ne_ench = "Enchant",
		ne_ench_tip = "Pick an enchant from the available T3 and T4 options",
		ne_selected_none = "Enchant not selected",
		ne_selected_fmt = "Selected: %s (T%d)",
		ne_stats_none = "No bonus data",
		ne_line_1 = " ",
		ne_line_2 = " ",
		ne_line_3 = " ",
		ne_line_4 = " ",
		ne_line_5 = " ",
		ne_line_6 = " ",
		ne_line_7 = " ",
		ne_line_8 = " ",
		ne_line_9 = " ",
		ne_line_10 = " ",
		ne_extract = "Extract enchant",
		ne_extract_tip = "Moves the neutral enhancement from the hidden slot\ninto the first free inventory or backpack slot.\nAfter that slot 17 is empty and cannot be filled directly",
		ne_status_found = "Ready: %s",
		ne_status_none = "No enhancement in the hidden slot",
		ne_status_sent = "Moved %s to slot %d",
		ne_status_override = "Craft sent: %s (T%d)",
		ne_status_low = "Tier is lower than the current craft",
		ne_err_full = "Inventory and backpack are full",
		ne_err_hero = "Hero not found",
		ne_err_hud = "HUD not found",
		ne_owned_none = "Extracted: none",
		ne_owned_fmt = "Extracted: %s",
		ne_debug = "Debug log",
		ne_debug_tip = "Writes override and extraction results to the log",
		ne_item = "Item",
		ne_item_tip = "Pick an inventory item to swap with hidden slot 17",
		ne_swap17 = "Swap with slot 17",
		ne_swap17_tip = "Swaps the selected item with what is in hidden slot 17.\nSlot 17 must not be empty. Pick an extracted enchant to swap it back",
		ne_swap_sent = "Swapped: %s",
		ne_swap_none = "Nothing selected",
		ne_swap_empty17 = "Slot 17 is empty: swap is not possible",
		ne_slot_main = "slot %d",
		ne_slot_bag = "bag %d",
		ne_status_slot17 = "Slot 17: %s",
		ne_status_empty17 = "Slot 17: empty",
		ne_credit = "tg: t.me/kkkreley",
	},
	ru = {
		ne_group_craft = "Крафт",
		ne_group_info = "Инфо",
		ne_override = "Подменять энчант",
		ne_override_tip = "Вкл: выбор в окне крафта пересылается\nс выбранным энчантом из доступных T3 и T4",
		ne_ench = "Энчант",
		ne_ench_tip = "Выбери энчант из доступных вариантов T3 и T4",
		ne_selected_none = "Энчант не выбран",
		ne_selected_fmt = "Выбран: %s (Т%d)",
		ne_stats_none = "Нет данных о бонусах",
		ne_line_1 = " ",
		ne_line_2 = " ",
		ne_line_3 = " ",
		ne_line_4 = " ",
		ne_line_5 = " ",
		ne_line_6 = " ",
		ne_line_7 = " ",
		ne_line_8 = " ",
		ne_line_9 = " ",
		ne_line_10 = " ",
		ne_extract = "Вытащить энчант",
		ne_extract_tip = "Переносит нейтральный энчант из скрытого слота\nв первый свободный слот инвентаря или рюкзака.\nПосле этого слот 17 пуст, и заполнить его напрямую нельзя",
		ne_status_found = "Готов: %s",
		ne_status_none = "В скрытом слоте энчанта нет",
		ne_status_sent = "Перенёс %s в слот %d",
		ne_status_override = "Крафт отправлен: %s (Т%d)",
		ne_status_low = "Тир ниже текущего крафта",
		ne_err_full = "Инвентарь и рюкзак полны",
		ne_err_hero = "Герой не найден",
		ne_err_hud = "HUD не найден",
		ne_owned_none = "Вытащено: нет",
		ne_owned_fmt = "Вытащено: %s",
		ne_debug = "Отладка в лог",
		ne_debug_tip = "Пишет в лог подмену крафта и вытаскивание",
		ne_item = "Предмет",
		ne_item_tip = "Выбери предмет из инвентаря для обмена со скрытым слотом 17",
		ne_swap17 = "Обменять со слотом 17",
		ne_swap17_tip = "Меняет выбранный предмет с тем, что лежит в скрытом слоте 17.\nСлот 17 не должен быть пуст. Выбери вытащенный энчант, чтобы вернуть его",
		ne_swap_sent = "Обменяно: %s",
		ne_swap_none = "Ничего не выбрано",
		ne_swap_empty17 = "Слот 17 пуст: обмен невозможен",
		ne_slot_main = "слот %d",
		ne_slot_bag = "рюкзак %d",
		ne_status_slot17 = "Слот 17: %s",
		ne_status_empty17 = "Слот 17: пусто",
		ne_credit = "тгк: t.me/kkkreley",
	},
})

local UI = localization.WrapLibrary(Menu)
local L = localization.Get
local JSON = require("assets.JSON")
local protobuf = require("protobuf")

local K = {
	MSG_CHOOSE = "CDOTAClientMsg_ChooseCraftedNeutralItem",
	MSG_ID_CHOOSE = 817,
	SLOT_ENH = 17,
	MAX_SLOT = 24,
	SLOTS_PER_TIER = 9,
	SCAN_INTERVAL = 0.5,
	ICON_PREFIX = "panorama/images/items/",
	ICON_SUFFIX = "_png.vtex_c",
}

local ITEM_BY_ID = {
	[1576] = "item_enhancement_vast",
	[1577] = "item_enhancement_quickened",
	[1581] = "item_enhancement_audacious",
	[1583] = "item_enhancement_mystical",
	[1584] = "item_enhancement_alert",
	[1585] = "item_enhancement_brawny",
	[1586] = "item_enhancement_tough",
	[1587] = "item_enhancement_feverish",
	[1588] = "item_enhancement_fleetfooted",
	[1589] = "item_enhancement_crude",
	[1590] = "item_enhancement_boundless",
	[1591] = "item_enhancement_wise",
	[1592] = "item_enhancement_timeless",
	[1593] = "item_enhancement_greedy",
	[1594] = "item_enhancement_vampiric",
	[1595] = "item_enhancement_keen_eyed",
	[1596] = "item_enhancement_evolved",
	[1597] = "item_enhancement_titanic",
	[1647] = "item_enhancement_fierce",
	[1648] = "item_enhancement_dominant",
	[1649] = "item_enhancement_restorative",
	[1650] = "item_enhancement_thick",
	[1651] = "item_enhancement_curious",
	[1865] = "item_enhancement_vital",
	[1866] = "item_enhancement_hulking",
	[1867] = "item_enhancement_manic",
	[1874] = "item_enhancement_nimble",
}

local ENCH_LEVEL = {
	[3] = {
		item_enhancement_alert = 3,
		item_enhancement_brawny = 3,
		item_enhancement_crude = 2,
		item_enhancement_greedy = 1,
		item_enhancement_keen_eyed = 2,
		item_enhancement_mystical = 3,
		item_enhancement_nimble = 2,
		item_enhancement_quickened = 3,
		item_enhancement_titanic = 2,
		item_enhancement_tough = 3,
	},
	[4] = {
		item_enhancement_audacious = 1,
		item_enhancement_evolved = 1,
		item_enhancement_feverish = 1,
		item_enhancement_fleetfooted = 1,
		item_enhancement_hulking = 1,
		item_enhancement_manic = 1,
		item_enhancement_timeless = 1,
		item_enhancement_vampiric = 1,
	},
}

local ENCH_VALUES = {
	item_enhancement_alert = {
		{ key = "bonus_attack_speed", values = { "8", "18", "28" } },
		{ key = "bonus_night_vision", values = { "0", "150", "200" } },
		{ key = "bonus_attack_range", values = { "0", "0", "80" } },
		{ key = "bonus_attack_range_melee", values = { "0", "0", "40" } },
	},
	item_enhancement_audacious = {
		{ key = "attack_speed", values = { "100" } },
		{ key = "magic_damage", values = { "80" } },
		{ key = "incoming_damage", values = { "10" } },
	},
	item_enhancement_boundless = {
		{ key = "bonus_attack_range", values = { "150" } },
		{ key = "bonus_cast_range", values = { "275" } },
	},
	item_enhancement_brawny = {
		{ key = "health_bonus", values = { "110", "170", "230" } },
		{ key = "health_regen", values = { "0", "4", "8" } },
		{ key = "lifesteal", values = { "0", "0", "16" } },
	},
	item_enhancement_crude = {
		{ key = "health_restoration", values = { "10", "15" } },
		{ key = "bat_reduce", values = { "7", "12" } },
		{ key = "intelligence_pct", values = { "-9" } },
	},
	item_enhancement_curious = {
		{ key = "item_" .. "potency", values = { "30" } },
	},
	item_enhancement_dominant = {
		{ key = "attack_speed", values = { "25" } },
		{ key = "magic_resist", values = { "15" } },
		{ key = "bonus_health", values = { "205" } },
	},
	item_enhancement_evolved = {
		{ key = "bonus_potency", values = { "20" } },
		{ key = "primary_stat", values = { "20" } },
		{ key = "primary_stat_universal", values = { "12" } },
	},
	item_enhancement_feverish = {
		{ key = "cooldown_reduction", values = { "15" } },
		{ key = "max_mana", values = { "20" } },
	},
	item_enhancement_fierce = {
		{ key = "movement_speed", values = { "30" } },
		{ key = "bonus_night_vision", values = { "250" } },
		{ key = "bonus_damage", values = { "15" } },
	},
	item_enhancement_fleetfooted = {
		{ key = "movespeed", values = { "115" } },
	},
	item_enhancement_greedy = {
		{ key = "bonus_gpm", values = { "80" } },
		{ key = "bonus_mana", values = { "200" } },
		{ key = "bonus_damage", values = { "-70" } },
	},
	item_enhancement_hulking = {
		{ key = "max_health", values = { "5" } },
		{ key = "max_health_regen", values = { "1.5" } },
		{ key = "attack_speed", values = { "-30" } },
	},
	item_enhancement_keen_eyed = {
		{ key = "cast_range_bonus", values = { "100", "120" } },
		{ key = "bonus_mana_regen", values = { "1", "2" } },
		{ key = "mana_reduction_pct", values = { "10", "14" } },
	},
	item_enhancement_manic = {
		{ key = "bat_reduce", values = { "18" } },
		{ key = "cast_speed", values = { "20" } },
		{ key = "vision_reduce", values = { "20" } },
	},
	item_enhancement_mystical = {
		{ key = "mana_regen", values = { "0.8", "2", "3.2" } },
		{ key = "magic_res", values = { "0", "12", "15" } },
		{ key = "manacost_reduction", values = { "0", "0", "15" } },
	},
	item_enhancement_nimble = {
		{ key = "movespeed_pct", values = { "6", "8" } },
		{ key = "bonus_damage", values = { "12", "18" } },
		{ key = "hp_regen_reduce", values = { "2", "3" } },
	},
	item_enhancement_quickened = {
		{ key = "movement_speed", values = { "14", "22", "30" } },
		{ key = "max_mana", values = { "0", "130", "200" } },
		{ key = "evasion", values = { "0", "0", "15" } },
	},
	item_enhancement_restorative = {
		{ key = "bonus_mana", values = { "200" } },
		{ key = "bonus_hp_regen", values = { "8" } },
		{ key = "heal_amp", values = { "10" } },
	},
	item_enhancement_thick = {
		{ key = "bonus_health", values = { "240" } },
		{ key = "bonus_mana_regen", values = { "3" } },
		{ key = "bonus_armor", values = { "7" } },
	},
	item_enhancement_timeless = {
		{ key = "debuff_amp", values = { "15" } },
		{ key = "spell_amp", values = { "10" } },
	},
	item_enhancement_titanic = {
		{ key = "base_attack_damage", values = { "10", "15" } },
		{ key = "status_resistance", values = { "11", "13" } },
		{ key = "attack_speed", values = { "-9" } },
	},
	item_enhancement_tough = {
		{ key = "bonus_damage", values = { "6", "11", "16" } },
		{ key = "armor", values = { "0", "5", "7" } },
		{ key = "knockback_resist", values = { "0", "0", "40" } },
	},
	item_enhancement_vampiric = {
		{ key = "attack_lifesteal", values = { "30" } },
		{ key = "spell_lifesteal", values = { "20" } },
		{ key = "bonus_night_vision", values = { "300" } },
	},
	item_enhancement_vast = {
		{ key = "attack_range", values = { "60", "90", "120" } },
		{ key = "bonus_damage", values = { "6", "10", "14" } },
		{ key = "bonus_armor", values = { "-4", "-6", "-8" } },
	},
	item_enhancement_vital = {
		{ key = "health_regen", values = { "2.25", "3" } },
		{ key = "mana_regen", values = { "0", "0.8" } },
	},
	item_enhancement_wise = {
		{ key = "bonus_xpm", values = { "1000" } },
		{ key = "max_mana_pct", values = { "15" } },
	},
}

local state = {
	enh17 = nil,
	owned = {},
	last_scan = 0,
	last_status = nil,
	last_owned = nil,
	last_selected = nil,
	last_stats = nil,
	sending = false,
	choices = {},
	choice_by_label = {},
	choices_sig = "",
	selected = nil,
	update_guard = false,
	item17 = nil,
	items = {},
	item_by_label = {},
	items_sig = "",
	selected_item = nil,
	update_guard_item = false,
}

local ui = {}

local function log(text)
	if ui.debug and ui.debug:Get() then
		Log.Write("[Neutral Enchant] " .. text)
	end
end

local function set_label_text(widget, key, last_key, text)
	if widget and state[last_key] ~= text then
		state[last_key] = text
		pcall(function() widget:ForceLocalization(text) end)
	end
end

local function set_status_text(text)
	set_label_text(ui.status, "status", "last_status", text)
end

local function set_owned_text(text)
	set_label_text(ui.owned, "owned", "last_owned", text)
end

local function is_enh(name)
	return type(name) == "string" and name:sub(1, 4) == "item" and name:find("enhancement_", 1, true) ~= nil
end

local function display_name(item_name)
	local ok, s = pcall(GameLocalizer.FindItem, item_name)
	if ok and type(s) == "string" and s ~= "" then return s end
	return (item_name:gsub("^item_", ""))
end

local function find_token(rest)
	local ok, text = pcall(GameLocalizer.Find, "#DOTA_Tooltip_ability_" .. rest)
	if ok and type(text) == "string" and text ~= "" then return text end
	ok, text = pcall(GameLocalizer.Find, "#DOTA_Tooltip_Ability_" .. rest)
	if ok and type(text) == "string" and text ~= "" then return text end
	return nil
end

local function value_at(values, level)
	local idx = math.min(level or 1, #values)
	if idx < 1 then idx = 1 end
	return values[idx]
end

local function stats_text(item_name, tier)
	local list = ENCH_VALUES[item_name]
	if not list then return "" end
	local level = ((ENCH_LEVEL[tier] or {})[item_name]) or 1
	local lines = {}
	for _, entry in ipairs(list) do
		local raw = value_at(entry.values, level)
		local number = tonumber(raw)
		local template = find_token(item_name .. "_" .. entry.key)
		if number and number ~= 0 and template then
			local percent = false
			if template:sub(1, 1) == "%" then
				percent = true
				template = template:sub(2)
			end
			local sign = template:sub(1, 1)
			if sign == "+" or sign == "-" then
				template = template:sub(2)
			else
				sign = number < 0 and "-" or "+"
			end
			template = template:gsub("<[^>]->", "")
			template = template:gsub("^%s+", "")
			local text = template
			local var = template:match("^%$([%w_]+)$")
			if var then
				local ok, vt = pcall(GameLocalizer.Find, "#dota_ability_variable_" .. var)
				if ok and type(vt) == "string" and vt ~= "" then text = vt else text = var end
			end
			local value_text = raw:gsub("^%-", "")
			lines[#lines + 1] = string.format("%s %s%s %s", sign, value_text, percent and "%" or "", text)
		end
	end
	return table.concat(lines, ", ")
end

local function scan_enh(hero, full)
	local found = {}
	local seen = {}
	local has_target = false
	for slot = 0, K.MAX_SLOT do
		local ok, it = pcall(NPC.GetItemByIndex, hero, slot)
		if ok and it and Entity.IsEntity(it) then
			local okn, nm = pcall(Ability.GetName, it)
			if okn and is_enh(nm) then
				local eidx = Entity.GetIndex(it)
				if eidx and not seen[eidx] then
					seen[eidx] = true
					found[#found + 1] = { item = it, ent = eidx, slot = slot, name = nm }
					if slot == K.SLOT_ENH then has_target = true end
				end
			end
		end
	end
	if full and not has_target then
		local all = nil
		local oka = pcall(function() all = Entities.GetAll() end)
		if oka and type(all) == "table" then
			for _, e in ipairs(all) do
				local eidx = Entity.GetIndex(e)
				if eidx and not seen[eidx] then
					local okn, nm = pcall(Ability.GetName, e)
					if okn and is_enh(nm) then
						local own_ok = false
						local ok1, own1 = pcall(Entity.GetOwner, e)
						if ok1 and own1 == hero then own_ok = true end
						if not own_ok then
							local ok2, own2 = pcall(Ability.GetOwner, e)
							if ok2 and own2 == hero then own_ok = true end
						end
						if not own_ok then
							local ok3, own3 = pcall(Entity.RecursiveGetOwner, e)
							if ok3 and own3 == hero then own_ok = true end
						end
						if own_ok then
							seen[eidx] = true
							found[#found + 1] = { item = e, ent = eidx, slot = -1, name = nm }
							log("fallback entity enh #" .. tostring(eidx) .. " " .. tostring(nm))
						end
					end
				end
			end
		end
	end
	return found
end

local function update_status(hero, full)
	local items = scan_enh(hero, full)
	local enh17 = nil
	local owned = {}
	for _, e in ipairs(items) do
		if e.slot == K.SLOT_ENH or e.slot == -1 then
			if not enh17 then enh17 = e end
		elseif e.slot >= 0 and e.slot <= 8 then
			owned[#owned + 1] = e
		end
	end
	state.enh17 = enh17
	state.owned = owned
	local ok17, it17 = pcall(NPC.GetItemByIndex, hero, K.SLOT_ENH)
	if ok17 and it17 and Entity.IsEntity(it17) then
		local okn, nm17 = pcall(Ability.GetName, it17)
		if okn and type(nm17) == "string" and nm17 ~= "" then
			state.item17 = { item = it17, ent = Entity.GetIndex(it17), name = nm17 }
		else
			state.item17 = { item = it17, ent = Entity.GetIndex(it17), name = "item" }
		end
	else
		state.item17 = nil
	end
	if state.item17 then
		set_status_text(string.format(L("ne_status_slot17"), display_name(state.item17.name)))
	else
		set_status_text(L("ne_status_empty17"))
	end
	if #owned == 0 then
		set_owned_text(L("ne_owned_none"))
	else
		local parts = {}
		for _, e in ipairs(owned) do
			parts[#parts + 1] = string.format("%s (%d)", display_name(e.name), e.slot + 1)
		end
		set_owned_text(string.format(L("ne_owned_fmt"), table.concat(parts, ", ")))
	end
end

local function send_move_item(item_idx, target_slot, hero_idx)
	local hud = Panorama.GetPanelByName("DotaHud", false)
	if not (hud and hud:IsValid()) then
		return false, L("ne_err_hud")
	end
	local js = string.format(
		"try{var ot=(typeof dotaunitorder_t!=='undefined'&&dotaunitorder_t.DOTA_UNIT_ORDER_MOVE_ITEM)||19;var oi=(typeof PlayerOrderIssuer_t!=='undefined'&&PlayerOrderIssuer_t.DOTA_ORDER_ISSUER_PASSED_UNIT_ONLY)||3;if(typeof Game!=='undefined'&&Game.PrepareUnitOrders){Game.PrepareUnitOrders({OrderType:ot,TargetIndex:%d,AbilityIndex:%d,UnitIndex:%d,OrderIssuer:oi,Queue:false,ShowEffects:false});}}catch(e){}",
		math.floor(target_slot), math.floor(item_idx), math.floor(hero_idx)
	)
	local ok, err = pcall(Engine.RunScript, js, hud)
	if not ok then return false, tostring(err) end
	return true
end

local function extract()
	local okh, hero = pcall(Heroes.GetLocal)
	if not okh or not hero or not Entity.IsEntity(hero) then
		set_status_text(L("ne_err_hero"))
		return
	end
	update_status(hero, true)
	local e17 = state.enh17
	if not e17 then
		set_status_text(L("ne_status_none"))
		log("no enhancement in hidden slot")
		return
	end
	local target = nil
	for s = 0, 8 do
		local ok, it = pcall(NPC.GetItemByIndex, hero, s)
		if ok and not it then
			target = s
			break
		end
	end
	if not target then
		set_status_text(L("ne_err_full"))
		log("inventory and backpack full")
		return
	end
	local hero_idx = Entity.GetIndex(hero)
	local ok_js, err = send_move_item(e17.ent, target, hero_idx)
	if ok_js then
		set_status_text(string.format(L("ne_status_sent"), display_name(e17.name), target + 1))
		log("order 19 enh=#" .. tostring(e17.ent) .. " " .. tostring(e17.name) .. " -> slot " .. tostring(target))
	else
		set_status_text(tostring(err))
		log("js fail: " .. tostring(err))
	end
end

local function arr_get(arr, index0)
	if type(arr) ~= "table" then return nil end
	if arr[0] ~= nil then return arr[index0] end
	return arr[index0 + 1]
end

local function build_choices()
	local list = {}
	local okp, player = pcall(Players.GetLocal)
	if not okp or not player then return list end
	local oki, info = pcall(Player.GetPlayerNeutralInfo, player)
	if not oki or type(info) ~= "table" then return list end
	local arr = info.enhancement_choices
	if type(arr) ~= "table" then return list end
	for tier = 3, 4 do
		for slot = 0, K.SLOTS_PER_TIER - 1 do
			local g = (tier - 1) * K.SLOTS_PER_TIER + slot
			local id = tonumber(arr_get(arr, g))
			if id and id > 0 then
				local name = ITEM_BY_ID[id]
				if name then
					list[#list + 1] = {
						tier = tier,
						slot = slot,
						global = g,
						id = id,
						name = name,
						title = display_name(name),
						stats = stats_text(name, tier),
					}
				end
			end
		end
	end
	return list
end

local function ulen(s)
	return utf8.len(s) or #s
end

local function split_stat_lines(text)
	local out = {}
	if type(text) ~= "string" or text == "" then return out end
	for raw_part in text:gmatch("[^,]+") do
		local part = raw_part:gsub("^%s+", ""):gsub("%s+$", "")
		if part ~= "" then
			local line = ""
			for word in part:gmatch("%S+") do
				if line == "" then
					line = word
				elseif ulen(line) + 1 + ulen(word) <= 28 then
					line = line .. " " .. word
				else
					if #out < 10 then out[#out + 1] = line end
					line = word
				end
			end
			if line ~= "" and #out < 10 then out[#out + 1] = line end
		end
		if #out >= 10 then break end
	end
	return out
end

local function set_stat_lines(lines)
	if not ui.lines then return end
	for i = 1, #ui.lines do
		local lbl = ui.lines[i]
		local text = lines[i]
		if text and text ~= "" then
			pcall(function()
				lbl:ForceLocalization(text)
				lbl:Visible(true)
			end)
		else
			pcall(function() lbl:Visible(false) end)
		end
	end
end

local function update_selected_info()
	local sel = state.selected
	if sel then
		set_label_text(ui.selected, "selected", "last_selected", string.format(L("ne_selected_fmt"), sel.title, sel.tier))
		local lines = split_stat_lines(sel.stats)
		if #lines == 0 then lines = { L("ne_stats_none") } end
		set_stat_lines(lines)
	else
		set_label_text(ui.selected, "selected", "last_selected", L("ne_selected_none"))
		set_stat_lines({ L("ne_stats_none") })
	end
end

local function refresh_choices(force)
	if not ui.ench then return end
	local list = build_choices()
	local sig_parts = {}
	for _, c in ipairs(list) do
		sig_parts[#sig_parts + 1] = tostring(c.global) .. ":" .. tostring(c.id)
	end
	local sig = table.concat(sig_parts, ",")
	if not force and sig == state.choices_sig then
		return
	end
	state.choices_sig = sig
	state.choices = list
	local map = {}
	local items = {}
	local prev = state.selected
	local sel = nil
	for _, c in ipairs(list) do
		local label = c.stats ~= "" and string.format("T%d  %s: %s", c.tier, c.title, c.stats) or string.format("T%d  %s", c.tier, c.title)
		c.label = label
		map[label] = c
		items[#items + 1] = { label, K.ICON_PREFIX .. c.name:gsub("^item_", "") .. K.ICON_SUFFIX, false }
		if prev and c.global == prev.global and c.id == prev.id then
			sel = c
		end
	end
	if not sel then
		for _, c in ipairs(list) do
			if c.tier == 4 then
				sel = c
				break
			end
		end
	end
	if not sel then sel = list[1] end
	state.choice_by_label = map
	state.selected = sel
	state.update_guard = true
	pcall(function() ui.ench:Update(items, true) end)
	if sel then
		pcall(function() ui.ench:Set({ sel.label }) end)
	end
	state.update_guard = false
	update_selected_info()
	log("choices refresh n=" .. tostring(#list) .. " selected=" .. tostring(sel and sel.name))
end

local function on_ench_changed()
	if state.update_guard then return end
	local enabled = nil
	local ok, list = pcall(function() return ui.ench:ListEnabled() end)
	if ok and type(list) == "table" then enabled = list end
	if not enabled or #enabled == 0 then
		if state.selected then
			pcall(function() ui.ench:Set({ state.selected.label }) end)
		end
		return
	end
	local id = enabled[1]
	local c = state.choice_by_label[id]
	if #enabled > 1 then
		pcall(function() ui.ench:Set({ id }) end)
	end
	if c then
		state.selected = c
		update_selected_info()
		log("selected " .. tostring(c.name) .. " tier=" .. tostring(c.tier) .. " global=" .. tostring(c.global))
	end
end

local function refresh_items(force)
	if not ui.item then return end
	local okh, hero = pcall(Heroes.GetLocal)
	if not okh or not hero or not Entity.IsEntity(hero) then return end
	local list = {}
	for slot = 0, 8 do
		local ok, it = pcall(NPC.GetItemByIndex, hero, slot)
		if ok and it and Entity.IsEntity(it) then
			local okn, nm = pcall(Ability.GetName, it)
			if okn and type(nm) == "string" and nm ~= "" then
				local loc_slot = slot <= 5 and string.format(L("ne_slot_main"), slot + 1) or string.format(L("ne_slot_bag"), slot - 5)
				local label = string.format("%s (%s)", display_name(nm), loc_slot)
				list[#list + 1] = { slot = slot, ent = Entity.GetIndex(it), name = nm, label = label, icon = K.ICON_PREFIX .. nm:gsub("^item_", "") .. K.ICON_SUFFIX }
			end
		end
	end
	local sig_parts = {}
	for _, c in ipairs(list) do
		sig_parts[#sig_parts + 1] = tostring(c.ent) .. "@" .. tostring(c.slot)
	end
	local sig = table.concat(sig_parts, ",")
	if not force and sig == state.items_sig then return end
	state.items_sig = sig
	state.items = list
	local map = {}
	local items = {}
	local prev = state.selected_item
	local sel = nil
	for _, c in ipairs(list) do
		map[c.label] = c
		items[#items + 1] = { c.label, c.icon, false }
		if prev and c.ent == prev.ent then sel = c end
	end
	state.item_by_label = map
	state.selected_item = sel
	state.update_guard_item = true
	pcall(function() ui.item:Update(items, true) end)
	if sel then
		pcall(function() ui.item:Set({ sel.label }) end)
	end
	state.update_guard_item = false
end

local function on_item_changed()
	if state.update_guard_item then return end
	local ok, enabled = pcall(function() return ui.item:ListEnabled() end)
	if not ok or type(enabled) ~= "table" or #enabled == 0 then
		if state.selected_item then
			pcall(function() ui.item:Set({ state.selected_item.label }) end)
		end
		return
	end
	local id = enabled[1]
	local c = state.item_by_label[id]
	if #enabled > 1 then
		pcall(function() ui.item:Set({ id }) end)
	end
	if c then
		state.selected_item = c
		log("selected item " .. tostring(c.name) .. " slot=" .. tostring(c.slot))
	end
end

local function swap_with_slot17()
	local okh, hero = pcall(Heroes.GetLocal)
	if not okh or not hero or not Entity.IsEntity(hero) then
		set_status_text(L("ne_err_hero"))
		return
	end
	update_status(hero, true)
	local it17 = state.item17
	if not it17 then
		set_status_text(L("ne_swap_empty17"))
		log("slot 17 empty")
		return
	end
	local sel = state.selected_item
	if not sel then
		set_status_text(L("ne_swap_none"))
		return
	end
	local ok, cur = pcall(NPC.GetItemByIndex, hero, sel.slot)
	if not ok or not cur or Entity.GetIndex(cur) ~= sel.ent then
		refresh_items(true)
		set_status_text(L("ne_swap_none"))
		return
	end
	local hero_idx = Entity.GetIndex(hero)
	local ok_js, err = send_move_item(it17.ent, sel.slot, hero_idx)
	if ok_js then
		local nm17 = display_name(it17.name)
		set_status_text(string.format(L("ne_swap_sent"), nm17))
		log("swap 17 -> slot " .. tostring(sel.slot) .. ": item17=" .. tostring(it17.name) .. " other=" .. tostring(sel.name))
	else
		set_status_text(tostring(err))
		log("swap js fail: " .. tostring(err))
	end
end

local function field(data, snake, camel)
	local v = data[snake]
	if v == nil then v = data[camel] end
	return v
end

local function handle_override(msg)
	if state.sending then return true end
	if not ui.override or not ui.override:Get() then return true end
	local sel = state.selected
	if not sel then return true end
	local okj, raw = pcall(protobuf.decodeToJSONfromObject, msg.msg_object or msg)
	if not okj or type(raw) ~= "string" then
		log("817 decode failed: " .. tostring(raw))
		return true
	end
	local okd, data = pcall(function() return JSON:decode(raw) end)
	if not okd or type(data) ~= "table" then
		log("817 json failed")
		return true
	end
	local real_tier = tonumber(field(data, "item_tier", "itemTier"))
	if real_tier == nil then
		log("817 no item_tier")
		return true
	end
	local artifact = tonumber(field(data, "neutral_item_index", "neutralItemIndex")) or 0
	local new_idx = sel.global - real_tier * K.SLOTS_PER_TIER
	if new_idx < 0 then
		log("override skipped: target " .. tostring(sel.global) .. " lower than real_tier " .. tostring(real_tier))
		set_status_text(L("ne_status_low"))
		return true
	end
	local payload = JSON:encode({
		neutral_item_index = artifact,
		item_tier = real_tier,
		enhancement_index = new_idx,
	})
	state.sending = true
	local ok, res = pcall(NetChannel.SendNetMessage, K.MSG_CHOOSE, payload)
	state.sending = false
	log("override 817 tier=" .. tostring(real_tier) .. " artifact=" .. tostring(artifact) .. " sel=" .. tostring(sel.name) .. " global=" .. tostring(sel.global) .. " idx=" .. tostring(new_idx) .. " sent=" .. tostring(ok) .. "/" .. tostring(res))
	if ok and res then
		set_status_text(string.format(L("ne_status_override"), sel.title, sel.tier))
		return false
	end
	return true
end

do
	local tab = UI.Create("Scripts", "Scripts", "Neutral Enchant")
	tab:Icon("\u{f0c1}")

	local page = tab:Create("Settings")
	local g_craft = page:Create("ne_group_craft", Enum.GroupSide.Left)
	local g_info = page:Create("ne_group_info", Enum.GroupSide.Right)

	ui.override = g_craft:Switch("ne_override", true, "\u{f0c1}")
	ui.override:ToolTip("ne_override_tip")

	ui.ench = g_craft:MultiSelect("ne_ench", {}, true)
	ui.ench:ToolTip("ne_ench_tip")
	pcall(function() ui.ench:OneItemSelection(true) end)
	ui.ench:SetCallback(function() on_ench_changed() end)

	ui.item = g_craft:MultiSelect("ne_item", {}, true)
	ui.item:ToolTip("ne_item_tip")
	pcall(function() ui.item:OneItemSelection(true) end)
	ui.item:SetCallback(function() on_item_changed() end)

	ui.swap17 = g_craft:Button("ne_swap17", function() swap_with_slot17() end)
	ui.swap17:Icon("\u{f0c1}")
	ui.swap17:ToolTip("ne_swap17_tip")

	ui.extract = g_craft:Button("ne_extract", function() extract() end)
	ui.extract:Icon("\u{f0c1}")
	ui.extract:ToolTip("ne_extract_tip")

	ui.selected = g_info:Label("ne_selected_none", "\u{f005}")
	ui.lines = {}
	for i = 1, 10 do
		local lbl = g_info:Label("ne_line_" .. i)
		lbl:Visible(false)
		ui.lines[i] = lbl
	end
	ui.status = g_info:Label("ne_status_none", "\u{f05a}")
	ui.owned = g_info:Label("ne_owned_none", "\u{f0c8}")
	ui.debug = g_info:Switch("ne_debug", false, "\u{f188}")
	ui.debug:ToolTip("ne_debug_tip")
	g_info:Label("ne_credit", "\u{f1d3}")
end

local script = {}

function script.OnSendNetMessage(msg)
	if msg and msg.message_id == K.MSG_ID_CHOOSE then
		return handle_override(msg)
	end
	return true
end

function script.OnUpdate()
	if not Engine.IsInGame() then return end
	local now = GameRules.GetGameTime()
	if now < state.last_scan then return end
	state.last_scan = now + K.SCAN_INTERVAL
	local okh, hero = pcall(Heroes.GetLocal)
	if okh and hero and Entity.IsEntity(hero) then
		update_status(hero, false)
	end
	refresh_choices(false)
	refresh_items(false)
end

return script
