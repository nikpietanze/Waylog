-- The Wayward window: an Inbox tab of caught waypoints and a Book tab of
-- saved ones, built from the client's own templates (ButtonFrameTemplate,
-- TabSystem, ScrollBox, SearchBox, filter dropdown and context menus) so it
-- picks up Forever's art.
local _, ns = ...

local WIDTH, HEIGHT = 440, 540
local MIN_WIDTH, MIN_HEIGHT, MAX_WIDTH, MAX_HEIGHT = 380, 360, 900, 1000
local ROW_HEIGHT, HEADER_HEIGHT = 40, 26
local PORTRAIT = [[Interface\Icons\INV_Misc_Map_01]]
local EDIT_ICON = [[Interface\Buttons\UI-GuildButton-PublicNote-Up]]
local GRAY = { 0.62, 0.62, 0.62 }

local frame, scrollBox, filterDropdown, search, emptyText, statusText
local tabs, tabIDs, tabNames = nil, {}, {}
local footer = {}
local current = "inbox"
local shown = {} -- Entries the current tab shows, for Save all and Dismiss all.
local flashTimer

StaticPopupDialogs.WAYWARD_CONFIRM = {
	text = "%s",
	button1 = YES,
	button2 = NO,
	OnAccept = function(_, action) action() end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	preferredIndex = 3,
}

local function confirm(text, action)
	StaticPopup_Show("WAYWARD_CONFIRM", text, nil, action)
end

local function setIcon(texture, atlas, file)
	if atlas and C_Texture.GetAtlasInfo(atlas) then
		texture:SetAtlas(atlas)
	else
		texture:SetTexture(file)
	end
end

local function ago(when)
	if not when then return "" end
	local seconds = time() - when
	if seconds < 60 then return "just now" end
	if seconds < 3600 then return ("%dm ago"):format(seconds / 60) end
	if seconds < 86400 then return ("%dh ago"):format(seconds / 3600) end
	if seconds < 30 * 86400 then return ("%dd ago"):format(seconds / 86400) end
	return date("%b %d, %Y", when)
end

-- A short message in the footer, in place of the count, for a few seconds.
local function flash(text)
	if not statusText then return end
	statusText:SetText(text)
	if flashTimer then flashTimer:Cancel() end
	flashTimer = C_Timer.NewTimer(3, function()
		flashTimer = nil
		ns.Refresh()
	end)
end

local function go(entry)
	local ok, reason = ns.Go(entry)
	if ok then
		flash("Waypoint set: " .. (entry.title or entry.zone or "waypoint"))
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
	else
		ns.Print(reason)
	end
end

local function save(entry)
	ns.SaveToBook(entry)
	flash("Saved to your book: " .. (entry.title or entry.zone or "waypoint"))
end

local function deleteEntry(entry)
	confirm(("Delete %s from your book?"):format(ns.Describe(entry)), function() ns.Delete(entry.key) end)
end

