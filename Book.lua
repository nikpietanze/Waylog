-- The inbox and the book: catching waypoints, saving, dismissing, undo,
-- filtering, sorting, import and export. Both lists live in the
-- account-wide saved variables, so every character shares one book. Pure
-- logic, covered by tests.
local _, ns = ...

ns.SOURCES = {
	{ key = "way", label = "/way" },
	{ key = "wayb", label = "/wayb" },
	{ key = "pin", label = "Map pins" },
	{ key = "addon", label = "Other addons" },
	{ key = "ww", label = "/ww" },
	{ key = "here", label = "Your location" },
	{ key = "import", label = "Imported" },
}
local SOURCE_LABEL = {}
for _, source in ipairs(ns.SOURCES) do SOURCE_LABEL[source.key] = source.label end

-- When the same spot arrives from two places, keep the more telling source.
local RANK = { way = 7, ww = 6, here = 5, wayb = 4, import = 3, pin = 2, addon = 1 }

-- Icons a book entry can wear in the list and on the world map.
ns.ICONS = {
	{ key = "star", label = "Star", file = [[Interface\TargetingFrame\UI-RaidTargetingIcon_1]] },
	{ key = "circle", label = "Circle", file = [[Interface\TargetingFrame\UI-RaidTargetingIcon_2]] },
	{ key = "diamond", label = "Diamond", file = [[Interface\TargetingFrame\UI-RaidTargetingIcon_3]] },
	{ key = "triangle", label = "Triangle", file = [[Interface\TargetingFrame\UI-RaidTargetingIcon_4]] },
	{ key = "moon", label = "Moon", file = [[Interface\TargetingFrame\UI-RaidTargetingIcon_5]] },
	{ key = "square", label = "Square", file = [[Interface\TargetingFrame\UI-RaidTargetingIcon_6]] },
	{ key = "cross", label = "Cross", file = [[Interface\TargetingFrame\UI-RaidTargetingIcon_7]] },
	{ key = "skull", label = "Skull", file = [[Interface\TargetingFrame\UI-RaidTargetingIcon_8]] },
	{ key = "treasure", label = "Treasure", file = [[Interface\Icons\INV_Box_01]] },
	{ key = "rare", label = "Rare", file = [[Interface\Icons\INV_Misc_Head_Dragon_01]] },
	{ key = "quest", label = "Quest", file = [[Interface\GossipFrame\AvailableQuestIcon]] },
	{ key = "vendor", label = "Vendor", file = [[Interface\Icons\INV_Misc_Coin_01]] },
	{ key = "herb", label = "Herb", file = [[Interface\Icons\INV_Misc_Herb_07]] },
	{ key = "ore", label = "Ore", file = [[Interface\Icons\INV_Ore_Copper_01]] },
	{ key = "fish", label = "Fishing", file = [[Interface\Icons\Trade_Fishing]] },
	{ key = "inn", label = "Inn", file = [[Interface\Icons\INV_Misc_Rune_01]] },
}
local ICON = {}
for _, icon in ipairs(ns.ICONS) do ICON[icon.key] = icon end

function ns.Icon(key)
	return key and ICON[key] or nil
end

local DISMISSED_LIMIT = 1000
local UNDO_LIMIT = 20
-- One /way can reach Wayward twice, for example from the /way command and
-- the map pin it drops. Arrivals this close together count once.
local ECHO_SECONDS = 2
-- Waypoints this close together are the same spot when merging is on.
local MERGE_YARDS = 10
local MERGE_MAP = 0.003 -- Fallback, in map widths, where world positions aren't known.
local NEAR_YARDS = 500 -- What "near" means in a search without a number.
local recent = {} -- Key -> GetTime() of the last arrival, this session only.
local DAY = 24 * 60 * 60
ns.AGES = {
	{ key = "any", label = "Any time" },
	{ key = "day", label = "Last 24 hours", seconds = DAY },
	{ key = "week", label = "Last 7 days", seconds = 7 * DAY },
	{ key = "month", label = "Last 30 days", seconds = 30 * DAY },
}
local AGE = {}
for _, age in ipairs(ns.AGES) do AGE[age.key] = age end

ns.SORTS = {
	{ key = "recent", inbox = "Last set", book = "Last saved" },
	{ key = "name", inbox = "Name", book = "Name" },
	{ key = "near", inbox = "Nearest", book = "Nearest" },
	{ key = "used", inbox = "Most used", book = "Most used" },
}

ns.ALL = "*"
ns.HERE = "@here"

-- While TomTom restores its saved waypoints at login, Wayward is "quiet":
-- restored waypoints it hasn't seen before still land in the inbox, but
-- dismissed ones stay dismissed and nothing counts as newly set.
ns.quiet = false

function ns.SourceLabel(source)
	return SOURCE_LABEL[source] or source or "?"
end

-- Two waypoints within 0.1 of each other on the same map are the same spot.
function ns.Key(map, x, y)
	return ("%d:%d:%d"):format(map, math.floor(x * 1000 + 0.5), math.floor(y * 1000 + 0.5))
