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
		gm_group = "God Mode",
		gm_revive = "Revive copy",
		gm_revive_tip = "Buyback order for a dead copy, clone or illusion.\nIt returns at the fountain without a time limit",
		gm_revive_all = "Revive all",
		gm_revive_all_tip = "One buyback order for all dead copies, clones and illusions at once",
		gm_select_all = "Select all copies",
		gm_select_all_tip = "Selects all alive copies, clones and illusions at once",
		gm_multi = "Cast all abilities in one click",
		gm_multi_tip = "When copies are selected, one cast sends the ability from every alive copy",
		gm_sel_key = "Select all key",
		gm_sel_key_tip = "Press to select all alive copies",
		gm_sel_key_name = "Select all copies",
		gm_copies_none = "Copies: 0 alive, 0 dead",
		gm_copies_fmt = "Copies: %d alive, %d dead",
		gm_arc_group = "Clone",
		gm_arc_revive = "Revive clone",
		gm_arc_revive_tip = "Buyback order for the dead Tempest Double.\nIt returns at the fountain without a time limit",
		gm_arc_none = "Clone: none",
		gm_arc_dead = "Clone: dead",
		gm_arc_alive = "Clone: alive",
		gm_illus_group = "Illusions",
		gm_illus_auto = "Auto revive illusions",
		gm_illus_auto_tip = "Revives a dead illusion instantly with a buyback order",
		gm_illus_revive = "Revive illusions",
		gm_illus_revive_tip = "One buyback order for all dead illusions",
		gm_illus_none = "Illusions: 0 alive, 0 dead",
		gm_illus_fmt = "Illusions: %d alive, %d dead",
		gm_aghs_yes = "Aghanim's Scepter: yes",
		gm_aghs_no = "Aghanim's Scepter: no",
		gm_debug = "Debug log",
		gm_debug_tip = "Writes what the script is doing\nto the log",
		gm_credit = "tg: t.me/kkkreley",
	},
	ru = {
		gm_group = "God Mode",
		gm_revive = "Возродить копию",
		gm_revive_tip = "Ордер выкупа для мёртвой копии, клона или иллюзии.\nВозвращает на фонтан без ограничения по времени",
		gm_revive_all = "Возродить всех",
		gm_revive_all_tip = "Один ордер выкупа сразу для всех мёртвых копий, клонов и иллюзий",
		gm_select_all = "Выделить все копии",
		gm_select_all_tip = "Выделяет сразу все живые копии, клонов и иллюзии",
		gm_multi = "Кастовать все способности одним кликом",
		gm_multi_tip = "Когда выделены копии, один каст отправляет способность со всех живых копий",
		gm_sel_key = "Клавиша выделения всех",
		gm_sel_key_tip = "Нажми, чтобы выделить все живые копии",
		gm_sel_key_name = "Выделить все копии",
		gm_copies_none = "Копии: живых 0, мёртвых 0",
		gm_copies_fmt = "Копии: живых %d, мёртвых %d",
		gm_arc_group = "Клон",
		gm_arc_revive = "Возродить клона",
		gm_arc_revive_tip = "Ордер выкупа для мёртвого Tempest Double.\nВозвращает на фонтан без ограничения по времени",
		gm_arc_none = "Клон: нет",
		gm_arc_dead = "Клон: мёртв",
		gm_arc_alive = "Клон: жив",
		gm_illus_group = "Иллюзии",
		gm_illus_auto = "Автовозрождение иллюзий",
		gm_illus_auto_tip = "Мгновенно возрождает мёртвую иллюзию ордером выкупа",
		gm_illus_revive = "Возродить иллюзии",
		gm_illus_revive_tip = "Один ордер выкупа для всех мёртвых иллюзий",
		gm_illus_none = "Иллюзии: живых 0, мёртвых 0",
		gm_illus_fmt = "Иллюзии: живых %d, мёртвых %d",
		gm_aghs_yes = "Аганим: есть",
		gm_aghs_no = "Аганима: нет",
		gm_debug = "Отладка в лог",
		gm_debug_tip = "Пишет в лог, что сейчас делает скрипт",
		gm_credit = "тгк: t.me/kkkreley",
	},
})

local UI = localization.WrapLibrary(Menu)
local L = localization.Get
local JSON = require("assets.JSON")
local protobuf = require("protobuf")

