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
		du_group_main = "Auto Dupe",
		du_group_info = "Info",
		du_enable = "Enable",
		du_enable_tip = "Starts the loop: picks the most expensive affordable recipe, buys its parts into the stash, buys the last part through a team mate's shared courier while selling the stash parts, then sells the result",
		du_gear = "Extra",
		du_debug = "Debug log",
		du_debug_tip = "Writes what the script is doing\nto the log",
		du_st_ready = "Ready",
		du_st_hero = "No living hero",
		du_st_courier = "Own courier is dead or missing",
		du_st_mate = "No team mate courier with shared control",
		du_st_mate_full = "Team mate courier has no free slot",
		du_st_own_full = "Own courier has no free slot",
		du_st_hero_full = "Free an inventory slot of the hero",
		du_st_no_space = "Free slots in hero inventory and stash",
		du_st_gold = "Need gold: %d (have %d)",
		du_st_buying = "Buying parts...",
		du_st_buy_fail = "Part purchase failed",
		du_st_clean = "Cleaning leftovers...",
		du_st_moving = "Moving parts to stash...",
		du_st_move_fail = "Could not move parts to stash",
		du_st_burst = "Duplicating...",
		du_st_burst_fail = "Burst failed",
		du_st_give = "Giving the item...",
		du_st_give_fail = "Could not take the item",
		du_st_sell = "Selling the item...",
		du_st_sold = "Round done: +%d gold",
		du_st_sell_fail = "Sale failed",
		du_gold_none = "Gold: 0",
		du_gold_fmt = "Gold: %d",
		du_cycles_none = "Cycles: 0",
		du_cycles_fmt = "Cycles: %d",
		du_credit = "tg: t.me/kkkreley",
	},
	ru = {
		du_group_main = "Автодюп",
		du_group_info = "Инфо",
		du_enable = "Включить",
		du_enable_tip = "Запускает цикл: выбирает самый дорогой доступный рецепт, покупает его детали в тайник, последнюю деталь покупает через курьера тиммейта с общим управлением, продаёт детали из тайника и затем продаёт готовый предмет",
		du_gear = "Дополнительно",
		du_debug = "Отладка в лог",
		du_debug_tip = "Пишет в лог, что сейчас делает скрипт",
		du_st_ready = "Готово",
		du_st_hero = "Нет живого героя",
		du_st_courier = "Свой курьер мёртв или отсутствует",
		du_st_mate = "Нет курьера тиммейта с общим контролем",
		du_st_mate_full = "Нет свободного слота на курьере тиммейта",
		du_st_own_full = "Нет свободного слота на своём курьере",
		du_st_hero_full = "Освободи слот инвентаря героя",
		du_st_no_space = "Освободи слоты инвентаря героя и тайника",
		du_st_gold = "Нужно золото: %d (есть %d)",
		du_st_buying = "Покупка деталей...",
		du_st_buy_fail = "Покупка деталей не удалась",
		du_st_clean = "Чистка остатков...",
		du_st_moving = "Перенос деталей в тайник...",
		du_st_move_fail = "Не удалось перенести детали в тайник",
		du_st_burst = "Дюп...",
		du_st_burst_fail = "Бурст не удался",
		du_st_give = "Передача предмета...",
		du_st_give_fail = "Не удалось забрать предмет",
		du_st_sell = "Продажа предмета...",
		du_st_sold = "Круг завершён: +%d золота",
		du_st_sell_fail = "Продажа не удалась",
		du_gold_none = "Золото: 0",
		du_gold_fmt = "Золото: %d",
		du_cycles_none = "Циклов: 0",
		du_cycles_fmt = "Циклов: %d",
		du_credit = "тгк: t.me/kkkreley",
	},
})

local UI = localization.WrapLibrary(Menu)
local L = localization.Get
local JSON = require("assets.JSON")
local protobuf = require("protobuf")

local K = {
	ORDER_GIVE = 13,
	ORDER_PURCHASE = 16,
	ORDER_SELL = 17,
	ORDER_MOVE = 19,
	ORDER_STOP = Enum.UnitOrder.DOTA_UNIT_ORDER_STOP,
	ORDER_STOP_NUM = 21,
	ISSUER = Enum.PlayerOrderIssuer.DOTA_ORDER_ISSUER_PASSED_UNIT_ONLY,
	MSG_ORDERS = "CDOTAClientMsg_ExecuteOrders",
	MSG_ID_ORDERS = 350,
	STASH_FIRST = 9,
	STASH_LAST = 14,
	COURIER_LAST = 5,
	TICK = 0.02,
	BUY_TIMEOUT = 2.5,
	STASH_TIMEOUT = 1.5,
	BURST_TIMEOUT = 2.2,
	GIVE_TIMEOUT = 2.0,
	SELL_TIMEOUT = 2.0,
	RETRY_DELAY = 0.1,
}

