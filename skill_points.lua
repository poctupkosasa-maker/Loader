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
		sp_group_main = "Skill Points",
		sp_group_info = "Info",
		sp_skill = "Skill",
		sp_skill_tip = "Pick the skill to level",
		sp_dump = "Level with all points",
		sp_dump_tip = "Sends one train order with the hero repeated for every unspent point.\nThe server checks the level and the max once, so all points go into the chosen skill",
		sp_lock = "Lock ability leveling",
		sp_lock_tip = "Blocks training abilities: hotkeys and the + button above skills\nUseful while saving points for the booster",
		sp_points_none = "Ability points: 0",
		sp_points_fmt = "Ability points: %d",
		sp_selected_none = "Selected: none",
		sp_selected_fmt = "Selected: %s (%d/%d)",
		sp_ready = "Ready",
		sp_sent_fmt = "Sent: %d points into %s",
		sp_done_fmt = "Done: %s %d/%d, points left: %d",
		sp_denied = "Server rejected: skill is at max or level requirement not met",
		sp_no_points = "No ability points",
		sp_no_skill = "Pick a skill",
		sp_no_hero = "No hero",
		sp_busy = "Wait for the previous order",
		sp_wait_seq = "Waiting for order number...",
		sp_seq_fail = "Could not get order number",
		sp_send_fail = "Failed to send order",
		sp_debug = "Debug log",
		sp_debug_tip = "Writes what the script is doing\nto the log",
		sp_credit = "tg: t.me/kkkreley",
	},
	ru = {
		sp_group_main = "Прокачка скиллов",
		sp_group_info = "Инфо",
		sp_skill = "Скилл",
		sp_skill_tip = "Выбери скилл для прокачки",
		sp_dump = "Вкачать все очки",
		sp_dump_tip = "Шлёт один приказ прокачки, где герой повторён столько раз,\nсколько у тебя свободных очков.\nСервер проверяет уровень и максимум один раз, поэтому все очки уйдут в выбранный скилл",
		sp_lock = "Залочить прокачку способностей",
		sp_lock_tip = "Блокирует прокачку способностей: горячие клавиши и кнопку + над скиллами\nУдобно, пока копишь очки под эксплойт",
		sp_points_none = "Очки умений: 0",
		sp_points_fmt = "Очки умений: %d",
		sp_selected_none = "Выбран: нет",
		sp_selected_fmt = "Выбран: %s (%d/%d)",
		sp_ready = "Готово",
		sp_sent_fmt = "Отправлено: %d очков в %s",
		sp_done_fmt = "Готово: %s %d/%d, осталось очков: %d",
		sp_denied = "Сервер отклонил: скилл на максимуме или не выполнено требование уровня",
		sp_no_points = "Нет свободных очков умений",
		sp_no_skill = "Выбери скилл",
		sp_no_hero = "Нет героя",
		sp_busy = "Подожди выполнения приказа",
		sp_wait_seq = "Жду номер приказа...",
		sp_seq_fail = "Не удалось получить номер приказа",
		sp_send_fail = "Не удалось отправить приказ",
		sp_debug = "Отладка в лог",
		sp_debug_tip = "Пишет в лог, что сейчас делает скрипт",
		sp_credit = "тгк: t.me/kkkreley",
	},
})

local UI = localization.WrapLibrary(Menu)
local L = localization.Get
local protobuf = require("protobuf")
local JSON = require("assets.JSON")

local K = {
	MSG_ORDERS = "CDOTAClientMsg_ExecuteOrders",
	MSG_ID_ORDERS = 350,
	ORDER_TRAIN = 11,
	ORDER_STOP = Enum.UnitOrder.DOTA_UNIT_ORDER_STOP,
	ISSUER = Enum.PlayerOrderIssuer.DOTA_ORDER_ISSUER_PASSED_UNIT_ONLY,
	MAX_ABILITIES = 24,
	SCAN_INTERVAL = 0.25,
	FIRST_CHECK = 0.7,
	CHECK_STEP = 0.15,
	GIVE_UP = 2.2,
	SEQ_TIMEOUT = 1.5,
	INT32_MAX = 2147483647,
	ICON_PREFIX = "panorama/images/spellicons/",
	ICON_SUFFIX = "_png.vtex_c",
}