local function dismissZone(zone)
	local list = {}
	for _, entry in pairs(ns.db.inbox) do
		if entry.zone == zone then list[#list + 1] = entry end
	end
	ns.DismissMany(list)
end

local function showMenu(row, entry)
	MenuUtil.CreateContextMenu(row, function(_, root)
		root:CreateTitle(entry.title or entry.zone or "Waypoint")
		root:CreateButton("Set waypoint", function() go(entry) end)
		if current == "inbox" then
			root:CreateButton("Save to book", function() save(entry) end)
			root:CreateButton("Save and edit...", function()
				ns.OpenEditor(ns.SaveToBook(entry))
			end)
		else
			root:CreateButton("Edit...", function() ns.OpenEditor(entry) end)
		end
		root:CreateButton("Link in chat", function() ns.LinkInChat(entry) end)
		root:CreateDivider()
		if current == "inbox" then
			root:CreateButton("Dismiss", function() ns.Dismiss(entry.key) end)
			if entry.zone then
				root:CreateButton(("Dismiss all in %s"):format(entry.zone), function()
					confirm(("Dismiss every inbox waypoint in %s?"):format(entry.zone), function()
						dismissZone(entry.zone)
					end)
				end)
			end
		else
			root:CreateButton(RED_FONT_COLOR:WrapTextInColorCode("Delete"), function() deleteEntry(entry) end)
		end
	end)
end

local function showTooltip(row)
	local entry = row.entry
	if not entry or not ns.db.tooltips then return end
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	GameTooltip:SetText(entry.title or entry.zone or "Waypoint")
	GameTooltip:AddLine(("%s  %s"):format(entry.zone or ("#" .. entry.map), ns.FormatCoords(entry.x, entry.y)), 1, 1, 1)
	if entry.note then
		GameTooltip:AddLine(entry.note, 1, 0.82, 0, true)
	end
	if entry.tags and #entry.tags > 0 then
		GameTooltip:AddLine("Tags: " .. ns.TagText(entry), 0.8, 0.8, 0.8, true)
	end
	GameTooltip:AddLine(("Set with %s %s"):format(ns.SourceLabel(entry.source), ago(entry.added)), unpack(GRAY))
	if (entry.count or 1) > 1 then
		GameTooltip:AddLine(("Set %d times, last %s"):format(entry.count, ago(entry.seen)), unpack(GRAY))
	end
	if entry.savedAt then
		GameTooltip:AddLine("Saved " .. ago(entry.savedAt), unpack(GRAY))
	end
	if entry.char and entry.char ~= ns.PlayerName() then
		GameTooltip:AddLine("By " .. entry.char, unpack(GRAY))
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddDoubleLine("Click", "Set waypoint", 1, 0.82, 0, 1, 1, 1)
	GameTooltip:AddDoubleLine("Shift-click", "Link in chat", 1, 0.82, 0, 1, 1, 1)
	GameTooltip:AddDoubleLine("Right-click", "More", 1, 0.82, 0, 1, 1, 1)
	GameTooltip:Show()
end

local function iconButton(parent, tooltip)
	local button = CreateFrame("Button", nil, parent)
	button:SetSize(20, 20)
	button.icon = button:CreateTexture(nil, "ARTWORK")
	button.icon:SetPoint("CENTER")
	button.icon:SetSize(16, 16)
	button.icon:SetAlpha(0.7)
	button:SetScript("OnEnter", function(self)
		self.icon:SetAlpha(1)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(self.tooltip or tooltip)
		GameTooltip:Show()
		parent:LockHighlight() -- Keep the row lit while the pointer is on its button.
	end)
	button:SetScript("OnLeave", function(self)
		self.icon:SetAlpha(0.7)
		GameTooltip:Hide()
		parent:UnlockHighlight()
	end)
	return button
end

local function buildRow(row)
	row.stripe = row:CreateTexture(nil, "BACKGROUND")
	row.stripe:SetAllPoints()
	row.stripe:SetColorTexture(1, 1, 1, 0.03)

	row.highlight = row:CreateTexture(nil, "HIGHLIGHT")
	row.highlight:SetAllPoints()
	row.highlight:SetColorTexture(1, 0.82, 0, 0.08)

	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(24, 24)
	row.icon:SetPoint("LEFT", 8, 0)

	row.second = iconButton(row)
	row.second:SetPoint("RIGHT", -8, 0)
	row.first = iconButton(row)
	row.first:SetPoint("RIGHT", row.second, "LEFT", -4, 0)

	row.title = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.title:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, 2)
	row.title:SetPoint("RIGHT", row.first, "LEFT", -6, 0)
	row.title:SetJustifyH("LEFT")
	row.title:SetWordWrap(false)

	row.detail = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	row.detail:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -3)
	row.detail:SetPoint("RIGHT", row.first, "LEFT", -6, 0)
	row.detail:SetJustifyH("LEFT")
	row.detail:SetWordWrap(false)
	row.detail:SetTextColor(unpack(GRAY))

	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	row:SetScript("OnClick", function(self, button)
		local entry = self.entry
		if not entry then return end
		if button == "RightButton" then
			showMenu(self, entry)
		elseif IsShiftKeyDown() then
			ns.LinkInChat(entry)
		else
			go(entry)
		end
	end)
	row:SetScript("OnEnter", showTooltip)
	row:SetScript("OnLeave", function() GameTooltip:Hide() end)
	row.built = true