local LADDER = {
	{ result = "item_buckler", title = "buckler", total = 425, profit = 175, last = { 85, "item_recipe_buckler", 250 }, stash = { { 12, "item_ring_of_protection" } } },
	{ result = "item_bracer", title = "bracer", total = 505, profit = 295, last = { 72, "item_recipe_bracer", 210 }, stash = { { 20, "item_circlet" }, { 13, "item_gauntlets" } } },
	{ result = "item_tranquil_boots", title = "tranquil_boots", total = 900, profit = 725, last = { 27, "item_ring_of_regen", 175 }, stash = { { 29, "item_boots" }, { 244, "item_wind_lace" } } },
	{ result = "item_oblivion_staff", title = "oblivion_staff", total = 1625, profit = 1450, last = { 28, "item_sobi_mask", 175 }, stash = { { 485, "item_blitz_knuckles" }, { 19, "item_robe" } } },
	{ result = "item_lesser_crit", title = "lesser_crit", total = 2000, profit = 1800, last = { 148, "item_recipe_lesser_crit", 200 }, stash = { { 5, "item_claymore" }, { 2, "item_blades_of_attack" } } },
	{ result = "item_blade_mail", title = "blade_mail", total = 2350, profit = 1950, last = { 126, "item_recipe_blade_mail", 400 }, stash = { { 3, "item_broadsword" }, { 1847, "item_splintmail" } } },
	{ result = "item_heavens_halberd", title = "heavens_halberd", total = 2400, profit = 1975, last = { 209, "item_recipe_heavens_halberd", 425 }, stash = { { 21, "item_ogre_axe" }, { 6, "item_helm_of_iron_will" } } },
	{ result = "item_specialists_array", title = "specialists_array", total = 2550, profit = 2000, last = { 1715, "item_recipe_specialists_array", 550 }, stash = { { 22, "item_blade_of_alacrity" }, { 3, "item_broadsword" } } },
	{ result = "item_basher", title = "basher", total = 2875, profit = 2050, last = { 142, "item_recipe_basher", 825 }, stash = { { 8, "item_mithril_hammer" }, { 17, "item_belt_of_strength" } } },
	{ result = "item_desolator", title = "desolator", total = 3500, profit = 3200, last = { 240, "item_blight_stone", 300 }, stash = { { 8, "item_mithril_hammer" }, { 8, "item_mithril_hammer" } } },
}


local state = {
	phase = "idle",
	deadline = 0,
	retry_at = 0,
	settle_at = 0,
	next_tick = 0,
	rewrite = nil,
	dummy_stops = 0,
	cycles = 0,
	round_gold = 0,
	step = nil,
	give_tries = 0,
	sell_tries = 0,
	clean_tries = 0,
	give_phase = "give",
	give_ent = nil,
	sell_ent = nil,
	result_before = nil,
	owned = {},
	last_phase = nil,
	last_gold = nil,
	last_cycles = nil,
	bad_steps = {},
	fail_counts = {},
}

local ui = {}

local function log(text)
	if ui.debug and ui.debug:Get() then
		Log.Write("[Item Dupe] " .. text)
	end
end

local function now_time()
	local ok, t = pcall(GameRules.GetGameTime)
	if ok and type(t) == "number" then return t end
	return 0
end

local function set_label(widget, field, text)
	if widget and state[field] ~= text then
		state[field] = text
		pcall(function() widget:ForceLocalization(text) end)
	end
end

local function set_phase(text)
	set_label(ui.phase, "last_phase", text)
end

local function slot_item(unit, slot)
	local ok, it = pcall(NPC.GetItemByIndex, unit, slot)
	if ok and it and Entity.IsEntity(it) then return it end
	return nil
end

local function item_name(item)
	local ok, nm = pcall(Ability.GetName, item)
	if ok and type(nm) == "string" then return nm end
	return nil
end

