-- Reads /way-style input ("[zone] x y [title]"), looks up zone names, and
-- formats waypoints back into /way lines. Pure logic, covered by tests.
local _, ns = ...

local MAX_MAP_ID = 3000
local MAX_CHOICES = 7

local function mapTypes()
	local T = Enum and Enum.UIMapType or {}
	return { [T.Continent or 2] = true, [T.Zone or 3] = true, [T.Micro or 5] = true }, T.Zone or 3
end

-- Case, spaces and punctuation don't matter when matching a zone name.
local function key(text)
	return (text:lower():gsub("[%s%p]", ""))
end

local zones, zoneNames

-- Zone names come from the client, so they're in the player's language.
local function buildIndex()
	if zones then return zones end
	zones, zoneNames = {}, {}
	local types = mapTypes()
	for id = 1, MAX_MAP_ID do
		local info = C_Map.GetMapInfo(id)
		if info and info.name and info.name ~= "" and types[info.mapType] then
			local parent = info.parentMapID and info.parentMapID ~= 0 and C_Map.GetMapInfo(info.parentMapID)
			local parentName = parent and parent.name or nil
			zones[#zones + 1] = {
				id = id,
				name = info.name,
				parent = parentName,
				type = info.mapType,
				key = key(info.name),
				parentKey = parentName and key(parentName) or nil,
			}
		end
	end
	return zones
end

function ns.ZoneCount()
	return #buildIndex()
end

-- For tests: forget the zone index so a new fake client can be read.
function ns.ResetZoneIndex()
	zones, zoneNames = nil, nil
end

function ns.ZoneName(map)
	zoneNames = zoneNames or {}
	if zoneNames[map] == nil then
		local info = map and C_Map.GetMapInfo(map)
		zoneNames[map] = info and info.name or false
	end
	return zoneNames[map] or nil
end

-- Narrows several matches down to one, preferring real zones over
-- continents and small sub-maps.
local function pick(matches, zoneType)
	if #matches == 1 then return matches[1] end
	local only
	for _, zone in ipairs(matches) do
		if zone.type == zoneType then
			if only then return nil end
			only = zone
		end
	end
	return only
end