end

local function detailLine(entry, grouped)
	local parts = {}
	if not grouped then parts[#parts + 1] = entry.zone or ("#" .. entry.map) end
	parts[#parts + 1] = ns.FormatCoords(entry.x, entry.y)
	if current == "inbox" then
		parts[#parts + 1] = ns.SourceLabel(entry.source)
		parts[#parts + 1] = ago(entry.seen)
		if (entry.count or 1) > 1 then parts[#parts + 1] = ("x%d"):format(entry.count) end
	else
		if entry.tags and #entry.tags > 0 then parts[#parts + 1] = ns.TagText(entry) end
		if entry.note then parts[#parts + 1] = entry.note end
	end
	return table.concat(parts, "  ·  ")
end

local function initRow(row, data)
	if not row.built then buildRow(row) end
	local entry = data.entry
	row.entry = entry
	row.stripe:SetShown(data.index % 2 == 0)
	row.title:SetText(entry.title or entry.zone or "Waypoint")
	row.title:SetTextColor(entry.title and 1 or 0.85, entry.title and 1 or 0.85, entry.title and 1 or 0.85)
	row.detail:SetText(detailLine(entry, data.grouped))

	if current == "inbox" then
		setIcon(row.icon, "Waypoint-MapPin-Untracked", PORTRAIT)
		setIcon(row.first.icon, "common-icon-plus", [[Interface\Buttons\UI-PlusButton-Up]])
		row.first.tooltip = "Save to book"
		row.first:SetScript("OnClick", function() save(entry) end)
		setIcon(row.second.icon, "common-icon-redx", [[Interface\Buttons\UI-StopButton]])
		row.second.tooltip = "Dismiss"
		row.second:SetScript("OnClick", function() ns.Dismiss(entry.key) end)
	else
		setIcon(row.icon, "Waypoint-MapPin-Tracked", PORTRAIT)
		row.first.icon:SetTexture(EDIT_ICON)
		row.first.tooltip = "Edit"
		row.first:SetScript("OnClick", function() ns.OpenEditor(entry) end)
		setIcon(row.second.icon, "common-icon-delete", [[Interface\Buttons\UI-StopButton]])
		row.second.tooltip = "Delete"
		row.second:SetScript("OnClick", function() deleteEntry(entry) end)
	end
end

local function buildHeader(header)
	header.background = header:CreateTexture(nil, "BACKGROUND")
	header.background:SetAllPoints()
	header.background:SetColorTexture(1, 0.82, 0, 0.06)

	header.line = header:CreateTexture(nil, "ARTWORK")
	header.line:SetPoint("BOTTOMLEFT")
	header.line:SetPoint("BOTTOMRIGHT")
	header.line:SetHeight(1)
	header.line:SetColorTexture(1, 0.82, 0, 0.25)

	header.toggle = header:CreateTexture(nil, "ARTWORK")
	header.toggle:SetSize(12, 12)
	header.toggle:SetPoint("LEFT", 10, 0)

	header.text = header:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	header.text:SetPoint("LEFT", header.toggle, "RIGHT", 8, 0)

	header.count = header:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	header.count:SetPoint("LEFT", header.text, "RIGHT", 6, 0)

	header.highlight = header:CreateTexture(nil, "HIGHLIGHT")
	header.highlight:SetAllPoints()
	header.highlight:SetColorTexture(1, 0.82, 0, 0.06)

	header:SetScript("OnClick", function(self)
		local key = current .. ":" .. self.zone
		ns.db.collapsed[key] = not ns.db.collapsed[key] or nil
		ns.Refresh()
	end)
	header.built = true
end

local function initHeader(header, data)
	if not header.built then buildHeader(header) end
	header.zone = data.zone
	header.text:SetText(data.zone)
	header.count:SetText(data.count)
	if data.collapsed then
		setIcon(header.toggle, "common-icon-plus", [[Interface\Buttons\UI-PlusButton-Up]])
	else
		setIcon(header.toggle, "common-icon-minus", [[Interface\Buttons\UI-MinusButton-Up]])
	end
end

local function buildDataProvider(results, grouped)
	local provider = CreateDataProvider()
	local index = 0
	local function add(entry)
		index = index + 1
		provider:Insert({ entry = entry, index = index, grouped = grouped })
	end
	if not grouped then
		for _, entry in ipairs(results) do add(entry) end
		return provider
	end
	local i = 1
	while i <= #results do
		local zone = results[i].zone or "?"
		local j = i
		while j <= #results and (results[j].zone or "?") == zone do j = j + 1 end
		local collapsed = ns.db.collapsed[current .. ":" .. zone] or false
		provider:Insert({ header = true, zone = zone, count = j - i, collapsed = collapsed })
		if not collapsed then
			index = 0
			for k = i, j - 1 do add(results[k]) end
		end
		i = j
	end
	return provider
end

local EMPTY = {
	inbox = "Nothing caught yet.\n\nUse /way like you always do,\nand your waypoints show up here.",
	book = "Your book is empty.\n\nSave waypoints from the Inbox,\nor use /ww like /way to save one directly.",
	filtered = "Nothing matches.\n\nClear the search or filters to see everything.",
}

local function updateTabs()
	if not tabs then return end
	for name, id in pairs(tabIDs) do
		local button = tabs:GetTabButton(id)
		local label = name == "inbox" and "Inbox" or "Book"
		local count = ns.Count(name)
		button.tabText = count > 0 and ("%s (%d)"):format(label, count) or label
		button:UpdateTabText()
	end
	tabs:MarkDirty()
	local unseen = (ns.db.unseen or 0) > 0 and current ~= "inbox"
	local inboxTab = tabs:GetTabButton(tabIDs.inbox)
	if inboxTab.SetTabNotification then
		inboxTab:SetTabNotification(unseen)
	end
end

local function updateFooter(count)
	local inbox = current == "inbox"
	footer.saveAll:SetShown(inbox)
	footer.dismissAll:SetShown(inbox)
	footer.addHere:SetShown(not inbox)
	footer.saveAll:SetEnabled(count > 0)
	footer.dismissAll:SetEnabled(count > 0)
	if not flashTimer then
		local total = ns.Count(current)
		if count == total then
			statusText:SetText(("%d %s"):format(total, total == 1 and "waypoint" or "waypoints"))
		else
			statusText:SetText(("%d of %d shown"):format(count, total))
		end
	end
end

-- Redraws the list. Pass true to start at the top, as on a tab switch.
function ns.Refresh(toTop)
	if not frame then return end
	if not frame:IsShown() then return end
	if current == "inbox" then ns.db.unseen = 0 end
	local filters = ns.Filters(current)
	shown = ns.Query(current, search:GetText())
	scrollBox:SetDataProvider(buildDataProvider(shown, filters.group),
		toTop and ScrollBoxConstants.DiscardScrollPosition or ScrollBoxConstants.RetainScrollPosition)
	if #shown == 0 then
		emptyText:SetText(ns.Count(current) == 0 and EMPTY[current] or EMPTY.filtered)
		emptyText:Show()
	else
		emptyText:Hide()
	end
	updateTabs()
	updateFooter(#shown)
	filterDropdown:ValidateResetState()
end

local function selectTab(name)
	current = name
	ns.db.tab = name
	if tabs then tabs:SetTabVisuallySelected(tabIDs[name]) end
	search:SetText("")
	ns.Refresh(true)
end

local function setupFilterMenu(_, root)
	local f = ns.Filters(current)
	local function changed()
		ns.Refresh()
		return MenuResponse.Refresh
	end

	local zone = root:CreateButton("Zone")
	local function zoneRadio(label, value)
		zone:CreateRadio(label, function() return f.zone == value end, function()
			f.zone = value
			return changed()
		end)
	end
	zoneRadio("All zones", ns.ALL)
	zoneRadio("Current zone", ns.HERE)
	local zones = ns.ZonesIn(current)
	if #zones > 0 then zone:CreateDivider() end
	for _, name in ipairs(zones) do zoneRadio(name, name) end

	local source = root:CreateButton("Source")
	for _, s in ipairs(ns.SOURCES) do
		source:CreateCheckbox(s.label, function() return not f.sources[s.key] end, function()
			f.sources[s.key] = not f.sources[s.key] or nil
			return changed()
		end)
	end

	local age = root:CreateButton(current == "book" and "Saved" or "Last set")
	for _, a in ipairs(ns.AGES) do
		age:CreateRadio(a.label, function() return f.age == a.key end, function()
			f.age = a.key
			return changed()
		end)
	end

	local me = ns.PlayerName()
	local char = root:CreateButton("Character")
	char:CreateRadio("All characters", function() return f.char == ns.ALL end, function()
		f.char = ns.ALL
		return changed()
	end)
	char:CreateRadio(("Only %s"):format(me and me:match("^[^-]+") or "this character"),
		function() return f.char ~= ns.ALL end, function()
			f.char = "this"
			return changed()
		end)

	if current == "book" then
		local tags = ns.AllTags()
		if #tags > 0 then
			local tag = root:CreateButton("Tag")
			tag:CreateRadio("All tags", function() return f.tag == ns.ALL end, function()
				f.tag = ns.ALL
				return changed()
			end)
			tag:CreateDivider()
			for _, name in ipairs(tags) do
				tag:CreateRadio(name, function() return f.tag == name end, function()
					f.tag = name
					return changed()
				end)
			end
		end
	end

	root:CreateDivider()
	root:CreateCheckbox("Group by zone", function() return f.group end, function()
		f.group = not f.group
		return changed()
	end)
end

local function savePosition()
	local point, _, relativePoint, x, y = frame:GetPoint()
	ns.db.window = ns.db.window or {}
	local w = ns.db.window
	w.point, w.relativePoint, w.x, w.y = point, relativePoint, x, y
	w.width, w.height = frame:GetSize()
end

local function restorePosition()
	local w = ns.db.window
	frame:ClearAllPoints()
	if w and w.point then
		frame:SetPoint(w.point, UIParent, w.relativePoint, w.x, w.y)
		frame:SetSize(w.width or WIDTH, w.height or HEIGHT)
	else
		frame:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
		frame:SetSize(WIDTH, HEIGHT)
	end
end

local function footerButton(text, width, onClick)
	local button = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	button:SetSize(width, 22)
	button:SetText(text)
	button:SetScript("OnClick", onClick)
	return button
end

local function create()
	if frame then return end

	frame = CreateFrame("Frame", "WaywardFrame", UIParent, "ButtonFrameTemplate")
	frame:SetToplevel(true)
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:SetResizable(true)
	frame:SetResizeBounds(MIN_WIDTH, MIN_HEIGHT, MAX_WIDTH, MAX_HEIGHT)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		savePosition()
	end)
	frame:SetTitle("Wayward")
	frame:SetPortraitToAsset(PORTRAIT)
	restorePosition()
	frame:Hide()
	tinsert(UISpecialFrames, "WaywardFrame")

	local resize = CreateFrame("Button", nil, frame, "PanelResizeButtonTemplate")
	resize:SetPoint("BOTTOMRIGHT", -2, 2)
	resize:Init(frame, MIN_WIDTH, MIN_HEIGHT, MAX_WIDTH, MAX_HEIGHT)
	resize:SetOnResizeStoppedCallback(savePosition)

	search = CreateFrame("EditBox", nil, frame, "SearchBoxTemplate")
	search:SetHeight(20)
	search:SetPoint("TOPLEFT", 66, -32)
	search:SetPoint("RIGHT", frame, "RIGHT", -128, 0)
	search:SetAutoFocus(false)
	search:HookScript("OnTextChanged", function() ns.Refresh() end)

	filterDropdown = CreateFrame("DropdownButton", nil, frame, "WowStyle1FilterDropdownTemplate")
	filterDropdown:SetPoint("TOPRIGHT", -14, -32) -- Sizes itself to its text.
	filterDropdown:SetupMenu(setupFilterMenu)
	filterDropdown:SetDefaultCallback(function()
		ns.ResetFilters(current)
		ns.Refresh()
	end)
	filterDropdown:SetIsDefaultCallback(function() return ns.IsDefaultFilters(current) end)

	scrollBox = CreateFrame("Frame", nil, frame.Inset, "WowScrollBoxList")
	scrollBox:SetPoint("TOPLEFT", 4, -4)
	scrollBox:SetPoint("BOTTOMRIGHT", -22, 4)
	local scrollBar = CreateFrame("EventFrame", nil, frame.Inset, "MinimalScrollBar")
	scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 6, 0)
	scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 6, 0)

	local view = CreateScrollBoxListLinearView()
	view:SetElementFactory(function(factory, data)
		if data.header then
			factory("WaywardHeaderTemplate", initHeader)
		else
			factory("WaywardRowTemplate", initRow)
		end
	end)
	view:SetElementExtentCalculator(function(_, data)
		return data.header and HEADER_HEIGHT or ROW_HEIGHT
	end)
	ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)

	emptyText = frame.Inset:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	emptyText:SetPoint("CENTER", 0, 20)
	emptyText:SetWidth(320)
	emptyText:SetJustifyH("CENTER")

	footer.saveAll = footerButton("Save all", 96, function()
		local list = shown
		if #list == 0 then return end
		confirm(("Save %d %s to your book?"):format(#list, #list == 1 and "waypoint" or "waypoints"), function()
			ns.SaveMany(list)
		end)
	end)
	footer.saveAll:SetPoint("BOTTOMLEFT", 6, 4)
	footer.dismissAll = footerButton("Dismiss all", 96, function()
		local list = shown
		if #list == 0 then return end
		confirm(("Dismiss %d %s?"):format(#list, #list == 1 and "waypoint" or "waypoints"), function()
			ns.DismissMany(list)
		end)
	end)
	footer.dismissAll:SetPoint("LEFT", footer.saveAll, "RIGHT", 4, 0)
	footer.addHere = footerButton("Add my location", 130, function()
		local point = ns.PlayerPoint()
		if not point then
			ns.Print("Can't read your position here.")
			return
		end
		point.title = UnitExists("target") and UnitName("target") or nil
		ns.OpenEditor(ns.SaveToBook(point, "here"))
	end)
	footer.addHere:SetPoint("BOTTOMLEFT", 6, 4)

	statusText = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	statusText:SetPoint("BOTTOMRIGHT", -26, 10)
	statusText:SetPoint("LEFT", footer.dismissAll, "RIGHT", 8, 0)
	statusText:SetJustifyH("RIGHT")
	statusText:SetWordWrap(false)

	tabs = CreateFrame("Frame", nil, frame, "TabSystemTemplate")
	tabs.minTabWidth, tabs.maxTabWidth = 100, 150
	tabs:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 22, 2)
	tabs:SetTabSelectedCallback(function(tabID)
		selectTab(tabNames[tabID])
		return true -- selectTab already selected it.
	end)
	for _, name in ipairs({ "inbox", "book" }) do
		local id = tabs:AddTab(name == "inbox" and "Inbox" or "Book")
		tabIDs[name], tabNames[id] = id, name
	end
	tabs:GetTabButton(tabIDs.inbox):SetTooltipText("Waypoints you set with /way, waiting to be saved")
	tabs:GetTabButton(tabIDs.book):SetTooltipText("Your saved waypoints, on every character")

	frame:HookScript("OnShow", function()
		PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN)
		selectTab(ns.db.tab == "book" and "book" or "inbox")
	end)
	frame:HookScript("OnHide", function()
		PlaySound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE)
		if ns.CloseEditor then ns.CloseEditor() end
	end)
end

function ns.ShowWindow(tab)
	create()
	if tab then ns.db.tab = tab end
	if frame:IsShown() then
		selectTab(ns.db.tab)
	else
		frame:Show()
	end
end

function ns.ToggleWindow()
	create()
	if frame:IsShown() then
		frame:Hide()
	else
		frame:Show()
	end
end

function ns.WindowFrame()
	return frame
end

-- Key binding (Esc > Options > Keybindings > AddOns > Wayward).
BINDING_HEADER_WAYWARD = "Wayward"
BINDING_NAME_WAYWARD_TOGGLE = "Open or close Wayward"
function Wayward_Toggle()
	ns.ToggleWindow()
end