local function list_items(unit, name, first, last)
	local out = {}
	for slot = first, last do
		local it = slot_item(unit, slot)
		if it and item_name(it) == name then
			out[#out + 1] = { item = it, slot = slot, ent = Entity.GetIndex(it) }
		end
	end
	return out
end

local function find_item(unit, name, first, last)
	for slot = first, last do
		local it = slot_item(unit, slot)
		if it and item_name(it) == name then return it, slot end
	end
	return nil, nil
end

local function item_with_ent(unit, ent_idx, first, last)
	for slot = first, last do
		local it = slot_item(unit, slot)
		if it and Entity.GetIndex(it) == ent_idx then return it, slot end
	end
	return nil, nil
end

local function free_slot(unit, first, last)
	for slot = first, last do
		if not slot_item(unit, slot) then return slot end
	end
	return nil
end

local function free_slot_count(unit, first, last)
	local n = 0
	for slot = first, last do
		if not slot_item(unit, slot) then n = n + 1 end
	end
	return n
end

local function parts_ready(hero, step, first, last)
	local need = {}
	for _, c in ipairs(step.stash) do
		need[c[2]] = (need[c[2]] or 0) + 1
	end
	for name, n in pairs(need) do
		if #list_items(hero, name, first, last) < n then return false end
	end
	return true
end

local function has_step_part(hero, step)
	for _, c in ipairs(step.stash) do
		if #list_items(hero, c[2], 0, 14) > 0 then return true end
	end
	return false
end

local function pick_step(gold, hero)
	local best = nil
	local stash_free = free_slot_count(hero, K.STASH_FIRST, K.STASH_LAST)
	local inv_free = free_slot_count(hero, 0, 8)
	for _, step in ipairs(LADDER) do
		local bad = state.bad_steps and state.bad_steps[step.result]
		if not bad and gold >= step.total and #step.stash <= stash_free and #step.stash <= inv_free and not has_step_part(hero, step) then
			if not best or (step.profit or 0) > (best.profit or 0) then
				best = step
			end
		end
	end
	return best
end

local function find_mate_courier(own, pid, team)
	local own_idx = own and Entity.IsEntity(own) and Entity.GetIndex(own) or nil
	local function check(c)
		if not c or not Entity.IsEntity(c) then return false end
		local idx = Entity.GetIndex(c)
		if idx == own_idx then return false end
		if not Entity.IsAlive(c) then return false end
		if team ~= nil then
			local okt, cteam = pcall(Entity.GetTeamNum, c)
			if okt and cteam ~= team then return false end
		end
		if pid ~= nil then
			local okc, ctrl = pcall(NPC.IsControllableByPlayer, c, pid)
			if not okc or not ctrl then return false end
		end
		return true
	end
	local ok, all = pcall(Couriers.GetAll)
	if ok and type(all) == "table" then
		for _, c in ipairs(all) do
			if check(c) then return c end
		end
	end
	local okn, npcs = pcall(NPCs.GetAll, Enum.UnitTypeFlags.TYPE_COURIER)
	if okn and type(npcs) == "table" then
		for _, c in ipairs(npcs) do
			if check(c) then return c end
		end
	end
	return nil
end

local function update_info(player)
	local gold = Player.GetTotalGold(player) or 0
	set_label(ui.gold, "last_gold", string.format(L("du_gold_fmt"), gold))
	if state.cycles > 0 then
		set_label(ui.cycles, "last_cycles", string.format(L("du_cycles_fmt"), state.cycles))
	else
		set_label(ui.cycles, "last_cycles", L("du_cycles_none"))
	end
end

local function mark_step_failed(step)
	if not step then return end
	state.fail_counts = state.fail_counts or {}
	state.bad_steps = state.bad_steps or {}
	local key = step.result
	local n = (state.fail_counts[key] or 0) + 1
	state.fail_counts[key] = n
	if n >= 2 then
		state.bad_steps[key] = true
		log("blacklist step " .. tostring(step.title) .. " after " .. tostring(n) .. " fails")
	end
end

local function retry_round(now)
	state.phase = "wait"
	state.retry_at = now + K.RETRY_DELAY
	state.rewrite = nil
	state.deadline = 0
end

local function request_rewrite(orders)
	if not orders or #orders == 0 then return false end
	local okp, player = pcall(Players.GetLocal)
	local okh, hero = pcall(Heroes.GetLocal)
	if not okp or not player or not okh or not hero or not Entity.IsEntity(hero) then return false end
	state.rewrite = { orders = orders, done = false }
	local ok = pcall(Player.PrepareUnitOrders, player, K.ORDER_STOP, nil, Vector(0, 0, 0), nil, K.ISSUER, hero, false, false, false, true, "du_req", false)
	if not ok then state.rewrite = nil end
	return ok
end

local function leftover_orders(hero, own)
	local orders = {}
	local hero_idx = Entity.GetIndex(hero)
	for slot = 0, 8 do
		local it = slot_item(hero, slot)
		if it and state.owned[Entity.GetIndex(it)] then
			orders[#orders + 1] = { otype = K.ORDER_SELL, units = { hero_idx }, ability = Entity.GetIndex(it), target = 0 }
		end
	end
	if own and Entity.IsEntity(own) then
		local own_idx = Entity.GetIndex(own)
		local used = {}
		for slot = 0, K.COURIER_LAST do
			local it = slot_item(own, slot)
			if it and not state.owned[Entity.GetIndex(it)] then used[slot] = true end
			if it and state.owned[Entity.GetIndex(it)] then
				orders[#orders + 1] = { otype = K.ORDER_SELL, units = { own_idx }, ability = Entity.GetIndex(it), target = 0 }
			end
		end
		for slot = K.STASH_FIRST, K.STASH_LAST do
			local it = slot_item(hero, slot)
			if it and state.owned[Entity.GetIndex(it)] then
				local ts = nil
				for s2 = 0, K.COURIER_LAST do
					if not used[s2] then ts = s2; used[s2] = true; break end
				end
				if ts then
					orders[#orders + 1] = { otype = K.ORDER_MOVE, units = { own_idx }, ability = Entity.GetIndex(it), target = ts }
					orders[#orders + 1] = { otype = K.ORDER_SELL, units = { own_idx }, ability = Entity.GetIndex(it), target = 0 }
				end
			end
		end
	end
	return orders
end

local function tick_clean(now, hero, own)
	local orders = leftover_orders(hero, own)
	if #orders == 0 then
		state.owned = {}
		state.phase = "prep"
		return
	end
	if request_rewrite(orders) then
		state.phase = "wait_clean"
		state.deadline = now + K.STASH_TIMEOUT
		state.settle_at = now + 0.06
		set_phase(L("du_st_clean"))
		log("clean leftovers orders=" .. tostring(#orders))
	else
		retry_round(now)
	end
end

local function tick_wait_clean(now, hero, own)
	local rw = state.rewrite
	if now < (state.settle_at or 0) then return end
	if not (rw and rw.done) then
		if now > state.deadline then retry_round(now) end
		return
	end
	local orders = leftover_orders(hero, own)
	if #orders == 0 then
		state.clean_tries = 0
		state.owned = {}
		state.phase = "prep"
		return
	end
	if now > state.deadline then
		state.clean_tries = (state.clean_tries or 0) + 1
		if state.clean_tries < 3 then
			state.phase = "clean"
			state.rewrite = nil
		else
			log("clean gave up left=" .. tostring(#orders))
			state.clean_tries = 0
			state.phase = "prep"
		end
	end
end

local function start_round(now, hero, player)
	local gold = Player.GetTotalGold(player) or 0
	state.round_gold = gold
	state.give_tries = 0
	state.sell_tries = 0
	state.give_ent = nil
	state.sell_ent = nil
	state.result_before = nil
	local step = pick_step(gold, hero)
	state.step = step
	if not step then
		local min_total = LADDER[1].total
		if gold < min_total then
			set_phase(string.format(L("du_st_gold"), min_total, gold))
		else
			set_phase(L("du_st_no_space"))
		end
		retry_round(now)
		return
	end
	local orders = {}
	for _, c in ipairs(step.stash) do
		orders[#orders + 1] = { otype = K.ORDER_PURCHASE, units = { Entity.GetIndex(hero) }, ability = c[1], target = 0 }
	end
	if request_rewrite(orders) then
		state.phase = "wait_buy"
		state.deadline = now + K.BUY_TIMEOUT
		set_phase(L("du_st_buying"))
		log("buy step=" .. step.title .. " total=" .. tostring(step.total) .. " parts=" .. tostring(#orders) .. " gold=" .. tostring(gold))
	else
		retry_round(now)
	end
end

local function tick_wait_buy(now, hero)
	local rw = state.rewrite
	if not (rw and rw.done) then
		if now > state.deadline then
			log("buy rewrite timeout")
			retry_round(now)
		end
		return
	end
	local step = state.step
	if step then
		for _, c2 in ipairs(step.stash) do
			for _, it in ipairs(list_items(hero, c2[2], 0, 14)) do
				state.owned[it.ent] = true
			end
		end
		if parts_ready(hero, step, 0, 14) then
			state.phase = "stash"
			return
		end
	end
	if now > state.deadline then
		set_phase(L("du_st_buy_fail"))
		log("buy fail step=" .. tostring(step and step.title))
		mark_step_failed(step)
		retry_round(now)
	end
end

local function tick_stash(now, hero)
	local step = state.step
	if not step then retry_round(now); return end
	if parts_ready(hero, step, K.STASH_FIRST, K.STASH_LAST) then
		state.phase = "burst"
		return
	end
	local need = {}
	for _, c in ipairs(step.stash) do
		need[c[2]] = (need[c[2]] or 0) + 1
	end
	local used = {}
	for slot = K.STASH_FIRST, K.STASH_LAST do
		used[slot] = slot_item(hero, slot) ~= nil
	end
	local orders = {}
	for name, n in pairs(need) do
		local in_stash = #list_items(hero, name, K.STASH_FIRST, K.STASH_LAST)
		local missing = n - math.min(n, in_stash)
		if missing > 0 then
			local inv_items = list_items(hero, name, 0, 8)
			for i = 1, #inv_items do
				if missing <= 0 then break end
				local ts = nil
				for slot = K.STASH_FIRST, K.STASH_LAST do
					if not used[slot] then ts = slot; used[slot] = true; break end
				end
				if not ts then break end
				orders[#orders + 1] = { otype = K.ORDER_MOVE, units = { Entity.GetIndex(hero) }, ability = inv_items[i].ent, target = ts }
				missing = missing - 1
			end
		end
	end
	if #orders == 0 then
		local was_ready = parts_ready(hero, step, K.STASH_FIRST, K.STASH_LAST)
		if was_ready then
			state.phase = "burst"
		else
			set_phase(L("du_st_move_fail"))
			retry_round(now)
		end
		return
	end
	if request_rewrite(orders) then
		state.phase = "wait_stash"
		state.deadline = now + K.STASH_TIMEOUT
		set_phase(L("du_st_moving"))
		log("move to stash n=" .. tostring(#orders) .. " step=" .. step.title)
	else
		retry_round(now)
	end
end

local function tick_wait_stash(now, hero)
	local rw = state.rewrite
	if not (rw and rw.done) then
		if now > state.deadline then
			log("stash rewrite timeout")
			retry_round(now)
		end
		return
	end
	local step = state.step
	if step and parts_ready(hero, step, K.STASH_FIRST, K.STASH_LAST) then
		state.phase = "burst"
		return
	end
	if now > state.deadline then
		set_phase(L("du_st_move_fail"))
		log("stash fail step=" .. tostring(step and step.title))
		mark_step_failed(step)
		retry_round(now)
	end
end

local function tick_burst(now, hero, player, own, mate)
	local step = state.step
	if not step then retry_round(now); return end
	local pre = find_item(hero, step.result, 0, 8)
	state.result_before = pre and Entity.GetIndex(pre) or nil
	if not free_slot(hero, 0, 8) then
		set_phase(L("du_st_hero_full"))
		retry_round(now)
		return
	end
	if not free_slot(mate, 0, K.COURIER_LAST) then
		set_phase(L("du_st_mate_full"))
		retry_round(now)
		return
	end
	local own_slot = free_slot(own, 0, K.COURIER_LAST)
	if not own_slot then
		set_phase(L("du_st_own_full"))
		retry_round(now)
		return
	end
	local gold = Player.GetTotalGold(player) or 0
	if gold < (step.last[3] or 0) then
		set_phase(string.format(L("du_st_gold"), step.last[3], gold))
		retry_round(now)
		return
	end
	local need = {}
	for _, c in ipairs(step.stash) do
		need[c[2]] = (need[c[2]] or 0) + 1
	end
	local parts = {}
	for name, n in pairs(need) do
		local items = list_items(hero, name, K.STASH_FIRST, K.STASH_LAST)
		if #items < n then
			state.phase = "prep"
			return
		end
		for i = 1, n do parts[#parts + 1] = items[i].ent end
	end
	local hero_idx = Entity.GetIndex(hero)
	local own_idx = Entity.GetIndex(own)
	local mate_idx = Entity.GetIndex(mate)
	local orders = {
		{ otype = K.ORDER_PURCHASE, units = { mate_idx }, ability = step.last[1], target = 0 },
	}
	for _, ent in ipairs(parts) do
		orders[#orders + 1] = { otype = K.ORDER_MOVE, units = { own_idx }, ability = ent, target = own_slot }
		orders[#orders + 1] = { otype = K.ORDER_SELL, units = { own_idx }, ability = ent, target = 0 }
	end
	if request_rewrite(orders) then
		state.phase = "wait_burst"
		state.deadline = now + K.BURST_TIMEOUT
		state.settle_at = now + 0.18
		set_phase(L("du_st_burst"))
		log("burst step=" .. step.title .. " gold=" .. tostring(gold) .. " hero#" .. tostring(hero_idx) .. " mate#" .. tostring(mate_idx) .. " own#" .. tostring(own_idx) .. " slot=" .. tostring(own_slot) .. " n=" .. tostring(#orders))
	else
		retry_round(now)
	end
end

local function tick_wait_burst(now, hero, player, own, mate)
	local step = state.step
	if not step then retry_round(now); return end
	local rw = state.rewrite
	if now < (state.settle_at or 0) then return end
	if not (rw and rw.done) then
		if now > state.deadline then
			log("burst rewrite timeout")
			retry_round(now)
		end
		return
	end
	local item_mate = find_item(mate, step.result, 0, K.COURIER_LAST)
	if item_mate then
		state.give_ent = Entity.GetIndex(item_mate)
		state.owned[state.give_ent] = true
		state.phase = "give"
		return
	end
	local item_own = find_item(own, step.result, 0, K.COURIER_LAST)
	if item_own then
		state.give_ent = Entity.GetIndex(item_own)
		state.owned[state.give_ent] = true
		state.phase = "give_own"
		return
	end
	local item_hero = find_item(hero, step.result, 0, 8)
	if item_hero and state.result_before ~= Entity.GetIndex(item_hero) then
		state.sell_ent = Entity.GetIndex(item_hero)
		state.owned[state.sell_ent] = true
		state.phase = "sell"
		return
	end
	if now > state.deadline then
		local gold = Player.GetTotalGold(player) or 0
		set_phase(L("du_st_burst_fail"))
		log("burst fail step=" .. step.title .. " gold=" .. tostring(gold))
		mark_step_failed(step)
		retry_round(now)
	end
end

local function tick_give(now, hero, mate)
	local step = state.step
	if not step then retry_round(now); return end
	local deso = find_item(mate, step.result, 0, K.COURIER_LAST)
	if not deso then
		if find_item(hero, step.result, 0, 8) then
			state.sell_ent = state.give_ent
			state.phase = "sell"
		else
			set_phase(L("du_st_give_fail"))
			retry_round(now)
		end
		return
	end
	state.give_ent = Entity.GetIndex(deso)
	local orders = { { otype = K.ORDER_GIVE, units = { Entity.GetIndex(mate) }, ability = state.give_ent, target = Entity.GetIndex(hero) } }
	if request_rewrite(orders) then
		state.phase = "wait_give"
		state.give_phase = "give"
		state.deadline = now + K.GIVE_TIMEOUT
		set_phase(L("du_st_give"))
		log("give " .. step.title .. "#" .. tostring(state.give_ent))
	else
		retry_round(now)
	end
end

local function tick_give_own(now, hero, own)
	local step = state.step
	if not step then retry_round(now); return end
	local deso = find_item(own, step.result, 0, K.COURIER_LAST)
	if not deso then
		if find_item(hero, step.result, 0, 8) then
			state.sell_ent = state.give_ent
			state.phase = "sell"
		else
			set_phase(L("du_st_give_fail"))
			retry_round(now)
		end
		return
	end
	state.give_ent = Entity.GetIndex(deso)
	local orders = { { otype = K.ORDER_GIVE, units = { Entity.GetIndex(own) }, ability = state.give_ent, target = Entity.GetIndex(hero) } }
	if request_rewrite(orders) then
		state.phase = "wait_give"
		state.give_phase = "give_own"
		state.deadline = now + K.GIVE_TIMEOUT
		set_phase(L("du_st_give"))
		log("give own " .. step.title .. "#" .. tostring(state.give_ent))
	else
		retry_round(now)
	end
end

local function tick_wait_give(now, hero)
	local rw = state.rewrite
	if not (rw and rw.done) then
		if now > state.deadline then retry_round(now) end
		return
	end
	if state.give_ent and item_with_ent(hero, state.give_ent, 0, 8) then
		state.sell_ent = state.give_ent
		state.phase = "sell"
		return
	end
	if now > state.deadline then
		state.give_tries = (state.give_tries or 0) + 1
		if state.give_tries < 2 then
			state.phase = state.give_phase or "give"
			state.rewrite = nil
		else
			set_phase(L("du_st_give_fail"))
			log("give fail tries=" .. tostring(state.give_tries))
			mark_step_failed(state.step)
			retry_round(now)
		end
	end
end

local function tick_sell(now, hero)
	local step = state.step
	if not step then retry_round(now); return end
	local item = nil
	if state.sell_ent then item = item_with_ent(hero, state.sell_ent, 0, 8) end
	if not item then
		local found = find_item(hero, step.result, 0, 8)
		if found and (not state.result_before or Entity.GetIndex(found) ~= state.result_before) then
			item = found
			state.sell_ent = Entity.GetIndex(found)
		end
	end
	if not item then
		retry_round(now)
		return
	end
	local orders = { { otype = K.ORDER_SELL, units = { Entity.GetIndex(hero) }, ability = state.sell_ent, target = 0 } }
	if request_rewrite(orders) then
		state.phase = "wait_sell"
		state.deadline = now + K.SELL_TIMEOUT
		state.settle_at = now + 0.10
		set_phase(L("du_st_sell"))
		log("sell " .. step.title .. "#" .. tostring(state.sell_ent))
	else
		retry_round(now)
	end
end

local function tick_wait_sell(now, hero, player)
	local rw = state.rewrite
	if now < (state.settle_at or 0) then return end
	if not (rw and rw.done) then
		if now > state.deadline then retry_round(now) end
		return
	end
	if not state.sell_ent or not item_with_ent(hero, state.sell_ent, 0, 8) then
		local gold = Player.GetTotalGold(player) or 0
		local profit = gold - (state.round_gold or gold)
		state.cycles = state.cycles + 1
		set_phase(string.format(L("du_st_sold"), profit))
		log("round done profit=" .. tostring(profit) .. " gold=" .. tostring(gold) .. " cycles=" .. tostring(state.cycles) .. " step=" .. tostring(state.step and state.step.title))
		state.phase = "wait"
		state.retry_at = now + 0.06
		state.rewrite = nil
		return
	end
	if now > state.deadline then
		state.sell_tries = (state.sell_tries or 0) + 1
		if state.sell_tries < 2 then
			state.phase = "sell"
			state.rewrite = nil
		else
			set_phase(L("du_st_sell_fail"))
			log("sell fail tries=" .. tostring(state.sell_tries))
			mark_step_failed(state.step)
			retry_round(now)
		end
	end
end

local function rewrite_orders(msg)
	local rw = state.rewrite
	if not rw or rw.done then return true end
	local okj, raw = pcall(protobuf.decodeToJSONfromObject, msg.msg_object or msg)
	if not okj or type(raw) ~= "string" then
		okj, raw = pcall(protobuf.decodeToJSONfromObject, msg)
	end
	if not okj or type(raw) ~= "string" then
		log("orders decode fail")
		return true
	end
	local okd, data = pcall(function() return JSON:decode(raw) end)
	if not okd or type(data) ~= "table" or type(data.orders) ~= "table" then
		log("orders json fail")
		return true
	end
	local trig = nil
	for _, order in ipairs(data.orders) do
		local kind = order.order_type
		if kind == nil then kind = order.orderType end
		local k = tonumber(kind)
		if k == K.ORDER_STOP_NUM or kind == "DOTA_UNIT_ORDER_STOP" then trig = order; break end
	end
	if not trig then return true end
	local base = tonumber(trig.sequence_number or trig.sequenceNumber)
	if not base then
		log("trigger has no sequence")
		return true
	end
	rw.done = true
	local sent_all = true
	for i, spec in ipairs(rw.orders) do
		local o = {}
		for key, val in pairs(trig) do o[key] = val end
		o.order_type = spec.otype
		o.orderType = nil
		o.units = spec.units
		o.target_index = spec.target or 0
		o.targetIndex = nil
		o.ability_index = spec.ability or 0
		o.abilityIndex = nil
		o.sequence_number = base + i - 1
		o.sequenceNumber = nil
		o.flags = 0
		data.orders = { o }
		local payload = JSON:encode(data)
		local ok, res = pcall(NetChannel.SendNetMessage, K.MSG_ORDERS, payload)
		if not (ok and res) then
			sent_all = false
			log("rewrite packet fail i=" .. tostring(i) .. " res=" .. tostring(ok and res or res))
		end
	end
	if sent_all and #rw.orders > 1 then
		state.dummy_stops = (state.dummy_stops or 0) + (#rw.orders - 1)
	end
	log("rewrite n=" .. tostring(#rw.orders) .. " base=" .. tostring(base) .. " ok=" .. tostring(sent_all))
	return false
end

do
	local tab = UI.Create("Scripts", "Scripts", "Item Dupe")
	tab:Icon("\u{f0c5}")

	local page = tab:Create("Settings")
	local g_main = page:Create("du_group_main", Enum.GroupSide.Left)
	local g_info = page:Create("du_group_info", Enum.GroupSide.Right)

	ui.enable = g_main:Switch("du_enable", false, "\u{f011}")
	ui.enable:ToolTip("du_enable_tip")
	local g_gear = ui.enable:Gear("du_gear")
	ui.debug = g_gear:Switch("du_debug", false, "\u{f188}")
	ui.debug:ToolTip("du_debug_tip")

	ui.phase = g_info:Label("du_st_ready", "\u{f05a}")
	ui.gold = g_info:Label("du_gold_none", "\u{f0d6}")
	ui.cycles = g_info:Label("du_cycles_none", "\u{f01e}")
	g_info:Label("du_credit", "\u{f1d3}")
end

local function on_enable_changed()
	if ui.enable:Get() then
		state.phase = "clean"
		state.cycles = 0
		state.clean_tries = 0
		state.owned = {}
		state.step = nil
		state.rewrite = nil
		state.dummy_stops = 0
		state.deadline = 0
		state.retry_at = 0
		state.next_tick = 0
		state.give_ent = nil
		state.sell_ent = nil
		state.result_before = nil
		state.bad_steps = {}
		state.fail_counts = {}
		set_phase(L("du_st_ready"))
		log("enabled")
	else
		state.phase = "idle"
		state.rewrite = nil
		log("disabled")
	end
end

ui.enable:SetCallback(on_enable_changed)

local script = {}

function script.OnSendNetMessage(msg)
	if msg and msg.message_id == K.MSG_ID_ORDERS then
		return rewrite_orders(msg)
	end
	return true
end

function script.OnUpdate()
	if not Engine.IsInGame() then return end
	local now = now_time()
	if (state.dummy_stops or 0) > 0 then
		local okp2, player2 = pcall(Players.GetLocal)
		local okh2, hero2 = pcall(Heroes.GetLocal)
		if okp2 and player2 and okh2 and hero2 and Entity.IsEntity(hero2) then
			local n = state.dummy_stops
			state.dummy_stops = 0
			for _ = 1, n do
				pcall(Player.PrepareUnitOrders, player2, K.ORDER_STOP, nil, Vector(0, 0, 0), nil, K.ISSUER, hero2, false, false, false, true, "du_seq", false)
			end
		end
	end
	if not ui.enable or not ui.enable:Get() then return end
	if now < state.next_tick then return end
	state.next_tick = now + K.TICK
	local okp, player = pcall(Players.GetLocal)
	local okh, hero = pcall(Heroes.GetLocal)
	if not okp or not player or not okh or not hero or not Entity.IsEntity(hero) or not Entity.IsAlive(hero) then
		set_phase(L("du_st_hero"))
		return
	end
	update_info(player)
	if state.phase == "idle" then return end
	if state.phase == "wait" then
		if now >= state.retry_at then state.phase = "clean" end
		return
	end
	local need_own = state.phase == "burst" or state.phase == "wait_burst" or state.phase == "give_own" or state.phase == "clean" or state.phase == "wait_clean"
	local need_mate = state.phase == "burst" or state.phase == "wait_burst" or state.phase == "give"
	local okc, own = pcall(Couriers.GetLocal)
	if not okc or not own or not Entity.IsEntity(own) then own = nil end
	if need_own and (not own or not Entity.IsAlive(own)) then
		set_phase(L("du_st_courier"))
		return
	end
	local mate = nil
	if need_mate then
		local okpid, pid = pcall(Hero.GetPlayerID, hero)
		if not okpid or type(pid) ~= "number" then pid = nil end
		local okteam, team = pcall(Entity.GetTeamNum, hero)
		mate = find_mate_courier(own, pid, okteam and team or nil)
		if not mate then
			set_phase(L("du_st_mate"))
			return
		end
	end
	if state.phase == "clean" then
		tick_clean(now, hero, own)
	elseif state.phase == "wait_clean" then
		tick_wait_clean(now, hero, own)
	elseif state.phase == "prep" then
		start_round(now, hero, player)
	elseif state.phase == "wait_buy" then
		tick_wait_buy(now, hero)
	elseif state.phase == "stash" then
		tick_stash(now, hero)
	elseif state.phase == "wait_stash" then
		tick_wait_stash(now, hero)
	elseif state.phase == "burst" then
		tick_burst(now, hero, player, own, mate)
	elseif state.phase == "wait_burst" then
		tick_wait_burst(now, hero, player, own, mate)
	elseif state.phase == "give" then
		tick_give(now, hero, mate)
	elseif state.phase == "give_own" then
		tick_give_own(now, hero, own)
	elseif state.phase == "wait_give" then
		tick_wait_give(now, hero)
	elseif state.phase == "sell" then
		tick_sell(now, hero)
	elseif state.phase == "wait_sell" then
		tick_wait_sell(now, hero, player)
	end
end

function script.OnGameEnd()
	state.phase = "idle"
	state.rewrite = nil
	state.dummy_stops = 0
	state.cycles = 0
	state.step = nil
	state.deadline = 0
	state.retry_at = 0
	state.settle_at = 0
	state.next_tick = 0
	state.give_phase = "give"
	state.give_ent = nil
	state.sell_ent = nil
	state.result_before = nil
	state.clean_tries = 0
	state.owned = {}
	pcall(function() ui.enable:Set(false) end)
end

return script