local state = {
	last_seq = nil,
	skills = {},
	skill_by_label = {},
	skills_sig = "",
	selected = nil,
	update_guard = false,
	last_scan = 0,
	last_now = nil,
	last_points = nil,
	last_selected = nil,
	last_status = nil,
	pending = nil,
	waiting = nil,
	wait_deadline = 0,
	bypass_lock = false,
}

local ui = {}

local function log(text)
	if ui.debug and ui.debug:Get() then
		Log.Write("[Skill Points] " .. text)
	end
end

local function now_time()
	local ok, t = pcall(GameRules.GetGameTime)
	if ok and type(t) == "number" then return t end
	return 0
end

local function set_status_text(text)
	if ui.status and state.last_status ~= text then
		state.last_status = text
		pcall(function() ui.status:ForceLocalization(text) end)
	end
end

local function set_points_text(text)
	if ui.points and state.last_points ~= text then
		state.last_points = text
		pcall(function() ui.points:ForceLocalization(text) end)
	end
end

local function set_selected_text(text)
	if ui.selected and state.last_selected ~= text then
		state.last_selected = text
		pcall(function() ui.selected:ForceLocalization(text) end)
	end
end

local function ability_title(name)
	local tokens = { "#DOTA_Tooltip_ability_" .. name, "#DOTA_Tooltip_Ability_" .. name }
	for _, token in ipairs(tokens) do
		local ok, text = pcall(GameLocalizer.Find, token)
		if ok and type(text) == "string" and text ~= "" then
			text = text:gsub("<[^>]->", "")
			if text ~= "" then return text end
		end
	end
	return name
end

local function learnable(ab)
	if not ab or not Entity.IsEntity(ab) then return false end
	local ok, nm = pcall(Ability.GetName, ab)
	if not ok or type(nm) ~= "string" or nm == "" then return false end
	if nm == "generic_hidden" or nm == "ability_base" then return false end
	local v
	ok, v = pcall(Ability.IsAttributes, ab)
	if ok and v then return false end
	ok, v = pcall(Ability.IsInnate, ab)
	if ok and v then return false end
	ok, v = pcall(Ability.IsInnatePassive, ab)
	if ok and v then return false end
	ok, v = pcall(Ability.IsHidden, ab)
	if ok and v then return false end
	ok, v = pcall(Ability.IsGrantedByFacet, ab)
	if ok and v then return false end
	ok, v = pcall(Ability.GetMaxLevel, ab)
	if ok and (type(v) ~= "number" or v < 1) then return false end
	return true
end

local function build_skills(hero)
	local list = {}
	local seen = {}
	for i = 0, K.MAX_ABILITIES - 1 do
		local ok, ab = pcall(NPC.GetAbilityByIndex, hero, i)
		if ok and learnable(ab) then
			local eidx = Entity.GetIndex(ab)
			if eidx and not seen[eidx] then
				seen[eidx] = true
				local okn, nm = pcall(Ability.GetName, ab)
				local okc, lvl = pcall(Ability.GetLevel, ab)
				local okx, maxl = pcall(Ability.GetMaxLevel, ab)
				list[#list + 1] = {
					ent = eidx,
					name = nm,
					level = okc and lvl or 0,
					max = okx and maxl or 1,
					title = ability_title(nm),
					icon = K.ICON_PREFIX .. nm .. K.ICON_SUFFIX,
				}
			end
		end
	end
	return list
end

local function update_labels(hero)
	local points = Hero.GetAbilityPoints(hero) or 0
	set_points_text(string.format(L("sp_points_fmt"), points))
	local sel = state.selected
	if sel then
		set_selected_text(string.format(L("sp_selected_fmt"), sel.title, sel.level, sel.max))
	else
		set_selected_text(L("sp_selected_none"))
	end
end