local function choices(matches)
	local seen, list = {}, {}
	for _, zone in ipairs(matches) do
		seen[zone.name] = (seen[zone.name] or 0) + 1
	end
	for _, zone in ipairs(matches) do
		if seen[zone.name] > 1 and zone.parent then
			list[#list + 1] = zone.name .. ":" .. zone.parent
		else
			list[#list + 1] = zone.name
		end
	end
	table.sort(list)
	return list
end

-- Returns mapID, name; or nil, error table.
function ns.ResolveZone(text)
	text = strtrim(text or "")
	if text == "" then
		return nil, { kind = "error", reason = "nozone" }
	end
	local id = text:match("^#(%d+)$")
	if id then
		id = tonumber(id)
		local info = C_Map.GetMapInfo(id)
		if not info then
			return nil, { kind = "error", reason = "nomap", map = id }
		end
		return id, info.name
	end

	local name, parent = text:match("^(.-):(.+)$")
	name = key(name or text)
	parent = parent and key(parent)
	if name == "" then
		return nil, { kind = "error", reason = "nozone" }
	end

	local _, zoneType = mapTypes()
	local exact, partial = {}, {}
	for _, zone in ipairs(buildIndex()) do
		if not parent or zone.parentKey == parent then
			if zone.key == name then
				exact[#exact + 1] = zone
			elseif zone.key:find(name, 1, true) then
				partial[#partial + 1] = zone
			end
		end
	end

	local matches = #exact > 0 and exact or partial
	if #matches == 0 then
		return nil, { kind = "error", reason = "notfound", zone = text }
	end
	local zone = pick(matches, zoneType)
	if zone then
		return zone.id, zone.name
	end
	if #matches > MAX_CHOICES then
		return nil, { kind = "error", reason = "toomany", zone = text }
	end
	return nil, { kind = "error", reason = "ambiguous", zone = text, choices = choices(matches) }
end

-- Turns the separators people type into plain "x y". TomTom reads
-- "12.3 45.6", "12,3 45,6" and "12.3, 45.6"; Wayward also reads "12.3,45.6".
local function normalize(text)
	text = text:gsub("(%d%.%d+),%s*(%d)", "%1 %2")
	text = text:gsub("(%d)[%.,] (%d)", "%1 %2")
	text = text:gsub("(%d),(%d)", "%1.%2")
	return text
end

local function number(word)
	if not word or word:find("^#") then return nil end
	return tonumber(word)
end

-- Reads "[zone] x y [title]" the way TomTom's /way does: the zone is every
-- word before the first number. Without a zone it uses defaultMap, or the
-- zone you're in. Returns a result table:
--   { kind = "point", map, x, y (0 to 1), title, zone, zoneGiven }
--   { kind = "error", reason, ... } where reason is usage, nozone, notfound,
--     ambiguous, toomany, range, nomap or nowhere
function ns.Parse(input, defaultMap)
	local words = {}
	for word in normalize(input or ""):gmatch("%S+") do
		words[#words + 1] = word
	end
	if #words == 0 then
		return { kind = "error", reason = "usage" }
	end

	local first
	for i, word in ipairs(words) do
		if number(word) then
			first = i
			break
		end
	end
	local x, y = first and number(words[first]), first and number(words[first + 1])
	if not x or not y then
		return { kind = "error", reason = "usage" }
	end
	if x < 0 or x > 100 or y < 0 or y > 100 then
		return { kind = "error", reason = "range" }
	end

	local map, zone
	if first == 1 then
		map = defaultMap or C_Map.GetBestMapForUnit("player")
		if not map then
			return { kind = "error", reason = "nowhere" }
		end
		zone = ns.ZoneName(map)
	else
		local err
		map, err = ns.ResolveZone(table.concat(words, " ", 1, first - 1))
		if not map then return err end
		zone = err
	end

	local title = table.concat(words, " ", first + 2)
	return {
		kind = "point",
		map = map,
		x = x / 100,
		y = y / 100,
		title = title ~= "" and title or nil,
		zone = zone,
		zoneGiven = first > 1,
	}
end

local REASONS = {
	usage = "Use /ww [zone] x y [title], like /ww Elwynn Forest 42.1 65.3 Goldshire inn.",
	nozone = "Name a zone, or leave it out to use the zone you're in.",
	notfound = "No zone called \"%s\".",
	toomany = "\"%s\" matches too many zones. Be more specific.",
	ambiguous = "Which \"%s\"? %s",
	range = "Coordinates go from 0 to 100.",
	nomap = "No map with ID %s.",
	nowhere = "Can't tell which zone you're in here. Name the zone.",
}

function ns.ParseErrorText(result)
	local text = REASONS[result.reason] or REASONS.usage
	if result.reason == "ambiguous" then
		return text:format(result.zone, table.concat(result.choices, ", "))
	elseif result.reason == "nomap" then
		return text:format(tostring(result.map))
	end
	return text:format(result.zone or "")
end

function ns.PrintParseError(result)
	ns.Print(ns.ParseErrorText(result))
end

local function coord(value)
	return ("%.1f"):format(value * 100)
end

function ns.FormatCoords(x, y)
	return coord(x) .. ", " .. coord(y)
end

-- A /way line anyone with TomTom can paste. Uses the zone's name when that
-- name leads back to the same map, otherwise its map ID.
function ns.WayString(entry)
	local zone = entry.zone
	if not zone or ns.ResolveZone(zone) ~= entry.map then
		zone = "#" .. entry.map
	end
	local line = ("/way %s %s %s"):format(zone, coord(entry.x), coord(entry.y))
	if entry.title then
		line = line .. " " .. entry.title
	end
	return line
end

-- Where the player is standing, or nil where the client won't say.
function ns.PlayerPoint()
	local map = C_Map.GetBestMapForUnit("player")
	local position = map and C_Map.GetPlayerMapPosition(map, "player")
	if not position then return nil end
	local x, y = position:GetXY()
	if not x or (x == 0 and y == 0) then return nil end
	return { map = map, x = x, y = y, zone = ns.ZoneName(map) }
end

-- Distances

-- Where a map position is in the world: continent ID and world coordinates
-- in yards, or nil where the client can't say (instances, old clients).
function ns.WorldPos(map, x, y)
	if not map or not C_Map.GetWorldPosFromMapPos or not CreateVector2D then return nil end
	local ok, continent, pos = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x, y))
	if not ok or not continent or not pos then return nil end
	local wx, wy = pos:GetXY()
	if not wx or not wy then return nil end
	return continent, wx, wy
end

-- A spot never moves, so its world position is worked out once per session.
local worldCache = {}
local function entryWorld(entry)
	local key = entry.key or ("%d:%s:%s"):format(entry.map, entry.x, entry.y)
	local cached = worldCache[key]
	if cached == nil then
		local continent, wx, wy = ns.WorldPos(entry.map, entry.x, entry.y)
		cached = continent and { continent, wx, wy } or false
		worldCache[key] = cached
	end
	return cached or nil
end

-- Where the player is, for distances: { map, zone, continent, wx, wy }, or
-- nil where the client won't say.
function ns.Here()
	local point = ns.PlayerPoint()
	if not point then return nil end
	point.continent, point.wx, point.wy = ns.WorldPos(point.map, point.x, point.y)
	return point
end

-- Yards between two points, or nil when they're on different continents or
-- either position is unknown.
local function between(a, b)
	if not a or not b or a[1] ~= b[1] then return nil end
	local dx, dy = a[2] - b[2], a[3] - b[3]
	return math.sqrt(dx * dx + dy * dy)
end

-- Yards from here (from ns.Here) to an entry.
function ns.Distance(entry, here)
	if not here or not here.continent then return nil end
	return between(entryWorld(entry), { here.continent, here.wx, here.wy })
end

-- Yards between two entries or points.
function ns.DistanceBetween(a, b)
	return between(entryWorld(a), entryWorld(b))
end

function ns.FormatDistance(yards)
	if not yards then return nil end
	if yards < 10000 then
		return ("%d yd"):format(yards + 0.5)
	end
	return ("%.0fk yd"):format(yards / 1000)
end

-- Where an entry sits on another map (a zone's spot on its continent, a
-- city's on its zone), as 0 to 1 coordinates, or nil when it isn't there.
local rectCache = {}
function ns.PositionOnMap(entry, mapID)
	if entry.map == mapID then return entry.x, entry.y end
	if not C_Map.GetMapRectOnMap then return nil end
	local cacheKey = entry.map .. ">" .. mapID
	local rect = rectCache[cacheKey]
	if rect == nil then
		local ok, minX, maxX, minY, maxY = pcall(C_Map.GetMapRectOnMap, entry.map, mapID)
		if ok and minX and maxX and minY and maxY and maxX > minX and maxY > minY then
			rect = { minX, maxX, minY, maxY }
		else
			rect = false
		end
		rectCache[cacheKey] = rect
	end
	if not rect then return nil end
	local x = rect[1] + entry.x * (rect[2] - rect[1])
	local y = rect[3] + entry.y * (rect[4] - rect[3])
	if x < 0 or x > 1 or y < 0 or y > 1 then return nil end
	return x, y
end