end

local function keyPoint(key)
	local map, x, y = key:match("^(%d+):(%d+):(%d+)$")
	if not map then return nil end
	return { key = key, map = tonumber(map), x = tonumber(x) / 1000, y = tonumber(y) / 1000 }
end

local function newEntry(point, source)
	local now = time()
	return {
		key = ns.Key(point.map, point.x, point.y),
		map = point.map,
		x = point.x,
		y = point.y,
		title = point.title,
		zone = point.zone or ns.ZoneName(point.map),
		source = source,
		via = point.via,
		added = now,
		seen = now,
		count = 1,
		char = ns.PlayerName(),
	}
end

local function copyEntry(entry)
	if not entry then return nil end
	local out = {}
	for k, v in pairs(entry) do out[k] = v end
	if entry.tags then
		out.tags = {}
		for i, tag in ipairs(entry.tags) do out.tags[i] = tag end
	end
	return out
end

-- An entry as it is now, to put back later. Undo puts the fields back into
-- the same table, so the window, the map and older undos that hold it still
-- see the right entry.
local function snapshot(entry)
	if not entry then return nil end
	return { ref = entry, fields = copyEntry(entry) }
end

local function restore(list, key, snap)
	if not snap then
		list[key] = nil
		return
	end
	local entry = snap.ref
	for k in pairs(entry) do entry[k] = nil end
	for k, v in pairs(copyEntry(snap.fields)) do entry[k] = v end
	list[key] = entry
end

local function oldest(list, field)
	local key, value
	for k, entry in pairs(list) do
		local v = type(entry) == "table" and entry[field] or entry
		if not value or v < value then
			key, value = k, v
		end
	end
	return key
end

local function size(list)
	local n = 0
	for _ in pairs(list) do n = n + 1 end
	return n
end

local function trim(list, limit, field)
	local n = size(list)
	while n > limit do
		list[oldest(list, field)] = nil
		n = n - 1
	end
end

local function plural(n, one, many)
	return ("%d %s"):format(n, n == 1 and one or (many or one .. "s"))
end

-- "Goldshire inn (Elwynn Forest 42.1, 65.3)"
function ns.Describe(entry)
	local place = ("%s %s"):format(entry.zone or ("#" .. entry.map), ns.FormatCoords(entry.x, entry.y))
	if entry.title then
		return ("%s (%s)"):format(entry.title, place)
	end
	return place
end

local function name(entry)
	return entry.title or entry.zone or "waypoint"
end

