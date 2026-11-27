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
