-- A fake WoW Forever client: just enough API to load Wayward's logic files
-- (not the window) and drive them with slash commands, TomTom callbacks and
-- events. Run the tests from the repo root.
local M = {}

-- Files with logic worth testing, in TOC order. The window, editor and
-- options need the real client.
M.FILES = { "Core.lua", "Coords.lua", "Book.lua", "Providers.lua" }

M.MAPS = {
	[1414] = { name = "Kalimdor", mapType = 2, parentMapID = 947 },
	[1415] = { name = "Eastern Kingdoms", mapType = 2, parentMapID = 947 },
	[1411] = { name = "Durotar", mapType = 3, parentMapID = 1414 },
	[1413] = { name = "The Barrens", mapType = 3, parentMapID = 1414 },
	[1454] = { name = "Orgrimmar", mapType = 3, parentMapID = 1414 },
	[1429] = { name = "Elwynn Forest", mapType = 3, parentMapID = 1415 },
	[1453] = { name = "Stormwind City", mapType = 3, parentMapID = 1415 },
	[1426] = { name = "Dun Morogh", mapType = 3, parentMapID = 1415 },
	[1416] = { name = "Alterac Mountains", mapType = 3, parentMapID = 1415 },
	[1427] = { name = "Searing Gorge", mapType = 3, parentMapID = 1415 },
	[1428] = { name = "Burning Steppes", mapType = 3, parentMapID = 1415 },
	[1430] = { name = "Deadwind Pass", mapType = 3, parentMapID = 1415 },
	[1431] = { name = "Duskwood", mapType = 3, parentMapID = 1415 },
	[1432] = { name = "Loch Modan", mapType = 3, parentMapID = 1415 },
	[1433] = { name = "Redridge Mountains", mapType = 3, parentMapID = 1415 },
	[1434] = { name = "Stranglethorn Vale", mapType = 3, parentMapID = 1415 },
	[1435] = { name = "Swamp of Sorrows", mapType = 3, parentMapID = 1415 },
	[1436] = { name = "Westfall", mapType = 3, parentMapID = 1415 },
	[1437] = { name = "Wetlands", mapType = 3, parentMapID = 1415 },
	-- A city sub-map that shares its zone's name.
	[1700] = { name = "Orgrimmar", mapType = 5, parentMapID = 1411 },
	-- Two real zones with the same name.
	[2001] = { name = "Dalaran", mapType = 3, parentMapID = 1416 },
	[2002] = { name = "Dalaran", mapType = 3, parentMapID = 1415 },
	-- Not a zone: dungeons aren't in the index.
	[2100] = { name = "Ragefire Chasm", mapType = 4, parentMapID = 1454 },
	[947] = { name = "Azeroth", mapType = 1 },
}

-- Fake world geometry: every continent is a million yards across, and each
-- zone is a 3000-yard square on its continent, placed by its map ID.
M.CONTINENT_YARDS = 1000000
M.ZONE_YARDS = 3000

local function continentOf(id)
	local m = M.MAPS[id]
	while m and m.mapType > 2 do
		id = m.parentMapID
		m = M.MAPS[id]
	end
	return m and m.mapType == 2 and id or nil
end

-- A zone's rectangle on its continent, in yards: left, top, size.
local function zoneRect(id)
	local m = M.MAPS[id]
	if not m then return nil end
	if m.mapType == 2 then return 0, 0, M.CONTINENT_YARDS end
	return (id % 100) * 10000, 5000, M.ZONE_YARDS
end
M.continentOf, M.zoneRect = continentOf, zoneRect

local function tocDeclares(root, file)
	for line in io.lines(root .. "/Wayward.toc") do
		if line:gsub("\r", "") == file then return true end
	end
	return false
end

