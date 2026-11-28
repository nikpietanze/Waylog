-- The Wayward window: an Inbox tab of caught waypoints and a Book tab of
-- saved ones, built from the client's own templates (ButtonFrameTemplate,
-- TabSystem, ScrollBox, SearchBox, filter dropdown and context menus) so it
-- picks up Forever's art.
local _, ns = ...

local WIDTH, HEIGHT = 440, 540
local MIN_WIDTH, MIN_HEIGHT, MAX_WIDTH, MAX_HEIGHT = 380, 360, 900, 1000
local ROW_HEIGHT, HEADER_HEIGHT = 40, 26
local INSET_TOP, INSET_TOP_WITH_CHIPS = -60, -84
local UNDO_SECONDS = 10
local MOVED_YARDS = 15 -- How far you walk before "Nearest" re-sorts.
local PORTRAIT = [[Interface\Icons\INV_Misc_Map_01]]
local EDIT_ICON = [[Interface\Buttons\UI-GuildButton-PublicNote-Up]]
local GRAY = { 0.62, 0.62, 0.62 }
local GOLD = { 1, 0.82, 0 }

local frame, scrollBox, filterDropdown, search, emptyText, statusText, undoButton, clearButton, chipBar
local tabs, tabIDs, tabNames = nil, {}, {}
local footer = {}
local chips = {}
local current = "inbox"
local shown = {} -- Entries the current tab shows, in order.
local visible = {} -- Entries with a row (not in a collapsed zone), in order.
local selected = {} -- Key -> true.
local anchor -- Key of the last row Ctrl-clicked, for Shift-click ranges.
local here -- Where the player was at the last redraw (ns.Here()).
local flashTimer, ticker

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

-- The popup's edit box moved between client versions.
local function popupEditBox(dialog)
	return dialog and (dialog.GetEditBox and dialog:GetEditBox() or dialog.editBox or dialog.EditBox)
end

StaticPopupDialogs.WAYWARD_TAGS = {
	text = "%s",
	button1 = ACCEPT,
	button2 = CANCEL,
	hasEditBox = true,
	maxLetters = 80,
	OnAccept = function(dialog, action)
		local box = popupEditBox(dialog)
		if box then action(box:GetText()) end
	end,
	EditBoxOnEnterPressed = function(box, action)
		action(box:GetText())
		box:GetParent():Hide()
	end,
	EditBoxOnEscapePressed = function(box) box:GetParent():Hide() end,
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
ns.SetIconTexture = setIcon

-- The icon an entry shows in the list and on the map.
function ns.EntryTexture(texture, entry, inInbox)
	local icon = ns.Icon(entry.icon)
	if icon then
		texture:SetTexture(icon.file)
	elseif inInbox then
		setIcon(texture, "Waypoint-MapPin-Untracked", PORTRAIT)
	else
		setIcon(texture, "Waypoint-MapPin-Tracked", PORTRAIT)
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

local function plural(n, one)
	return ("%d %s"):format(n, n == 1 and one or one .. "s")
end

local function capitalize(text)
	return (text:gsub("^%l", string.upper))
end

local function chatOpen()
	if ChatFrameUtil and ChatFrameUtil.GetActiveWindow then return ChatFrameUtil.GetActiveWindow() ~= nil end
	if ChatEdit_GetActiveWindow then return ChatEdit_GetActiveWindow() ~= nil end
	return false
end

-- Footer messages

-- The footer's right side, right to left: Clear (while rows are selected),
-- Undo (after an action), then the status text.
local function layoutStatus()
	undoButton:ClearAllPoints()
	if clearButton:IsShown() then
		undoButton:SetPoint("RIGHT", clearButton, "LEFT", -4, 0)
	else
		undoButton:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -24, 4)
	end
	statusText:ClearAllPoints()
	statusText:SetPoint("BOTTOM", frame, "BOTTOM", 0, 10)
	statusText:SetPoint("LEFT", footer.last, "RIGHT", 8, 0)
	if undoButton:IsShown() then
		statusText:SetPoint("RIGHT", undoButton, "LEFT", -6, 0)
	elseif clearButton:IsShown() then
		statusText:SetPoint("RIGHT", clearButton, "LEFT", -6, 0)
	else
		statusText:SetPoint("RIGHT", frame, "RIGHT", -26, 0)
	end
