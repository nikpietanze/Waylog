-- Behavior tests against the fake client in wowmock.lua.
-- Usage: lua5.1 tests/test_wayward.lua [repo root]
local root = arg[1] or "."
package.path = root .. "/tests/?.lua;" .. package.path
local mock = require("wowmock")
local realPrint = print

local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	_G.print = realPrint
	if ok then
		passed = passed + 1
		print("  ok   " .. name)
	else
		failed = failed + 1
		print("  FAIL " .. name .. "\n       " .. tostring(err))
	end
end

local function eq(actual, expected, msg)
	if actual ~= expected then
		error((msg and (msg .. ": ") or "") .. "expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
	end
end

local function near(actual, expected, msg)
	if type(actual) ~= "number" or math.abs(actual - expected) > 1e-9 then
		error((msg and (msg .. ": ") or "") .. "expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
	end
end

local function count(list)
	local n = 0
	for _ in pairs(list) do n = n + 1 end
	return n
end

local function only(list)
	assert(count(list) == 1, "expected exactly one entry, got " .. count(list))
	local _, entry = next(list)
	return entry
end

local function printedMatch(W, pattern)
	for _, line in ipairs(W.printed) do
		if line:find(pattern) then return line end
	end
	return nil
end

local function fresh(opts, saved)
	local W = mock.install(root, saved, opts)
	W.ns.ResetZoneIndex()
	return W
end

-- TomTom has finished restoring its waypoints.
local function settle(W)
	W.advance(11)
end

print("Parsing")

test("x y uses the zone you're in", function()
	local W = fresh()
	local r = W.ns.Parse("42.1 65.3")
	eq(r.kind, "point")
	eq(r.map, 1429)
	near(r.x, 0.421)
	near(r.y, 0.653)
	eq(r.title, nil)
	eq(r.zone, "Elwynn Forest")
end)

test("zone name, coordinates and a title", function()
	local W = fresh()
	local r = W.ns.Parse("Stormwind City 52.6 65.7 Trade District bank")
	eq(r.kind, "point")
	eq(r.map, 1453)
	eq(r.title, "Trade District bank")
	eq(r.zone, "Stormwind City")
end)

test("zone names ignore case, spaces and punctuation", function()
	local W = fresh()
	eq(W.ns.Parse("stormwindcity 50 50").map, 1453)
	eq(W.ns.Parse("STORMWIND city 50 50").map, 1453)
	eq(W.ns.Parse("Swamp-of-Sorrows 50 50").map, 1435)
end)

test("part of a zone name is enough when it's unique", function()
	local W = fresh()
	eq(W.ns.Parse("Elwynn 42 65").map, 1429)
	eq(W.ns.Parse("barrens 42 65").map, 1413)
end)

test("#mapID", function()
	local W = fresh()
	local r = W.ns.Parse("#1411 52 43 Razor Hill")
	eq(r.map, 1411)
	eq(r.zone, "Durotar")
	eq(r.title, "Razor Hill")
	eq(W.ns.Parse("#99999 1 2").reason, "nomap")
end)

test("coordinate separators TomTom reads", function()
	local W = fresh()
	for _, text in ipairs({ "12.3 45.6", "12,3 45,6", "12.3, 45.6", "12.3,45.6" }) do
		local r = W.ns.Parse(text)
		eq(r.kind, "point", text)
		near(r.x, 0.123, text)
		near(r.y, 0.456, text)
	end
	local r = W.ns.Parse("12, 45")
	near(r.x, 0.12)
	near(r.y, 0.45)
end)

test("a single number isn't a waypoint", function()
	local W = fresh()
	eq(W.ns.Parse("12,45").reason, "usage")
	eq(W.ns.Parse("Elwynn Forest").reason, "usage")
	eq(W.ns.Parse("").reason, "usage")
end)

test("numbers in the title stay in the title", function()
	local W = fresh()
	local r = W.ns.Parse("Westfall 56 47 Sentinel Hill box 3")
	eq(r.map, 1436)
	eq(r.title, "Sentinel Hill box 3")
end)

test("coordinates outside 0 to 100", function()
	local W = fresh()
	eq(W.ns.Parse("150 20").reason, "range")
	eq(W.ns.Parse("Elwynn -1 20").reason, "range")
end)

test("unknown and vague zone names", function()
	local W = fresh()
	local r = W.ns.Parse("Nowhere 10 10")
	eq(r.reason, "notfound")
	eq(W.ns.ParseErrorText(r), "No zone called \"Nowhere\".")
	eq(W.ns.Parse("r 10 10").reason, "toomany")
end)

test("a zone beats a sub-map with the same name", function()
	local W = fresh()
	eq(W.ns.Parse("Orgrimmar 50 50").map, 1454)
end)

test("two zones with one name ask which one", function()
	local W = fresh()
	local r = W.ns.Parse("Dalaran 50 50")
	eq(r.reason, "ambiguous")
	eq(W.ns.ParseErrorText(r), "Which \"Dalaran\"? Dalaran:Alterac Mountains, Dalaran:Eastern Kingdoms")
	eq(W.ns.Parse("Dalaran:Alterac Mountains 50 50").map, 2001)
	eq(W.ns.Parse("dalaran:eastern 50 50").map, nil) -- Parent must match in full.
end)

test("dungeons aren't zones", function()
	local W = fresh()
	eq(W.ns.Parse("Ragefire Chasm 50 50").reason, "notfound")
end)

test("a fallback zone for input without one", function()
	local W = fresh()
	local r = W.ns.Parse("10 20 Chest", 1431)
	eq(r.map, 1431)
	eq(r.zone, "Duskwood")
	eq(r.zoneGiven, false)
	eq(W.ns.Parse("Westfall 10 20", 1431).zoneGiven, true)
	eq(W.ns.Parse("10 20").map, 1429)
end)

test("no current zone", function()
	local W = fresh()
	W.map = nil
	eq(W.ns.Parse("50 50").reason, "nowhere")
end)

test("/way lines round-trip", function()
	local W = fresh()
	local entry = { map = 1453, x = 0.526, y = 0.657, zone = "Stormwind City", title = "Bank" }
	eq(W.ns.WayString(entry), "/way Stormwind City 52.6 65.7 Bank")
	local back = W.ns.Parse((W.ns.WayString(entry):gsub("^/way ", "")))
	eq(back.map, 1453)
	eq(back.title, "Bank")
	-- A name that leads elsewhere falls back to the map ID.
	eq(W.ns.WayString({ map = 1700, x = 0.5, y = 0.5, zone = "Orgrimmar" }), "/way #1700 50.0 50.0")
	eq(W.ns.WayString({ map = 2001, x = 0.5, y = 0.5, zone = "Dalaran" }), "/way #2001 50.0 50.0")
end)

print("Catching with TomTom")

test("/way lands in the inbox", function()
	local W = fresh({ tomtom = true })
	settle(W)
	W.tomtomWay(1429, 0.421, 0.653, "Goldshire inn")
	local entry = only(W.db.inbox)
	eq(entry.title, "Goldshire inn")
	eq(entry.zone, "Elwynn Forest")
	eq(entry.source, "way")
	eq(entry.char, "Aldric-Doomhowl")
	eq(entry.count, 1)
	eq(W.db.unseen, 1)
end)

test("the same spot again counts instead of duplicating", function()
	local W = fresh({ tomtom = true })
	settle(W)
	W.tomtomWay(1429, 0.421, 0.653)
	W.advance(60)
	W.tomtomWay(1429, 0.4212, 0.6528, "Inn")
	local entry = only(W.db.inbox)
	eq(entry.count, 2)
	eq(entry.title, "Inn")
	eq(entry.seen, W.now)
end)

test("TomTom's default title doesn't count as a title", function()
	local W = fresh({ tomtom = true })
	settle(W)
	W.tomtomWay(1429, 0.5, 0.5, "TomTom waypoint")
	eq(only(W.db.inbox).title, nil)
end)

test("/wayb and other addons", function()
	local W = fresh({ tomtom = true })
	settle(W)
	TomTom:AddWaypoint(1429, 0.1, 0.1, { title = "Here", from = "TomTom/wayb" })
	TomTom:AddWaypoint(1429, 0.2, 0.2, { title = "Quest", from = "SomeGuide" })
	eq(only(W.db.inbox).source, "wayb")
	W.db.catchAddons = true
	TomTom:AddWaypoint(1429, 0.3, 0.3, { title = "Quest", from = "SomeGuide" })
	eq(count(W.db.inbox), 2)
	eq(W.db.inbox[W.ns.Key(1429, 0.3, 0.3)].source, "addon")
	eq(W.db.inbox[W.ns.Key(1429, 0.3, 0.3)].via, "SomeGuide")
end)

test("turning a source off stops catching it", function()
	local W = fresh({ tomtom = true })
	settle(W)
	W.db.catchWay = false
	W.tomtomWay(1429, 0.5, 0.5)
	eq(count(W.db.inbox), 0)
end)

test("Wayward's own waypoints aren't caught", function()
	local W = fresh({ tomtom = true })
	settle(W)
	W.ns.SlashCommand("Westfall 56 47 Sentinel Hill")
	eq(count(W.db.inbox), 0)
	eq(#W.tomtomAdded, 1)
	eq(W.tomtomAdded[1].from, "Wayward")
end)

test("spots already in the book stay out of the inbox", function()
	local W = fresh({ tomtom = true })
	settle(W)
	W.ns.SlashCommand("Westfall 56 47 Sentinel Hill")
	W.tomtomWay(1436, 0.56, 0.47)
	eq(count(W.db.inbox), 0)
	eq(only(W.db.book).count, 2)
	W.db.skipSaved = false
	W.tomtomWay(1436, 0.56, 0.47)
	eq(count(W.db.inbox), 1)
end)

test("waypoints TomTom restores at login are imported quietly", function()
	local W = fresh({ tomtom = true })
	W.tomtomWay(1429, 0.5, 0.5, "Old one")
	local entry = only(W.db.inbox)
	eq(entry.title, "Old one")
	eq(W.db.unseen, 0)
end)

test("dismissed waypoints stay dismissed when TomTom restores them", function()
	local W = fresh({ tomtom = true })
	settle(W)
	W.tomtomWay(1429, 0.5, 0.5)
	W.ns.Dismiss(W.ns.Key(1429, 0.5, 0.5))
	eq(count(W.db.inbox), 0)

	-- Next login: TomTom restores its saved waypoints.
	local saved = W.db
	W = fresh({ tomtom = true }, saved)
	W.tomtomWay(1429, 0.5, 0.5)
	eq(count(W.db.inbox), 0)
	TomTom.fire("WaypointsReloaded")

	-- Setting it again on purpose brings it back.
	W.tomtomWay(1429, 0.5, 0.5)
	eq(count(W.db.inbox), 1)
	eq(W.db.dismissed[W.ns.Key(1429, 0.5, 0.5)], nil)
end)

test("restored waypoints don't bump counts", function()
	local W = fresh({ tomtom = true })
	settle(W)
	W.tomtomWay(1429, 0.5, 0.5)
	local saved = W.db
	W = fresh({ tomtom = true }, saved)
	W.tomtomWay(1429, 0.5, 0.5)
	eq(only(W.db.inbox).count, 1)
end)

test("the inbox keeps its newest waypoints", function()
	local W = fresh({ tomtom = true })
	settle(W)
	W.db.inboxLimit = 3
	for i = 1, 5 do
		W.advance(1)
		W.tomtomWay(1429, i / 10, 0.5)
	end
	eq(count(W.db.inbox), 3)
	eq(W.db.inbox[W.ns.Key(1429, 0.1, 0.5)], nil)
	eq(W.db.inbox[W.ns.Key(1429, 0.2, 0.5)], nil)
	assert(W.db.inbox[W.ns.Key(1429, 0.5, 0.5)])
end)

test("announce prints new waypoints", function()
	local W = fresh({ tomtom = true })
	settle(W)
	W.db.announce = true
	W.tomtomWay(1429, 0.421, 0.653, "Inn")
	assert(printedMatch(W, "Caught Inn %(Elwynn Forest 42.1, 65.3%)"), "no announcement")
end)

print("Catching without TomTom")

test("another addon's /way is followed", function()
	local W = fresh({ wayAddon = true })
	settle(W)
	W.slash("OTHERWAY", "Duskwood 73 44 Darkshire")
	eq(W.wayAddonGot[1], "Duskwood 73 44 Darkshire")
	local entry = only(W.db.inbox)
	eq(entry.map, 1431)
	eq(entry.title, "Darkshire")
	eq(entry.source, "way")
end)

test("another addon's /wayb catches where you stand", function()
	local W = fresh({ wayAddon = true })
	W.slash("OTHERWAYB", "Camp")
	local entry = only(W.db.inbox)
	eq(entry.source, "wayb")
	eq(entry.title, "Camp")
	near(entry.x, 0.42)
end)

test("/way subcommands aren't waypoints", function()
	local W = fresh({ wayAddon = true })
	W.slash("OTHERWAY", "reset all")
	eq(count(W.db.inbox), 0)
end)

test("an addon that registers /way late is still followed", function()
	local W = fresh()
	_G.SLASH_LATEWAY1 = "/way"
	SlashCmdList.LATEWAY = function() end
	W.advance(3)
	W.slash("LATEWAY", "Wetlands 10 60")
	eq(only(W.db.inbox).map, 1437)
	eq(SlashCmdList.WAYWARDWAY, nil)
	_G.SLASH_LATEWAY1 = nil
end)

test("a /way registered late is found after the chat box has run commands", function()
	local W = fresh()
	_G.SLASH_LATEWAY1 = "/way"
	SlashCmdList.LATEWAY = function() end
	W.importSlash() -- The player typed some other slash command.
	assert(rawget(SlashCmdList, "LATEWAY") == nil)
	W.advance(3)
	eq(_G.SLASH_WAYWARDWAY1, nil)
	settle(W)
	W.slash("LATEWAY", "Wetlands 10 60")
	eq(only(W.db.inbox).map, 1437)
	_G.SLASH_LATEWAY1 = nil
end)

test("with no /way at all, Wayward provides one", function()
	local W = fresh()
	eq(SlashCmdList.WAYWARDWAY, nil)
	W.advance(3)
	eq(_G.SLASH_WAYWARDWAY1, "/way")
	settle(W)
	W.slash("WAYWARDWAY", "Duskwood 73 44 Darkshire")
	eq(W.userWaypoint.uiMapID, 1431)
	local entry = only(W.db.inbox)
	eq(entry.source, "way")
	eq(entry.title, "Darkshire")
	eq(entry.count, 1)
	W.slash("WAYWARDWAY", "Nowhere 1 2")
	assert(printedMatch(W, "No zone called"))
	W.slash("WAYWARDWAY", "")
	assert(printedMatch(W, "Use /way %[zone%]"))
	W.ns.SlashCommand("status")
	assert(printedMatch(W, "Wayward's own /way"))
	_G.SLASH_WAYWARDWAY1 = nil
end)

test("a TomTom stand-in's waypoints count as other addons', not Wayward's own", function()
	local W = fresh()
	local added = {}
	_G.TomTom = { isWaypointTrackerBridge = true, AddWaypoint = function(_, map, x, y, o) added[#added + 1] = o end }
	W.advance(3)
	settle(W)
	W.db.catchAddons = true
	TomTom:AddWaypoint(1429, 0.2, 0.2, { title = "Guide", from = "SomeGuide" })
	eq(only(W.db.inbox).source, "addon")
	W.ns.Go({ map = 1429, x = 0.3, y = 0.3, zone = "Elwynn Forest" })
	eq(added[#added].from, "Wayward")
	eq(count(W.db.inbox), 1)
	_G.TomTom = nil
end)

test("map pins are caught", function()
	local W = fresh()
	settle(W)
	C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(1426, 0.3, 0.4))
	local entry = only(W.db.inbox)
	eq(entry.source, "pin")
	eq(entry.zone, "Dun Morogh")
	W.db.catchPins = false
	C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(1426, 0.6, 0.4))
	eq(count(W.db.inbox), 1)
end)

test("a /way that also drops a map pin is one waypoint from /way", function()
	local W = fresh({ wayAddon = true })
	settle(W)
	-- The /way addon sets a Blizzard pin before Wayward's hook runs.
	SlashCmdList.OTHERWAY = (function(hooked)
		return function(msg)
			C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(1431, 0.73, 0.44))
			return hooked(msg)
		end
	end)(SlashCmdList.OTHERWAY)
	W.slash("OTHERWAY", "Duskwood 73 44")
	local entry = only(W.db.inbox)
	eq(entry.source, "way")
	eq(entry.count, 1)
	-- Setting it again later does count.
	W.advance(5)
	W.slash("OTHERWAY", "Duskwood 73 44")
	eq(entry.count, 2)
end)

print("Saving")

test("/ww saves to the book and sets the waypoint", function()
	local W = fresh({ tomtom = true })
	settle(W)
	W.ns.SlashCommand("Elwynn Forest 42.1 65.3 Goldshire inn")
	local entry = only(W.db.book)
	eq(entry.title, "Goldshire inn")
	eq(entry.source, "ww")
	assert(entry.savedAt)
	eq(#W.tomtomAdded, 1)
	eq(W.tomtomAdded[1].title, "Goldshire inn")
	assert(printedMatch(W, "Saved Goldshire inn %(Elwynn Forest 42.1, 65.3%) to your book"))
end)

test("/ww without setting the waypoint", function()
	local W = fresh({ tomtom = true })
	settle(W)
	W.db.wwSetsWaypoint = false
	W.ns.SlashCommand("42 65")
	eq(count(W.db.book), 1)
	eq(#W.tomtomAdded, 0)
end)

test("/ww moves a caught waypoint into the book", function()
	local W = fresh({ tomtom = true })
	settle(W)
	W.tomtomWay(1429, 0.421, 0.653)
	W.ns.SlashCommand("Elwynn 42.1 65.3 Inn")
	eq(count(W.db.inbox), 0)
	local entry = only(W.db.book)
	eq(entry.title, "Inn")
	eq(entry.source, "way")
end)

test("/ww errors explain themselves", function()
	local W = fresh({ tomtom = true })
	W.ns.SlashCommand("Nowhere 1 2")
	assert(printedMatch(W, "No zone called"))
	W.ns.SlashCommand("Dalaran 1 2")
	assert(printedMatch(W, "Which \"Dalaran\""))
	eq(count(W.db.book), 0)
end)

test("/ww hands TomTom's subcommands to TomTom", function()
	local W = fresh({ tomtom = true })
	W.ns.SlashCommand("reset all")
	eq(W.wayAddonGot[1], "reset all")
	W = fresh()
	W.ns.SlashCommand("list")
	assert(printedMatch(W, "needs TomTom"))
end)

test("/ww here saves where you stand", function()
	local W = fresh({ tomtom = true })
	W.ns.SlashCommand("here Fishing spot")
	local entry = only(W.db.book)
	eq(entry.title, "Fishing spot")
	eq(entry.source, "here")
	eq(entry.map, 1429)
	W.x = nil
	W.ns.SlashCommand("here")
	assert(printedMatch(W, "Can't read your position"))
end)

test("without TomTom, waypoints use Blizzard's map pin", function()
	local W = fresh()
	settle(W)
	W.ns.SlashCommand("Elwynn 42 65 Inn")
	eq(W.userWaypoint.uiMapID, 1429)
	eq(W.superTracked, true)
	eq(count(W.db.inbox), 0) -- Wayward's own pin isn't caught.
	local ok, reason = W.ns.Go({ map = 1414, x = 0.5, y = 0.5 })
	eq(ok, false)
	assert(reason:find("TomTom"))
end)

test("save, edit, dismiss and delete", function()
	local W = fresh({ tomtom = true })
	settle(W)
	W.tomtomWay(1429, 0.1, 0.1, "A")
	W.tomtomWay(1429, 0.2, 0.2, "B")
	local a = W.db.inbox[W.ns.Key(1429, 0.1, 0.1)]
	W.ns.SaveToBook(a)
	eq(count(W.db.inbox), 1)
	eq(count(W.db.book), 1)
	W.ns.UpdateEntry(a, { title = "  ", note = "Vendor", tags = "shop, Shop, food ,," })
	eq(a.title, nil)
	eq(a.note, "Vendor")
	eq(#a.tags, 2)
	eq(W.ns.TagText(a), "shop, food")
	W.ns.Dismiss(W.ns.Key(1429, 0.2, 0.2))
	eq(count(W.db.inbox), 0)
	W.ns.Delete(a.key)
	eq(count(W.db.book), 0)
end)

print("Filtering")

local function seed(W)
	settle(W)
	W.tomtomWay(1429, 0.1, 0.1, "Goldshire inn") -- Elwynn, now
	W.advance(3 * 86400)
	W.map = 1436
	W.tomtomWay(1436, 0.5, 0.5, "Sentinel Hill") -- Westfall
	W.advance(10)
	C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(1431, 0.7, 0.4)) -- Duskwood pin
end

local function titles(list)
	local out = {}
	for _, e in ipairs(list) do out[#out + 1] = e.title or e.zone end
	return table.concat(out, ",")
end

test("newest first, then by zone when grouped", function()
	local W = fresh({ tomtom = true })
	seed(W)
	eq(titles(W.ns.Query("inbox")), "Duskwood,Sentinel Hill,Goldshire inn")
	W.ns.Filters("inbox").group = true
	eq(titles(W.ns.Query("inbox")), "Duskwood,Goldshire inn,Sentinel Hill")
end)

test("search matches every word, anywhere", function()
	local W = fresh({ tomtom = true })
	seed(W)
	eq(titles(W.ns.Query("inbox", "hill west")), "Sentinel Hill")
	eq(titles(W.ns.Query("inbox", "elwynn")), "Goldshire inn")
	eq(titles(W.ns.Query("inbox", "10.0")), "Goldshire inn")
	eq(titles(W.ns.Query("inbox", "nothing")), "")
end)

test("zone, source, age and character filters", function()
	local W = fresh({ tomtom = true })
	seed(W)
	local f = W.ns.Filters("inbox")
	f.zone = W.ns.HERE
	eq(titles(W.ns.Query("inbox")), "Sentinel Hill")
	f.zone = "Elwynn Forest"
	eq(titles(W.ns.Query("inbox")), "Goldshire inn")
	assert(not W.ns.IsDefaultFilters("inbox"))
	W.ns.ResetFilters("inbox")
	assert(W.ns.IsDefaultFilters("inbox"))

	f.sources.pin = true
	eq(titles(W.ns.Query("inbox")), "Sentinel Hill,Goldshire inn")
	W.ns.ResetFilters("inbox")

	f.age = "day"
	eq(titles(W.ns.Query("inbox")), "Duskwood,Sentinel Hill")
	W.ns.ResetFilters("inbox")

	W.db.inbox[W.ns.Key(1429, 0.1, 0.1)].char = "Someone-Else"
	f.char = "this"
	eq(titles(W.ns.Query("inbox")), "Duskwood,Sentinel Hill")
end)

test("book tags filter and list", function()
	local W = fresh({ tomtom = true })
	seed(W)
	for _, entry in ipairs(W.ns.Query("inbox")) do W.ns.SaveToBook(entry) end
	local inn = W.db.book[W.ns.Key(1429, 0.1, 0.1)]
	W.ns.UpdateEntry(inn, { title = "Goldshire inn", tags = "Food, rest" })
	eq(table.concat(W.ns.AllTags(), ","), "Food,rest")
	W.ns.Filters("book").tag = "food"
	eq(titles(W.ns.Query("book")), "Goldshire inn")
	eq(table.concat(W.ns.ZonesIn("book"), ","), "Duskwood,Elwynn Forest,Westfall")
end)

print("Nearby spots")

test("a waypoint a few yards from a known one is the same spot", function()
	local W = fresh({ tomtom = true })
	settle(W)
	W.tomtomWay(1429, 0.421, 0.653, "Inn")
	W.advance(60)
	W.tomtomWay(1429, 0.423, 0.654) -- About 6 yards away in a 3000-yard zone.
	local entry = only(W.db.inbox)
	eq(entry.count, 2)
	eq(entry.title, "Inn")
	W.tomtomWay(1429, 0.43, 0.653) -- 27 yards: a different spot.
	eq(count(W.db.inbox), 2)
end)

test("merging can be turned off", function()
	local W = fresh({ tomtom = true })
	settle(W)
	W.db.mergeNearby = false
	W.tomtomWay(1429, 0.421, 0.653)
	W.tomtomWay(1429, 0.423, 0.654)
	eq(count(W.db.inbox), 2)
end)

test("nearby spots merge without world positions too", function()
	local W = fresh({ tomtom = true })
	settle(W)
	W.noWorld = true
	W.tomtomWay(1429, 0.421, 0.653)
	W.tomtomWay(1429, 0.423, 0.654)
	eq(count(W.db.inbox), 1)
end)

test("a spot near a saved one stays out of the inbox, and /ww updates it", function()
	local W = fresh({ tomtom = true })
	settle(W)
	W.ns.SlashCommand("Elwynn 42.1 65.3 Inn")
	W.tomtomWay(1429, 0.422, 0.654)
	eq(count(W.db.inbox), 0)
	W.ns.SlashCommand("Elwynn 42.2 65.4 Lion's Pride Inn")
	eq(only(W.db.book).title, "Lion's Pride Inn")
end)

test("a spot near a dismissed one stays dismissed when TomTom restores it", function()
	local W = fresh({ tomtom = true })
	settle(W)
	W.tomtomWay(1429, 0.5, 0.5)
	W.ns.Dismiss(W.ns.Key(1429, 0.5, 0.5))
	local saved = W.db
	W = fresh({ tomtom = true }, saved)
	W.tomtomWay(1429, 0.501, 0.501)
	eq(count(W.db.inbox), 0)
end)

test("saving an inbox entry near a named book entry keeps the book's name", function()
	local W = fresh({ tomtom = true })
	settle(W)
	W.db.skipSaved = false
	W.ns.SlashCommand("Elwynn 42.1 65.3 Inn")
	W.tomtomWay(1429, 0.422, 0.654, "TomTom title")
	W.ns.SaveToBook(only(W.db.inbox))
	eq(only(W.db.book).title, "Inn")
	eq(count(W.db.inbox), 0)
end)

print("Undo")

test("dismiss, delete, save, tags and icons undo", function()
	local W = fresh({ tomtom = true })
	settle(W)
	W.tomtomWay(1429, 0.1, 0.1, "A")
	W.tomtomWay(1429, 0.2, 0.2, "B")
	local a = W.db.inbox[W.ns.Key(1429, 0.1, 0.1)]

	eq(W.ns.Dismiss(a.key), "dismissed A")
	eq(W.ns.Undo(), "dismissed A")
	eq(W.db.inbox[a.key], a)
	eq(W.db.dismissed[a.key], nil)

	eq(W.ns.SaveMany({ a, W.db.inbox[W.ns.Key(1429, 0.2, 0.2)] }), "saved 2 waypoints")
	eq(count(W.db.book), 2)
	W.ns.Undo()
	eq(count(W.db.book), 0)
	eq(count(W.db.inbox), 2)
	eq(W.db.inbox[a.key].savedAt, nil)

	W.ns.SaveMany({ W.db.inbox[a.key] })
	local saved = W.db.book[a.key]
	eq(W.ns.AddTags({ saved }, "food, Food, rest"), "tagged A")
	eq(W.ns.TagText(saved), "food, rest")
	W.ns.Undo()
	eq(W.ns.TagText(saved), "")
	W.ns.SetIcon({ saved }, "skull")
	eq(saved.icon, "skull")
	W.ns.Undo()
	eq(saved.icon, nil)
	W.ns.SetIcon({ saved }, "not an icon")
	eq(saved.icon, nil)

	eq(W.ns.Delete(a.key), "deleted A")
	eq(count(W.db.book), 0)
	W.ns.SlashCommand("undo")
	eq(count(W.db.book), 1)
	assert(printedMatch(W, "Undone: deleted A"))
end)

test("undo when there's nothing to undo", function()
	local W = fresh()
	eq(W.ns.Undo(), nil)
	W.ns.SlashCommand("undo")
	assert(printedMatch(W, "Nothing to undo"))
	eq(W.ns.Dismiss("1:1:1"), nil)
	eq(W.ns.DeleteMany({}), nil)
	eq(W.ns.SaveMany({}), nil)
end)

test("undoing an inbox import puts back trimmed, dismissed and updated waypoints", function()
	local W = fresh({ tomtom = true })
	settle(W)
	W.db.inboxLimit = 3
	W.tomtomWay(1429, 0.1, 0.1, "Kept")
	W.advance(1)
	W.tomtomWay(1429, 0.2, 0.2, "Gone")
	W.ns.Dismiss(W.ns.Key(1429, 0.2, 0.2))
	W.advance(1)
	W.ns.SlashCommand("Westfall 50 50 Saved")
	W.advance(5)
	W.ns.Import(table.concat({
		"/way Elwynn 20 20",
		"/way Elwynn 30 30",
		"/way Elwynn 40 40",
		"/way Westfall 50 50",
	}, "\n"))
	eq(count(W.db.inbox), 3)
	eq(W.db.inbox[W.ns.Key(1429, 0.1, 0.1)], nil) -- Trimmed: the oldest.
	eq(W.db.dismissed[W.ns.Key(1429, 0.2, 0.2)], nil) -- Set again.
	eq(W.db.book[W.ns.Key(1436, 0.5, 0.5)].count, 2)
	W.ns.Undo()
	eq(only(W.db.inbox).title, "Kept")
	assert(W.db.dismissed[W.ns.Key(1429, 0.2, 0.2)], "dismissed again")
	eq(W.db.book[W.ns.Key(1436, 0.5, 0.5)].count, 1)

	W.advance(5)
	W.ns.Import("/way Elwynn 10 10 Renamed")
	eq(only(W.db.inbox).title, "Renamed")
	eq(only(W.db.inbox).count, 2)
	W.ns.Undo()
	eq(only(W.db.inbox).title, "Kept")
	eq(only(W.db.inbox).count, 1)
end)

test("older undos still work after an undo puts an entry back", function()
	local W = fresh({ tomtom = true })
	settle(W)
	W.db.skipSaved = false
	W.ns.SlashCommand("Elwynn 42.1 65.3 Inn")
	local inn = only(W.db.book)
	W.ns.SetIcon({ inn }, "skull")
	W.tomtomWay(1429, 0.421, 0.653)
	W.ns.SaveMany({ only(W.db.inbox) })
	W.ns.Undo() -- The save.
	eq(only(W.db.book), inn) -- The same table, not a copy.
	W.ns.Undo() -- The icon.
	eq(inn.icon, nil)
end)

print("Old inbox waypoints")

test("inbox waypoints not set again in N days clear and stay dismissed", function()
	local W = fresh({ tomtom = true })
	settle(W)
	W.tomtomWay(1429, 0.1, 0.1, "Old")
	W.advance(10 * 86400)
	W.tomtomWay(1429, 0.2, 0.2, "New")
	eq(W.ns.PruneInbox(), 0) -- Off by default.
	W.db.inboxMaxDays = 7
	eq(W.ns.PruneInbox(), 1)
	eq(only(W.db.inbox).title, "New")
	assert(W.db.dismissed[W.ns.Key(1429, 0.1, 0.1)])
end)

print("Search and sort")

test("search fields: tag, zone, from, note, icon, near, exclusions and phrases", function()
	local W = fresh({ tomtom = true })
	seed(W)
	for _, entry in ipairs(W.ns.Query("inbox")) do W.ns.SaveToBook(entry) end
	local inn = W.db.book[W.ns.Key(1429, 0.1, 0.1)]
	W.ns.UpdateEntry(inn, { title = "Goldshire inn", note = "Ask for the stew", tags = "Food, rest", icon = "inn" })
	eq(titles(W.ns.Query("book", "tag:food")), "Goldshire inn")
	eq(titles(W.ns.Query("book", "#res")), "Goldshire inn")
	eq(titles(W.ns.Query("book", "zone:west")), "Sentinel Hill")
	eq(titles(W.ns.Query("book", "from:pin")), "Duskwood")
	eq(titles(W.ns.Query("book", "from:map")), "Duskwood")
	eq(titles(W.ns.Query("book", "note:stew")), "Goldshire inn")
	eq(titles(W.ns.Query("book", "icon:inn")), "Goldshire inn")
	eq(titles(W.ns.Query("book", "-elwynn -duskwood")), "Sentinel Hill")
	eq(titles(W.ns.Query("book", "\"sentinel hill\"")), "Sentinel Hill")
	eq(titles(W.ns.Query("book", "\"hill sentinel\"")), "")
	eq(titles(W.ns.Query("book", "tag:")), "Duskwood,Goldshire inn,Sentinel Hill")
	-- The player is in Westfall at 42, 65: Sentinel Hill is 510 yards off.
	eq(titles(W.ns.Query("book", "near")), "")
	eq(titles(W.ns.Query("book", "near:600")), "Sentinel Hill")
	eq(titles(W.ns.Query("book", "near:100")), "")
	eq(titles(W.ns.Query("book", "-5")), "") -- A negative number is a word, not an exclusion.
end)

test("sort by name, nearest and most used", function()
	local W = fresh({ tomtom = true })
	settle(W)
	W.map, W.x, W.y = 1429, 0.5, 0.5
	W.tomtomWay(1429, 0.9, 0.9, "b far")
	W.advance(1)
	W.tomtomWay(1429, 0.55, 0.5, "c close")
	W.advance(1)
	W.tomtomWay(1436, 0.5, 0.5, "a other zone")
	W.advance(5)
	W.tomtomWay(1429, 0.9, 0.9)
	local f = W.ns.Filters("inbox")
	eq(f.sort, "recent")
	f.sort = "name"
	eq(titles(W.ns.Query("inbox")), "a other zone,b far,c close")
	f.sort = "near"
	eq(titles(W.ns.Query("inbox")), "c close,b far,a other zone")
	f.sort = "used"
	eq(titles(W.ns.Query("inbox")), "b far,a other zone,c close")
	f.group, f.sort = true, "near"
	eq(titles(W.ns.Query("inbox")), "c close,b far,a other zone") -- The nearest zone first.
	f.sort = "name"
	eq(titles(W.ns.Query("inbox")), "b far,c close,a other zone") -- Zones by name: Elwynn, Westfall.
	eq(W.ns.Filters("book").sort, "name")
	eq(W.ns.SortLabel("book", "recent"), "Last saved")
end)

test("active filters list what's on and clear one at a time", function()
	local W = fresh({ tomtom = true })
	local f = W.ns.Filters("book")
	eq(#W.ns.ActiveFilters("book"), 0)
	f.zone, f.age, f.char, f.tag, f.icon = W.ns.HERE, "day", "this", "food", "herb"
	f.sources.pin = true
	local labels = {}
	for _, a in ipairs(W.ns.ActiveFilters("book")) do labels[#labels + 1] = a.label end
	eq(table.concat(labels, ","), "Current zone,No Map pins,Last 24 hours,Only Aldric,Tag: food,Icon: Herb")
	f.sources.way = true
	eq(W.ns.ActiveFilters("book")[2].label, "2 sources hidden")
	W.ns.ActiveFilters("book")[1].clear()
	eq(f.zone, W.ns.ALL)
	eq(#W.ns.ActiveFilters("inbox"), 0)
	f.sort, f.group = "near", false
	W.ns.ResetFilters("book")
	assert(W.ns.IsDefaultFilters("book"))
	eq(f.sort, "near") -- Sorting isn't a filter.
end)

print("Distances")

test("distances, formatting and map positions", function()
	local W = fresh()
	local here = W.ns.Here()
	eq(here.map, 1429)
	near(W.ns.Distance({ map = 1429, x = 0.42, y = 0.75 }, here), 300)
	near(W.ns.Distance({ map = 1436, x = 0.42, y = 0.65 }, here), 70000) -- Westfall, same continent.
	eq(W.ns.Distance({ map = 1411, x = 0.5, y = 0.5 }, here), nil) -- Durotar is on Kalimdor.
	eq(W.ns.Distance({ map = 1429, x = 0.5, y = 0.5 }, nil), nil)
	eq(W.ns.FormatDistance(299.6), "300 yd")
	eq(W.ns.FormatDistance(70000), "70k yd")
	eq(W.ns.FormatDistance(nil), nil)
	local x, y = W.ns.PositionOnMap({ map = 1429, x = 0.5, y = 0.5 }, 1415)
	near(x, (29 * 10000 + 1500) / 1000000)
	near(y, (5000 + 1500) / 1000000)
	eq(W.ns.PositionOnMap({ map = 1429, x = 0.5, y = 0.5 }, 1414), nil)
	eq(W.ns.PositionOnMap({ map = 1429, x = 0.5, y = 0.5 }, 1429), 0.5)
	W.x = nil
	eq(W.ns.Here(), nil)
end)

print("Import and export")

test("pasted lines split into /way inputs", function()
	local W = fresh()
	local parts = W.ns.SplitWayLines(table.concat({
		"/way Elwynn Forest 42.1 65.3 Inn",
		"",
		"-- a comment",
		"1. Chest /way 10 20 Chest /way 30 40",
		"Westfall 56 47 Hill",
		"/WAY #1431 73 44",
		"see http://example.com/way/1 /tway 5 5",
	}, "\r\n"))
	local out = {}
	for _, p in ipairs(parts) do out[#out + 1] = p.line .. "=" .. p.text end
	eq(table.concat(out, "|"),
		"1=Elwynn Forest 42.1 65.3 Inn|4=10 20 Chest|4=30 40|5=Westfall 56 47 Hill|6=#1431 73 44|7=5 5")
end)

test("import into the inbox: zones carry down, failures are reported", function()
	local W = fresh({ tomtom = true })
	settle(W)
	W.map = 1436 -- Standing in Westfall.
	local r = W.ns.Import(table.concat({
		"/way 10 10 Uses where you are",
		"/way Duskwood 73 44 Darkshire",
		"/way 20 20 Also Duskwood",
		"/way Nowhere 1 2",
		"/way 120 5",
	}, "\n"))
	eq(r.added, 3)
	eq(r.updated, 0)
	eq(#r.failed, 2)
	eq(r.failed[1].line, 4)
	eq(r.failed[1].reason, "No zone called \"Nowhere\".")
	eq(W.db.inbox[W.ns.Key(1436, 0.1, 0.1)].title, "Uses where you are")
	eq(W.db.inbox[W.ns.Key(1431, 0.2, 0.2)].title, "Also Duskwood")
	eq(W.db.inbox[W.ns.Key(1431, 0.2, 0.2)].source, "import")
	W.db.announce = true
	local again = W.ns.Import("/way Duskwood 20 20")
	eq(again.added, 0)
	eq(again.updated, 1)
	eq(printedMatch(W, "Caught"), nil) -- Imports don't announce.
	eq(W.ns.Undo(), "imported 1 waypoint")
	eq(count(W.db.inbox), 3) -- That import added nothing, so undoing it removes nothing.
	W.ns.Undo()
	eq(count(W.db.inbox), 0)
end)

test("import into the book with tags", function()
	local W = fresh({ tomtom = true })
	settle(W)
	W.ns.SlashCommand("Duskwood 73 44 Darkshire")
	W.ns.AddTags({ only(W.db.book) }, "town")
	local r = W.ns.Import("/way Duskwood 73 44 Darkshire\n/way Duskwood 20 20 Raven Hill", { book = true, tags = "duskwood" })
	eq(r.added, 1)
	eq(r.updated, 1)
	eq(count(W.db.book), 2)
	eq(W.ns.TagText(W.db.book[W.ns.Key(1431, 0.73, 0.44)]), "town, duskwood")
	eq(W.ns.TagText(W.db.book[W.ns.Key(1431, 0.2, 0.2)]), "duskwood")
	W.ns.Undo()
	eq(count(W.db.book), 1)
	eq(W.ns.TagText(only(W.db.book)), "town")
end)

test("export writes /way lines by zone and name, and they import back", function()
	local W = fresh({ tomtom = true })
	settle(W)
	W.ns.SlashCommand("Westfall 56 47 Sentinel Hill")
	W.ns.SlashCommand("Elwynn 30 30 Mill")
	W.ns.SlashCommand("Elwynn 42.1 65.3 Inn")
	local list = {}
	for _, entry in pairs(W.db.book) do list[#list + 1] = entry end
	local text = W.ns.ExportText(list)
	eq(text, table.concat({
		"/way Elwynn Forest 42.1 65.3 Inn",
		"/way Elwynn Forest 30.0 30.0 Mill",
		"/way Westfall 56.0 47.0 Sentinel Hill",
	}, "\n"))
	local W2 = fresh({ tomtom = true })
	settle(W2)
	eq(W2.ns.Import(text, { book = true }).added, 3)
end)

test("a Wayward string carries names, notes, tags and icons", function()
	local W = fresh({ tomtom = true })
	settle(W)
	W.ns.SlashCommand("Elwynn 42.1 65.3 Goldshire inn")
	W.ns.SlashCommand("Westfall 56.04 47.11 Sentinel Hill")
	W.ns.SlashCommand("Duskwood 73 44")
	local inn = W.db.book[W.ns.Key(1429, 0.421, 0.653)]
	W.ns.UpdateEntry(inn, { title = "Lion's Pride Inn 100% \"stew\"", note = "Tabs\there,\nnew line, é ✓",
		tags = "food, rest", icon = "inn" })
	local list = {}
	for _, entry in pairs(W.db.book) do list[#list + 1] = entry end
	local text = W.ns.ExportString(list)
	assert(text:find("^!WW1![%w%+/=]+$"), text)

	local W2 = fresh({ tomtom = true })
	settle(W2)
	local r = W2.ns.Import("Here's my book: " .. text .. " enjoy", { book = true })
	eq(r.added, 3)
	eq(#r.failed, 0)
	local got = W2.db.book[W2.ns.Key(1429, 0.421, 0.653)]
	eq(got.title, "Lion's Pride Inn 100% \"stew\"")
	eq(got.note, "Tabs\there,\nnew line, é ✓")
	eq(W2.ns.TagText(got), "food, rest")
	eq(got.icon, "inn")
	eq(got.zone, "Elwynn Forest")
	eq(got.source, "import")
	local hill = W2.db.book[W2.ns.Key(1436, 0.5604, 0.4711)]
	near(hill.x, 0.5604)
	eq(W2.db.book[W2.ns.Key(1431, 0.73, 0.44)].title, nil)
end)

test("every length of Wayward string survives the trip", function()
	local W = fresh({ tomtom = true })
	settle(W)
	for n = 1, 5 do
		local entry = { map = 1429, x = 0.5, y = 0.5, title = ("x"):rep(n), key = "k" }
		local points = W.ns.ReadWaywardString(1, W.ns.ExportString({ entry }):match("^!WW1!(.*)$"))
		eq(points[1].title, entry.title)
	end
end)

test("importing a Wayward string fills in, never overwrites", function()
	local W = fresh({ tomtom = true })
	settle(W)
	W.ns.SlashCommand("Elwynn 42.1 65.3 Goldshire inn")
	local mine = only(W.db.book)
	W.ns.UpdateEntry(mine, { title = "My name", note = "My note", tags = "mine", icon = "star" })
	local theirs = { map = 1429, x = 0.421, y = 0.653, key = "k", title = "Their name", note = "Their note",
		tags = { "theirs" }, icon = "skull" }
	local r = W.ns.Import(W.ns.ExportString({ theirs }), { book = true })
	eq(r.updated, 1)
	eq(mine.title, "My name")
	eq(mine.note, "My note")
	eq(mine.icon, "star")
	eq(W.ns.TagText(mine), "mine, theirs")
	W.ns.Undo()
	eq(W.ns.TagText(mine), "mine")

	-- Into the inbox, a new waypoint keeps everything; saving it keeps it too.
	local r2 = W.ns.Import(W.ns.ExportString({ { map = 1436, x = 0.5, y = 0.5, key = "k", title = "Hill",
		note = "Note", tags = { "a" }, icon = "rare" } }))
	eq(r2.added, 1)
	local entry = only(W.db.inbox)
	eq(entry.note, "Note")
	eq(entry.icon, "rare")
	W.ns.SaveToBook(entry)
	eq(W.db.book[entry.key].icon, "rare")
end)

test("broken, newer and mixed pastes", function()
	local W = fresh({ tomtom = true })
	settle(W)
	local good = W.ns.ExportString({ { map = 1429, x = 0.1, y = 0.1, key = "k", title = "A" } })
	local r = W.ns.Import(table.concat({
		good:sub(1, #good - 3), -- Cut short.
		"!WW9!AAAA",
		"!WW1!$$$$",
		good,
		"/way Westfall 56 47 Hill",
	}, "\n"))
	eq(r.added, 2)
	eq(#r.failed, 3)
	eq(r.failed[1].line, 1)
	assert(r.failed[1].reason:find("Copy all of it"), r.failed[1].reason)
	assert(r.failed[2].reason:find("newer Wayward"))
	eq(r.failed[3].line, 3)
	-- An icon this version doesn't know is dropped, not kept.
	local odd = W.ns.ExportString({ { map = 1429, x = 0.3, y = 0.3, key = "k", icon = "dragon" } })
	eq(W.ns.ReadWaywardString(1, odd:match("^!WW1!(.*)$"))[1].icon, nil)
end)

test("/ww import with a string imports it straight away", function()
	local W = fresh({ tomtom = true })
	settle(W)
	local text = W.ns.ExportString({ { map = 1436, x = 0.5, y = 0.5, key = "k", title = "Hill", note = "N" } })
	W.ns.SlashCommand("import " .. text)
	eq(W.db.book[W.ns.Key(1436, 0.5, 0.5)].note, "N")
	assert(printedMatch(W, "Imported into your book: 1 new%. /ww undo takes it back%."))
	W.ns.SlashCommand("import /way Duskwood 73 44 Darkshire")
	eq(only(W.db.inbox).title, "Darkshire")
	assert(printedMatch(W, "Imported into your inbox: 1 new"))

	-- The chat box cut a long string short.
	local long = W.ns.ExportString({ { map = 1429, x = 0.1, y = 0.1, key = "k", note = ("x"):rep(400) } })
	W.ns.SlashCommand("import " .. long:sub(1, 250))
	assert(printedMatch(W, "Copy all of it"))
	assert(printedMatch(W, "chat box stops at 255 characters"))
end)

test("/ww export and import open the dialog", function()
	local W = fresh()
	local opened
	W.ns.OpenExport = function(list) opened = #list end
	W.ns.OpenImport = function() opened = "import" end
	W.ns.SlashCommand("export")
	assert(printedMatch(W, "Your book is empty"))
	W.ns.SlashCommand("Elwynn 42 65 Inn")
	W.ns.SlashCommand("export")
	eq(opened, 1)
	W.ns.SlashCommand("import")
	eq(opened, "import")
end)

print("Routes")

test("a route sets every waypoint in TomTom, nearest first", function()
	local W = fresh({ tomtom = true })
	settle(W)
	local closest
	TomTom.SetClosestWaypoint = function() closest = true end
	local list = { { map = 1429, x = 0.1, y = 0.1, title = "A" }, { map = 1429, x = 0.2, y = 0.2, title = "B" } }
	eq(W.ns.SetRoute(list), 2)
	eq(#W.tomtomAdded, 2)
	eq(closest, true)
	eq(count(W.db.inbox), 0)
	local n, reason = W.ns.SetRoute({})
	eq(n, 0)
	assert(reason)
	local many = {}
	for i = 1, W.ns.ROUTE_LIMIT + 1 do many[i] = { map = 1429, x = 0.5, y = 0.5 } end
	n, reason = W.ns.SetRoute(many)
	eq(n, 0)
	assert(reason:find("more than"))
end)

test("a route needs TomTom", function()
	local W = fresh()
	settle(W)
	local n, reason = W.ns.SetRoute({ { map = 1429, x = 0.1, y = 0.1 } })
	eq(n, 0)
	assert(reason:find("TomTom"))
end)

print("Saved variables")

test("defaults fill in and old data survives", function()
	local W = fresh(nil, { book = { ["1:1:1"] = { key = "1:1:1", map = 1, x = 0, y = 0 } }, catchPins = false })
	eq(W.db.catchPins, false)
	eq(W.db.catchWay, true)
	eq(W.db.inboxLimit, 300)
	eq(count(W.db.book), 1)
	eq(W.db.version, 1)
end)

test("status prints without errors", function()
	local W = fresh({ tomtom = true })
	W.ns.SlashCommand("status")
	assert(printedMatch(W, "dev on client 1.60.1"))
	assert(printedMatch(W, "TomTom callbacks"))
	W = fresh({ wayAddon = true })
	W.advance(3)
	W.ns.SlashCommand("status")
	assert(printedMatch(W, "/way command %(OTHERWAY%)"))
	assert(printedMatch(W, "Blizzard map pin"))
end)

print(("\n%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
