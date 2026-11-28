-- Wayward: catches the waypoints you set with /way into an inbox, so saving
-- them to a waypoint book is one click instead of typing them in again.

local ADDON_NAME, ns = ...

ns.COLOR = "ffe0b45a"

local DB_VERSION = 1
local DEFAULTS = {
	inbox = {}, -- Waypoints caught from /way and friends, keyed by ns.Key().
	book = {}, -- Saved waypoints, keyed the same way.
	dismissed = {}, -- Key -> time, so a waypoint TomTom restores at login stays dismissed.
	-- Catching
	catchWay = true,
	catchWayback = true,
	catchPins = true,
	catchAddons = false,
	skipSaved = true, -- Don't queue a waypoint that is already in the book.
	mergeNearby = true, -- A waypoint a few yards from a known one counts as the same spot.
	inboxLimit = 300,
	inboxMaxDays = 0, -- Clear inbox waypoints not set again in this many days. 0 keeps them.
	announce = false, -- Print a chat line for each new inbox waypoint.
	-- /ww
	wwSetsWaypoint = true,
	-- World map
	mapPins = true, -- Show the book on the world map.
	mapInboxPins = false, -- Show the inbox on the world map.
	mapButton = true, -- A Wayward button on the world map.
	-- Window
	tooltips = true,
	tab = "inbox",
	filters = {}, -- Per tab: zone, sources, age, character, tag, icon, sort, grouping.
	collapsed = {}, -- Zone name -> true for collapsed groups in the book.
	window = nil, -- Saved position.
	unseen = 0, -- Inbox waypoints caught since the inbox was last viewed.
}