local K = {
	VENGE_AB = "vengefulspirit_command_aura",
	ARC_AB = "arc_warden_tempest_double",
	VENGE_MOD = "modifier_vengefulspirit_hybrid_special",
	MEEPO = "npc_dota_hero_meepo",
	ARC_HERO = "npc_dota_hero_arc_warden",
	MSG_ORDERS = "CDOTAClientMsg_ExecuteOrders",
	MSG_ID_ORDERS = 350,
	ORDER_BUYBACK = 23,
	ORDER_CAST_POSITION = 5,
	ORDER_CAST_TARGET = 6,
	ORDER_CAST_NO_TARGET = 8,
	ORDER_STOP = Enum.UnitOrder.DOTA_UNIT_ORDER_STOP,
	MAX_ABILITIES = 24,
	ISSUER = Enum.PlayerOrderIssuer.DOTA_ORDER_ISSUER_PASSED_UNIT_ONLY,
	SCAN_INTERVAL = 0.25,
	CLICK_RADIUS = 110,
	ENEMY_RADIUS = 85,
	FIRST_CHECK = 0.6,
	CHECK_STEP = 0.15,
	GIVE_UP = 2.5,
}

local state = {
	tracked = {},
	by_ent = {},
	mouse_down = nil,
	lmb_down = nil,
	force = nil,
	rewrite = nil,
	pending = nil,
	sending_multi = false,
	multi_guard = nil,
	dummy_stops = 0,
	last_scan = 0,
	last_now = nil,
	last_copies = nil,
	last_aghs = nil,
	last_arc = nil,
	last_illus = nil,
}

local ui = {}

local function log(text)
	if ui.debug and ui.debug:Get() then
		Log.Write("[God Mode] " .. text)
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

local function is_standard_illusion(obj)
	local ok, ill = pcall(NPC.IsIllusion, obj)
	if not ok or not ill then return false end
	local okm, has = pcall(NPC.HasModifier, obj, K.VENGE_MOD)
	if okm and has then return false end
	return true
end

