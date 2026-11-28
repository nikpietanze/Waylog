-- Where waypoints come from and where they go.
--
-- Catching: with TomTom, Wayward listens to TomTom's WaypointAdded callback,
-- which tells /way, /wayb and other addons' waypoints apart. Without TomTom,
-- it hooks whichever addon owns /way (Waypoint Tracker and others) and reads
-- the same text that addon got. When nothing owns /way, Wayward answers it
-- itself with Blizzard map pins. Map pins are caught from
-- USER_WAYPOINT_UPDATED either way.
--
-- Setting: TomTom (or a TomTom stand-in) when present, else a Blizzard pin.
local _, ns = ...

local QUIET_SECONDS = 10 -- How long after login TomTom may still be restoring waypoints.
local OWN_PIN_SECONDS = 2 -- Map pin events this soon after Wayward set a waypoint are its own.

local captureMode = "nothing yet"
local ignorePinsUntil = 0

local function realTomTom()
	return type(TomTom) == "table" and type(TomTom.AddWaypoint) == "function" and not TomTom.isWaypointTrackerBridge
end

-- TomTom's "from" field says who set a waypoint.
local function sourceFor(from)
	if from == "TomTom/way" then return "way" end
	if from == "TomTom/wayb" then return "wayb" end
	if from == "Wayward" then return nil end
	return "addon"
end

local CATCH_SETTING = { way = "catchWay", wayb = "catchWayback", pin = "catchPins", addon = "catchAddons" }

function ns.CatchPoint(point, source)
	local setting = source and CATCH_SETTING[source]
	if not setting or not ns.db[setting] then return nil end
	return ns.Capture(point, source)
end

-- TomTom's waypoint handle: { mapID, x, y, title = ..., from = ... }.
local function pointFromUid(uid)
	if type(uid) ~= "table" then return nil end
	local map, x, y = uid[1], uid[2], uid[3]
	if type(map) ~= "number" or type(x) ~= "number" or type(y) ~= "number" then return nil end
	local title = uid.title
	if title == "" or title == "TomTom waypoint" then title = nil end
	return { map = map, x = x, y = y, title = title, via = uid.from or uid.source }
end

function ns.EndQuiet()
	ns.quiet = false
end

local function listenToTomTom()
	if type(TomTom.RegisterCallback) == "function" then
		TomTom.RegisterCallback(ns, "WaypointAdded", function(_, uid)
			local point = pointFromUid(uid)
			if point then ns.CatchPoint(point, sourceFor(point.via)) end
		end)
		TomTom.RegisterCallback(ns, "WaypointsReloaded", ns.EndQuiet)
		captureMode = "TomTom callbacks"
	else
		-- Older TomTom without callbacks.
		hooksecurefunc(TomTom, "AddWaypoint", function(_, map, x, y, opts)
			opts = opts or {}
			local from = opts.from or opts.source
			ns.CatchPoint({ map = map, x = x, y = y, title = opts.title, via = from }, sourceFor(from))
		end)
		captureMode = "TomTom AddWaypoint hook"
	end
end

-- The SlashCmdList key that owns a command such as "/way". Once the chat box
-- has run any slash command, Blizzard moves SlashCmdList's entries into a
-- hidden proxy table and records each command in hash_ChatTypeInfoList, so
-- look in all three places.
local function scanSlashList(list, command)
	for key in pairs(list) do
		for i = 1, 20 do
			local name = _G["SLASH_" .. key .. i]
			if not name then break end
			if name:lower() == command then return key end
		end
	end
	return nil
end

function ns.SlashKeyFor(command)
	local known = type(hash_ChatTypeInfoList) == "table" and hash_ChatTypeInfoList[command:upper()]
	if known and SlashCmdList[known] then return known end
	local key = scanSlashList(SlashCmdList, command)
	if key then return key end
	local meta = getmetatable(SlashCmdList)
	if meta and type(meta.__index) == "table" then
		return scanSlashList(meta.__index, command)
	end
	return nil
end

local hookedSlash = {}

local function hookSlash(command, handler)
	local key = ns.SlashKeyFor(command)
	if not key or key == "WAYWARD" or key == "WAYWARDWAY" then return nil end
	if not hookedSlash[key] then
		hooksecurefunc(SlashCmdList, key, handler)
		hookedSlash[key] = command
	end
	return key
end

local function onWay(text)
	local result = ns.Parse(text)
	if result.kind == "point" then
		ns.CatchPoint(result, "way")
	end
end

local function onWayback(text)
	local point = ns.PlayerPoint()
	if point then
		text = strtrim(text or "")
		point.title = text ~= "" and text or nil
		ns.CatchPoint(point, "wayb")
	end
end

-- /way when no addon provides one: set a Blizzard map pin and catch it.
local function ownWay(text)
	local result = ns.Parse(text)
	if result.kind ~= "point" then
		ns.Print((ns.ParseErrorText(result):gsub("/ww", "/way")))
		return
	end
	local ok, reason = ns.Go(result)
	if not ok then ns.Print(reason) end
	ns.CatchPoint(result, "way")
end

