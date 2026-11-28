-- The import and export dialog: paste a list of /way lines (from a guide, a
-- Wowhead comment or a friend) into the inbox or book, or copy waypoints out
-- as /way lines anyone with TomTom can use.
local _, ns = ...

local dialog, scroll, box, hint, result, toBook, toBookLabel, tagsLabel, tags, primary
local mode

local function setText(text)
	box:SetText(text or "")
	box:SetCursorPosition(0)
	scroll:SetVerticalScroll(0)
end

local function summary(r)
	local parts = {}
	if r.added > 0 then parts[#parts + 1] = ("%d new"):format(r.added) end
	if r.updated > 0 then parts[#parts + 1] = ("%d already there"):format(r.updated) end
	if #r.failed > 0 then parts[#parts + 1] = ("%d not understood"):format(#r.failed) end
	if #parts == 0 then return "Nothing to import." end
	return "Imported: " .. table.concat(parts, ", ") .. "."
end

local function runImport()
	local book = toBook:GetChecked()
	local r = ns.Import(box:GetText(), { book = book, tags = tags:GetText() })
	local text = summary(r)
	if #r.failed > 0 then
		local first = r.failed[1]
		text = text .. ("\nLine %d: %s"):format(first.line, first.reason)
	end
	result:SetText(text)
	ns.Print(summary(r) .. ((r.added + r.updated) > 0 and " /ww undo takes it back." or ""))
	for _, failure in ipairs(r.failed) do
		print(("  line %d, \"%s\": %s"):format(failure.line, failure.text, failure.reason))
	end
	if r.added + r.updated > 0 then
		ns.ShowWindow(book and "book" or "inbox")
		if #r.failed == 0 then dialog:Hide() end
	end
end

local function updateTags()
	local on = toBook:GetChecked() and true or false
	tags:SetEnabled(on)
	tags:SetAlpha(on and 1 or 0.5)
	tagsLabel:SetAlpha(on and 1 or 0.5)
end

local function create()
	if dialog then return end
	dialog = CreateFrame("Frame", "WaywardShare", UIParent, "ButtonFrameTemplate")
	ButtonFrameTemplate_HidePortrait(dialog)
	dialog:SetSize(440, 400)
	dialog:SetFrameStrata("DIALOG")
	dialog:SetToplevel(true)
	dialog:SetClampedToScreen(true)
	dialog:SetMovable(true)
	dialog:EnableMouse(true)
	dialog:RegisterForDrag("LeftButton")
	dialog:SetScript("OnDragStart", dialog.StartMoving)
	dialog:SetScript("OnDragStop", dialog.StopMovingOrSizing)
	dialog:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
	dialog:Hide()
	tinsert(UISpecialFrames, "WaywardShare")

	hint = dialog:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	hint:SetPoint("TOPLEFT", 16, -32)
	hint:SetPoint("RIGHT", -16, 0)
	hint:SetJustifyH("LEFT")

	scroll = CreateFrame("ScrollFrame", nil, dialog.Inset, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 8, -8)
	scroll:SetPoint("BOTTOMRIGHT", -28, 64)

	box = CreateFrame("EditBox", nil, scroll)
	box:SetMultiLine(true)
	box:SetAutoFocus(false)
	box:SetFontObject(ChatFontNormal)
	box:SetWidth(380)
	box:SetMaxLetters(0)
	box:SetScript("OnEscapePressed", function() dialog:Hide() end)
	box:SetScript("OnTextChanged", function(self, userInput)
		if userInput then result:SetText("") end
		local parent = self:GetParent()
		if parent and parent.UpdateScrollChildRect then parent:UpdateScrollChildRect() end
	end)
	scroll:SetScrollChild(box)
	-- Clicking anywhere in the text area puts the cursor in the box.
	scroll:EnableMouse(true)
	scroll:SetScript("OnMouseDown", function() box:SetFocus() end)
	scroll:HookScript("OnSizeChanged", function(self, width)
		if width and width > 0 then box:SetWidth(width) end
	end)

	toBook = CreateFrame("CheckButton", nil, dialog.Inset, "UICheckButtonTemplate")
	toBook:SetSize(24, 24)
	toBook:SetPoint("BOTTOMLEFT", 8, 34)
	toBook:SetScript("OnClick", updateTags)
	toBookLabel = dialog.Inset:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	toBookLabel:SetPoint("LEFT", toBook, "RIGHT", 2, 0)
	toBookLabel:SetText("Save straight to my book")

	tagsLabel = dialog.Inset:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	tagsLabel:SetPoint("BOTTOMLEFT", 14, 14)
	tagsLabel:SetText("Tags")
	tags = CreateFrame("EditBox", nil, dialog.Inset, "InputBoxTemplate")
	tags:SetHeight(20)
	tags:SetPoint("LEFT", tagsLabel, "RIGHT", 10, 0)
	tags:SetPoint("RIGHT", dialog.Inset, "RIGHT", -14, 0)
	tags:SetAutoFocus(false)
	tags:SetMaxLetters(80)
	tags:SetScript("OnEscapePressed", function() dialog:Hide() end)
	tags:SetScript("OnEnterPressed", runImport)

	result = dialog:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	result:SetPoint("BOTTOMLEFT", 12, 8)
	result:SetPoint("RIGHT", dialog, "RIGHT", -200, 0)
	result:SetJustifyH("LEFT")
	result:SetWordWrap(true)

	primary = CreateFrame("Button", nil, dialog, "UIPanelButtonTemplate")
	primary:SetSize(90, 22)
	primary:SetPoint("BOTTOMRIGHT", -98, 4)
	primary:SetScript("OnClick", function()
		if mode == "import" then
			runImport()
		else
			box:SetFocus()
			box:HighlightText()
		end
	end)

	local close = CreateFrame("Button", nil, dialog, "UIPanelButtonTemplate")
	close:SetSize(90, 22)
	close:SetText(CLOSE)
	close:SetPoint("LEFT", primary, "RIGHT", 4, 0)
	close:SetScript("OnClick", function() dialog:Hide() end)
end

local function showControls(import)
	toBook:SetShown(import)
	toBookLabel:SetShown(import)
	tags:SetShown(import)
	tagsLabel:SetShown(import)
	scroll:ClearAllPoints()
	scroll:SetPoint("TOPLEFT", 8, -8)
	scroll:SetPoint("BOTTOMRIGHT", -28, import and 64 or 8)
end

function ns.OpenImport()
	create()
	mode = "import"
	dialog:SetTitle("Import waypoints")
	hint:SetText("Paste /way lines, one or more per line. A line without a zone uses the zone above it.")
	primary:SetText("Import")
	showControls(true)
	toBook:SetChecked(false)
	tags:SetText("")
	updateTags()
	result:SetText("")
	setText("")
	dialog:Show()
	box:SetFocus()
end

function ns.OpenExport(entries)
	create()
	mode = "export"
	dialog:SetTitle(("Export %d %s"):format(#entries, #entries == 1 and "waypoint" or "waypoints"))
	hint:SetText("Ctrl-C copies the selected text. Anyone with TomTom can paste it into /ttpaste, "
		.. "or into Wayward's Import.")
	primary:SetText("Select all")
	showControls(false)
	result:SetText("")
	setText(ns.ExportText(entries))
	dialog:Show()
	box:SetFocus()
	box:HighlightText()
end

function ns.ShareFrame()
	return dialog
end