end

-- A short message in the footer, in place of the count, for a few seconds.
-- With undoable set, an Undo button sits beside it.
local function flash(text, undoable)
	if not statusText then return end
	statusText:SetText(text)
	undoButton:SetShown(undoable and true or false)
	layoutStatus()
	if flashTimer then flashTimer:Cancel() end
	flashTimer = C_Timer.NewTimer(undoable and UNDO_SECONDS or 3, function()
		flashTimer = nil
		undoButton:Hide()
		layoutStatus()
		ns.Refresh()
	end)
end

-- Shows what an undoable action did, with the Undo button.
local function done(label)
	if label then flash(capitalize(label), true) end
end

local function undo()
	local label = ns.Undo()
	if label then
		flash("Undone: " .. label)
	else
		flash("Nothing to undo")
	end
end

-- Actions

local function go(entry)
	local ok, reason = ns.Go(entry)
	if ok then
		flash("Waypoint set: " .. (entry.title or entry.zone or "waypoint"))
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
	else
		ns.Print(reason)
	end
end

local function save(list)
	done(ns.SaveMany(list))
end

local function dismiss(list)
	done(ns.DismissMany(list))
end

local function delete(list)
	done(ns.DeleteMany(list))
end

local function tag(list)
	if #list == 0 then return end
	StaticPopup_Show("WAYWARD_TAGS", ("Add tags to %s (separate with commas):"):format(
		#list == 1 and (list[1].title or list[1].zone or "this waypoint") or plural(#list, "waypoint")), nil,
		function(text) done(ns.AddTags(list, text)) end)
end

local function route(list)
	local function set()
		local n, reason = ns.SetRoute(list)
		if n > 0 then
			flash(("%s set, nearest first"):format(plural(n, "waypoint")))
		else
			ns.Print(reason)
		end
	end
	if #list > 10 then
		confirm(("Set %d waypoints in TomTom?"):format(#list), set)
	else
		set()
	end
end

local function dismissZone(zone)
	local list = {}
	for _, entry in pairs(ns.db.inbox) do
		if entry.zone == zone then list[#list + 1] = entry end
	end
	dismiss(list)
end

-- Selection

local function selectionList()
	local list = {}
	for _, entry in ipairs(shown) do
		if selected[entry.key] then list[#list + 1] = entry end
	end
	return list
end

local function selectionCount()
	local n = 0
	for _ in pairs(selected) do n = n + 1 end
	return n
end

local function clearSelection()
	wipe(selected)
	anchor = nil
	ns.Refresh()
end

-- What the footer buttons and the More menu act on: the selection, or else
-- everything the filters show.
local function targetList()
	local list = selectionList()
	if #list > 0 then return list, true end
	return shown, false
end

local function toggleSelected(entry)
	selected[entry.key] = not selected[entry.key] or nil
	anchor = entry.key
	ns.Refresh()
end

-- Selects from the last Ctrl-clicked row to this one, wherever the list has
-- moved it since.
local function selectRange(entry, pos)
	local from = pos
	for i, e in ipairs(visible) do
		if e.key == anchor then from = i end
	end
	local step = pos >= from and 1 or -1
	for i = from, pos, step do
		if visible[i] then selected[visible[i].key] = true end
	end
	anchor = entry.key
	ns.Refresh()
end

-- Menus

local function iconMenu(parent, list)
	local menu = parent:CreateButton("Icon")
	menu:CreateRadio("None", function()
		for _, entry in ipairs(list) do
			if entry.icon then return false end
		end
		return true
	end, function() done(ns.SetIcon(list, nil)) end)
	for _, icon in ipairs(ns.ICONS) do
		menu:CreateRadio(("|T%s:14:14|t %s"):format(icon.file, icon.label), function()
			for _, entry in ipairs(list) do
				if entry.icon ~= icon.key then return false end
			end
			return true
		end, function() done(ns.SetIcon(list, icon.key)) end)
	end
end

local function showSelectionMenu(row, list)
	MenuUtil.CreateContextMenu(row, function(_, root)
		root:CreateTitle(plural(#list, "waypoint") .. " selected")
		if current == "inbox" then
			root:CreateButton(("Save %d to book"):format(#list), function() save(list) end)
		else
			root:CreateButton("Add tags...", function() tag(list) end)
			iconMenu(root, list)
		end
		root:CreateButton("Set as TomTom route", function() route(list) end)
		root:CreateButton("Export...", function() ns.OpenExport(list) end)
		root:CreateDivider()
		root:CreateButton("Clear selection", clearSelection)
		if current == "inbox" then
			root:CreateButton(("Dismiss %d"):format(#list), function() dismiss(list) end)
		else
			root:CreateButton(RED_FONT_COLOR:WrapTextInColorCode(("Delete %d"):format(#list)), function() delete(list) end)
		end
	end)
end

local function showMenu(row, entry)
	if selected[entry.key] and selectionCount() > 1 then
		showSelectionMenu(row, selectionList())
		return
	end
	MenuUtil.CreateContextMenu(row, function(_, root)
		root:CreateTitle(entry.title or entry.zone or "Waypoint")
		root:CreateButton("Set waypoint", function() go(entry) end)
		if ns.ShowOnMap then
			root:CreateButton("Show on world map", function() ns.ShowOnMap(entry) end)
		end
		if current == "inbox" then
			root:CreateButton("Save to book", function() save({ entry }) end)
			root:CreateButton("Save and edit...", function()
				ns.OpenEditor(ns.SaveToBook(entry))
			end)
		else
			root:CreateButton("Edit...", function() ns.OpenEditor(entry) end)
			iconMenu(root, { entry })
		end
		root:CreateButton("Link in chat", function() ns.LinkInChat(entry) end)
		root:CreateButton(selected[entry.key] and "Deselect" or "Select", function()
			toggleSelected(entry)
		end)
		root:CreateDivider()
		if current == "inbox" then
			root:CreateButton("Dismiss", function() dismiss({ entry }) end)
			if entry.zone then
				root:CreateButton(("Dismiss all in %s"):format(entry.zone), function() dismissZone(entry.zone) end)
			end
		else
			root:CreateButton(RED_FONT_COLOR:WrapTextInColorCode("Delete"), function() delete({ entry }) end)
		end
	end)
end

-- Shared by list rows and world map pins.
function ns.FillTooltip(tooltip, entry, hints)
	tooltip:SetText(entry.title or entry.zone or "Waypoint")
	local where = ("%s  %s"):format(entry.zone or ("#" .. entry.map), ns.FormatCoords(entry.x, entry.y))
	local yards = ns.Distance(entry, ns.Here())
	if yards then where = where .. "  ·  " .. ns.FormatDistance(yards) end
	tooltip:AddLine(where, 1, 1, 1)
	if entry.note then
		tooltip:AddLine(entry.note, GOLD[1], GOLD[2], GOLD[3], true)
	end
	if entry.tags and #entry.tags > 0 then
		tooltip:AddLine("Tags: " .. ns.TagText(entry), 0.8, 0.8, 0.8, true)
	end
	tooltip:AddLine(("Set with %s %s"):format(ns.SourceLabel(entry.source), ago(entry.added)), unpack(GRAY))
	if (entry.count or 1) > 1 then
		tooltip:AddLine(("Set %d times, last %s"):format(entry.count, ago(entry.seen)), unpack(GRAY))
	end
	if entry.savedAt then
		tooltip:AddLine("Saved " .. ago(entry.savedAt), unpack(GRAY))
	end
	if entry.char and entry.char ~= ns.PlayerName() then
		tooltip:AddLine("By " .. entry.char, unpack(GRAY))
	end
	if hints then
		tooltip:AddLine(" ")
		for _, hint in ipairs(hints) do
			tooltip:AddDoubleLine(hint[1], hint[2], GOLD[1], GOLD[2], GOLD[3], 1, 1, 1)
		end
	end
end

local function showTooltip(row)
	local entry = row.entry
	if not entry or not ns.db.tooltips then return end
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	local selecting = next(selected) ~= nil
	ns.FillTooltip(GameTooltip, entry, {
		{ "Click", "Set waypoint" },
		{ "Ctrl-click", selected[entry.key] and "Deselect" or "Select" },
		selecting and { "Shift-click", "Select up to here" } or { "Shift-click", "Link in chat" },
		{ "Right-click", "More" },
	})
	GameTooltip:Show()
end

-- Rows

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

local function onRowClick(row, button)
	local entry = row.entry
	if not entry then return end
	if button == "RightButton" then
		showMenu(row, entry)
	elseif IsControlKeyDown() then
		toggleSelected(entry)
	elseif IsShiftKeyDown() then
		if next(selected) and not chatOpen() then
			selectRange(entry, row.pos)
		else
			ns.LinkInChat(entry)
		end
	else
		go(entry)
	end
end

local function buildRow(row)
	row.stripe = row:CreateTexture(nil, "BACKGROUND")
	row.stripe:SetAllPoints()
	row.stripe:SetColorTexture(1, 1, 1, 0.03)

	row.selectedTexture = row:CreateTexture(nil, "BACKGROUND", nil, 1)
	row.selectedTexture:SetAllPoints()
	row.selectedTexture:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.16)

	row.selectedBar = row:CreateTexture(nil, "ARTWORK")
	row.selectedBar:SetPoint("TOPLEFT")
	row.selectedBar:SetPoint("BOTTOMLEFT")
	row.selectedBar:SetWidth(3)
	row.selectedBar:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.9)

	row.highlight = row:CreateTexture(nil, "HIGHLIGHT")
	row.highlight:SetAllPoints()
	row.highlight:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.08)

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
	row:SetScript("OnClick", onRowClick)
	row:SetScript("OnEnter", showTooltip)
	row:SetScript("OnLeave", function() GameTooltip:Hide() end)
	row.built = true
end

local function detailLine(entry, grouped)
	local parts = {}
	local yards = ns.Distance(entry, here)
	if yards then parts[#parts + 1] = ns.FormatDistance(yards) end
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
	row.pos = data.pos
	row.grouped = data.grouped
	local isSelected = selected[entry.key] or false
	row.stripe:SetShown(data.index % 2 == 0 and not isSelected)
	row.selectedTexture:SetShown(isSelected)
	row.selectedBar:SetShown(isSelected)
	row.title:SetText(entry.title or entry.zone or "Waypoint")
	local shade = entry.title and 1 or 0.85
	row.title:SetTextColor(shade, shade, shade)
	row.detail:SetText(detailLine(entry, data.grouped))
	ns.EntryTexture(row.icon, entry, current == "inbox")

	if current == "inbox" then
		setIcon(row.first.icon, "common-icon-plus", [[Interface\Buttons\UI-PlusButton-Up]])
		row.first.tooltip = "Save to book"
		row.first:SetScript("OnClick", function() save({ entry }) end)
		setIcon(row.second.icon, "common-icon-redx", [[Interface\Buttons\UI-StopButton]])
		row.second.tooltip = "Dismiss"
		row.second:SetScript("OnClick", function() dismiss({ entry }) end)
	else
		row.first.icon:SetTexture(EDIT_ICON)
		row.first.tooltip = "Edit"
		row.first:SetScript("OnClick", function() ns.OpenEditor(entry) end)
		setIcon(row.second.icon, "common-icon-delete", [[Interface\Buttons\UI-StopButton]])
		row.second.tooltip = "Delete"
		row.second:SetScript("OnClick", function() delete({ entry }) end)
	end
end

local function buildHeader(header)
	header.background = header:CreateTexture(nil, "BACKGROUND")
	header.background:SetAllPoints()
	header.background:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.06)

	header.line = header:CreateTexture(nil, "ARTWORK")
	header.line:SetPoint("BOTTOMLEFT")
	header.line:SetPoint("BOTTOMRIGHT")
	header.line:SetHeight(1)
	header.line:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.25)

	header.toggle = header:CreateTexture(nil, "ARTWORK")
	header.toggle:SetSize(12, 12)
	header.toggle:SetPoint("LEFT", 10, 0)

	header.text = header:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	header.text:SetPoint("LEFT", header.toggle, "RIGHT", 8, 0)

	header.count = header:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	header.count:SetPoint("LEFT", header.text, "RIGHT", 6, 0)

	header.distance = header:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	header.distance:SetPoint("RIGHT", -12, 0)

	header.highlight = header:CreateTexture(nil, "HIGHLIGHT")
	header.highlight:SetAllPoints()
	header.highlight:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.06)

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
	header.distance:SetText(data.nearest and ns.FormatDistance(data.nearest) or "")
	if data.collapsed then
		setIcon(header.toggle, "common-icon-plus", [[Interface\Buttons\UI-PlusButton-Up]])
	else
		setIcon(header.toggle, "common-icon-minus", [[Interface\Buttons\UI-MinusButton-Up]])
	end
end

local function buildDataProvider(results, grouped)
	local provider = CreateDataProvider()
	wipe(visible)
	local index = 0
	local function add(entry)
		index = index + 1
		visible[#visible + 1] = entry
		provider:Insert({ entry = entry, index = index, grouped = grouped, pos = #visible })
	end
	if not grouped then
		for _, entry in ipairs(results) do add(entry) end
		return provider
	end
	local i = 1
	while i <= #results do
		local zone = results[i].zone or "?"
		local j = i
		local nearest
		while j <= #results and (results[j].zone or "?") == zone do
			local yards = ns.Distance(results[j], here)
			if yards and (not nearest or yards < nearest) then nearest = yards end
			j = j + 1
		end
		local collapsed = ns.db.collapsed[current .. ":" .. zone] or false
		provider:Insert({ header = true, zone = zone, count = j - i, collapsed = collapsed, nearest = nearest })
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

-- Filter chips

local function chip(i)
	if chips[i] then return chips[i] end
	local button = CreateFrame("Button", nil, chipBar)
	button:SetHeight(18)
	button.background = button:CreateTexture(nil, "BACKGROUND")
	button.background:SetAllPoints()
	button.background:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.14)
	button.highlight = button:CreateTexture(nil, "HIGHLIGHT")
	button.highlight:SetAllPoints()
	button.highlight:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.14)
	button.text = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	button.text:SetPoint("LEFT", 6, 0)
	button.close = button:CreateTexture(nil, "ARTWORK")
	button.close:SetSize(10, 10)
	button.close:SetPoint("RIGHT", -4, 0)
	setIcon(button.close, "common-icon-redx", [[Interface\Buttons\UI-StopButton]])
	button:SetScript("OnClick", function(self) self.clear() end)
	button:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:SetText(self.hint)
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", function() GameTooltip:Hide() end)
	chips[i] = button
	return button
end

local function updateChips()
	local list = {}
	local active = ns.ActiveFilters(current)
	for _, filter in ipairs(active) do
		list[#list + 1] = {
			label = filter.label,
			hint = "Remove this filter",
			clear = function()
				filter.clear()
				ns.Refresh()
			end,
		}
	end
	if #active > 1 then
		list[#list + 1] = {
			label = "Clear all",
			hint = "Remove every filter",
			clear = function()
				ns.ResetFilters(current)
				ns.Refresh()
			end,
		}
	end

	local width = chipBar:GetWidth()
	if not width or width <= 0 then width = math.huge end
	local x = 0
	for i = 1, math.max(#list, #chips) do
		local item = list[i]
		if item then
			local button = chip(i)
			button.text:SetText(item.label)
			button.clear, button.hint = item.clear, item.hint
			local w = (button.text:GetStringWidth() or 60) + 24
			button:SetWidth(w)
			button:ClearAllPoints()
			button:SetPoint("LEFT", chipBar, "LEFT", x, 0)
			button:SetShown(x + w <= width)
			x = x + w + 4
		elseif chips[i] then
			chips[i]:Hide()
		end
	end

	local top = #list > 0 and INSET_TOP_WITH_CHIPS or INSET_TOP
	chipBar:SetShown(#list > 0)
	frame.Inset:ClearAllPoints()
	frame.Inset:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, top)
	frame.Inset:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -6, 26)
end

-- Tabs and footer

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
	local n = selectionCount()
	footer.save:SetShown(inbox)
	footer.dismiss:SetShown(inbox)
	footer.addHere:SetShown(not inbox and n == 0)
	footer.import:SetShown(not inbox and n == 0)
	footer.export:SetShown(not inbox and n == 0)
	footer.export:SetEnabled(count > 0)
	footer.tag:SetShown(not inbox and n > 0)
	footer.delete:SetShown(not inbox and n > 0)
	footer.last = inbox and footer.dismiss or (n > 0 and footer.delete or footer.export)

	footer.save:SetText(n > 0 and ("Save %d"):format(n) or "Save all")
	footer.dismiss:SetText(n > 0 and ("Dismiss %d"):format(n) or "Dismiss all")
	footer.tag:SetText(("Tag %d..."):format(n))
	footer.delete:SetText(("Delete %d"):format(n))
	footer.save:SetEnabled(count > 0)
	footer.dismiss:SetEnabled(count > 0)
	clearButton:SetShown(n > 0)
	layoutStatus()

	if not flashTimer then
		local total = ns.Count(current)
		if n > 0 then
			statusText:SetText(("%d of %d selected"):format(n, count))
		elseif count == total then
			statusText:SetText(plural(total, "waypoint"))
		else
			statusText:SetText(("%d of %d shown"):format(count, total))
		end
	end
end

-- Redraws the list. Pass true to start at the top, as on a tab switch.
function ns.Refresh(toTop)
	if not frame or not frame:IsShown() then return end
	if current == "inbox" then ns.db.unseen = 0 end
	local filters = ns.Filters(current)
	local context
	shown, context = ns.Query(current, search:GetText())
	here = context.here

	-- Forget selected entries that are gone or filtered out.
	local inList = {}
	for _, entry in ipairs(shown) do inList[entry.key] = true end
	for key in pairs(selected) do
		if not inList[key] then selected[key] = nil end
	end

	scrollBox:SetDataProvider(buildDataProvider(shown, filters.group),
		toTop and ScrollBoxConstants.DiscardScrollPosition or ScrollBoxConstants.RetainScrollPosition)
	if #shown == 0 then
		emptyText:SetText(ns.Count(current) == 0 and EMPTY[current] or EMPTY.filtered)
		emptyText:Show()
	else
		emptyText:Hide()
	end
	updateChips()
	updateTabs()
	updateFooter(#shown)
	filterDropdown:ValidateResetState()
end

-- Once a second while the window is open: keep distances current, and
-- re-sort when you've walked somewhere new.
local lastSortedAt
local function yardsBetween(a, b)
	if not (a and b and a.wx and b.wx and a.continent == b.continent) then return math.huge end
	return math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2)
end

local function tick()
	if not frame:IsShown() then return end
	local now = ns.Here()
	if not now and not here then return end
	if (now and now.map) ~= (here and here.map) then
		-- A new zone: "Current zone" and distances all change.
		lastSortedAt = now
		ns.Refresh()
		return
	end
	-- Where the client won't give world positions there are no distances.
	if not (now and now.wx and here and here.wx) then return end
	if yardsBetween(now, here) < 1 then return end
	local live = ns.Filters(current).sort == "near" or ns.ParseSearch(search:GetText()).near
	if live and yardsBetween(now, lastSortedAt) > MOVED_YARDS then
		lastSortedAt = now
		ns.Refresh()
		return
	end
	here = now
	if scrollBox.ForEachFrame then
		scrollBox:ForEachFrame(function(row)
			if row.entry and row.detail then row.detail:SetText(detailLine(row.entry, row.grouped)) end
		end)
	end
end

local function selectTab(name)
	if current ~= name then
		wipe(selected)
		anchor = nil
	end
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
			local tagMenu = root:CreateButton("Tag")
			tagMenu:CreateRadio("All tags", function() return f.tag == ns.ALL end, function()
				f.tag = ns.ALL
				return changed()
			end)
			tagMenu:CreateDivider()
			for _, name in ipairs(tags) do
				tagMenu:CreateRadio(name, function() return f.tag == name end, function()
					f.tag = name
					return changed()
				end)
			end
		end
		local icons = ns.IconsInBook()
		if #icons > 0 then
			local iconFilter = root:CreateButton("Icon")
			iconFilter:CreateRadio("All icons", function() return f.icon == ns.ALL end, function()
				f.icon = ns.ALL
				return changed()
			end)
			iconFilter:CreateDivider()
			for _, icon in ipairs(icons) do
				iconFilter:CreateRadio(("|T%s:14:14|t %s"):format(icon.file, icon.label),
					function() return f.icon == icon.key end, function()
						f.icon = icon.key
						return changed()
					end)
			end
		end
	end

	root:CreateDivider()
	local sort = root:CreateButton("Sort by")
	for _, s in ipairs(ns.SORTS) do
		sort:CreateRadio(s[current], function() return f.sort == s.key end, function()
			f.sort = s.key
			return changed()
		end)
	end
	root:CreateCheckbox("Group by zone", function() return f.group end, function()
		f.group = not f.group
		return changed()
	end)
end

local function showMoreMenu(owner)
	MenuUtil.CreateContextMenu(owner, function(_, root)
		local list, isSelection = targetList()
		local which = isSelection and "selected" or "shown"
		root:CreateButton("Import...", function() ns.OpenImport() end)
		local export = root:CreateButton(("Export %d %s..."):format(#list, which), function() ns.OpenExport(list) end)
		export:SetEnabled(#list > 0)
		local book = {}
		for _, entry in pairs(ns.db.book) do book[#book + 1] = entry end
		local exportBook = root:CreateButton(("Export whole book (%d)..."):format(#book), function()
			ns.OpenExport(book)
		end)
		exportBook:SetEnabled(#book > 0)
		local routeItem = root:CreateButton(("Set %d %s as TomTom route"):format(#list, which), function()
			route(list)
		end)
		routeItem:SetEnabled(#list > 0)
		root:CreateDivider()
		local last = ns.LastUndo()
		local undoItem = root:CreateButton(last and ("Undo: " .. last.label) or "Undo", undo)
		undoItem:SetEnabled(last ~= nil)
		root:CreateButton("Options", function() ns.OpenOptions() end)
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

local function showSearchHelp(self)
	GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
	GameTooltip:SetText("Search")
	GameTooltip:AddLine("Every word has to match, anywhere: name, zone, note, tags or coordinates.", 1, 1, 1, true)
	GameTooltip:AddLine(" ")
	local function hint(left, right)
		GameTooltip:AddDoubleLine(left, right, GOLD[1], GOLD[2], GOLD[3], 1, 1, 1)
	end
	hint("tag:herbs  or  #herbs", "Has that tag")
	hint("zone:elwynn", "In that zone")
	hint("from:pin", "Set that way")
	hint("near  or  near:200", "Within 500 (or 200) yards")
	hint("-word", "Leaves out matches")
	hint("\"two words\"", "Matches the phrase")
	hint("Enter", "Set the top waypoint")
	GameTooltip:Show()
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
	resize:SetOnResizeStoppedCallback(function()
		savePosition()
		ns.Refresh() -- Chips that didn't fit may fit now.
	end)

	-- Import, export, route, undo and options, beside the close button.
	local more = CreateFrame("Button", nil, frame)
	more:SetSize(18, 18)
	if frame.CloseButton then
		more:SetPoint("RIGHT", frame.CloseButton, "LEFT", -2, 0)
	else
		more:SetPoint("TOPRIGHT", -28, -4)
	end
	more.icon = more:CreateTexture(nil, "ARTWORK")
	more.icon:SetAllPoints()
	setIcon(more.icon, "questlog-icon-setting", [[Interface\Buttons\UI-OptionsButton]])
	more.highlight = more:CreateTexture(nil, "HIGHLIGHT")
	more.highlight:SetAllPoints()
	setIcon(more.highlight, "questlog-icon-setting", [[Interface\Buttons\UI-OptionsButton]])
	more.highlight:SetBlendMode("ADD")
	more:SetScript("OnClick", showMoreMenu)
	more:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("More")
		GameTooltip:AddLine("Import, export, TomTom routes, undo and options", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	more:SetScript("OnLeave", function() GameTooltip:Hide() end)

	search = CreateFrame("EditBox", nil, frame, "SearchBoxTemplate")
	search:SetHeight(20)
	search:SetPoint("TOPLEFT", 66, -32)
	search:SetPoint("RIGHT", frame, "RIGHT", -128, 0)
	search:SetAutoFocus(false)
	search:HookScript("OnTextChanged", function() ns.Refresh() end)
	search:HookScript("OnEnterPressed", function(self)
		self:ClearFocus()
		if shown[1] then go(shown[1]) end
	end)
	search:HookScript("OnEnter", showSearchHelp)
	search:HookScript("OnLeave", function() GameTooltip:Hide() end)

	filterDropdown = CreateFrame("DropdownButton", nil, frame, "WowStyle1FilterDropdownTemplate")
	filterDropdown:SetPoint("TOPRIGHT", -14, -32) -- Sizes itself to its text.
	filterDropdown:SetupMenu(setupFilterMenu)
	filterDropdown:SetDefaultCallback(function()
		ns.ResetFilters(current)
		ns.Refresh()
	end)
	filterDropdown:SetIsDefaultCallback(function() return ns.IsDefaultFilters(current) end)

	chipBar = CreateFrame("Frame", nil, frame)
	chipBar:SetHeight(18)
	chipBar:SetPoint("TOPLEFT", 10, -61)
	chipBar:SetPoint("RIGHT", frame, "RIGHT", -10, 0)
	chipBar:Hide()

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

	-- Footer. Each button acts on the selection, or on everything shown.
	footer.save = footerButton("Save all", 92, function() save((targetList())) end)
	footer.save:SetPoint("BOTTOMLEFT", 6, 4)
	footer.dismiss = footerButton("Dismiss all", 92, function() dismiss((targetList())) end)
	footer.dismiss:SetPoint("LEFT", footer.save, "RIGHT", 4, 0)
	footer.addHere = footerButton("Add my location", 120, function()
		local point = ns.PlayerPoint()
		if not point then
			ns.Print("Can't read your position here.")
			return
		end
		point.title = UnitExists("target") and UnitName("target") or nil
		ns.OpenEditor(ns.SaveToBook(point, "here"))
	end)
	footer.addHere:SetPoint("BOTTOMLEFT", 6, 4)
	footer.import = footerButton("Import", 64, function() ns.OpenImport() end)
	footer.import:SetPoint("LEFT", footer.addHere, "RIGHT", 4, 0)
	footer.export = footerButton("Export", 64, function() ns.OpenExport(shown) end)
	footer.export:SetPoint("LEFT", footer.import, "RIGHT", 4, 0)
	local function footerTooltip(button, title, text)
		button:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText(title)
			GameTooltip:AddLine(text(), 1, 1, 1, true)
			GameTooltip:Show()
		end)
		button:SetScript("OnLeave", function() GameTooltip:Hide() end)
	end
	footerTooltip(footer.import, "Import", function()
		return "Paste a Wayward string from a friend or a backup, or a list of /way lines from a guide."
	end)
	footerTooltip(footer.export, "Export", function()
		if #shown == ns.Count("book") then
			return ("Copy your whole book (%d) as a Wayward string, with names, notes, tags and icons."):format(#shown)
		end
		return ("Copy the %d waypoints shown as a Wayward string. Clear the search and filters to export "
			.. "the whole book."):format(#shown)
	end)
	footer.tag = footerButton("Tag...", 92, function() tag(selectionList()) end)
	footer.tag:SetPoint("BOTTOMLEFT", 6, 4)
	footer.delete = footerButton("Delete", 92, function() delete(selectionList()) end)
	footer.delete:SetPoint("LEFT", footer.tag, "RIGHT", 4, 0)
	footer.last = footer.dismiss

	clearButton = footerButton("Clear", 60, clearSelection)
	clearButton:SetPoint("BOTTOMRIGHT", -24, 4)
	clearButton:Hide()
	clearButton:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Clear the selection")
		GameTooltip:Show()
	end)
	clearButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

	undoButton = footerButton("Undo", 60, undo)
	undoButton:Hide()

	statusText = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	statusText:SetJustifyH("RIGHT")
	statusText:SetWordWrap(false)
	layoutStatus()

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
		local pruned = ns.PruneInbox()
		lastSortedAt = ns.Here()
		selectTab(ns.db.tab == "book" and "book" or "inbox")
		if pruned > 0 then done(("cleared %s not set in %d days"):format(plural(pruned, "old waypoint"), ns.db.inboxMaxDays)) end
		if ticker then ticker:Cancel() end
		ticker = C_Timer.NewTicker(1, tick)
	end)
	frame:HookScript("OnHide", function()
		PlaySound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE)
		if ticker then
			ticker:Cancel()
			ticker = nil
		end
		wipe(selected)
		anchor = nil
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

-- For the world map's pins: the window's actions, with its undo message.
ns.Actions = {
	go = go,
	save = function(entry) save({ entry }) end,
	dismiss = function(entry) dismiss({ entry }) end,
	delete = function(entry) delete({ entry }) end,
	flash = flash,
}

-- Key binding (Esc > Options > Keybindings > AddOns > Wayward).
BINDING_HEADER_WAYWARD = "Wayward"
BINDING_NAME_WAYWARD_TOGGLE = "Open or close Wayward"
function Wayward_Toggle()
	ns.ToggleWindow()
end