-- Without TomTom, follow whichever addon answers /way. Addons register their
-- commands at different times, so this runs more than once. On the last
-- pass, if nothing has claimed /way, Wayward takes it.
local function hookWayCommands(lastPass)
	if realTomTom() then return end

	-- A TomTom stand-in (like Waypoint Tracker's) passes other addons' waypoints on.
	if type(TomTom) == "table" and type(TomTom.AddWaypoint) == "function" and not ns.standInHooked then
		ns.standInHooked = true
		hooksecurefunc(TomTom, "AddWaypoint", function(_, map, x, y, opts)
			opts = opts or {}
			if opts.from == "Wayward" then return end
			ns.CatchPoint({ map = map, x = x, y = y, title = opts.title, via = opts.from }, "addon")
		end)
	end

	hookSlash("/wayb", onWayback)
	local way = hookSlash("/way", onWay)
	if way then
		captureMode = ("the /way command (%s)"):format(way)
	elseif lastPass then
		SLASH_WAYWARDWAY1 = "/way"
		SlashCmdList.WAYWARDWAY = ownWay
		captureMode = "Wayward's own /way"
	else
		captureMode = "no /way command found"
	end
end

local function onUserWaypoint()
	if GetTime() < ignorePinsUntil or not C_Map.HasUserWaypoint() then return end
	local pin = C_Map.GetUserWaypoint()
	if not pin or not pin.uiMapID or not pin.position then return end
	local x, y = pin.position.x, pin.position.y
	if not x or not y then return end
	ns.CatchPoint({ map = pin.uiMapID, x = x, y = y, zone = ns.ZoneName(pin.uiMapID) }, "pin")
end

ns.OnLoad(function()
	-- Quiet until TomTom (or the game, for map pins) has restored waypoints.
	ns.quiet = true
	-- TomTom is an optional dependency, so it has loaded by now if installed.
	if realTomTom() then listenToTomTom() end
end)

ns.OnLogin(function()
	ns.PruneInbox()
	hookWayCommands()
	C_Timer.After(3, function() hookWayCommands(true) end)
	C_Timer.After(QUIET_SECONDS, ns.EndQuiet)
	local events = CreateFrame("Frame")
	events:RegisterEvent("USER_WAYPOINT_UPDATED")
	events:SetScript("OnEvent", onUserWaypoint)
end)

function ns.CaptureName()
	return captureMode .. (ns.db.catchPins and ", map pins" or "")
end

function ns.ProviderName()
	if realTomTom() then
		return "TomTom " .. (C_AddOns.GetAddOnMetadata("TomTom", "Version") or "")
	elseif type(TomTom) == "table" and TomTom.AddWaypoint then
		return "TomTom stand-in" .. (TomTom.isWaypointTrackerBridge and " (Waypoint Tracker)" or "")
	end
	return "Blizzard map pin"
end

local function hasTomTom()
	return type(TomTom) == "table" and type(TomTom.AddWaypoint) == "function"
end

-- Sets a waypoint to an entry. Returns true, or false and a reason.
function ns.Go(entry)
	ignorePinsUntil = GetTime() + OWN_PIN_SECONDS
	if hasTomTom() then
		local ok = pcall(TomTom.AddWaypoint, TomTom, entry.map, entry.x, entry.y, {
			title = entry.title or ns.Describe(entry),
			from = "Wayward",
			minimap = true,
			world = true,
			crazy = true,
		})
		if ok then
			entry.visited = time()
			return true
		end
	end
	if C_Map.CanSetUserWaypointOnMap and not C_Map.CanSetUserWaypointOnMap(entry.map) then
		return false, "The map can't hold a waypoint there. Install TomTom for waypoints anywhere."
	end
	local ok = pcall(function()
		C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(entry.map, entry.x, entry.y))
		if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
			C_SuperTrack.SetSuperTrackedUserWaypoint(true)
		end
	end)
	if not ok then
		return false, "Couldn't set the waypoint."
	end
	entry.visited = time()
	return true
end

-- Puts an entry's /way line in the chat box.
function ns.LinkInChat(entry)
	local text = ns.WayString(entry)
	if ChatFrameUtil and ChatFrameUtil.InsertLink and ChatFrameUtil.InsertLink(text) then return end
	if ChatFrameUtil and ChatFrameUtil.OpenChat then
		ChatFrameUtil.OpenChat(text)
	elseif ChatFrame_OpenChat then
		ChatFrame_OpenChat(text)
	end
end

-- Sets a waypoint to every entry, for TomTom to lead you through: its arrow
-- points at the closest one, and at the next closest when you arrive.
-- Returns how many were set, or 0 and a reason.
ns.ROUTE_LIMIT = 100
function ns.SetRoute(entries)
	if #entries == 0 then return 0, "Nothing to set." end
	if not hasTomTom() then
		return 0, "Setting several waypoints at once needs TomTom. Blizzard's map holds one pin."
	end
	if #entries > ns.ROUTE_LIMIT then
		return 0, ("That's more than %d waypoints. Filter the list down first."):format(ns.ROUTE_LIMIT)
	end
	local n = 0
	for _, entry in ipairs(entries) do
		if ns.Go(entry) then n = n + 1 end
	end
	if type(TomTom.SetClosestWaypoint) == "function" then
		pcall(TomTom.SetClosestWaypoint, TomTom)
	end
	return n
end