-- "Goldshire inn" for one, "3 waypoints" for several.
local function what(entries)
	if #entries == 1 then return name(entries[1]) end
	return plural(#entries, "waypoint")
end

-- Nearby spots

local function isNear(a, b)
	if a.map ~= b.map then return false end
	local yards = ns.DistanceBetween(a, b)
	if yards then return yards <= MERGE_YARDS end
	return math.abs(a.x - b.x) <= MERGE_MAP and math.abs(a.y - b.y) <= MERGE_MAP
end

-- The key of the closest entry in a list that counts as the same spot.
local function findNear(list, point)
	local best, bestDistance
	for key, entry in pairs(list) do
		if entry.map == point.map and isNear(entry, point) then
			local d = math.abs(entry.x - point.x) + math.abs(entry.y - point.y)
			if not bestDistance or d < bestDistance then
				best, bestDistance = key, d
			end
		end
	end
	return best
end

local function findNearDismissed(point)
	for key in pairs(ns.db.dismissed) do
		local spot = keyPoint(key)
		if spot and spot.map == point.map and isNear(spot, point) then return key end
	end
	return nil
end

-- Where a point belongs: the inbox key and book key it matches, if any.
local function targets(point)
	local db = ns.db
	local key = ns.Key(point.map, point.x, point.y)
	local inboxKey = point.key and db.inbox[point.key] and point.key
		or db.inbox[key] and key
		or db.mergeNearby and findNear(db.inbox, point)
		or nil
	local bookKey = point.key and db.book[point.key] and point.key
		or db.book[key] and key
		or db.mergeNearby and findNear(db.book, point)
		or nil
	return inboxKey, bookKey
end

-- Undo

local undoStack = {}

local function pushUndo(label, restore)
	undoStack[#undoStack + 1] = { label = label, restore = restore, at = GetTime() }
	while #undoStack > UNDO_LIMIT do table.remove(undoStack, 1) end
	return label
end

-- Undoes the last dismiss, delete, save, tag or import. Returns what was
-- undone, or nil.
function ns.Undo()
	local last = table.remove(undoStack)
	if not last then return nil end
	last.restore()
	ns.Changed()
	return last.label
end

-- The last thing that can be undone: { label, at }, or nil.
function ns.LastUndo()
	return undoStack[#undoStack]
end

-- Catching

function ns.TrimInbox()
	trim(ns.db.inbox, ns.db.inboxLimit, "seen")
	ns.Changed()
end

local function rememberDismissed(key)
	ns.db.dismissed[key] = time()
end

-- Clears inbox waypoints that haven't been set again in inboxMaxDays.
-- They're dismissed (with an undo), so TomTom restoring them doesn't bring
-- them back. Returns how many went and the undo label.
function ns.PruneInbox()
	local days = ns.db.inboxMaxDays or 0
	if days <= 0 then return 0 end
	local cutoff = time() - days * DAY
	local old = {}
	for _, entry in pairs(ns.db.inbox) do
		if (entry.seen or entry.added or 0) < cutoff then old[#old + 1] = entry end
	end
	if #old == 0 then return 0 end
	local label = ns.DismissMany(old)
	return #old, label
end

-- Records a waypoint the player set somewhere else. Returns what happened
-- ("new", "updated", "known", "saved", "dismissed" or nil) and the entry.
function ns.Capture(point, source)
	if not point or not point.map or not point.x or not point.y then return nil end
	local db = ns.db
	local now = time()
	local inboxKey, bookKey = targets(point)

	local saved = bookKey and db.book[bookKey]
	if saved and db.skipSaved then
		local key = saved.key
		if not ns.quiet and not (recent[key] and GetTime() - recent[key] < ECHO_SECONDS) then
			saved.seen = now
			saved.count = (saved.count or 1) + 1
			ns.Changed()
		end
		recent[key] = GetTime()
		return "saved", saved
	end

	local entry = inboxKey and db.inbox[inboxKey]
	local key = entry and inboxKey or ns.Key(point.map, point.x, point.y)
	local echo = recent[key] and GetTime() - recent[key] < ECHO_SECONDS
	recent[key] = GetTime()

	if entry then
		if ns.quiet then return "known", entry end
		if not echo then
			entry.seen = now
			entry.count = (entry.count or 1) + 1
		end
		if point.title and not (point.fillOnly and entry.title) then entry.title = point.title end
		if (RANK[source] or 0) > (RANK[entry.source] or 0) then
			entry.source = source
			entry.via = point.via
		end
		ns.Changed()
		return "updated", entry
	end

	local dismissedKey = db.dismissed[key] and key or db.mergeNearby and findNearDismissed(point)
	if dismissedKey then
		if ns.quiet then return "dismissed" end
		db.dismissed[dismissedKey] = nil
	end

	entry = newEntry(point, source)
	db.inbox[entry.key] = entry
	trim(db.inbox, db.inboxLimit, "seen")
	if not ns.quiet then
		db.unseen = (db.unseen or 0) + 1
		if db.announce and source ~= "import" then
			ns.Print(("Caught %s. /ww to save it."):format(ns.Describe(entry)))
		end
	end
	ns.Changed()
	return "new", entry
end

-- Saving and editing

-- Saves a point (or an inbox entry) to the book, taking it out of the inbox.
-- A spot already in the book (or a few yards from one) is updated instead.
-- A title on the point replaces the saved one, unless the point is the
-- inbox's copy and the book already has a name for it.
function ns.SaveToBook(point, source)
	local db = ns.db
	local inboxKey, bookKey = targets(point)
	local queued = inboxKey and db.inbox[inboxKey]
	local entry = bookKey and db.book[bookKey]
	if entry then
		if point.title and (point ~= queued or not entry.title) and not (point.fillOnly and entry.title) then
			entry.title = point.title
		end
	else
		entry = queued or newEntry(point, source)
		entry.key = entry.key or ns.Key(point.map, point.x, point.y)
		entry.savedAt = time()
		db.book[entry.key] = entry
		if point.title then entry.title = point.title end
	end
	entry.tags = entry.tags or {}
	if inboxKey then
		db.inbox[inboxKey] = nil
		db.dismissed[inboxKey] = nil
	end
	ns.Changed()
	return entry
end

-- Saves points to the book with one undo. Returns what to call it, like
-- "saved 3 waypoints".
local function saveWithUndo(points, source, after)
	local db = ns.db
	local undo, saved = {}, {}
	for _, point in ipairs(points) do
		local inboxKey, bookKey = targets(point)
		local before = {
			inboxKey = inboxKey,
			inbox = inboxKey and snapshot(db.inbox[inboxKey]),
			bookKey = bookKey,
			book = bookKey and snapshot(db.book[bookKey]),
		}
		local entry = ns.SaveToBook(point, source)
		if after then after(entry, point) end
		before.savedKey = entry.key
		undo[#undo + 1] = before
		saved[#saved + 1] = entry
	end
	return saved, undo
end

local function restoreSaves(undo)
	local db = ns.db
	for i = #undo, 1, -1 do
		local u = undo[i]
		db.book[u.savedKey] = nil
		if u.bookKey then restore(db.book, u.bookKey, u.book) end
		if u.inboxKey then restore(db.inbox, u.inboxKey, u.inbox) end
	end
end

function ns.SaveMany(entries)
	if #entries == 0 then return nil end
	local saved, undo = saveWithUndo(entries)
	return pushUndo("saved " .. what(saved), function() restoreSaves(undo) end)
end

-- Edits a book entry. Empty text clears a field. An icon of "" clears it.
function ns.UpdateEntry(entry, fields)
	local function clean(text)
		text = strtrim(text or "")
		return text ~= "" and text or nil
	end
	entry.title = clean(fields.title)
	entry.note = clean(fields.note)
	entry.tags = ns.ParseTags(fields.tags)
	if fields.icon ~= nil then
		entry.icon = ICON[fields.icon] and fields.icon or nil
	end
	ns.Changed()
end

local function hasTag(entry, tag)
	for _, t in ipairs(entry.tags or {}) do
		if t:lower() == tag:lower() then return true end
	end
	return false
end

local function addTags(entry, tags)
	entry.tags = entry.tags or {}
	for _, tag in ipairs(tags) do
		if not hasTag(entry, tag) then entry.tags[#entry.tags + 1] = tag end
	end
end

-- Adds comma-separated tags to book entries, with one undo.
function ns.AddTags(entries, text)
	local tags = ns.ParseTags(text)
	if #tags == 0 or #entries == 0 then return nil end
	local before = {}
	for i, entry in ipairs(entries) do
		before[i] = copyEntry(entry).tags
		addTags(entry, tags)
	end
	ns.Changed()
	return pushUndo("tagged " .. what(entries), function()
		for i, entry in ipairs(entries) do entry.tags = before[i] end
	end)
end

-- Gives book entries an icon (a key from ns.ICONS, or nil for none).
function ns.SetIcon(entries, icon)
	if #entries == 0 then return nil end
	icon = ICON[icon] and icon or nil
	local before = {}
	for i, entry in ipairs(entries) do
		before[i] = entry.icon or false
		entry.icon = icon
	end
	ns.Changed()
	return pushUndo("changed the icon of " .. what(entries), function()
		for i, entry in ipairs(entries) do entry.icon = before[i] or nil end
	end)
end

-- Dismissing and deleting

function ns.DismissMany(entries)
	local db = ns.db
	local gone = {}
	for _, entry in ipairs(entries) do
		local key = entry.key
		if db.inbox[key] then
			gone[#gone + 1] = { key = key, entry = db.inbox[key], dismissed = db.dismissed[key] }
			db.inbox[key] = nil
			rememberDismissed(key)
		end
	end
	if #gone == 0 then return nil end
	trim(db.dismissed, DISMISSED_LIMIT)
	ns.Changed()
	local list = {}
	for i, g in ipairs(gone) do list[i] = g.entry end
	return pushUndo("dismissed " .. what(list), function()
		for _, g in ipairs(gone) do
			db.inbox[g.key] = g.entry
			db.dismissed[g.key] = g.dismissed
		end
	end)
end

function ns.Dismiss(key)
	local entry = ns.db.inbox[key]
	if entry then return ns.DismissMany({ entry }) end
end

function ns.DeleteMany(entries)
	local db = ns.db
	local gone = {}
	for _, entry in ipairs(entries) do
		if db.book[entry.key] then
			gone[#gone + 1] = db.book[entry.key]
			db.book[entry.key] = nil
		end
	end
	if #gone == 0 then return nil end
	ns.Changed()
	return pushUndo("deleted " .. what(gone), function()
		for _, entry in ipairs(gone) do db.book[entry.key] = entry end
	end)
end

function ns.Delete(key)
	local entry = ns.db.book[key]
	if entry then return ns.DeleteMany({ entry }) end
end

-- Tags

function ns.ParseTags(text)
	local tags, seen = {}, {}
	for tag in (text or ""):gmatch("[^,]+") do
		tag = strtrim(tag)
		local lower = tag:lower()
		if tag ~= "" and not seen[lower] then
			seen[lower] = true
			tags[#tags + 1] = tag
		end
	end
	return tags
end

function ns.TagText(entry)
	return table.concat(entry.tags or {}, ", ")
end

function ns.AllTags()
	local seen, list = {}, {}
	for _, entry in pairs(ns.db.book) do
		for _, tag in ipairs(entry.tags or {}) do
			if not seen[tag:lower()] then
				seen[tag:lower()] = true
				list[#list + 1] = tag
			end
		end
	end
	table.sort(list, function(a, b) return a:lower() < b:lower() end)
	return list
end

-- The icons the book uses, in ns.ICONS order.
function ns.IconsInBook()
	local used = {}
	for _, entry in pairs(ns.db.book) do
		if entry.icon then used[entry.icon] = true end
	end
	local list = {}
	for _, icon in ipairs(ns.ICONS) do
		if used[icon.key] then list[#list + 1] = icon end
	end
	return list
end

local function listFor(tab)
	return tab == "book" and ns.db.book or ns.db.inbox
end

function ns.Count(tab)
	return size(listFor(tab))
end

function ns.ZonesIn(tab)
	local seen, list = {}, {}
	for _, entry in pairs(listFor(tab)) do
		local zone = entry.zone or "?"
		if not seen[zone] then
			seen[zone] = true
			list[#list + 1] = zone
		end
	end
	table.sort(list)
	return list
end

-- Filters

local DEFAULT_GROUP = { inbox = false, book = true }
local DEFAULT_SORT = { inbox = "recent", book = "name" }

function ns.Filters(tab)
	local all = ns.db.filters
	local filters = all[tab]
	if not filters then
		filters = {}
		all[tab] = filters
	end
	filters.zone = filters.zone or ns.ALL
	filters.age = filters.age or "any"
	filters.char = filters.char or ns.ALL
	filters.tag = filters.tag or ns.ALL
	filters.icon = filters.icon or ns.ALL
	filters.sources = filters.sources or {}
	filters.sort = filters.sort or DEFAULT_SORT[tab]
	if filters.group == nil then filters.group = DEFAULT_GROUP[tab] end
	return filters
end

function ns.SortLabel(tab, key)
	for _, sort in ipairs(ns.SORTS) do
		if sort.key == key then return sort[tab] end
	end
	return key
end

-- Sorting and grouping are how the list looks, not what it shows, so they
-- aren't filters.
function ns.IsDefaultFilters(tab)
	return #ns.ActiveFilters(tab) == 0
end

function ns.ResetFilters(tab)
	local f = ns.Filters(tab)
	f.zone, f.age, f.char, f.tag, f.icon = ns.ALL, "any", ns.ALL, ns.ALL, ns.ALL
	wipe(f.sources)
end

-- The filters in use, each with a label and a function that turns it off.
-- The window shows them as chips under the search box.
function ns.ActiveFilters(tab)
	local f = ns.Filters(tab)
	local list = {}
	local function add(label, clear) list[#list + 1] = { label = label, clear = clear } end
	if f.zone == ns.HERE then
		add("Current zone", function() f.zone = ns.ALL end)
	elseif f.zone ~= ns.ALL then
		add(f.zone, function() f.zone = ns.ALL end)
	end
	local hidden = {}
	for _, source in ipairs(ns.SOURCES) do
		if f.sources[source.key] then hidden[#hidden + 1] = source.label end
	end
	if #hidden == 1 then
		add("No " .. hidden[1], function() wipe(f.sources) end)
	elseif #hidden > 1 then
		add(("%d sources hidden"):format(#hidden), function() wipe(f.sources) end)
	end
	if f.age ~= "any" and AGE[f.age] then
		add(AGE[f.age].label, function() f.age = "any" end)
	end
	if f.char ~= ns.ALL then
		local me = ns.PlayerName()
		add("Only " .. (me and me:match("^[^-]+") or "this character"), function() f.char = ns.ALL end)
	end
	if tab == "book" and f.tag ~= ns.ALL then
		add("Tag: " .. f.tag, function() f.tag = ns.ALL end)
	end
	if tab == "book" and f.icon ~= ns.ALL then
		local icon = ICON[f.icon]
		add("Icon: " .. (icon and icon.label or f.icon), function() f.icon = ns.ALL end)
	end
	return list
end

-- Search

local FIELDS = {
	zone = "zone", z = "zone", tag = "tag", t = "tag", from = "source", source = "source", src = "source",
	icon = "icon", note = "note", near = "near",
}

-- Reads the search box. Plain words must all match somewhere; "quoted
-- phrases" match as a whole; -word excludes; zone:, tag: (or #tag), from:,
-- icon: and note: look in one field; near or near:300 keeps waypoints within
-- that many yards.
function ns.ParseSearch(text)
	local q = { terms = {}, exclude = {}, zone = {}, tag = {}, source = {}, icon = {}, note = {} }
	text = (text or ""):lower()
	text = text:gsub('"([^"]*)"', function(phrase)
		phrase = strtrim(phrase)
		if phrase ~= "" then q.terms[#q.terms + 1] = phrase end
		return " "
	end)
	for word in text:gmatch("%S+") do
		local field, value = word:match("^(%a+):(.*)$")
		field = field and FIELDS[field]
		if field == "near" then
			q.near = tonumber(value) or NEAR_YARDS
		elseif field then
			if value ~= "" then table.insert(q[field], value) end
		elseif word == "near" then
			q.near = NEAR_YARDS
		elseif word:match("^#%a") then
			table.insert(q.tag, word:sub(2))
		elseif word:match("^%-.") and not tonumber(word) then
			q.exclude[#q.exclude + 1] = word:sub(2)
		else
			q.terms[#q.terms + 1] = word
		end
	end
	return q
end

local function contains(text, part)
	return (text or ""):lower():find(part, 1, true) ~= nil
end

local function anyTagContains(entry, part)
	for _, tag in ipairs(entry.tags or {}) do
		if contains(tag, part) then return true end
	end
	return false
end

local function matchesSearch(entry, q, context)
	local icon = entry.icon and ICON[entry.icon]
	local haystack = table.concat({
		entry.title or "", entry.zone or "", entry.note or "", ns.TagText(entry),
		ns.FormatCoords(entry.x, entry.y), ns.SourceLabel(entry.source), icon and icon.label or "",
	}, " "):lower()
	for _, term in ipairs(q.terms) do
		if not haystack:find(term, 1, true) then return false end
	end
	for _, term in ipairs(q.exclude) do
		if haystack:find(term, 1, true) then return false end
	end
	for _, part in ipairs(q.zone) do
		if not contains(entry.zone, part) then return false end
	end
	for _, part in ipairs(q.tag) do
		if not anyTagContains(entry, part) then return false end
	end
	for _, part in ipairs(q.source) do
		if entry.source ~= part and not contains(ns.SourceLabel(entry.source), part) then return false end
	end
	for _, part in ipairs(q.icon) do
		if not icon or not (icon.key:find(part, 1, true) or contains(icon.label, part)) then return false end
	end
	for _, part in ipairs(q.note) do
		if not contains(entry.note, part) then return false end
	end
	if q.near then
		local yards = ns.Distance(entry, context.here)
		if not yards or yards > q.near then return false end
	end
	return true
end

function ns.Matches(entry, tab, filters, q, context)
	if filters.sources[entry.source] then return false end
	if filters.zone == ns.HERE then
		if entry.map ~= context.map and entry.zone ~= context.zone then return false end
	elseif filters.zone ~= ns.ALL and entry.zone ~= filters.zone then
		return false
	end
	local age = AGE[filters.age]
	if age and age.seconds then
		local when = tab == "book" and (entry.savedAt or entry.added) or entry.seen
		if not when or context.now - when > age.seconds then return false end
	end
	if filters.char ~= ns.ALL and entry.char ~= context.char then return false end
	if tab == "book" and filters.tag ~= ns.ALL and not hasTag(entry, filters.tag) then return false end
	if tab == "book" and filters.icon ~= ns.ALL and entry.icon ~= filters.icon then return false end
	return matchesSearch(entry, q, context)
end

-- Sorting

local function sortName(entry)
	return (entry.title or entry.zone or ""):lower()
end

local function comparator(tab, sort, distance)
	local field = tab == "book" and "savedAt" or "seen"
	local function byName(a, b)
		if sortName(a) ~= sortName(b) then return sortName(a) < sortName(b) end
		return a.key < b.key
	end
	local function byRecent(a, b)
		local ta, tb = a[field] or a.added or 0, b[field] or b.added or 0
		if ta ~= tb then return ta > tb end
		return a.key < b.key
	end
	if sort == "name" then return byName end
	if sort == "used" then
		return function(a, b)
			local ca, cb = a.count or 1, b.count or 1
			if ca ~= cb then return ca > cb end
			return byRecent(a, b)
		end
	end
	if sort == "near" then
		return function(a, b)
			local da, db = distance[a] or math.huge, distance[b] or math.huge
			if da ~= db then return da < db end
			return byName(a, b)
		end
	end
	return byRecent
end

-- The entries the tab shows, in display order, and the context they were
-- picked in ({ now, map, zone, char, here }).
function ns.Query(tab, text)
	local filters = ns.Filters(tab)
	local here = ns.Here()
	local map = here and here.map or C_Map.GetBestMapForUnit("player")
	local context = { now = time(), map = map, zone = map and ns.ZoneName(map), char = ns.PlayerName(), here = here }
	local q = ns.ParseSearch(text)
	local results = {}
	for _, entry in pairs(listFor(tab)) do
		if ns.Matches(entry, tab, filters, q, context) then
			results[#results + 1] = entry
		end
	end

	local distance = {}
	if filters.sort == "near" then
		for _, entry in ipairs(results) do distance[entry] = ns.Distance(entry, here) end
	end
	local compare = comparator(tab, filters.sort, distance)

	if filters.group then
		-- Zones in name order, or nearest zone first when sorting by distance.
		local rank = {}
		if filters.sort == "near" then
			for _, entry in ipairs(results) do
				local zone = entry.zone or ""
				local d = distance[entry] or math.huge
				if not rank[zone] or d < rank[zone] then rank[zone] = d end
			end
		end
		table.sort(results, function(a, b)
			local za, zb = a.zone or "", b.zone or ""
			if za ~= zb then
				if rank[za] and rank[zb] and rank[za] ~= rank[zb] then return rank[za] < rank[zb] end
				return za < zb
			end
			return compare(a, b)
		end)
	else
		table.sort(results, compare)
	end
	return results, context
end

-- Import and export

local COMMANDS = { way = true, tway = true, ww = true, wayward = true }

-- Wayward strings: "!WW1!" and base64 text holding every field of a list of
-- waypoints (name, note, tags, icon), so a book can be backed up or shared
-- whole. /way lines only carry the spot and the name.

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local B64_INDEX = {}
for i = 1, 64 do B64_INDEX[B64:sub(i, i)] = i - 1 end

local function encode64(data)
	local out = {}
	for i = 1, #data, 3 do
		local a, b, c = data:byte(i, i + 2)
		local n = a * 65536 + (b or 0) * 256 + (c or 0)
		local d1, d2 = math.floor(n / 262144) % 64, math.floor(n / 4096) % 64
		local d3, d4 = math.floor(n / 64) % 64, n % 64
		out[#out + 1] = B64:sub(d1 + 1, d1 + 1) .. B64:sub(d2 + 1, d2 + 1)
			.. (b and B64:sub(d3 + 1, d3 + 1) or "=") .. (c and B64:sub(d4 + 1, d4 + 1) or "=")
	end
	return table.concat(out)
end

local function decode64(text)
	if #text == 0 or #text % 4 ~= 0 then return nil end
	local out = {}
	for i = 1, #text, 4 do
		local n, pad = 0, 0
		for j = i, i + 3 do
			local ch = text:sub(j, j)
			local v = B64_INDEX[ch]
			if ch == "=" then
				v, pad = 0, pad + 1
			elseif not v or pad > 0 then
				return nil
			end
			n = n * 64 + v
		end
		local a, b, c = math.floor(n / 65536) % 256, math.floor(n / 256) % 256, n % 256
		out[#out + 1] = string.char(a) .. (pad < 2 and string.char(b) or "") .. (pad < 1 and string.char(c) or "")
	end
	return table.concat(out)
end

local function escape(text)
	return ((text or ""):gsub("[%%\t\n]", function(ch) return ("%%%02X"):format(ch:byte()) end))
end

local function unescape(text)
	text = text:gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end)
	return text ~= "" and text or nil
end

local WAYWARD_VERSION = 1

-- Entries as one Wayward string.
function ns.ExportString(entries)
	local rows = { "Wayward\t" .. WAYWARD_VERSION }
	for _, entry in ipairs(entries) do
		rows[#rows + 1] = table.concat({
			entry.map,
			math.floor(entry.x * 10000 + 0.5),
			math.floor(entry.y * 10000 + 0.5),
			escape(entry.title),
			escape(entry.note),
			escape(ns.TagText(entry)),
			escape(entry.icon),
		}, "\t")
	end
	return "!WW" .. WAYWARD_VERSION .. "!" .. encode64(table.concat(rows, "\n"))
end

-- The points in a Wayward string, or nil and why not.
function ns.ReadWaywardString(version, data)
	if version ~= WAYWARD_VERSION then
		return nil, "Made by a newer Wayward. Update Wayward to import it."
	end
	local text = decode64(data or "")
	if not text or not text:find("^Wayward\t") then
		return nil, "Not a complete Wayward string. Copy all of it, from !WW to the end."
	end
	local points = {}
	local first = true
	for row in (text .. "\n"):gmatch("([^\n]*)\n") do
		if first then
			first = false
		elseif row ~= "" then
			local f = {}
			for field in (row .. "\t"):gmatch("([^\t]*)\t") do f[#f + 1] = field end
			local map, x, y = tonumber(f[1]), tonumber(f[2]), tonumber(f[3])
			if map and x and y and x >= 0 and x <= 10000 and y >= 0 and y <= 10000 then
				local icon = unescape(f[7] or "")
				points[#points + 1] = {
					map = map,
					x = x / 10000,
					y = y / 10000,
					zone = ns.ZoneName(map),
					title = unescape(f[4] or ""),
					note = unescape(f[5] or ""),
					tags = ns.ParseTags(unescape(f[6] or "")),
					icon = ICON[icon] and icon or nil,
					fillOnly = true,
				}
			end
		end
	end
	return points
end

-- Fills in what an imported Wayward point carries, without overwriting.
local function fillFrom(entry, point)
	if point.note and not entry.note then entry.note = point.note end
	if point.icon and not entry.icon then entry.icon = point.icon end
	if point.tags and #point.tags > 0 then addTags(entry, point.tags) end
end

-- Splits pasted text into the /way inputs it holds: one per /way command,
-- or the whole line when it has none, plus any Wayward strings. Returns
-- { line, text } pairs, or { line, wayward, version } for Wayward strings.
function ns.SplitWayLines(text)
	local out = {}
	local n = 0
	for line in ((text or "") .. "\n"):gmatch("([^\n]*)\n") do
		n = n + 1
		line = strtrim((line:gsub("\r", "")))
		local strings
		line, strings = line:gsub("!WW(%d+)!([%w%+/=]*)", function(version, data)
			out[#out + 1] = { line = n, wayward = data, version = tonumber(version) }
			return " "
		end)
		line = strtrim(line)
		if line ~= "" and not line:find("^%-%-") and not line:find("^//") then
			local starts = {}
			for start, command, after in line:gmatch("()/(%a+)()") do
				if COMMANDS[command:lower()] and (after > #line or line:sub(after, after):find("%s")) then
					starts[#starts + 1] = { start = start, after = after }
				end
			end
			-- Words around a Wayward string ("here's my book: ...") aren't
			-- a waypoint; a /way command next to one still is.
			if #starts == 0 then
				if strings == 0 then out[#out + 1] = { line = n, text = line } end
			else
				for i, s in ipairs(starts) do
					local stop = starts[i + 1] and starts[i + 1].start - 1 or #line
					local part = strtrim(line:sub(s.after, stop))
					if part ~= "" then out[#out + 1] = { line = n, text = part } end
				end
			end
		end
	end
	return out
end

-- Imports pasted /way lines and Wayward strings into the inbox, or the book
-- when opts.book is set (with opts.tags added). A /way line without a zone
-- uses the zone of the line above it. Notes, tags and icons from a Wayward
-- string fill in what an entry doesn't have; they never overwrite.
-- Returns { added, updated, failed = { { line, text, reason } } } and
-- pushes one undo.
function ns.Import(text, opts)
	opts = opts or {}
	local db = ns.db
	local result = { added = 0, updated = 0, failed = {} }
	local points = {}
	local lastMap
	for _, part in ipairs(ns.SplitWayLines(text)) do
		local parsed = part.wayward and { kind = "wayward" } or ns.Parse(part.text, lastMap)
		if parsed.kind == "wayward" then
			local list, reason = ns.ReadWaywardString(part.version, part.wayward)
			if list then
				for _, point in ipairs(list) do points[#points + 1] = point end
			else
				result.failed[#result.failed + 1] = { line = part.line, text = "!WW" .. part.version .. "!...", reason = reason }
			end
		elseif parsed.kind == "point" then
			if parsed.zoneGiven then lastMap = parsed.map end
			points[#points + 1] = parsed
		else
			result.failed[#result.failed + 1] = { line = part.line, text = part.text, reason = ns.ParseErrorText(parsed) }
		end
	end
	if #points == 0 then return result end

	if opts.book then
		local tags = ns.ParseTags(opts.tags)
		local _, undo = saveWithUndo(points, "import", function(entry, point)
			fillFrom(entry, point)
			addTags(entry, tags)
		end)
		for _, u in ipairs(undo) do
			if u.bookKey then result.updated = result.updated + 1 else result.added = result.added + 1 end
		end
		pushUndo("imported " .. plural(#points, "waypoint"), function() restoreSaves(undo) end)
	else
		-- Importing can touch a lot: new rows, counts and titles on known
		-- ones, rows pushed out of a full inbox, dismissed spots set again
		-- and counts on spots already in the book. Undo puts all of it back.
		local inbox, dismissed, book = {}, {}, {}
		for key, entry in pairs(db.inbox) do inbox[key] = snapshot(entry) end
		for key, when in pairs(db.dismissed) do dismissed[key] = when end
		for key, entry in pairs(db.book) do book[key] = { entry, entry.count, entry.seen } end
		for _, point in ipairs(points) do
			local status, entry = ns.Capture(point, "import")
			if status == "new" or status == "updated" or status == "known" then fillFrom(entry, point) end
			if status == "new" then
				result.added = result.added + 1
			elseif status then
				result.updated = result.updated + 1
			end
		end
		pushUndo("imported " .. plural(#points, "waypoint"), function()
			wipe(db.inbox)
			for key, snap in pairs(inbox) do restore(db.inbox, key, snap) end
			wipe(db.dismissed)
			for key, when in pairs(dismissed) do db.dismissed[key] = when end
			for _, saved in pairs(book) do saved[1].count, saved[1].seen = saved[2], saved[3] end
		end)
	end
	return result
end

-- "Imported into your book: 3 new, 1 already there."
function ns.ImportSummary(r, book)
	local parts = {}
	if r.added > 0 then parts[#parts + 1] = ("%d new"):format(r.added) end
	if r.updated > 0 then parts[#parts + 1] = ("%d already there"):format(r.updated) end
	if #r.failed > 0 then parts[#parts + 1] = ("%d not understood"):format(#r.failed) end
	if #parts == 0 then return "Nothing to import." end
	return ("Imported into your %s: %s."):format(book and "book" or "inbox", table.concat(parts, ", "))
end

-- Prints how an import went, with each line that didn't work.
function ns.ReportImport(r, book, typedInChat)
	ns.Print(ns.ImportSummary(r, book) .. ((r.added + r.updated) > 0 and " /ww undo takes it back." or ""))
	for _, failure in ipairs(r.failed) do
		print(("  line %d, \"%s\": %s"):format(failure.line, failure.text, failure.reason))
	end
	if typedInChat and #r.failed > 0 then
		ns.Print("The chat box stops at 255 characters. For a longer string, type /ww import on its own "
			.. "and paste it into the window.")
	end
end

-- Entries as /way lines, one per line, by zone and then name.
function ns.ExportText(entries)
	local list = {}
	for i, entry in ipairs(entries) do list[i] = entry end
	table.sort(list, function(a, b)
		if (a.zone or "") ~= (b.zone or "") then return (a.zone or "") < (b.zone or "") end
		if sortName(a) ~= sortName(b) then return sortName(a) < sortName(b) end
		return a.key < b.key
	end)
	local lines = {}
	for i, entry in ipairs(list) do lines[i] = ns.WayString(entry) end
	return table.concat(lines, "\n")
end
