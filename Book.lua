-- The inbox and the book: catching waypoints, saving, dismissing, filtering.
-- Both live in the account-wide saved variables, so every character shares
-- one book. Pure logic, covered by tests.
local _, ns = ...

ns.SOURCES = {
	{ key = "way", label = "/way" },
	{ key = "wayb", label = "/wayb" },
	{ key = "pin", label = "Map pins" },
	{ key = "addon", label = "Other addons" },
	{ key = "ww", label = "/ww" },
	{ key = "here", label = "Your location" },
}
local SOURCE_LABEL = {}
for _, source in ipairs(ns.SOURCES) do SOURCE_LABEL[source.key] = source.label end

-- When the same spot arrives from two places, keep the more telling source.
local RANK = { way = 6, ww = 5, here = 4, wayb = 3, pin = 2, addon = 1 }

local DISMISSED_LIMIT = 1000
-- One /way can reach Wayward twice, for example from the /way command and
-- the map pin it drops. Arrivals this close together count once.
local ECHO_SECONDS = 2
local recent = {} -- Key -> GetTime() of the last arrival, this session only.
local DAY = 24 * 60 * 60
ns.AGES = {
	{ key = "any", label = "Any time" },
	{ key = "day", label = "Last 24 hours", seconds = DAY },
	{ key = "week", label = "Last 7 days", seconds = 7 * DAY },
	{ key = "month", label = "Last 30 days", seconds = 30 * DAY },
}
local AGE_SECONDS = {}
for _, age in ipairs(ns.AGES) do AGE_SECONDS[age.key] = age.seconds end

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

function ns.TrimInbox()
	trim(ns.db.inbox, ns.db.inboxLimit, "seen")
	ns.Changed()
end

-- Records a waypoint the player set somewhere else. Returns what happened
-- ("new", "updated", "known", "saved", "dismissed" or nil) and the entry.
function ns.Capture(point, source)
	if not point or not point.map or not point.x or not point.y then return nil end
	local db = ns.db
	local key = ns.Key(point.map, point.x, point.y)
	local now = time()

	local saved = db.book[key]
	if saved and db.skipSaved then
		if not ns.quiet and not (recent[key] and GetTime() - recent[key] < ECHO_SECONDS) then
			saved.seen = now
			saved.count = (saved.count or 1) + 1
			ns.Changed()
		end
		recent[key] = GetTime()
		return "saved", saved
	end

	local echo = recent[key] and GetTime() - recent[key] < ECHO_SECONDS
	recent[key] = GetTime()

	local entry = db.inbox[key]
	if entry then
		if ns.quiet then return "known", entry end
		if not echo then
			entry.seen = now
			entry.count = (entry.count or 1) + 1
		end
		if point.title then entry.title = point.title end
		if (RANK[source] or 0) > (RANK[entry.source] or 0) then
			entry.source = source
			entry.via = point.via
		end
		ns.Changed()
		return "updated", entry
	end

	if db.dismissed[key] then
		if ns.quiet then return "dismissed" end
		db.dismissed[key] = nil
	end

	entry = newEntry(point, source)
	db.inbox[key] = entry
	trim(db.inbox, db.inboxLimit, "seen")
	if not ns.quiet then
		db.unseen = (db.unseen or 0) + 1
		if db.announce then
			ns.Print(("Caught %s. /ww to save it."):format(ns.Describe(entry)))
		end
	end
	ns.Changed()
	return "new", entry
end

-- Saves a point (or an inbox entry) to the book, taking it out of the inbox.
-- A title on the point replaces the saved one.
function ns.SaveToBook(point, source)
	local db = ns.db
	local key = ns.Key(point.map, point.x, point.y)
	local queued = db.inbox[key]
	local entry = db.book[key]
	if not entry then
		entry = queued or newEntry(point, source)
		entry.key = key
		entry.savedAt = time()
		db.book[key] = entry
	end
	if point.title then entry.title = point.title end
	entry.tags = entry.tags or {}
	db.inbox[key] = nil
	db.dismissed[key] = nil
	ns.Changed()
	return entry
end

function ns.SaveMany(entries)
	for _, entry in ipairs(entries) do
		ns.SaveToBook(entry)
	end
end

