-- A small dialog for naming a saved waypoint and giving it a note and tags.
local _, ns = ...

local ICON_SIZE, ICON_GAP, ICONS_PER_ROW = 22, 4, 9

local editor, place
local fields = {}
local order = { "title", "note", "tags" }
local iconButtons = {}
local editing, pickedIcon

local function save()
	if editing then
		ns.UpdateEntry(editing, {
			title = fields.title:GetText(),
			note = fields.note:GetText(),
			tags = fields.tags:GetText(),
			icon = pickedIcon or "",
		})
	end
	editor:Hide()
end

local function showPicked()
	for _, button in ipairs(iconButtons) do
		button.selected:SetShown(button.key == pickedIcon)
	end
end

local function iconButton(i, icon)
	local button = CreateFrame("Button", nil, editor.Inset)
	button:SetSize(ICON_SIZE, ICON_SIZE)
	local row, col = math.floor((i - 1) / ICONS_PER_ROW), (i - 1) % ICONS_PER_ROW
	button:SetPoint("TOPLEFT", 20 + col * (ICON_SIZE + ICON_GAP), -182 - row * (ICON_SIZE + ICON_GAP))
	button.selected = button:CreateTexture(nil, "BACKGROUND")
	button.selected:SetPoint("TOPLEFT", -2, 2)
	button.selected:SetPoint("BOTTOMRIGHT", 2, -2)
	button.selected:SetColorTexture(1, 0.82, 0, 0.6)
	button.icon = button:CreateTexture(nil, "ARTWORK")
	button.icon:SetAllPoints()
	if icon then
		button.icon:SetTexture(icon.file)
	else
		ns.SetIconTexture(button.icon, "common-icon-redx", [[Interface\Buttons\UI-StopButton]])
	end
	button.highlight = button:CreateTexture(nil, "HIGHLIGHT")
	button.highlight:SetAllPoints()
	button.highlight:SetColorTexture(1, 1, 1, 0.2)
	button.key = icon and icon.key or nil
	button:SetScript("OnClick", function(self)
		pickedIcon = self.key
		showPicked()
	end)
	button:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(icon and icon.label or "No icon")
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", function() GameTooltip:Hide() end)
	iconButtons[#iconButtons + 1] = button
end

local function field(key, label, hint, y)
	local text = editor.Inset:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	text:SetPoint("TOPLEFT", 14, y)
	text:SetText(label)

	local box = CreateFrame("EditBox", nil, editor.Inset, "InputBoxTemplate")
	box:SetHeight(20)
	box:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 6, -4)
	box:SetPoint("RIGHT", editor.Inset, "RIGHT", -14, 0)
	box:SetAutoFocus(false)
	box:SetMaxLetters(key == "note" and 200 or 80)
	box:SetScript("OnEnterPressed", save)
	box:SetScript("OnEscapePressed", function() editor:Hide() end)
	box:SetScript("OnTabPressed", function(self)
		for i, k in ipairs(order) do
			if fields[k] == self then
				local step = IsShiftKeyDown() and -1 or 1
				fields[order[(i - 1 + step) % #order + 1]]:SetFocus()
				return
			end
		end
	end)

	if hint then
		local hintText = editor.Inset:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		hintText:SetPoint("LEFT", text, "RIGHT", 6, 0)
		hintText:SetText(hint)
	end
	fields[key] = box
end

local function create()
	if editor then return end
	editor = CreateFrame("Frame", "WaywardEditor", UIParent, "ButtonFrameTemplate")
	ButtonFrameTemplate_HidePortrait(editor)
	editor:SetSize(340, 330)
	editor:SetFrameStrata("DIALOG")
	editor:SetToplevel(true)
	editor:SetClampedToScreen(true)
	editor:SetMovable(true)
	editor:EnableMouse(true)
	editor:RegisterForDrag("LeftButton")
	editor:SetScript("OnDragStart", editor.StartMoving)
	editor:SetScript("OnDragStop", editor.StopMovingOrSizing)
	editor:SetTitle("Edit waypoint")
	editor:Hide()
	tinsert(UISpecialFrames, "WaywardEditor")

	place = editor:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	place:SetPoint("TOPLEFT", 16, -34)
	place:SetPoint("RIGHT", -16, 0)
	place:SetJustifyH("LEFT")
	place:SetWordWrap(false)

	field("title", "Name", nil, -12)
	field("note", "Note", nil, -62)
	field("tags", "Tags", "separate with commas", -112)

	local iconLabel = editor.Inset:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	iconLabel:SetPoint("TOPLEFT", 14, -162)
	iconLabel:SetText("Icon")
	local iconHint = editor.Inset:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	iconHint:SetPoint("LEFT", iconLabel, "RIGHT", 6, 0)
	iconHint:SetText("shown in the list and on the world map")
	iconButton(1, nil)
	for i, icon in ipairs(ns.ICONS) do iconButton(i + 1, icon) end

	local saveButton = CreateFrame("Button", nil, editor, "UIPanelButtonTemplate")
	saveButton:SetSize(90, 22)
	saveButton:SetText(SAVE)
	saveButton:SetPoint("BOTTOMRIGHT", -98, 4)
	saveButton:SetScript("OnClick", save)

	local cancel = CreateFrame("Button", nil, editor, "UIPanelButtonTemplate")
	cancel:SetSize(90, 22)
	cancel:SetText(CANCEL)
	cancel:SetPoint("LEFT", saveButton, "RIGHT", 4, 0)
	cancel:SetScript("OnClick", function() editor:Hide() end)

	editor:HookScript("OnHide", function() editing = nil end)
end

function ns.OpenEditor(entry)
	create()
	editing = entry
	place:SetText(("%s  %s"):format(entry.zone or ("#" .. entry.map), ns.FormatCoords(entry.x, entry.y)))
	fields.title:SetText(entry.title or "")
	fields.note:SetText(entry.note or "")
	fields.tags:SetText(ns.TagText(entry))
	pickedIcon = ns.Icon(entry.icon) and entry.icon or nil
	showPicked()

	editor:ClearAllPoints()
	local window = ns.WindowFrame and ns.WindowFrame()
	if window and window:IsShown() then
		editor:SetPoint("TOPLEFT", window, "TOPRIGHT", 4, 0)
	else
		editor:SetPoint("CENTER", UIParent, "CENTER", 0, 80)
	end
	editor:Show()
	fields.title:SetFocus()
	fields.title:HighlightText()
end

function ns.CloseEditor()
	if editor then editor:Hide() end
end
