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
-- word before the first number. Returns a result table:
--   { kind = "point", map, x, y (0 to 1), title, zone }
--   { kind = "error", reason, ... } where reason is usage, nozone, notfound,
--     ambiguous, toomany, range, nomap or nowhere
function ns.Parse(input)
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
		map = C_Map.GetBestMapForUnit("player")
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
