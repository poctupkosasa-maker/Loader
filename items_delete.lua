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
		dcd_group_main = "Main",
		dcd_enable = "Enable",
		dcd_gear_manage = "Control",
		dcd_bind_toggle = "On / off",
		dcd_bind_name = "DC Dupe",
		dcd_group_panel = "Items",
		dcd_hero = "Hero",
		dcd_item = "Item",
		dcd_delete = "Delete selected",
		dcd_delete_all = "Delete all hero items",
		dcd_refresh = "Refresh",
		dcd_status = "Status",
		dcd_none = "-",
		dcd_credit = "tg: t.me/kkkreley",
	},
	ru = {
		dcd_group_main = "Основное",
		dcd_enable = "Включить",
		dcd_gear_manage = "Управление",
		dcd_bind_toggle = "Вкл / выкл",
		dcd_bind_name = "DC Dupe",
		dcd_group_panel = "Предметы",
		dcd_hero = "Герой",
		dcd_item = "Предмет",
		dcd_delete = "Удалить выбранный",
		dcd_delete_all = "Удалить все у героя",
		dcd_refresh = "Обновить",
		dcd_status = "Статус",
		dcd_none = "-",
		dcd_credit = "тгк: t.me/kkkreley",
	},
})

local UI = localization.WrapLibrary(Menu)
local L = localization.Get

local state = {
	enabled = false,
	next_scan = 0,
	next_send = 0,
	queue = {},
	queued = {},
	tried = {},
	hero_list = {},
	combo_heroes = {},
	item_list = {},
	items_by_idx = {},
	last_hero_sig = "",
	last_item_sig = "",
	status = "",
	first_paint = false,
}

local function log(text)
	Log.Write("[B1] " .. tostring(text))
end

local ui = {}

local function set_status(text)
	if state.status == text then return end
	state.status = text
	pcall(function () ui.status:ForceLocalization(text) end)
end

do
	local tab = UI.Create("Scripts", "Scripts", "DC Dupe")
	tab:Icon("\u{f0c5}")
	local page = tab:Create("Настройки")
	local group = page:Create("dcd_group_main", Enum.GroupSide.Left)
	ui.enabled = group:Switch("dcd_enable", false, "\u{f011}")
	local gear = ui.enabled:Gear("dcd_gear_manage")
	ui.bind = gear:Bind("dcd_bind_toggle", Enum.ButtonCode.KEY_NONE, "\u{f11c}")
	ui.bind:Properties(L("dcd_bind_name"), nil, true)
	group:Label("dcd_credit", "\u{f1d3}")
	local panel = tab:Create("Панель")
	local pgroup = panel:Create("dcd_group_panel", Enum.GroupSide.Left)
	ui.hero = pgroup:Combo("dcd_hero", { L("dcd_none") }, 0)
	ui.item = pgroup:Combo("dcd_item", { L("dcd_none") }, 0)
	ui.del = pgroup:Button("dcd_delete", function () end)
	ui.delall = pgroup:Button("dcd_delete_all", function () end)
	ui.refresh = pgroup:Button("dcd_refresh", function () end)
	ui.status = pgroup:Label("dcd_status")
	pgroup:Label("dcd_credit", "\u{f1d3}")
	ui.enabled:SetCallback(function (widget)
		local enabled = widget:Get()
		ui.bind:SetToggled(enabled)
		if enabled ~= state.enabled then
			state.enabled = enabled
			if enabled then
				state.next_scan = 0
				state.next_send = 0
				log("auto enabled")
				set_status("АВТО: удаляю предметы чужих героев")
			else
				log("auto disabled")
				set_status("АВТО выключено")
			end
		end
	end, true)
end

local crc_table = {}
for i = 0, 255 do
	local c = i
	for _ = 1, 8 do
		if (c & 1) == 1 then
			c = (c >> 1) ~ 0xEDB88320
		else
			c = c >> 1
		end
	end
	crc_table[i] = c
end

local function crc32(data)
	local crc = 0xFFFFFFFF
	for i = 1, #data do
		crc = (crc >> 8) ~ crc_table[(crc ~ data:byte(i)) & 0xFF]
	end
	return (crc ~ 0xFFFFFFFF) & 0xFFFFFFFF
end

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