-- Edits a book entry. Empty text clears a field.
function ns.UpdateEntry(entry, fields)
	local function clean(text)
		text = strtrim(text or "")
		return text ~= "" and text or nil
	end
	entry.title = clean(fields.title)
	entry.note = clean(fields.note)
	entry.tags = ns.ParseTags(fields.tags)
	ns.Changed()
end

function ns.Dismiss(key)
	local db = ns.db
	if not db.inbox[key] then return end
	db.inbox[key] = nil
	db.dismissed[key] = time()
	trim(db.dismissed, DISMISSED_LIMIT)
	ns.Changed()
end

function ns.DismissMany(entries)
	for _, entry in ipairs(entries) do
		ns.Dismiss(entry.key)
	end
end

function ns.Delete(key)
	if ns.db.book[key] then
		ns.db.book[key] = nil
		ns.Changed()
	end
end

-- "Goldshire inn (Elwynn Forest 42.1, 65.3)"
function ns.Describe(entry)
	local place = ("%s %s"):format(entry.zone or ("#" .. entry.map), ns.FormatCoords(entry.x, entry.y))
	if entry.title then
		return ("%s (%s)"):format(entry.title, place)
	end
	return place
end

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

local function hasTag(entry, tag)
	for _, t in ipairs(entry.tags or {}) do
		if t:lower() == tag:lower() then return true end
	end
	return false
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
	filters.sources = filters.sources or {}
	if filters.group == nil then filters.group = DEFAULT_GROUP[tab] end
	return filters
end

-- Grouping is how the list looks, not what it shows, so it isn't a filter.
function ns.IsDefaultFilters(tab)
	local f = ns.Filters(tab)
	if f.zone ~= ns.ALL or f.age ~= "any" or f.char ~= ns.ALL or f.tag ~= ns.ALL then
		return false
	end
	for _, hidden in pairs(f.sources) do
		if hidden then return false end
	end
	return true
end

function ns.ResetFilters(tab)
	local f = ns.Filters(tab)
	f.zone, f.age, f.char, f.tag = ns.ALL, "any", ns.ALL, ns.ALL
	wipe(f.sources)
end

local function words(text)
	local list = {}
	for word in (text or ""):lower():gmatch("%S+") do
		list[#list + 1] = word
	end
	return list
end

local function matchesText(entry, terms)
	if #terms == 0 then return true end
	local haystack = table.concat({
		entry.title or "", entry.zone or "", entry.note or "", ns.TagText(entry),
		ns.FormatCoords(entry.x, entry.y), ns.SourceLabel(entry.source),
	}, " "):lower()
	for _, term in ipairs(terms) do
		if not haystack:find(term, 1, true) then return false end
	end
	return true
end

function ns.Matches(entry, tab, filters, terms, context)
	if filters.sources[entry.source] then return false end
	if filters.zone == ns.HERE then
		if entry.map ~= context.map and entry.zone ~= context.zone then return false end
	elseif filters.zone ~= ns.ALL and entry.zone ~= filters.zone then
		return false
	end
	local seconds = AGE_SECONDS[filters.age]
	if seconds then
		local when = tab == "book" and (entry.savedAt or entry.added) or entry.seen
		if not when or context.now - when > seconds then return false end
	end
	if filters.char ~= ns.ALL and entry.char ~= context.char then return false end
	if tab == "book" and filters.tag ~= ns.ALL and not hasTag(entry, filters.tag) then return false end
	return matchesText(entry, terms)
end

local function sortName(entry)
	return (entry.title or ""):lower()
end

-- The entries the tab shows, in display order.
function ns.Query(tab, text)
	local filters = ns.Filters(tab)
	local map = C_Map.GetBestMapForUnit("player")
	local context = { now = time(), map = map, zone = map and ns.ZoneName(map), char = ns.PlayerName() }
	local terms = words(text)
	local results = {}
	for _, entry in pairs(listFor(tab)) do
		if ns.Matches(entry, tab, filters, terms, context) then
			results[#results + 1] = entry
		end
	end
	if filters.group then
		table.sort(results, function(a, b)
			if a.zone ~= b.zone then return (a.zone or "") < (b.zone or "") end
			if sortName(a) ~= sortName(b) then return sortName(a) < sortName(b) end
			return a.key < b.key
		end)
	else
		local field = tab == "book" and "savedAt" or "seen"
		table.sort(results, function(a, b)
			local ta, tb = a[field] or 0, b[field] or 0
			if ta ~= tb then return ta > tb end
			return a.key < b.key
		end)
	end
	return results
end
