-- The import and export dialog. Import reads /way lines (from a guide, a
-- Wowhead comment or a friend) and Wayward strings into the inbox or book.
-- Export writes a Wayward string, which keeps notes, tags and icons, or /way
-- lines anyone with TomTom can use.
local _, ns = ...

local dialog, scroll, box, hint, result, toBook, toBookLabel, tagsLabel, tags, primary
local asLines, asLinesLabel
local mode, exporting
local bookTouched -- The player set "Save straight to my book" themselves.

local EXPORT_HINT = {
	string = "Ctrl-C copies it. Paste it into Wayward's Import (gear menu or /ww import) to get every "
		.. "waypoint back with its name, note, tags and icon.",
	lines = "Ctrl-C copies them. Anyone with TomTom can paste these into /ttpaste. Notes, tags and icons "
		.. "aren't included.",
}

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

local function fillExport()
	if not exporting then return end
	local lines = asLines:GetChecked()
	hint:SetText(lines and EXPORT_HINT.lines or EXPORT_HINT.string)
	setText(lines and ns.ExportText(exporting) or ns.ExportString(exporting))
	box:SetFocus()
	box:HighlightText()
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
	-- A paste can fire this once per character, so the work waits for the
	-- next frame and runs once.
	local pending, typed
	box:SetScript("OnTextChanged", function(self, userInput)
		typed = typed or userInput
		if pending then return end
		pending = true
		C_Timer.After(0, function()
			pending = false
			if typed then
				result:SetText("")
				-- A Wayward string is a saved book: it goes to the book
				-- unless the player said otherwise.
				if mode == "import" and not bookTouched and self:GetText():find("!WW%d+!") then
					toBook:SetChecked(true)
					updateTags()
				end
			end
			typed = false
			local parent = self:GetParent()
			if parent and parent.UpdateScrollChildRect then parent:UpdateScrollChildRect() end
		end)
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
	toBook:SetScript("OnClick", function()
		bookTouched = true
		updateTags()
	end)
	toBookLabel = dialog.Inset:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	toBookLabel:SetPoint("LEFT", toBook, "RIGHT", 2, 0)
	toBookLabel:SetText("Save straight to my book")

	asLines = CreateFrame("CheckButton", nil, dialog.Inset, "UICheckButtonTemplate")
	asLines:SetSize(24, 24)
	asLines:SetPoint("BOTTOMLEFT", 8, 6)
	asLines:SetScript("OnClick", fillExport)
	asLinesLabel = dialog.Inset:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	asLinesLabel:SetPoint("LEFT", asLines, "RIGHT", 2, 0)
	asLinesLabel:SetText("As /way lines, for TomTom (drops notes, tags and icons)")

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
	asLines:SetShown(not import)
	asLinesLabel:SetShown(not import)
	scroll:ClearAllPoints()
	scroll:SetPoint("TOPLEFT", 8, -8)
	scroll:SetPoint("BOTTOMRIGHT", -28, import and 64 or 34)
end

function ns.OpenImport()
	create()
	mode = "import"
	dialog:SetTitle("Import waypoints")
	hint:SetText("Paste a Wayward string, or /way lines (one or more per line; a line without a zone uses "
		.. "the zone above it).")
	primary:SetText("Import")
	showControls(true)
	bookTouched = false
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
	exporting = entries
	dialog:SetTitle(("Export %d %s"):format(#entries, #entries == 1 and "waypoint" or "waypoints"))
	primary:SetText("Select all")
	showControls(false)
	result:SetText("")
	dialog:Show()
	fillExport()
end

function ns.ShareFrame()
	return dialog
end
