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
		du_enable_tip = "Starts the loop: buy, dupe with a dead courier, pick up, sell\nEvery sale moves the ladder to a more expensive item",
		du_gear = "Extra",
		du_debug = "Debug log",
		du_debug_tip = "Writes what the script is doing\nto the log",
		du_st_ready = "Ready",
		du_st_hero = "No living hero",
		du_st_courier = "Courier must be dead",
		du_st_need_gold = "Need gold: %d (have %d)",
		du_st_no_space = "Need %d free inventory slots (have %d)",
		du_st_buying = "Buying %s...",
		du_st_buy_fail = "Purchase failed",
		du_st_drop = "Dropping %s...",
		du_st_drop_fail = "Drop order failed",
		du_st_pick = "Picking up: %d left",
		du_st_pick_timeout = "Pickup timeout",
		du_st_combine_fail = "Combine failed",
		du_st_sell = "Selling %s...",
		du_st_sold = "Sold %s: +%d gold",
		du_st_sell_fail = "Sale failed",
		du_gold_none = "Gold: 0",
		du_gold_fmt = "Gold: %d",
		du_next_none = "Next: none",
		du_next_fmt = "Next: %s",
		du_cycles_none = "Cycles: 0",
		du_cycles_fmt = "Cycles: %d",
		du_credit = "tg: t.me/kkkreley",
	},
	ru = {
		du_group_main = "Автодюп",
		du_group_info = "Инфо",
		du_enable = "Включить",
		du_enable_tip = "Запускает цикл: покупка, дюп мёртвым курьером, подбор, продажа\nПосле каждой продажи следующий предмет дороже",
		du_gear = "Дополнительно",
		du_debug = "Отладка в лог",
		du_debug_tip = "Пишет в лог, что сейчас делает скрипт",
		du_st_ready = "Готово",
		du_st_hero = "Нет живого героя",
		du_st_courier = "Курьер должен быть мёртв",
		du_st_need_gold = "Нужно золото: %d (есть %d)",
		du_st_no_space = "Нужно %d свободных слотов инвентаря (свободно %d)",
		du_st_buying = "Покупка: %s...",
		du_st_buy_fail = "Покупка не удалась",
		du_st_drop = "Дроп: %s...",
		du_st_drop_fail = "Приказ дропа не прошёл",
		du_st_pick = "Подбор: осталось %d",
		du_st_pick_timeout = "Таймаут подбора",
		du_st_combine_fail = "Предмет не собрался",
		du_st_sell = "Продажа: %s...",
		du_st_sold = "Продано %s: +%d золота",
		du_st_sell_fail = "Продажа не удалась",
		du_gold_none = "Золото: 0",
		du_gold_fmt = "Золото: %d",
		du_next_none = "Следующий: нет",
		du_next_fmt = "Следующий: %s",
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
	BUY = Enum.UnitOrder.DOTA_UNIT_ORDER_PURCHASE_ITEM,
	DROP_FOUNTAIN = Enum.UnitOrder.DOTA_UNIT_ORDER_DROP_ITEM_AT_FOUNTAIN,
	PICKUP = Enum.UnitOrder.DOTA_UNIT_ORDER_PICKUP_ITEM,
	SELL = Enum.UnitOrder.DOTA_UNIT_ORDER_SELL_ITEM,
	ISSUER = Enum.PlayerOrderIssuer.DOTA_ORDER_ISSUER_PASSED_UNIT_ONLY,
	DROP_NUM = 37,
	MSG_ORDERS = "CDOTAClientMsg_ExecuteOrders",
	MSG_ID_ORDERS = 350,
	MAX_SLOT = 8,
	MAIN_SLOT = 5,
	TICK = 0.05,
	BUY_TIMEOUT = 3.0,
	DROP_TIMEOUT = 1.5,
	PICK_TIMEOUT = 9.0,
	SELL_TIMEOUT = 1.5,
	PICK_RETRY = 0.3,
	RETRY_DELAY = 0.25,
}