-- opts.tomtom: install a fake TomTom with callbacks.
-- opts.wayAddon: install a fake non-TomTom addon that owns /way.
-- opts.files: which files to load (default M.FILES).
-- opts.setup(W): runs before the files load, to add more fake API.
function M.install(root, savedDB, opts)
	opts = opts or {}
	local W = {
		now = 1000000, -- time()
		clock = 500, -- GetTime()
		printed = {},
		timers = {},
		frames = {},
		map = 1429, -- Where the player is.
		x = 0.42, y = 0.65,
		userWaypoint = nil, -- { uiMapID, position = { x, y } }
		superTracked = false,
		tomtomAdded = {}, -- Every TomTom:AddWaypoint call.
		wayAddonGot = {}, -- Text the fake /way addon received.
	}

	_G.print = function(...)
		local parts = {}
		for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
		W.printed[#W.printed + 1] = table.concat(parts, " ")
	end
	_G.time = function() return W.now end
	_G.GetTime = function() return W.clock end
	_G.date = os.date
	_G.GetBuildInfo = function() return "1.60.1", "71139", "Nov 1 2026", 16001 end
	_G.C_AddOns = { GetAddOnMetadata = function(_, field) return field == "Version" and "@project-version@" or nil end }
	_G.strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
	_G.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
	_G.UnitFullName = function(unit) if unit == "player" then return "Aldric", "Doomhowl" end end
	_G.Enum = { UIMapType = { Cosmic = 0, World = 1, Continent = 2, Zone = 3, Dungeon = 4, Micro = 5, Orphan = 6 } }

	_G.hooksecurefunc = function(target, name, hook)
		if type(target) == "string" then
			target, name, hook = _G, target, name
		end
		local original = target[name]
		target[name] = function(...)
			local a, b, c, d = original(...)
			hook(...)
			return a, b, c, d
		end
	end

	_G.C_Timer = {
		After = function(seconds, fn) W.timers[#W.timers + 1] = { at = W.clock + seconds, fn = fn } end,
		NewTimer = function(seconds, fn)
			local timer = { at = W.clock + seconds, fn = fn }
			timer.Cancel = function() timer.cancelled = true end
			W.timers[#W.timers + 1] = timer
			return timer
		end,
		NewTicker = function(seconds, fn)
			local ticker = { cancelled = false }
			local function schedule()
				W.timers[#W.timers + 1] = {
					at = W.clock + seconds,
					fn = function()
						if ticker.cancelled then return end
						fn(ticker)
						schedule()
					end,
				}
			end
			ticker.Cancel = function() ticker.cancelled = true end
			ticker.IsCancelled = function() return ticker.cancelled end
			schedule()
			return ticker
		end,
	}
	_G.CreateVector2D = function(x, y)
		return { x = x, y = y, GetXY = function(self) return self.x, self.y end }
	end

	_G.CreateFrame = function()
		local f = { events = {}, scripts = {} }
		function f:RegisterEvent(e) self.events[e] = true end
		function f:UnregisterEvent(e) self.events[e] = nil end
		function f:SetScript(k, fn) self.scripts[k] = fn end
		W.frames[#W.frames + 1] = f
		return f
	end

	_G.C_Map = {
		GetMapInfo = function(id)
			local m = M.MAPS[id]
			if not m then return nil end
			return { mapID = id, name = m.name, mapType = m.mapType, parentMapID = m.parentMapID or 0 }
		end,
		GetBestMapForUnit = function(unit) if unit == "player" then return W.map end end,
		GetPlayerMapPosition = function(map, unit)
			if unit ~= "player" or map ~= W.map or not W.x then return nil end
			return { GetXY = function() return W.x, W.y end }
		end,
		CanSetUserWaypointOnMap = function(map) return M.MAPS[map] ~= nil and M.MAPS[map].mapType == 3 end,
		SetUserWaypoint = function(point)
			W.userWaypoint = point
			W.fire("USER_WAYPOINT_UPDATED")
		end,
		GetWorldPosFromMapPos = function(map, pos)
			local continent = continentOf(map)
			local left, top, yards = zoneRect(map)
			if not continent or W.noWorld then return nil end
			return continent, _G.CreateVector2D(left + pos.x * yards, top + pos.y * yards)
		end,
		GetMapRectOnMap = function(map, top)
			if map == top or continentOf(map) ~= top then return nil end
			local left, y, yards = zoneRect(map)
			local c = M.CONTINENT_YARDS
			return left / c, (left + yards) / c, y / c, (y + yards) / c
		end,
		HasUserWaypoint = function() return W.userWaypoint ~= nil end,
		GetUserWaypoint = function() return W.userWaypoint end,
	}
	_G.UiMapPoint = {
		CreateFromCoordinates = function(map, x, y) return { uiMapID = map, position = { x = x, y = y } } end,
	}
	_G.C_SuperTrack = { SetSuperTrackedUserWaypoint = function(on) W.superTracked = on end }

	-- Like the real client, SlashCmdList is a proxy: once the chat box runs a
	-- slash command, entries move into a hidden table (W.importSlash).
	local slashProxy = {}
	_G.SlashCmdList = setmetatable({}, { __index = slashProxy })
	_G.hash_ChatTypeInfoList = {}
	_G.SLASH_WAYWARDWAY1 = nil
	_G.TomTom = nil
	_G.WaywardDB = savedDB

	if opts.tomtom then
		local callbacks = {}
		local tt = { waypoints = {} }
		function tt.RegisterCallback(owner, event, fn)
			callbacks[event] = callbacks[event] or {}
			callbacks[event][owner] = fn
		end
		function tt:AddWaypoint(map, x, y, o)
			o = o or {}
			local uid = { map, x, y, title = o.title, from = o.from }
			W.tomtomAdded[#W.tomtomAdded + 1] = uid
			for _, fn in pairs(callbacks.WaypointAdded or {}) do fn("WaypointAdded", uid) end
			return uid
		end
		function tt.fire(event, ...)
			for _, fn in pairs(callbacks[event] or {}) do fn(event, ...) end
		end
		_G.TomTom = tt
		_G.SLASH_TOMTOM_WAY1 = "/way"
		_G.SlashCmdList.TOMTOM_WAY = function(msg) W.wayAddonGot[#W.wayAddonGot + 1] = msg end
	end

	if opts.wayAddon then
		_G.SLASH_OTHERWAY1 = "/way"
		_G.SLASH_OTHERWAYB1 = "/wayb"
		_G.SlashCmdList.OTHERWAY = function(msg) W.wayAddonGot[#W.wayAddonGot + 1] = msg end
		_G.SlashCmdList.OTHERWAYB = function(msg) W.wayAddonGot[#W.wayAddonGot + 1] = "b:" .. msg end
	else
		_G.SLASH_OTHERWAY1, _G.SLASH_OTHERWAYB1 = nil, nil
	end

	function W.fire(event, ...)
		for _, f in ipairs(W.frames) do
			if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
		end
	end

	-- Moves both clocks forward and runs any timers that came due.
	function W.advance(seconds)
		W.clock = W.clock + seconds
		W.now = W.now + math.floor(seconds)
		local due = {}
		for i = #W.timers, 1, -1 do
			if W.timers[i].at <= W.clock then
				due[#due + 1] = table.remove(W.timers, i)
			end
		end
		for i = #due, 1, -1 do
			if not due[i].cancelled then due[i].fn() end
		end
	end

	-- What the chat box does before running any slash command.
	function W.importSlash()
		for key, fn in pairs(_G.SlashCmdList) do
			local i = 1
			while _G["SLASH_" .. key .. i] do
				_G.hash_ChatTypeInfoList[_G["SLASH_" .. key .. i]:upper()] = key
				i = i + 1
			end
			slashProxy[key] = fn
		end
		for key in pairs(_G.SlashCmdList) do rawset(_G.SlashCmdList, key, nil) end
	end

	-- Typing a slash command, the way the chat box runs it.
	function W.slash(key, msg)
		W.importSlash()
		_G.SlashCmdList[key](msg)
	end

	-- Typing /way with TomTom installed: TomTom resolves it and adds it.
	function W.tomtomWay(map, x, y, title)
		return _G.TomTom:AddWaypoint(map, x, y, { title = title, from = "TomTom/way" })
	end

	if opts.setup then opts.setup(W) end

	W.ns = {}
	for _, file in ipairs(opts.files or M.FILES) do
		assert(tocDeclares(root, file), file .. " is missing from Wayward.toc")
		local chunk = assert(loadfile(root .. "/" .. file))
		chunk("Wayward", W.ns)
	end
	W.fire("ADDON_LOADED", "Wayward")
	W.fire("PLAYER_LOGIN")
	W.db = _G.WaywardDB
	W.printed = {}
	return W
end

return M