local function scan_copies(hero)
	local list = {}
	local kinds = {}
	local seen = {}
	local function add(u, kind)
		if u and Entity.IsEntity(u) then
			local e = Entity.GetIndex(u)
			if e and not seen[e] then
				seen[e] = true
				list[#list + 1] = u
				kinds[e] = kind
			end
		end
	end
	local function via(ab_name, finder)
		local ok, ab = pcall(NPC.GetAbility, hero, ab_name)
		if ok and ab and Entity.IsEntity(ab) then
			local okf, c = pcall(finder, ab)
			if okf and c and Entity.IsEntity(c) then add(c, "copy") end
		end
	end
	via(K.VENGE_AB, CustomEntities.GetVengeIllusion)
	via(K.ARC_AB, CustomEntities.GetTempestDouble)
	local okp, pid = pcall(Hero.GetPlayerID, hero)
	if not okp or type(pid) ~= "number" or pid < 0 then return list, kinds end
	local okt, team = pcall(Entity.GetTeamNum, hero)
	if not okt then team = nil end
	local okn, hero_name = pcall(NPC.GetUnitName, hero)
	if not okn then hero_name = nil end
	local okpl, local_player = pcall(Players.GetLocal)
	local pl_idx = nil
	if okpl and local_player and Entity.IsEntity(local_player) then pl_idx = Entity.GetIndex(local_player) end
	local okh, all = pcall(Heroes.GetAll)
	if not okh or type(all) ~= "table" then return list, kinds end
	for _, u in ipairs(all) do
		if u ~= hero and Entity.IsEntity(u) then
			local e = Entity.GetIndex(u)
			if e and not seen[e] then
				local owned = false
				local oku, upid = pcall(Hero.GetPlayerID, u)
				if oku and upid == pid then owned = true end
				if not owned then
					local okc, ctrl = pcall(NPC.IsControllableByPlayer, u, pid)
					if okc and ctrl then owned = true end
				end
				if not owned and pl_idx ~= nil then
					local okr, root = pcall(Entity.RecursiveGetOwner, u)
					if okr and root and Entity.IsEntity(root) and Entity.GetIndex(root) == pl_idx then owned = true end
					if not owned then
						local oko, own = pcall(Entity.GetOwner, u)
						if oko and own and Entity.IsEntity(own) and Entity.GetIndex(own) == pl_idx then owned = true end
					end
				end
				if owned and team ~= nil then
					local oktu, uteam = pcall(Entity.GetTeamNum, u)
					if oktu and uteam ~= team then owned = false end
				end
				if owned then
					local okill, isill = pcall(NPC.IsIllusion, u)
					local oknm, uname = pcall(NPC.GetUnitName, u)
					if okill and isill then
						add(u, "illusion")
					elseif hero_name and oknm and uname == hero_name and uname ~= K.MEEPO then
						add(u, "copy")
					end
				end
			end
		end
	end
	return list, kinds
end

local function refresh_copies(hero)
	local list, kinds = scan_copies(hero)
	local seen = {}
	for _, c in ipairs(list) do
		local ent = Entity.GetIndex(c)
		if ent and not seen[ent] then
			seen[ent] = true
			local okz, isalive = pcall(Entity.IsAlive, c)
			local alive = okz and isalive or false
			local rec = state.by_ent[ent]
			if not rec then
				rec = { ent = ent, obj = c, alive = alive, kind = kinds[ent] or "copy" }
				state.tracked[#state.tracked + 1] = rec
				state.by_ent[ent] = rec
				log("found copy#" .. tostring(ent) .. " kind=" .. rec.kind .. " alive=" .. tostring(alive))
			else
				rec.obj = c
				rec.alive = alive
				if kinds[ent] then rec.kind = kinds[ent] end
				rec.gone = nil
			end
			if rec.alive then
				rec.standard = is_standard_illusion(c)
				rec.auto_tried = nil
			elseif rec.standard == nil then
				rec.standard = is_standard_illusion(c)
			end
		end
	end
	local alive_n, dead_n = 0, 0
	local keep = {}
	for _, rec in ipairs(state.tracked) do
		if not seen[rec.ent] then
			if rec.obj and Entity.IsEntity(rec.obj) then
				local okz, isalive = pcall(Entity.IsAlive, rec.obj)
				if okz then rec.alive = isalive end
			else
				rec.obj = nil
				rec.alive = false
				rec.gone = true
			end
		end
		if rec.gone then
			state.by_ent[rec.ent] = nil
		else
			keep[#keep + 1] = rec
			if rec.alive then alive_n = alive_n + 1 else dead_n = dead_n + 1 end
		end
	end
	state.tracked = keep
	return alive_n, dead_n
end

local function selection_matches(player, objs)
	local ok, list = pcall(Player.GetSelectedUnits, player)
	if not ok or type(list) ~= "table" then return false end
	if #list ~= #objs then return false end
	local present = {}
	for _, u in ipairs(list) do
		if u and Entity.IsEntity(u) then present[Entity.GetIndex(u)] = true end
	end
	for _, obj in ipairs(objs) do
		if not (obj and Entity.IsEntity(obj) and present[Entity.GetIndex(obj)]) then return false end
	end
	return true
end

local function apply_selection(objs)
	local okp, player = pcall(Players.GetLocal)
	if not okp or not player then return end
	pcall(Player.ClearSelectedUnits, player)
	for _, obj in ipairs(objs) do
		if obj and Entity.IsEntity(obj) then
			pcall(Player.AddSelectedUnit, player, obj)
		end
	end
end

local function select_objects(objs, duration)
	local list = {}
	for _, obj in ipairs(objs) do
		if obj and Entity.IsEntity(obj) then list[#list + 1] = obj end
	end
	if #list == 0 then return false end
	state.force = { objs = list, expires = now_time() + (duration or 0.3) }
	apply_selection(list)
	return true
end

local function update_status(hero, player, alive_n, dead_n)
	if alive_n and dead_n then
		set_label(ui.copy, "last_copies", string.format(L("gm_copies_fmt"), alive_n, dead_n))
	end
	local oka, has = pcall(NPC.HasScepter, hero)
	if oka and has then
		set_label(ui.aghs, "last_aghs", L("gm_aghs_yes"))
	else
		set_label(ui.aghs, "last_aghs", L("gm_aghs_no"))
	end
	local arc_state = nil
	for i = #state.tracked, 1, -1 do
		local rec = state.tracked[i]
		if rec.obj and Entity.IsEntity(rec.obj) then
			local okn, nm = pcall(NPC.GetUnitName, rec.obj)
			if okn and nm == K.ARC_HERO then
				if rec.alive then arc_state = "alive" else arc_state = "dead" end
				break
			end
		end
	end
	if arc_state == "alive" then
		set_label(ui.arc, "last_arc", L("gm_arc_alive"))
	elseif arc_state == "dead" then
		set_label(ui.arc, "last_arc", L("gm_arc_dead"))
	else
		set_label(ui.arc, "last_arc", L("gm_arc_none"))
	end
	local ill_a, ill_d = 0, 0
	for _, rec in ipairs(state.tracked) do
		if rec.standard then
			if rec.alive then ill_a = ill_a + 1 else ill_d = ill_d + 1 end
		end
	end
	set_label(ui.illus_cnt, "last_illus", string.format(L("gm_illus_fmt"), ill_a, ill_d))
end

local function process_pending(now)
	local p = state.pending
	if not p or now < p.at then return end
	local okh, hero = pcall(Heroes.GetLocal)
	if okh and hero and Entity.IsEntity(hero) then
		local alive_n, dead_n = refresh_copies(hero)
		local revived = 0
		local list = p.ents or {}
		for _, ent in ipairs(list) do
			local rec = state.by_ent[ent]
			if rec and rec.alive then revived = revived + 1 end
		end
		if revived >= #list then
			state.pending = nil
			state.rewrite = nil
			log("revived copies=" .. tostring(revived))
			local okp, player = pcall(Players.GetLocal)
			update_status(hero, okp and player or nil, alive_n, dead_n)
			return
		end
		if now >= p.deadline and revived > 0 then
			state.pending = nil
			state.rewrite = nil
			log("partially revived " .. tostring(revived) .. "/" .. tostring(#list))
			local okp, player = pcall(Players.GetLocal)
			update_status(hero, okp and player or nil, alive_n, dead_n)
			return
		end
	end
	if now < p.deadline then
		p.at = now + K.CHECK_STEP
		return
	end
	local done = state.rewrite and state.rewrite.done
	local list = p.ents or {}
	state.pending = nil
	state.rewrite = nil
	log("failed copies=" .. table.concat(list, ",") .. " rewrite_done=" .. tostring(done))
end

local function local_hero()
	local okh, hero = pcall(Heroes.GetLocal)
	if not okh or not hero or not Entity.IsEntity(hero) then return nil end
	return hero
end

local function select_all_copies()
	local okp, player = pcall(Players.GetLocal)
	local hero = local_hero()
	if not okp or not player or not hero then
		return
	end
	refresh_copies(hero)
	local objs = {}
	for _, rec in ipairs(state.tracked) do
		if rec.alive and rec.obj and Entity.IsEntity(rec.obj) then objs[#objs + 1] = rec.obj end
	end
	if #objs == 0 then
		return
	end
	select_objects(objs, 0.4)
	log("select all copies n=" .. tostring(#objs))
end

local function enter_revive(ents)
	if not ents or #ents == 0 then return false end
	local hero = local_hero()
	if not hero then return false end
	local okp, player = pcall(Players.GetLocal)
	if not okp or not player then return false end
	if state.pending or state.rewrite then return false end
	state.rewrite = { ents = ents, done = false }
	local now = now_time()
	state.pending = { ents = ents, at = now + K.FIRST_CHECK, deadline = now + K.GIVE_UP }
	Player.PrepareUnitOrders(player, K.ORDER_STOP, nil, Vector(0, 0, 0), nil, K.ISSUER, hero, false, false, false, true, "gm_revive", false)
	log("request buyback copies=" .. table.concat(ents, ","))
	return true
end

local function revive_copies(all_mode)
	local hero = local_hero()
	if not hero then return end
	if state.pending or state.rewrite then return end
	refresh_copies(hero)
	local ents = {}
	if all_mode then
		for _, rec in ipairs(state.tracked) do
			if not rec.alive and rec.obj and Entity.IsEntity(rec.obj) then ents[#ents + 1] = rec.ent end
		end
	else
		for i = #state.tracked, 1, -1 do
			local rec = state.tracked[i]
			if not rec.alive and rec.obj and Entity.IsEntity(rec.obj) then ents[1] = rec.ent; break end
		end
	end
	if not enter_revive(ents) then log("no dead copy") end
end

local function is_arc_rec(rec)
	if not rec.obj or not Entity.IsEntity(rec.obj) then return false end
	local okn, nm = pcall(NPC.GetUnitName, rec.obj)
	return okn and nm == K.ARC_HERO
end

local function revive_arc()
	local hero = local_hero()
	if not hero then return end
	if state.pending or state.rewrite then return end
	refresh_copies(hero)
	for i = #state.tracked, 1, -1 do
		local rec = state.tracked[i]
		if not rec.alive and is_arc_rec(rec) then
			enter_revive({ rec.ent })
			return
		end
	end
	log("no dead arc clone")
end

local function revive_standard_illusions(auto)
	local list = {}
	for _, rec in ipairs(state.tracked) do
		if rec.standard and not rec.alive and (not auto or not rec.auto_tried) and rec.obj and Entity.IsEntity(rec.obj) then
			list[#list + 1] = rec
		end
	end
	if #list == 0 then return false end
	local ents = {}
	for _, rec in ipairs(list) do ents[#ents + 1] = rec.ent end
	if not enter_revive(ents) then return false end
	for _, rec in ipairs(list) do rec.auto_tried = true end
	log((auto and "auto revive illusions n=" or "revive illusions n=") .. tostring(#ents))
	return true
end

local function revive_illusions()
	local hero = local_hero()
	if not hero then return end
	if state.pending or state.rewrite then return end
	refresh_copies(hero)
	revive_standard_illusions(false)
end

local function auto_revive_illusions()
	if not ui.auto_illus or not ui.auto_illus:Get() then return end
	if state.pending or state.rewrite then return end
	revive_standard_illusions(true)
end

local function ability_name_by_index(copy, ab_index)
	for i = 0, K.MAX_ABILITIES - 1 do
		local ok, ab = pcall(NPC.GetAbilityByIndex, copy, i)
		if ok and ab and Entity.IsEntity(ab) and Entity.GetIndex(ab) == ab_index then
			local okn, nm = pcall(Ability.GetName, ab)
			if okn and type(nm) == "string" and nm ~= "" then return nm end
		end
	end
	return nil
end

local function copy_targets_by_name(ab_name)
	local list = {}
	for _, rec in ipairs(state.tracked) do
		if rec.alive and rec.obj and Entity.IsEntity(rec.obj) and not is_standard_illusion(rec.obj) then
			local ok, ab = pcall(NPC.GetAbility, rec.obj, ab_name)
			if ok and ab and Entity.IsEntity(ab) then
				local okl, lvl = pcall(Ability.GetLevel, ab)
				if okl and (tonumber(lvl) or 0) >= 1 then
					list[#list + 1] = { rec = rec, ab_ent = Entity.GetIndex(ab) }
				end
			end
		end
	end
	return list
end

local function copy_cast_targets(source_ent, ab_index)
	local src = state.by_ent[source_ent]
	if not src or not src.alive or not src.obj or not Entity.IsEntity(src.obj) then return nil end
	if is_standard_illusion(src.obj) then return nil end
	local name = ability_name_by_index(src.obj, ab_index)
	if not name then return nil end
	return name, copy_targets_by_name(name)
end

local function order_cast_kind(order)
	local kind = order.order_type
	if kind == nil then kind = order.orderType end
	local k = tonumber(kind)
	local cast = k == K.ORDER_CAST_POSITION or k == K.ORDER_CAST_TARGET or k == K.ORDER_CAST_NO_TARGET
		or kind == "DOTA_UNIT_ORDER_CAST_POSITION" or kind == "DOTA_UNIT_ORDER_CAST_TARGET" or kind == "DOTA_UNIT_ORDER_CAST_NO_TARGET"
	return cast
end

local function copy_source_of(order)
	if type(order.units) ~= "table" then return nil end
	for _, u in ipairs(order.units) do
		local ent = tonumber(u)
		local rec = ent and state.by_ent[ent]
		if rec and rec.alive and rec.obj and Entity.IsEntity(rec.obj) and not is_standard_illusion(rec.obj) then
			return ent, rec
		end
	end
	return nil
end

local function expand_cast_orders(msg)
	if state.sending_multi then return true end
	local okj, raw = pcall(protobuf.decodeToJSONfromObject, msg.msg_object or msg)
	if not okj or type(raw) ~= "string" then
		okj, raw = pcall(protobuf.decodeToJSONfromObject, msg)
	end
	if not okj or type(raw) ~= "string" then return true end
	local okd, data = pcall(function() return JSON:decode(raw) end)
	if not okd or type(data) ~= "table" or type(data.orders) ~= "table" or #data.orders == 0 then return true end
	local now = now_time()
	local guard = state.multi_guard
	local guard_on = guard and now < guard.expires
	local groups = {}
	local info = {}
	local base0 = nil
	local need_work = false
	for i, order in ipairs(data.orders) do
		local seq = tonumber(order.sequence_number or order.sequenceNumber)
		if seq and seq > 0 and (base0 == nil or seq < base0) then base0 = seq end
		local entry = { order = order }
		if order_cast_kind(order) then
			local src_ent = copy_source_of(order)
			if src_ent then
				local ab_idx = tonumber(order.ability_index or order.abilityIndex or 0) or 0
				local name, list = copy_cast_targets(src_ent, ab_idx)
				if name then
					if guard_on and guard.name == name then
						entry.drop = true
						need_work = true
					elseif list and #list > 1 then
						if groups[name] then
							entry.drop = true
						else
							entry.cast = true
							entry.name = name
							entry.list = list
							entry.seq = seq
							groups[name] = entry
						end
						need_work = true
					end
				end
			end
		end
		info[i] = entry
	end
	if not need_work then return true end
	local has_cast = false
	local has_keep = false
	for _, entry in ipairs(info) do
		if entry.cast then has_cast = true end
		if not entry.drop then has_keep = true end
	end
	if not has_keep then return false end
	if not has_cast then
		local kept = {}
		for _, entry in ipairs(info) do
			if not entry.drop then kept[#kept + 1] = entry.order end
		end
		data.orders = kept
		local payload = JSON:encode(data)
		state.sending_multi = true
		local ok, res = pcall(NetChannel.SendNetMessage, K.MSG_ORDERS, payload)
		state.sending_multi = false
		if not (ok and res) then
			log("multicast send fail " .. tostring(ok and res))
			return true
		end
		return false
	end
	local out = {}
	local seq_cursor = base0
	local expanded_name = nil
	for _, entry in ipairs(info) do
		if entry.cast then
			expanded_name = entry.name
			local list = entry.list
			for _, item in ipairs(list) do
				local o = {}
				for key, val in pairs(entry.order) do o[key] = val end
				o.units = { item.rec.ent }
				o.ability_index = item.ab_ent
				o.abilityIndex = nil
				if seq_cursor then
					o.sequence_number = seq_cursor
					o.sequenceNumber = nil
					seq_cursor = seq_cursor + 1
				end
				out[#out + 1] = o
			end
			log("multicast " .. entry.name .. " copies=" .. tostring(#list) .. " seq=" .. tostring(entry.seq))
		elseif not entry.drop then
			if seq_cursor then
				entry.order.sequence_number = seq_cursor
				entry.order.sequenceNumber = nil
				seq_cursor = seq_cursor + 1
			end
			out[#out + 1] = entry.order
		end
	end
	local extra = 0
	if seq_cursor and base0 then
		extra = seq_cursor - (base0 + #data.orders)
		if extra < 0 then extra = 0 end
	end
	if expanded_name then state.multi_guard = { name = expanded_name, expires = now + 0.25 } end
	if #out == 0 then return false end
	data.orders = out
	local payload = JSON:encode(data)
	state.sending_multi = true
	local ok, res = pcall(NetChannel.SendNetMessage, K.MSG_ORDERS, payload)
	state.sending_multi = false
	if not (ok and res) then
		log("multicast send fail " .. tostring(ok and res))
		return true
	end
	if extra > 0 then state.dummy_stops = (state.dummy_stops or 0) + extra end
	return false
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
	if not okd or type(data) ~= "table" or type(data.orders) ~= "table" or not data.orders[1] then
		log("orders json fail")
		return true
	end
	local order = data.orders[1]
	order.order_type = K.ORDER_BUYBACK
	order.orderType = nil
	local units = {}
	for i, ent in ipairs(rw.ents or {}) do units[i] = ent end
	order.units = units
	order.target_index = 0
	order.targetIndex = nil
	order.ability_index = 0
	order.abilityIndex = nil
	order.flags = 0
	data.orders = { order }
	rw.done = true
	local payload = JSON:encode(data)
	local ok, res = pcall(NetChannel.SendNetMessage, K.MSG_ORDERS, payload)
	log("rewrite buyback units=[" .. table.concat(units, ",") .. "] sent=" .. tostring(ok and res))
	return false
end

local function screen_point(ent, zoff)
	local ok, sp, vis = pcall(Render.WorldToScreen, Entity.GetAbsOrigin(ent) + Vector(0, 0, zoff or 0))
	if ok and sp and vis then return sp.x or 0, sp.y or 0 end
	return nil
end

local function cursor_world_ok(cx, cy)
	local oks, size = pcall(Render.ScreenSize)
	if oks and size then
		local w, h = size.x or 0, size.y or 0
		if w > 0 and h > 0 then
			if cy < h * 0.05 or cy > h * 0.80 then return false end
			if cx < w * 0.25 and cy > h * 0.72 then return false end
		end
	end
	return true
end

local function copy_at_cursor()
	local okc, cx, cy = pcall(Input.GetCursorPos)
	if not okc or type(cx) ~= "number" or type(cy) ~= "number" then return nil end
	if not cursor_world_ok(cx, cy) then return nil end
	local best, best_d = nil, nil
	for _, rec in ipairs(state.tracked) do
		if rec.alive and rec.obj and Entity.IsEntity(rec.obj) then
			local sx, sy = screen_point(rec.obj, 90)
			if sx then
				local dx, dy = sx - cx, sy - cy
				local d = math.sqrt(dx * dx + dy * dy)
				if d <= K.CLICK_RADIUS and (not best_d or d < best_d) then
					best, best_d = rec, d
				end
			end
		end
	end
	return best
end

local function enemy_at_cursor(team, cx, cy)
	local ok, e = pcall(Input.GetNearestUnitToCursor, team, Enum.TeamType.TEAM_ENEMY)
	if ok and e and Entity.IsEntity(e) then
		local sx, sy = screen_point(e, 60)
		if sx then
			local dx, dy = sx - cx, sy - cy
			if dx * dx + dy * dy <= K.ENEMY_RADIUS * K.ENEMY_RADIUS then return true end
		end
	end
	return false
end

local function cursor_xy()
	local ok, x, y = pcall(Input.GetCursorPos)
	if ok and type(x) == "number" and type(y) == "number" then return x, y end
	return nil, nil
end

local function handle_lmb_release(hero, team, x0, y0, x1, y1)
	local dx, dy = x1 - x0, y1 - y0
	local dist = math.sqrt(dx * dx + dy * dy)
	if dist > 14 then
		if not cursor_world_ok(x0, y0) then return end
		local rx0, ry0 = math.min(x0, x1), math.min(y0, y1)
		local rx1, ry1 = math.max(x0, x1), math.max(y0, y1)
		local objs = {}
		local copies = 0
		local hsx, hsy = screen_point(hero, 80)
		if hsx and hsx >= rx0 and hsx <= rx1 and hsy >= ry0 and hsy <= ry1 then
			objs[#objs + 1] = hero
		end
		for _, rec in ipairs(state.tracked) do
			if rec.alive and rec.obj and Entity.IsEntity(rec.obj) then
				local sx, sy = screen_point(rec.obj, 90)
				if sx and sx >= rx0 and sx <= rx1 and sy >= ry0 and sy <= ry1 then
					objs[#objs + 1] = rec.obj
					copies = copies + 1
				end
			end
		end
		log(string.format("box release dist=%.0f copies=%d total=%d", dist, copies, #objs))
		if copies > 0 then
			select_objects(objs, 0.4)
		end
		return
	end
	local rec = copy_at_cursor()
	if rec then
		if team and enemy_at_cursor(team, x1, y1) then return end
		select_objects({ rec.obj })
		log("click select copy#" .. tostring(rec.ent))
	else
		log(string.format("click release no copy dist=%.0f", dist))
	end
end

local function bind_pressed(widget)
	if not widget then return false end
	local okp, pressed = pcall(function() return widget:IsPressed() end)
	if not okp or not pressed then return false end
	local okc, cap = pcall(Input.IsInputCaptured)
	if okc and cap then return false end
	local okm, opened = pcall(Menu.Opened)
	if okm and opened then return false end
	local okpw, pop = pcall(Input.IsPopupOpen)
	if okpw and pop then return false end
	return true
end

do
	local tab = UI.Create("Scripts", "Scripts", "God Mode")
	tab:Icon("\u{f0e2}")

	local page = tab:Create("God Mode")
	local g_main = page:Create("gm_group", Enum.GroupSide.Left)

	ui.revive = g_main:Button("gm_revive", function() revive_copies(false) end)
	ui.revive:Icon("\u{f0e2}")
	ui.revive:ToolTip("gm_revive_tip")

	ui.revive_all = g_main:Button("gm_revive_all", function() revive_copies(true) end)
	ui.revive_all:Icon("\u{f01e}")
	ui.revive_all:ToolTip("gm_revive_all_tip")

	ui.multi = g_main:Switch("gm_multi", false, "\u{f0e7}")
	ui.multi:ToolTip("gm_multi_tip")

	ui.select_all = g_main:Button("gm_select_all", function() select_all_copies() end)
	ui.select_all:Icon("\u{f0c1}")
	ui.select_all:ToolTip("gm_select_all_tip")

	ui.sel_key = g_main:Bind("gm_sel_key", Enum.ButtonCode.KEY_NONE, "\u{f11c}")
	ui.sel_key:ToolTip("gm_sel_key_tip")
	ui.sel_key:Properties(L("gm_sel_key_name"))

	ui.copy = g_main:Label("gm_copies_none", "\u{f0c0}")
	ui.aghs = g_main:Label("gm_aghs_no", "\u{f0e7}")
	ui.debug = g_main:Switch("gm_debug", false, "\u{f188}")
	ui.debug:ToolTip("gm_debug_tip")
	g_main:Label("gm_credit", "\u{f1d3}")

	local arc_page = tab:Create("Arc Warden")
	local g_arc = arc_page:Create("gm_arc_group", Enum.GroupSide.Left)

	ui.arc_revive = g_arc:Button("gm_arc_revive", function() revive_arc() end)
	ui.arc_revive:Icon("\u{f0e2}")
	ui.arc_revive:ToolTip("gm_arc_revive_tip")
	ui.arc = g_arc:Label("gm_arc_none", "\u{f0c0}")

	local illus_page = tab:Create("Illusions")
	local g_illus = illus_page:Create("gm_illus_group", Enum.GroupSide.Left)

	ui.auto_illus = g_illus:Switch("gm_illus_auto", true, "\u{f021}")
	ui.auto_illus:ToolTip("gm_illus_auto_tip")
	ui.illus_revive = g_illus:Button("gm_illus_revive", function() revive_illusions() end)
	ui.illus_revive:Icon("\u{f01e}")
	ui.illus_revive:ToolTip("gm_illus_revive_tip")
	ui.illus_cnt = g_illus:Label("gm_illus_none", "\u{f0c0}")
end

local script = {}

function script.OnSendNetMessage(msg)
	if msg and msg.message_id == K.MSG_ID_ORDERS then
		if state.rewrite and not state.rewrite.done then
			return rewrite_orders(msg)
		end
		if ui.multi and ui.multi:Get() then
			return expand_cast_orders(msg)
		end
	end
	return true
end

function script.OnKeyEvent(data)
	if not data then return true end
	if data.key ~= Enum.ButtonCode.KEY_MOUSE1 then return true end
	if data.event ~= Enum.EKeyEvent.EKeyEvent_KEY_DOWN then return true end
	if not Engine.IsInGame() then return true end
	local okc, cap = pcall(Input.IsInputCaptured)
	if okc and cap then return true end
	local okm, opened = pcall(Menu.Opened)
	if okm and opened then return true end
	local okpw, pop = pcall(Input.IsPopupOpen)
	if okpw and pop then return true end
	local hero = local_hero()
	if not hero then return true end
	refresh_copies(hero)
	local rec = copy_at_cursor()
	if not rec then return true end
	local okx, cx, cy = pcall(Input.GetCursorPos)
	if okx and type(cx) == "number" and type(cy) == "number" then
		local okt, team = pcall(Entity.GetTeamNum, hero)
		if okt and team and enemy_at_cursor(team, cx, cy) then return true end
	end
	log("lmb down on copy#" .. tostring(rec.ent))
	return false
end

function script.OnUpdate()
	if not Engine.IsInGame() then return end
	local now = now_time()
	if state.last_now and now + 5 < state.last_now then
		state.tracked = {}
		state.by_ent = {}
		state.mouse_down = nil
		state.lmb_down = nil
		state.force = nil
		state.rewrite = nil
		state.pending = nil
		state.sending_multi = false
		state.multi_guard = nil
		state.dummy_stops = 0
		state.last_copies = nil
		state.last_aghs = nil
		state.last_arc = nil
		state.last_illus = nil
		state.last_scan = 0
	end
	state.last_now = now
	if state.pending then process_pending(now) end
	if (state.dummy_stops or 0) > 0 then
		local okp2, player2 = pcall(Players.GetLocal)
		local okh2, hero2 = pcall(Heroes.GetLocal)
		if okp2 and player2 and okh2 and hero2 and Entity.IsEntity(hero2) then
			local n = state.dummy_stops
			state.dummy_stops = 0
			for _ = 1, n do
				pcall(Player.PrepareUnitOrders, player2, K.ORDER_STOP, nil, Vector(0, 0, 0), nil, K.ISSUER, hero2, false, false, false, true, "gm_seq", false)
			end
		end
	end
	if bind_pressed(ui.sel_key) then select_all_copies() end
	local hero = local_hero()
	if not hero then return end
	local okp, player = pcall(Players.GetLocal)
	if okp and player then
		local okcap, cap = pcall(Input.IsInputCaptured)
		local okop, opened = pcall(Menu.Opened)
		local okpop, pop = pcall(Input.IsPopupOpen)
		if (okcap and cap) or (okop and opened) or (okpop and pop) then
			state.lmb_down = nil
		else
			local okd, down = pcall(Input.IsKeyDown, Enum.ButtonCode.KEY_MOUSE1)
			down = okd and down
			if down and not state.lmb_down then
				local x, y = cursor_xy()
				if x then state.lmb_down = { x = x, y = y } end
			elseif not down and state.lmb_down then
				local md = state.lmb_down
				state.lmb_down = nil
				local x, y = cursor_xy()
				if x then
					refresh_copies(hero)
					local okt, team = pcall(Entity.GetTeamNum, hero)
					handle_lmb_release(hero, okt and team or nil, md.x, md.y, x, y)
				end
			end
		end
	end
	if okp and player and state.force then
		if now <= state.force.expires then
			if not selection_matches(player, state.force.objs) then
				apply_selection(state.force.objs)
			end
		else
			state.force = nil
		end
	end
	if now < state.last_scan then
		auto_revive_illusions()
		return
	end
	state.last_scan = now + K.SCAN_INTERVAL
	local alive_n, dead_n = refresh_copies(hero)
	update_status(hero, okp and player or nil, alive_n, dead_n)
	auto_revive_illusions()
end

function script.OnGameEnd()
	state.tracked = {}
	state.by_ent = {}
	state.mouse_down = nil
	state.lmb_down = nil
	state.force = nil
	state.rewrite = nil
	state.pending = nil
	state.sending_multi = false
	state.multi_guard = nil
	state.dummy_stops = 0
	state.last_copies = nil
	state.last_aghs = nil
	state.last_arc = nil
	state.last_illus = nil
	state.last_scan = 0
	state.last_now = nil
end

return script