local function to_base64(blob)
	local out = {}
	for i = 1, #blob, 3 do
		local a, b, c = blob:byte(i, i + 2)
		local n = a * 65536 + (b or 0) * 256 + (c or 0)
		local q1, q2 = math.floor(n / 262144) % 64, math.floor(n / 4096) % 64
		local q3, q4 = math.floor(n / 64) % 64, n % 64
		out[#out + 1] = B64:sub(q1 + 1, q1 + 1) .. B64:sub(q2 + 1, q2 + 1)
			.. (b and B64:sub(q3 + 1, q3 + 1) or "=") .. (c and B64:sub(q4 + 1, q4 + 1) or "=")
	end
	return table.concat(out)
end

local function encode_event(name, fields)
	local parts = { "\0", name, "\0" }
	for _, field in ipairs(fields) do
		local key, value = field[1], field[2]
		if type(value) == "string" then
			parts[#parts + 1] = "\1" .. key .. "\0" .. value .. "\0"
		else
			parts[#parts + 1] = "\2" .. key .. "\0" .. string.pack("<i4", math.floor(value))
		end
	end
	parts[#parts + 1] = "\11\11"
	local body = table.concat(parts)
	return "VBKV" .. string.pack("<I4", crc32(body)) .. body
end

local function send_delete(job, now)
	local blob = encode_event("dark_carnival_pick_enchantment_target", {
		{ "enchantment_paper", job.idx },
		{ "target", job.idx },
	})
	local payload = '{"event_name":"dark_carnival_pick_enchantment_target","data":"' .. to_base64(blob) .. '"}'
	local ok, accepted = pcall(NetChannel.SendNetMessage, "CClientMsg_CustomGameEvent", payload)
	if not ok then
		log(string.format("send error %s#%d: %s", job.name, job.idx, tostring(accepted)))
		set_status("Ошибка отправки: " .. tostring(accepted))
		return
	end
	local prev = state.tried[job.idx]
	local attempts = (prev and prev.attempts or 0) + 1
	state.tried[job.idx] = {
		at = now,
		attempts = attempts,
		final = accepted ~= true,
		name = job.name,
		owner = job.owner or "?",
		retry_sent = false,
	}
	log(string.format("sent attempt=%d paper=%s#%d owner=%s accepted=%s",
		attempts, job.name, job.idx, tostring(job.owner or "?"), tostring(accepted)))
	set_status(string.format("Отправлено: %s #%d", job.name, job.idx))
end

local function enqueue(idx, name, owner)
	if state.queued[idx] then return end
	state.queued[idx] = true
	state.queue[#state.queue + 1] = { idx = idx, name = name, owner = owner }
end

local function scan_board(my_pid)
	local heroes = {}
	local seen_units = {}
	local items_by_idx = {}
	local local_hero = nil
	local okl, lh = pcall(Heroes.GetLocal)
	if okl then local_hero = lh end
	local function add_unit(unit, max_slot, fallback_name)
		if not unit or not Entity.IsEntity(unit) then return end
		local oki, uidx = pcall(Entity.GetIndex, unit)
		if not oki or type(uidx) ~= "number" or seen_units[uidx] then return end
		seen_units[uidx] = true
		local okn, uname = pcall(Entity.GetUnitName, unit)
		if not okn or type(uname) ~= "string" then uname = fallback_name or "?" end
		if fallback_name == "hero" then
			uname = uname:gsub("^npc_dota_hero_", "")
		end
		local entry = {
			unit_idx = uidx,
			unit_name = uname,
			label = string.format("%s #%d", uname, uidx),
			items = {},
		}
		for slot = 0, max_slot do
			local ok, item = pcall(NPC.GetItemByIndex, unit, slot)
			if ok and item and Entity.IsEntity(item) then
				local iok, idx = pcall(Entity.GetIndex, item)
				if iok and type(idx) == "number" and idx > 0 and not items_by_idx[idx] then
					local nok, name = pcall(Entity.GetUnitName, item)
					local info = {
						idx = idx,
						slot = slot,
						name = (nok and type(name) == "string") and name or "?",
						owner = entry.label,
						owner_idx = uidx,
					}
					items_by_idx[idx] = info
					entry.items[#entry.items + 1] = info
				end
			end
		end
		heroes[#heroes + 1] = entry
	end
	local function hero_allowed(unit)
		if not unit or not Entity.IsEntity(unit) or unit == local_hero then return false end
		local okp, pid = pcall(Hero.GetPlayerID, unit)
		if okp and type(pid) == "number" and pid == my_pid then return false end
		return true
	end
	local okh, list = pcall(Heroes.GetAll)
	if okh and type(list) == "table" then
		for _, unit in ipairs(list) do
			if hero_allowed(unit) then add_unit(unit, 16, "hero") end
		end
	end
	local okn, npcs = pcall(NPCs.GetAll, Enum.UnitTypeFlags.TYPE_HERO)
	local npc_filtered = okn
	if not okn then okn, npcs = pcall(NPCs.GetAll) end
	if okn and type(npcs) == "table" then
		for _, unit in ipairs(npcs) do
			local ish = npc_filtered
			if not ish then
				local okhv, hres = pcall(NPC.IsHero, unit)
				ish = okhv and hres
			end
			if ish and hero_allowed(unit) then add_unit(unit, 16, "hero") end
		end
	end
	local okc, couriers = pcall(Couriers.GetAll)
	if okc and type(couriers) == "table" then
		local okcl, local_courier = pcall(Couriers.GetLocal)
		if not okcl then local_courier = nil end
		for _, courier in ipairs(couriers) do
			if courier and courier ~= local_courier and Entity.IsEntity(courier) then
				local okp, cpid = pcall(Courier.GetPlayerID, courier)
				if not (okp and type(cpid) == "number" and cpid == my_pid) then
					add_unit(courier, 8, "courier")
				end
			end
		end
	end
	table.sort(heroes, function (a, b) return a.unit_idx < b.unit_idx end)
	return heroes, items_by_idx
end

local function item_label(it)
	return string.format("[%d] %s #%d", it.slot, it.name, it.idx)
end

local function force_resync()
	state.last_hero_sig = ""
	state.last_item_sig = ""
	state.next_scan = 0
end

local function hero_combo_matches(hidx, h)
	local ok, list = pcall(function () return ui.hero:List() end)
	if not ok or type(list) ~= "table" then return true end
	return list[hidx + 1] == h.label
end

local function item_combo_matches(iidx, it)
	local ok, list = pcall(function () return ui.item:List() end)
	if not ok or type(list) ~= "table" then return true end
	return list[iidx + 1] == item_label(it)
end

local function refresh_hero_combo()
	local labels = {}
	local sig = {}
	for _, h in ipairs(state.hero_list) do
		labels[#labels + 1] = h.label
		sig[#sig + 1] = tostring(h.unit_idx) .. ":" .. h.label
	end
	if #labels == 0 then labels[1] = L("dcd_none") end
	local hs = table.concat(sig, "|")
	if hs == state.last_hero_sig then return end
	local old_idx = ui.hero:Get() or 0
	local old = state.combo_heroes[old_idx + 1]
	local new_idx = 0
	if old then
		for i, h in ipairs(state.hero_list) do
			if h.unit_idx == old.unit_idx then new_idx = i - 1; break end
		end
	end
	state.last_hero_sig = hs
	state.combo_heroes = state.hero_list
	ui.hero:Update(labels, new_idx)
	ui.hero:Set(new_idx)
end

local function sync_items(force)
	local hidx = ui.hero:Get() or 0
	local h = state.hero_list[hidx + 1]
	local items = h and h.items or {}
	local labels = {}
	local sig = { h and tostring(h.unit_idx) or "0" }
	for _, it in ipairs(items) do
		labels[#labels + 1] = item_label(it)
		sig[#sig + 1] = string.format("%d:%s:%d", it.idx, it.name, it.slot)
	end
	if #labels == 0 then labels[1] = L("dcd_none") end
	local is = table.concat(sig, "|")
	if (not force) and is == state.last_item_sig then
		state.item_list = items
		return
	end
	local old_idx = ui.item:Get() or 0
	local old = state.item_list[old_idx + 1]
	local new_idx = 0
	if old then
		for i, it in ipairs(items) do
			if it.idx == old.idx then new_idx = i - 1; break end
		end
	end
	state.last_item_sig = is
	state.item_list = items
	ui.item:Update(labels, new_idx)
	ui.item:Set(new_idx)
end

local function selected_hero()
	local hidx = ui.hero:Get() or 0
	return state.hero_list[hidx + 1]
end

local actions = {}

function actions.delete_selected()
	local hidx = ui.hero:Get() or 0
	local h = state.hero_list[hidx + 1]
	local iidx = ui.item:Get() or 0
	local it = state.item_list[iidx + 1]
	if not h or not it then
		log("manual: nothing selected")
		set_status("Ничего не выбрано")
		return
	end
	if not hero_combo_matches(hidx, h) or not item_combo_matches(iidx, it) then
		force_resync()
		log("manual: combo out of sync, resyncing")
		set_status("Списки обновляются, повтори выбор")
		return
	end
	log(string.format("manual: chosen %s#%d on %s", it.name, it.idx, h.label))
	enqueue(it.idx, it.name, h.label)
end

function actions.delete_all()
	local hidx = ui.hero:Get() or 0
	local h = state.hero_list[hidx + 1]
	if not h or #h.items == 0 then
		log("manual: no items on selected hero")
		set_status("У героя нет предметов")
		return
	end
	if not hero_combo_matches(hidx, h) then
		force_resync()
		log("manual: combo out of sync, resyncing")
		set_status("Списки обновляются, повтори выбор")
		return
	end
	log(string.format("manual: delete all on %s (%d items)", h.label, #h.items))
	for _, it in ipairs(h.items) do
		enqueue(it.idx, it.name, h.label)
	end
end

function actions.refresh()
	force_resync()
	log("manual: refresh")
end

do
	ui.hero:SetCallback(function (widget)
		state.last_item_sig = ""
		sync_items(true)
	end)
	ui.del:SetCallback(function (widget) actions.delete_selected() end)
	ui.delall:SetCallback(function (widget) actions.delete_all() end)
	ui.refresh:SetCallback(function (widget) actions.refresh() end)
end

local script = {}

function script.OnUpdate()
	if ui.bind:IsPressed() and not Input.IsInputCaptured() then
		ui.enabled:Set(not ui.enabled:Get())
	end
	ui.bind:SetToggled(ui.enabled:Get())
	local now = GameRules.GetGameTime()
	local hero = Heroes.GetLocal()
	if not hero or not Entity.IsEntity(hero) then return end
	if now >= state.next_scan then
		state.next_scan = now + 0.4
		local okp, my_pid = pcall(Hero.GetPlayerID, hero)
		if not okp or type(my_pid) ~= "number" then my_pid = -1 end
		local hero_list, items_by_idx = scan_board(my_pid)
		state.hero_list = hero_list
		state.items_by_idx = items_by_idx
		refresh_hero_combo()
		sync_items(false)
		if state.enabled then
			for idx, info in pairs(items_by_idx) do
				if not state.tried[idx] then
					enqueue(idx, info.name, info.owner)
				end
			end
		end
		for idx, t in pairs(state.tried) do
			if not items_by_idx[idx] then
				log(string.format("GONE %s#%d owner=%s attempts=%d", t.name, idx, tostring(t.owner), t.attempts))
				state.tried[idx] = nil
				set_status(string.format("Удалён: %s #%d", t.name, idx))
			elseif now - t.at >= 1.5 then
				if t.attempts < 2 and not t.retry_sent then
					t.retry_sent = true
					enqueue(idx, t.name, t.owner)
				elseif t.attempts >= 2 and not t.final then
					t.final = true
					log(string.format("STILL %s#%d owner=%s attempts=%d", t.name, idx, tostring(t.owner), t.attempts))
					set_status(string.format("Не удалился: %s #%d", t.name, idx))
				end
			end
		end
		if not state.first_paint then
			state.first_paint = true
			local total = 0
			for _ in pairs(items_by_idx) do total = total + 1 end
			if total == 0 then
				set_status(string.format("Чужих героев: %d, предметов нет", #hero_list))
			else
				set_status(string.format("Найдено: героев %d, предметов %d", #hero_list, total))
			end
		end
	end
	if now >= state.next_send and #state.queue > 0 then
		local job = table.remove(state.queue, 1)
		state.queued[job.idx] = nil
		send_delete(job, now)
		state.next_send = now + 0.25
	end
end

function script.OnGameEnd()
	state.queue = {}
	state.queued = {}
	state.tried = {}
	state.hero_list = {}
	state.combo_heroes = {}
	state.item_list = {}
	state.items_by_idx = {}
	state.last_hero_sig = ""
	state.last_item_sig = ""
	state.first_paint = false
	log("game end reset")
end

return script