local LADDER = {
	{ result = "item_soul_ring", dup = "item_gauntlets", slots = 3, recipe = true, cost = 665,
		buy = { { 12, "item_ring_of_protection", 1 }, { 177, "item_recipe_soul_ring", 1 }, { 13, "item_gauntlets", 1 } },
		need = { "item_ring_of_protection", "item_recipe_soul_ring", "item_gauntlets" } },
	{ result = "item_orb_of_corrosion", dup = "item_slippers", slots = 4, cost = 740,
		buy = { { 1575, "item_orb_of_frost", 1 }, { 240, "item_blight_stone", 1 }, { 14, "item_slippers", 1 } },
		need = { "item_orb_of_frost", "item_blight_stone", "item_slippers" } },
	{ result = "item_desolator", dup = "item_mithril_hammer", slots = 3, cost = 1900,
		buy = { { 240, "item_blight_stone", 1 }, { 8, "item_mithril_hammer", 1 } },
		need = { "item_blight_stone", "item_mithril_hammer" } },
}

local state = {
	phase = "idle",
	step = nil,
	deadline = 0,
	retry_at = 0,
	next_tick = 0,
	gold_start = 0,
	rewrite = nil,
	last_pick = 0,
	pick_clear_at = nil,
	sell_retried = false,
	cycles = 0,
	last_phase = nil,
	last_gold = nil,
	last_next = nil,
	last_cycles = nil,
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

local function item_title(name)
	local ok, s = pcall(GameLocalizer.FindItem, name)
	if ok and type(s) == "string" and s ~= "" then return s end
	return (name:gsub("^item_", ""))
end

local function find_item(hero, name)
	for slot = 0, K.MAX_SLOT do
		local ok, it = pcall(NPC.GetItemByIndex, hero, slot)
		if ok and it and Entity.IsEntity(it) then
			local okn, nm = pcall(Ability.GetName, it)
			if okn and nm == name then return it, slot end
		end
	end
	return nil
end

local function free_slots(hero, first, last)
	local n = 0
	for slot = first, last do
		local ok, it = pcall(NPC.GetItemByIndex, hero, slot)
		if not ok or not it or not Entity.IsEntity(it) then n = n + 1 end
	end
	return n
end

local function free_main_slots(hero)
	return free_slots(hero, 0, K.MAIN_SLOT)
end

local function free_backpack_slots(hero)
	return free_slots(hero, 6, K.MAX_SLOT)
end

local function find_boxes(item_ent)
	local out = {}
	local ok, all = pcall(PhysicalItems.GetAll)
	if not ok or type(all) ~= "table" then return out end
	for _, phys in ipairs(all) do
		local okg, it = pcall(PhysicalItem.GetItem, phys)
		if okg and it and Entity.IsEntity(it) and Entity.GetIndex(it) == item_ent then
			out[#out + 1] = phys
		end
	end
	return out
end

local function update_info(player)
	local gold = Player.GetTotalGold(player) or 0
	set_label(ui.gold, "last_gold", string.format(L("du_gold_fmt"), gold))
	local nxt = nil
	for i = #LADDER, 1, -1 do
		if gold >= LADDER[i].cost then nxt = LADDER[i]; break end
	end
	if nxt then
		set_label(ui.next, "last_next", string.format(L("du_next_fmt"), item_title(nxt.result)))
	else
		set_label(ui.next, "last_next", L("du_next_none"))
	end
	if state.cycles > 0 then
		set_label(ui.cycles, "last_cycles", string.format(L("du_cycles_fmt"), state.cycles))
	else
		set_label(ui.cycles, "last_cycles", L("du_cycles_none"))
	end
end

local function reset_cycle(now)
	state.phase = "wait"
	state.retry_at = now + K.RETRY_DELAY
	state.step = nil
	state.rewrite = nil
	state.pick_clear_at = nil
	state.sell_retried = false
end

local function start_buy(now, hero, player)
	local gold = Player.GetTotalGold(player) or 0
	local free = free_main_slots(hero)
	local chosen = nil
	local chosen_need = nil
	local blocked_need = nil
	for i = #LADDER, 1, -1 do
		local step = LADDER[i]
		if gold >= step.cost then
			local need = step.slots
			if step.recipe and free_backpack_slots(hero) < 1 then
				need = need + 1
			end
			if free >= need then
				chosen = step
				chosen_need = need
				break
			end
			if not blocked_need then blocked_need = need end
		end
	end
	if not chosen then
		if blocked_need then
			set_phase(string.format(L("du_st_no_space"), blocked_need, free))
		else
			set_phase(string.format(L("du_st_need_gold"), LADDER[1].cost, gold))
		end
		return
	end
	state.step = chosen
	state.gold_start = gold
	for _, b in ipairs(chosen.buy) do
		for _ = 1, b[3] do
			Player.PrepareUnitOrders(player, K.BUY, b[1], Vector(0, 0, 0), b[1], K.ISSUER, hero, false, false, false, true, "du_buy", false)
		end
	end
	state.phase = "wait_buy"
	state.deadline = now + K.BUY_TIMEOUT
	set_phase(string.format(L("du_st_buying"), item_title(chosen.result)))
	log("buy " .. tostring(chosen.result) .. " slots=" .. tostring(chosen_need) .. " gold=" .. tostring(gold))
end

local function start_drop(now, hero, player, item, slot)
	local okc, courier = pcall(Couriers.GetLocal)
	if not okc or not courier or not Entity.IsEntity(courier) or Entity.IsAlive(courier) then
		set_phase(L("du_st_courier"))
		reset_cycle(now)
		return
	end
	state.rewrite = {
		item_ent = Entity.GetIndex(item),
		slot = slot,
		hero_ent = Entity.GetIndex(hero),
		courier_ent = Entity.GetIndex(courier),
		done = false,
	}
	Player.PrepareUnitOrders(player, K.DROP_FOUNTAIN, nil, Entity.GetAbsOrigin(hero), item, K.ISSUER, courier, false, false, false, true, "du_drop", false)
	state.phase = "wait_drop"
	state.deadline = now + K.DROP_TIMEOUT
	set_phase(string.format(L("du_st_drop"), item_title(state.step.dup)))
	log("drop request slot=" .. tostring(slot) .. " item#" .. tostring(state.rewrite.item_ent))
end

local function start_sell(now, hero, player, item)
	state.sell_retried = false
	Player.PrepareUnitOrders(player, K.SELL, nil, Entity.GetAbsOrigin(hero), item, K.ISSUER, hero, false, false, false, true, "du_sell", false)
	state.phase = "wait_sell"
	state.deadline = now + K.SELL_TIMEOUT
	set_phase(string.format(L("du_st_sell"), item_title(state.step.result)))
	local okp, pt = pcall(Item.GetPurchaseTime, item)
	log("sell " .. tostring(state.step.result) .. " age=" .. string.format("%.2f", now - (okp and tonumber(pt) or now)))
end

local function tick_wait_buy(now, hero, player)
	local step = state.step
	if not step then reset_cycle(now); return end
	local ready = true
	for _, name in ipairs(step.need) do
		if not find_item(hero, name) then ready = false; break end
	end
	if ready then
		local item, slot = find_item(hero, step.dup)
		if item then
			start_drop(now, hero, player, item, slot)
			return
		end
	end
	if now > state.deadline then
		set_phase(L("du_st_buy_fail"))
		log("buy timeout " .. tostring(step.result))
		reset_cycle(now)
	end
end

local function tick_wait_drop(now)
	local rw = state.rewrite
	if rw and rw.done then
		local boxes = find_boxes(rw.item_ent)
		if #boxes > 0 then
			state.phase = "pick"
			state.deadline = now + K.PICK_TIMEOUT
			state.last_pick = 0
			state.pick_clear_at = nil
			log("boxes after drop: " .. tostring(#boxes))
			return
		end
	end
	if now > state.deadline then
		set_phase(L("du_st_drop_fail"))
		log("drop timeout done=" .. tostring(rw and rw.done))
		reset_cycle(now)
	end
end

local function tick_pick(now, hero, player)
	local boxes = find_boxes(state.rewrite.item_ent)
	if #boxes == 0 then
		if not state.pick_clear_at then
			state.pick_clear_at = now + 0.2
			return
		end
		if now < state.pick_clear_at then return end
		local item = find_item(hero, state.step.result)
		if item then
			start_sell(now, hero, player, item)
		else
			set_phase(L("du_st_combine_fail"))
			log("combine fail result=" .. tostring(state.step.result))
			reset_cycle(now)
		end
		return
	end
	state.pick_clear_at = nil
	if now - state.last_pick >= K.PICK_RETRY then
		state.last_pick = now
		Player.PrepareUnitOrders(player, K.PICKUP, boxes[1], Entity.GetAbsOrigin(hero), nil, K.ISSUER, hero, false, false, false, true, "du_pick", false)
	end
	set_phase(string.format(L("du_st_pick"), #boxes))
	if now > state.deadline then
		set_phase(L("du_st_pick_timeout"))
		log("pick timeout left=" .. tostring(#boxes))
		reset_cycle(now)
	end
end

local function tick_wait_sell(now, hero, player)
	local step = state.step
	if not step then reset_cycle(now); return end
	local item = find_item(hero, step.result)
	if not item then
		local gold = Player.GetTotalGold(player) or 0
		local profit = gold - (state.gold_start or gold)
		state.cycles = state.cycles + 1
		set_phase(string.format(L("du_st_sold"), item_title(step.result), profit))
		log("sold " .. tostring(step.result) .. " profit=" .. tostring(profit) .. " cycles=" .. tostring(state.cycles))
		reset_cycle(now)
		return
	end
	if now > state.deadline then
		if not state.sell_retried then
			state.sell_retried = true
			state.deadline = now + K.SELL_TIMEOUT
			Player.PrepareUnitOrders(player, K.SELL, nil, Entity.GetAbsOrigin(hero), item, K.ISSUER, hero, false, false, false, true, "du_sell", false)
			return
		end
		set_phase(L("du_st_sell_fail"))
		log("sell timeout item=" .. tostring(step.result))
		reset_cycle(now)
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
	local matched = false
	for _, order in ipairs(data.orders) do
		local kind = order.order_type
		if kind == nil then kind = order.orderType end
		if tonumber(kind) == K.DROP_NUM or kind == "DOTA_UNIT_ORDER_DROP_ITEM_AT_FOUNTAIN" then
			order.order_type = K.DROP_NUM
			order.orderType = nil
			order.units = { rw.hero_ent, rw.courier_ent, rw.courier_ent }
			order.target_index = rw.slot
			order.targetIndex = nil
			order.ability_index = rw.item_ent
			order.abilityIndex = nil
			matched = true
		end
	end
	if not matched then return true end
	rw.done = true
	local payload = JSON:encode(data)
	local ok, res = pcall(NetChannel.SendNetMessage, K.MSG_ORDERS, payload)
	log("rewrite drop units=[" .. tostring(rw.hero_ent) .. "," .. tostring(rw.courier_ent) .. "," .. tostring(rw.courier_ent) .. "] slot=" .. tostring(rw.slot) .. " item#" .. tostring(rw.item_ent) .. " sent=" .. tostring(ok and res))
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
	ui.next = g_info:Label("du_next_none", "\u{f062}")
	ui.cycles = g_info:Label("du_cycles_none", "\u{f01e}")
	g_info:Label("du_credit", "\u{f1d3}")
end

local function on_enable_changed()
	if ui.enable:Get() then
		state.phase = "buy"
		state.cycles = 0
		state.step = nil
		state.rewrite = nil
		state.next_tick = 0
		set_phase(L("du_st_ready"))
		log("enabled")
	else
		state.phase = "idle"
		state.step = nil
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
	if not ui.enable or not ui.enable:Get() then return end
	if not Engine.IsInGame() then return end
	local now = now_time()
	if now < state.next_tick then return end
	state.next_tick = now + K.TICK
	local okp, player = pcall(Players.GetLocal)
	local okh, hero = pcall(Heroes.GetLocal)
	if not okp or not player or not okh or not hero or not Entity.IsEntity(hero) or not Entity.IsAlive(hero) then
		set_phase(L("du_st_hero"))
		return
	end
	update_info(player)
	if state.phase == "wait" then
		if now >= state.retry_at then state.phase = "buy" end
		return
	end
	if state.phase == "idle" then return end
	local okc, courier = pcall(Couriers.GetLocal)
	if not okc or not courier or not Entity.IsEntity(courier) or Entity.IsAlive(courier) then
		set_phase(L("du_st_courier"))
		return
	end
	if state.phase == "buy" then
		start_buy(now, hero, player)
	elseif state.phase == "wait_buy" then
		tick_wait_buy(now, hero, player)
	elseif state.phase == "wait_drop" then
		tick_wait_drop(now)
	elseif state.phase == "pick" then
		tick_pick(now, hero, player)
	elseif state.phase == "wait_sell" then
		tick_wait_sell(now, hero, player)
	end
end

function script.OnGameEnd()
	state.phase = "idle"
	state.step = nil
	state.rewrite = nil
	state.cycles = 0
	pcall(function() ui.enable:Set(false) end)
end

return script