local loadCallbacks, loginCallbacks = {}, {}
function ns.OnLoad(fn) loadCallbacks[#loadCallbacks + 1] = fn end
function ns.OnLogin(fn) loginCallbacks[#loginCallbacks + 1] = fn end

function ns.Print(message)
	print("|c" .. ns.COLOR .. "Wayward|r " .. message)
end

function ns.Version()
	local version = C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version")
	-- Split the token so the packager only substitutes it in the TOC.
	if not version or version == "@project" .. "-version@" then
		return "dev"
	end
	return version
end

local function copy(value)
	if type(value) ~= "table" then return value end
	local out = {}
	for k, v in pairs(value) do out[k] = copy(v) end
	return out
end

function ns.Migrate(db)
	for key, value in pairs(DEFAULTS) do
		if db[key] == nil then
			db[key] = copy(value)
		end
	end
	db.version = DB_VERSION
	return db
end

-- Something in the inbox or book changed. The window and the world map
-- redraw once per frame at most, however many changes arrive.
local changePending
function ns.Changed()
	if changePending then return end
	changePending = true
	C_Timer.After(0, function()
		changePending = false
		if ns.Refresh then ns.Refresh() end
		if ns.RefreshMap then ns.RefreshMap() end
	end)
end

function ns.PlayerName()
	local name, realm = UnitFullName("player")
	if not name then return nil end
	if realm and realm ~= "" then
		return name .. "-" .. realm
	end
	return name
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function(self, event, name)
	if event == "ADDON_LOADED" then
		if name ~= ADDON_NAME then return end
		self:UnregisterEvent("ADDON_LOADED")
		WaywardDB = ns.Migrate(WaywardDB or {})
		ns.db = WaywardDB
		for _, fn in ipairs(loadCallbacks) do fn() end
	elseif event == "PLAYER_LOGIN" then
		self:UnregisterEvent("PLAYER_LOGIN")
		for _, fn in ipairs(loginCallbacks) do fn() end
	end
end)

local function count(list)
	local n = 0
	for _ in pairs(list) do n = n + 1 end
	return n
end

local function printStatus()
	local version, build, _, interface = GetBuildInfo()
	ns.Print(("%s on client %s (%s), interface %s"):format(ns.Version(), version, build, interface))
	print(("  waypoints: %s"):format(ns.ProviderName and ns.ProviderName() or "?"))
	print(("  catching: %s"):format(ns.CaptureName and ns.CaptureName() or "?"))
	print(("  inbox=%d book=%d dismissed=%d limit=%d"):format(count(ns.db.inbox), count(ns.db.book),
		count(ns.db.dismissed), ns.db.inboxLimit))
	print(("  /way=%s /wayb=%s pins=%s addons=%s skipSaved=%s"):format(tostring(ns.db.catchWay),
		tostring(ns.db.catchWayback), tostring(ns.db.catchPins), tostring(ns.db.catchAddons),
		tostring(ns.db.skipSaved)))
	local here = ns.PlayerPoint and ns.PlayerPoint()
	if here then
		print(("  here: map=%d %s"):format(here.map, ns.FormatCoords(here.x, here.y)))
	end
	if ns.ZoneCount then
		print(("  zones indexed: %d"):format(ns.ZoneCount()))
	end
end

local function printHelp()
	ns.Print("Commands:")
	print("  /ww - open or close Wayward")
	print("  /ww [zone] x y [title] - set a waypoint like /way and save it to your book")
	print("  /ww here [title] - save where you're standing")
	print("  /ww inbox | book - open a tab")
	print("  /ww import [string] - import a Wayward string or /way lines (no string opens a window to paste into)")
	print("  /ww export - copy your book as a Wayward string, with notes, tags and icons")
	print("  /ww undo - undo the last dismiss, delete, save or import")
	print("  /ww options | status | help")
end

-- Addon compartment (the addons button by the minimap).
function Wayward_OnCompartmentClick(_, mouseButton)
	if mouseButton == "RightButton" then
		ns.OpenOptions()
	else
		ns.ToggleWindow()
	end
end

function Wayward_OnCompartmentEnter(_, button)
	GameTooltip:SetOwner(button, "ANCHOR_LEFT")
	GameTooltip:SetText("Wayward")
	local inbox = count(ns.db.inbox)
	GameTooltip:AddLine(("%d in your inbox, %d in your book"):format(inbox, count(ns.db.book)), 1, 1, 1)
	GameTooltip:AddDoubleLine("Left-click", "Open Wayward", 1, 0.82, 0, 1, 1, 1)
	GameTooltip:AddDoubleLine("Right-click", "Options", 1, 0.82, 0, 1, 1, 1)
	GameTooltip:Show()
end

function Wayward_OnCompartmentLeave()
	GameTooltip:Hide()
end

-- /way subcommands that belong to TomTom; /ww hands them over so it can
-- stand in for /way.
local WAY_SUBCOMMANDS = { list = true, ["local"] = true, arrow = true, block = true, reset = true }

function ns.SlashCommand(input)
	input = strtrim(input or "")
	local word, rest = input:match("^(%S+)%s*(.-)$")
	word = word and word:lower() or ""

	if word == "" then
		ns.ToggleWindow()
	elseif word == "inbox" or word == "book" then
		ns.ShowWindow(word)
	elseif word == "options" or word == "config" then
		ns.OpenOptions()
	elseif word == "status" then
		printStatus()
	elseif word == "help" then
		printHelp()
	elseif word == "undo" then
		local label = ns.Undo()
		ns.Print(label and ("Undone: %s."):format(label) or "Nothing to undo.")
	elseif word == "import" then
		if rest == "" then
			ns.OpenImport()
		else
			-- A Wayward string is a saved book, so it goes to the book;
			-- /way lines go to the inbox like any other /way.
			local book = rest:find("!WW%d+!") ~= nil
			ns.ReportImport(ns.Import(rest, { book = book }), book, #input >= 250)
		end
	elseif word == "export" then
		local list = {}
		for _, entry in pairs(ns.db.book) do list[#list + 1] = entry end
		if #list == 0 then
			ns.Print("Your book is empty.")
		else
			ns.OpenExport(list)
		end
	elseif word == "here" then
		local point = ns.PlayerPoint()
		if not point then
			ns.Print("Can't read your position here.")
			return
		end
		point.title = rest ~= "" and rest or nil
		local entry = ns.SaveToBook(point, "here")
		ns.Print(("Saved %s to your book."):format(ns.Describe(entry)))
	elseif WAY_SUBCOMMANDS[word] then
		local way = SlashCmdList.TOMTOM_WAY
		if way then
			way(input)
		else
			ns.Print(("/ww %s needs TomTom."):format(word))
		end
	else
		local result = ns.Parse(input)
		if result.kind == "point" then
			local entry = ns.SaveToBook(result, "ww")
			ns.Print(("Saved %s to your book."):format(ns.Describe(entry)))
			if ns.db.wwSetsWaypoint then
				local ok, reason = ns.Go(entry)
				if not ok then ns.Print(reason) end
			end
		else
			ns.PrintParseError(result)
		end
	end
end

SLASH_WAYWARD1 = "/ww"
SLASH_WAYWARD2 = "/wayward"
SlashCmdList.WAYWARD = function(input) ns.SlashCommand(input) end