local function refresh_skills(force)
	if not ui.skill then return end
	local okh, hero = pcall(Heroes.GetLocal)
	if not okh or not hero or not Entity.IsEntity(hero) then return end
	local list = build_skills(hero)
	local parts = {}
	for _, c in ipairs(list) do
		parts[#parts + 1] = tostring(c.ent) .. ":" .. tostring(c.level) .. "/" .. tostring(c.max)
	end
	local sig = table.concat(parts, ",")
	if not force and sig == state.skills_sig then
		update_labels(hero)
		return
	end
	state.skills_sig = sig
	state.skills = list
	local map = {}
	local items = {}
	local prev = state.selected
	local sel = nil
	for _, c in ipairs(list) do
		local label = string.format("%s  %d/%d", c.title, c.level, c.max)
		c.label = label
		map[label] = c
		items[#items + 1] = { label, c.icon, false }
		if prev and c.name == prev.name then sel = c end
	end
	if not sel then sel = list[1] end
	if not sel then sel = prev end
	state.skill_by_label = map
	state.selected = sel
	state.update_guard = true
	pcall(function() ui.skill:Update(items, true) end)
	if sel and sel.label then
		pcall(function() ui.skill:Set({ sel.label }) end)
	end
	state.update_guard = false
	update_labels(hero)
	log("skills refresh n=" .. tostring(#list) .. " selected=" .. tostring(sel and sel.name) .. " points=" .. tostring(Hero.GetAbilityPoints(hero) or 0))
end

local function on_skill_changed()
	if state.update_guard then return end
	local ok, enabled = pcall(function() return ui.skill:ListEnabled() end)
	if not ok or type(enabled) ~= "table" or #enabled == 0 then
		if state.selected and state.selected.label then
			pcall(function() ui.skill:Set({ state.selected.label }) end)
		end
		return
	end
	local id = enabled[1]
	local c = state.skill_by_label[id]
	if #enabled > 1 then
		pcall(function() ui.skill:Set({ id }) end)
	end
	if c then
		state.selected = c
		local okh, hero = pcall(Heroes.GetLocal)
		if okh and hero and Entity.IsEntity(hero) then update_labels(hero) end
		log("selected " .. tostring(c.name) .. " level=" .. tostring(c.level) .. "/" .. tostring(c.max))
	end
end

local function send_train(hero_idx, ability_idx, count, seq)
	local units = {}
	for i = 1, count do units[i] = tostring(hero_idx) end
	local payload = string.format(
		'{"orders":[{"order_type":%d,"units":[%s],"target_index":0,"ability_index":%d,"sequence_number":%d,"flags":0}]}',
		K.ORDER_TRAIN, table.concat(units, ","), ability_idx, seq)
	state.bypass_lock = true
	local ok, res = pcall(NetChannel.SendNetMessage, K.MSG_ORDERS, payload)
	state.bypass_lock = false
	return ok and res == true, tostring(res)
end

local function send_stop()
	local okp, player = pcall(Players.GetLocal)
	local okh, hero = pcall(Heroes.GetLocal)
	if not okp or not player or not okh or not hero or not Entity.IsEntity(hero) then return false end
	local ok = pcall(Player.PrepareUnitOrders, player, K.ORDER_STOP, nil, Vector(0, 0, 0), nil, K.ISSUER, hero, false, false, false, true, "sp_seq", false)
	return ok
end

local function send_pending(hero)
	local p = state.pending
	if not p then return end
	if state.last_seq == nil or state.last_seq >= K.INT32_MAX then
		state.pending = nil
		set_status_text(L("sp_seq_fail"))
		log("no sequence")
		return
	end
	local seq = state.last_seq + 1
	local ok, res = send_train(Entity.GetIndex(hero), p.ent, p.count, seq)
	if not ok then
		state.pending = nil
		set_status_text(L("sp_send_fail"))
		log("send fail: " .. res)
		return
	end
	state.last_seq = seq
	local t = now_time()
	p.at = t + K.FIRST_CHECK
	p.deadline = t + K.GIVE_UP
	set_status_text(string.format(L("sp_sent_fmt"), p.count, p.title))
	log("sent: ability=" .. p.name .. "#" .. tostring(p.ent) .. " units=" .. tostring(p.count) .. " seq=" .. tostring(seq))
end

local function dump_points()
	local okh, hero = pcall(Heroes.GetLocal)
	if not okh or not hero or not Entity.IsEntity(hero) then
		set_status_text(L("sp_no_hero"))
		return
	end
	if state.pending or state.waiting then
		set_status_text(L("sp_busy"))
		return
	end
	local points = Hero.GetAbilityPoints(hero) or 0
	if points <= 0 then
		set_status_text(L("sp_no_points"))
		log("no points")
		return
	end
	local sel = state.selected
	if not sel then
		set_status_text(L("sp_no_skill"))
		return
	end
	local ok, ab = pcall(NPC.GetAbility, hero, sel.name)
	if not ok or not ab or not Entity.IsEntity(ab) then
		refresh_skills(true)
		set_status_text(L("sp_no_skill"))
		return
	end
	local lvl = Ability.GetLevel(ab) or 0
	local maxl = Ability.GetMaxLevel(ab) or sel.max
	local req = {
		name = sel.name,
		ent = Entity.GetIndex(ab),
		title = sel.title,
		count = points,
		before_level = lvl,
		before_max = maxl,
		at = 0,
		deadline = 0,
	}
	if state.last_seq ~= nil then
		state.pending = req
		send_pending(hero)
	else
		state.waiting = req
		state.wait_deadline = now_time() + K.SEQ_TIMEOUT
		set_status_text(L("sp_wait_seq"))
		if not send_stop() then
			state.waiting = nil
			set_status_text(L("sp_seq_fail"))
			log("stop order failed")
		end
	end
end

local function process_pending(now)
	local p = state.pending
	if not p or now < p.at then return end
	local okh, hero = pcall(Heroes.GetLocal)
	if not okh or not hero or not Entity.IsEntity(hero) then return end
	local ok, ab = pcall(NPC.GetAbility, hero, p.name)
	local lvl = nil
	local maxl = p.before_max
	if ok and ab and Entity.IsEntity(ab) then
		lvl = Ability.GetLevel(ab)
		local okm, m = pcall(Ability.GetMaxLevel, ab)
		if okm and m then maxl = m end
	end
	if lvl and lvl > p.before_level then
		state.pending = nil
		local points = Hero.GetAbilityPoints(hero) or 0
		set_status_text(string.format(L("sp_done_fmt"), p.title, lvl, maxl, points))
		log("done: " .. p.name .. " " .. tostring(p.before_level) .. " -> " .. tostring(lvl) .. "/" .. tostring(maxl) .. " points=" .. tostring(points))
		refresh_skills(true)
		return
	end
	if now < p.deadline then
		p.at = now + K.CHECK_STEP
		return
	end
	state.pending = nil
	set_status_text(L("sp_denied"))
	log("denied: " .. p.name .. " level=" .. tostring(lvl) .. " points=" .. tostring(Hero.GetAbilityPoints(hero) or 0))
	refresh_skills(true)
end

local function filter_train(msg)
	if not ui.lock or not ui.lock:Get() or state.bypass_lock then return true end
	local okj, raw = pcall(protobuf.decodeToJSONfromObject, msg.msg_object or msg)
	if not okj or type(raw) ~= "string" then
		okj, raw = pcall(protobuf.decodeToJSONfromObject, msg)
	end
	if not okj or type(raw) ~= "string" then return true end
	local okd, data = pcall(function() return JSON:decode(raw) end)
	if not okd or type(data) ~= "table" or type(data.orders) ~= "table" then return true end
	local kept = {}
	local blocked = 0
	for _, order in ipairs(data.orders) do
		local kind = order.order_type
		if kind == nil then kind = order.orderType end
		if tonumber(kind) == K.ORDER_TRAIN or kind == "DOTA_UNIT_ORDER_TRAIN_ABILITY" then
			blocked = blocked + 1
		else
			kept[#kept + 1] = order
		end
	end
	if blocked == 0 then return true end
	log("lock blocked train orders=" .. tostring(blocked))
	if #kept == 0 then return false end
	data.orders = kept
	local payload = JSON:encode(data)
	local ok, res = pcall(NetChannel.SendNetMessage, K.MSG_ORDERS, payload)
	log("lock forwarded orders kept=" .. tostring(#kept) .. " sent=" .. tostring(ok and res))
	return false
end

local function capture_sequence(msg)
	local obj = msg.msg_object or msg
	local ok, raw = pcall(protobuf.decodeToJSONfromObject, obj)
	if not ok or type(raw) ~= "string" then
		ok, raw = pcall(protobuf.decodeToJSONfromObject, msg)
	end
	if not ok or type(raw) ~= "string" then return end
	for value in raw:gmatch('"sequence_?[nN]umber"%s*:%s*"?(%d+)"?') do
		local observed = tonumber(value)
		if observed and (state.last_seq == nil or observed > state.last_seq) then
			state.last_seq = observed
		end
	end
end

do
	local tab = UI.Create("Scripts", "Scripts", "Skill Points")
	tab:Icon("\u{f062}")

	local page = tab:Create("Settings")
	local g_main = page:Create("sp_group_main", Enum.GroupSide.Left)
	local g_info = page:Create("sp_group_info", Enum.GroupSide.Right)

	ui.lock = g_main:Switch("sp_lock", false, "\u{f023}")
	ui.lock:ToolTip("sp_lock_tip")
	ui.lock:SetCallback(function() log("lock=" .. tostring(ui.lock:Get())) end)

	ui.skill = g_main:MultiSelect("sp_skill", {}, true)
	ui.skill:ToolTip("sp_skill_tip")
	pcall(function() ui.skill:OneItemSelection(true) end)
	ui.skill:SetCallback(function() on_skill_changed() end)

	ui.dump = g_main:Button("sp_dump", function() dump_points() end)
	ui.dump:Icon("\u{f062}")
	ui.dump:ToolTip("sp_dump_tip")

	ui.points = g_info:Label("sp_points_none", "\u{f0e7}")
	ui.selected = g_info:Label("sp_selected_none", "\u{f05b}")
	ui.status = g_info:Label("sp_ready", "\u{f05a}")
	ui.debug = g_info:Switch("sp_debug", false, "\u{f188}")
	ui.debug:ToolTip("sp_debug_tip")
	g_info:Label("sp_credit", "\u{f1d3}")
end

local script = {}

function script.OnSendNetMessage(msg)
	if msg and msg.message_id == K.MSG_ID_ORDERS then
		local keep = filter_train(msg)
		capture_sequence(msg)
		return keep
	end
	return true
end

function script.OnUpdate()
	if not Engine.IsInGame() then return end
	local now = now_time()
	if state.last_now and now + 5 < state.last_now then
		state.last_seq = nil
		state.pending = nil
		state.waiting = nil
		state.skills_sig = ""
		state.last_points = nil
		state.last_selected = nil
	end
	state.last_now = now
	if state.waiting then
		local w = state.waiting
		if state.last_seq ~= nil then
			state.waiting = nil
			state.pending = w
			local okh, hero = pcall(Heroes.GetLocal)
			if okh and hero and Entity.IsEntity(hero) then
				send_pending(hero)
			else
				state.pending = nil
				set_status_text(L("sp_no_hero"))
			end
		elseif now >= state.wait_deadline then
			state.waiting = nil
			set_status_text(L("sp_seq_fail"))
			log("sequence timeout")
		end
	end
	process_pending(now)
	if now < state.last_scan then return end
	state.last_scan = now + K.SCAN_INTERVAL
	local okh, hero = pcall(Heroes.GetLocal)
	if not okh or not hero or not Entity.IsEntity(hero) then return end
	refresh_skills(false)
end

function script.OnGameEnd()
	state.last_seq = nil
	state.pending = nil
	state.waiting = nil
	state.skills_sig = ""
	state.last_points = nil
	state.last_selected = nil
	state.last_status = nil
	state.last_scan = 0
	state.last_now = nil
	state.bypass_lock = false
end

return script
