-- Smoke tests for the window, editor and options against stand-in frames.
-- These can't show that anything looks right; they run every code path in
-- UI.lua, Editor.lua and Options.lua so typos and nil calls fail here
-- instead of in game.
-- Usage: lua5.1 tests/test_ui.lua [repo root]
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

local function count(list)
	local n = 0
	for _ in pairs(list) do n = n + 1 end
	return n
end

-- Stand-in widgets: every method (a capitalized key) exists. The ones
-- Wayward reads back (text, shown state, points, scripts) keep real state.
-- Lowercase keys are plain fields, nil until set, like on real frames.
local noop = function() end
local Widget = {}
Widget.__index = function(_, key)
	if Widget[key] then return Widget[key] end
	if type(key) == "string" and key:find("^%u") then return noop end
	return nil
end
local function widget(kind, parent)
	return setmetatable({ _kind = kind, _parent = parent, _scripts = {}, _text = "", _shown = true, _events = {} }, Widget)
end
function Widget:SetScript(k, fn) self._scripts[k] = fn end
function Widget:GetScript(k) return self._scripts[k] end
function Widget:HookScript(k, fn)
	local old = self._scripts[k]
	self._scripts[k] = function(...)
		if old then old(...) end
		fn(...)
	end
end
function Widget:RegisterEvent(e) self._events[e] = true end
function Widget:UnregisterEvent(e) self._events[e] = nil end
function Widget:SetText(t)
	self._text = t or ""
	if self._scripts.OnTextChanged then self._scripts.OnTextChanged(self, true) end
end
function Widget:GetText() return self._text end
function Widget:Show()
	local was = self._shown
	self._shown = true
	if not was and self._scripts.OnShow then self._scripts.OnShow(self) end
end
function Widget:Hide()
	local was = self._shown
	self._shown = false
	if was and self._scripts.OnHide then self._scripts.OnHide(self) end
end
function Widget:SetShown(on) if on then self:Show() else self:Hide() end end
function Widget:IsShown() return self._shown end
function Widget:GetPoint() return "CENTER", nil, "CENTER", 10, 20 end
function Widget:GetSize() return 440, 540 end
function Widget:CreateTexture() return widget("Texture", self) end
function Widget:CreateFontString() return widget("FontString", self) end
function Widget:Click(button) self._scripts.OnClick(self, button or "LeftButton") end

local menus = {} -- Every menu built, newest last.

local function description()
	local d = { items = {} }
	local function add(kind, text, a, b)
		local item = { kind = kind, text = text, a = a, b = b, sub = description() }
		d.items[#d.items + 1] = item
		return item.sub
	end
	function d:CreateTitle(text) return add("title", text) end
	function d:CreateButton(text, fn) return add("button", text, fn) end
	function d:CreateRadio(text, isSelected, set) assert(type(isSelected()) == "boolean"); return add("radio", text, isSelected, set) end
	function d:CreateCheckbox(text, isSelected, set) assert(type(isSelected()) == "boolean"); return add("checkbox", text, isSelected, set) end
	function d:CreateDivider() return add("divider") end
	function d:find(text)
		for _, item in ipairs(self.items) do
			if item.text == text then return item end
		end
	end
	return d
end

local function installUI(W)
	local created = {}
	W.created = created
	local baseCreate = CreateFrame
	_G.CreateFrame = function(kind, name, parent, template)
		if kind == "Frame" and not name and not parent and not template then return baseCreate() end
		local f = widget(kind, parent)
		f.template = template
		if template == "ButtonFrameTemplate" then
			f.Inset = widget("Frame", f)
		elseif template == "TabSystemTemplate" then
			f.buttons = {}
			function f:AddTab(text)
				local b = widget("Button", f)
				b.tabText = text
				function b:UpdateTabText() self.label = self.tabText end
				f.buttons[#f.buttons + 1] = b
				return #f.buttons
			end
			function f:GetTabButton(id) return f.buttons[id] end
			function f:SetTabSelectedCallback(fn) f.callback = fn end
			function f:SetTabVisuallySelected(id) f.selected = id end
		elseif template == "WowStyle1FilterDropdownTemplate" then
			function f:SetupMenu(fn) f.generator = fn end
			function f:Open()
				local d = description()
				f.generator(f, d)
				menus[#menus + 1] = d
				return d
			end
		elseif template == "WowScrollBoxList" then
			function f:SetDataProvider(provider)
				f.provider = provider
				f.rows = {}
				for _, data in ipairs(provider.items) do
					local template, init
					f.view.factory(function(t, i) template, init = t, i end, data)
					assert(f.view.extent(1, data) > 0)
					local row = widget("Button", f)
					init(row, data)
					f.rows[#f.rows + 1] = { template = template, frame = row, data = data }
				end
			end
		end
		if name then _G[name] = f end
		created[#created + 1] = f
		W.frames[#W.frames + 1] = f
		return f
	end
	_G.UIParent = widget("Frame")
	_G.UISpecialFrames = {}
	_G.tinsert = table.insert
	_G.unpack = unpack
	_G.YES, _G.NO, _G.SAVE, _G.CANCEL = "Yes", "No", "Save", "Cancel"
	_G.SOUNDKIT = setmetatable({}, { __index = function() return 1 end })
	_G.PlaySound = noop
	_G.IsShiftKeyDown = function() return W.shift end
	_G.UnitExists = function() return W.targetName ~= nil end
	_G.UnitName = function() return W.targetName end
	_G.RED_FONT_COLOR = { WrapTextInColorCode = function(_, t) return t end }
	_G.GameTooltip = widget("GameTooltip")
	_G.C_Texture = { GetAtlasInfo = function(atlas) return atlas ~= "common-icon-delete" and {} or nil end }
	_G.StaticPopupDialogs = {}
	_G.StaticPopup_Show = function(which, text, _, data)
		W.popup = { which = which, text = text, accept = function() _G.StaticPopupDialogs[which].OnAccept(nil, data) end }
	end
	_G.MenuResponse = { Refresh = 2 }
	_G.MenuUtil = {
		CreateContextMenu = function(owner, generator)
			local d = description()
			generator(owner, d)
			menus[#menus + 1] = d
		end,
	}
	_G.ScrollBoxConstants = { RetainScrollPosition = true }
	_G.CreateDataProvider = function()
		local p = { items = {} }
		function p:Insert(item) self.items[#self.items + 1] = item end
		return p
	end
	_G.CreateScrollBoxListLinearView = function()
		local v = {}
		function v:SetElementFactory(fn) v.factory = fn end
		function v:SetElementExtentCalculator(fn) v.extent = fn end
		return v
	end
	_G.ScrollUtil = { InitScrollBoxListWithScrollBar = function(box, _, view) box.view = view end }
	_G.ButtonFrameTemplate_HidePortrait = noop
	_G.ChatFrameUtil = { InsertLink = function(text) W.chat = text; return true end }

	-- Settings
	W.settings = {}
	_G.Settings = {
		VarType = { Boolean = "boolean", Number = "number", String = "string" },
		RegisterVerticalLayoutCategory = function(name)
			W.category = { name = name, GetID = function() return 77 end }
			W.layout = { initializers = {}, AddInitializer = function(self, i) table.insert(self.initializers, i) end }
			return W.category, W.layout
		end,
		RegisterAddOnSetting = function(_, variable, key, tbl, varType, name, default)
			assert(type(tbl[key]) == varType, key .. " saved type")
			assert(tbl[key] == default, key .. " default differs from Core.lua")
			local s = { key = key, name = name }
			W.settings[key] = s
			return s
		end,
		SetOnValueChangedCallback = function(variable, fn) W.settings[variable:gsub("^Wayward_", "")].onChange = fn end,
		CreateCheckbox = function() return {} end,
		CreateSlider = function() return {} end,
		CreateSliderOptions = function() return { SetLabelFormatter = function(_, _, fn) assert(fn(300) == "300") end } end,
		RegisterAddOnCategory = noop,
		OpenToCategory = function(id) W.openedCategory = id end,
	}
	_G.MinimalSliderWithSteppersMixin = { Label = { Right = 1 } }
	_G.CreateSettingsListSectionHeaderInitializer = function(text) return { header = text } end
	_G.CreateSettingsButtonInitializer = function(name, text, onClick) return { name = name, onClick = onClick } end

end

local ALL_FILES = {}
for _, f in ipairs(mock.FILES) do ALL_FILES[#ALL_FILES + 1] = f end
for _, f in ipairs({ "UI.lua", "Editor.lua", "Options.lua" }) do ALL_FILES[#ALL_FILES + 1] = f end

local function fresh()
	local W = mock.install(root, nil, { tomtom = true, files = ALL_FILES, setup = installUI })
	W.ns.ResetZoneIndex()
	W.advance(11)
	return W
end

-- Runs pending C_Timer.After(0) refreshes.
local function frameTick(W) W.advance(0) end

local function rows(W)
	return _G.WaywardFrame and W.box.rows or {}
end

local function open(W, tab)
	W.ns.ShowWindow(tab)
	for _, f in ipairs(W.created) do
		if f.template == "WowScrollBoxList" then W.box = f end
		if f.template == "WowStyle1FilterDropdownTemplate" then W.filter = f end
		if f.template == "TabSystemTemplate" then W.tabs = f end
		if f.template == "SearchBoxTemplate" then W.search = f end
	end
end

local function rowTitled(W, title)
	for _, row in ipairs(rows(W)) do
		if row.data.entry and row.data.entry.title == title then return row.frame end
	end
end

print("Window")

test("opens empty with a hint", function()
	local W = fresh()
	open(W)
	assert(WaywardFrame:IsShown())
	eq(#rows(W), 0)
	eq(W.tabs.selected, 1)
	eq(W.tabs.buttons[1].label, "Inbox")
end)

test("lists caught waypoints and updates as they arrive", function()
	local W = fresh()
	open(W)
	W.tomtomWay(1429, 0.421, 0.653, "Goldshire inn")
	W.tomtomWay(1436, 0.56, 0.47, "Sentinel Hill")
	frameTick(W)
	eq(#rows(W), 2)
	eq(rows(W)[1].template, "WaywardRowTemplate")
	eq(W.tabs.buttons[1].label, "Inbox (2)")
	eq(W.db.unseen, 0) -- Seen while the inbox is open.
end)

test("row buttons save and dismiss", function()
	local W = fresh()
	W.tomtomWay(1429, 0.421, 0.653, "Goldshire inn")
	W.tomtomWay(1436, 0.56, 0.47, "Sentinel Hill")
	open(W)
	rowTitled(W, "Goldshire inn").first:Click()
	rowTitled(W, "Sentinel Hill").second:Click()
	frameTick(W)
	eq(count(W.db.book), 1)
	eq(count(W.db.inbox), 0)
	eq(#rows(W), 0)
end)

test("clicking a row sets the waypoint, shift-click links it", function()
	local W = fresh()
	W.tomtomWay(1429, 0.421, 0.653, "Goldshire inn")
	open(W)
	local added = #W.tomtomAdded
	rowTitled(W, "Goldshire inn"):Click("LeftButton")
	eq(#W.tomtomAdded, added + 1)
	eq(W.tomtomAdded[#W.tomtomAdded].from, "Wayward")
	W.shift = true
	rowTitled(W, "Goldshire inn"):Click("LeftButton")
	eq(W.chat, "/way Elwynn Forest 42.1 65.3 Goldshire inn")
end)

test("tooltips render", function()
	local W = fresh()
	W.tomtomWay(1429, 0.421, 0.653, "Goldshire inn")
	open(W)
	local row = rowTitled(W, "Goldshire inn")
	row._scripts.OnEnter(row)
	row.first._scripts.OnEnter(row.first)
	row.first._scripts.OnLeave(row.first)
	row._scripts.OnLeave(row)
end)

test("inbox context menu", function()
	local W = fresh()
	W.tomtomWay(1429, 0.421, 0.653, "Goldshire inn")
	W.tomtomWay(1429, 0.3, 0.3, "Other")
	open(W)
	rowTitled(W, "Goldshire inn"):Click("RightButton")
	local menu = menus[#menus]
	assert(menu:find("Set waypoint") and menu:find("Link in chat") and menu:find("Dismiss"))
	menu:find("Dismiss all in Elwynn Forest").a()
	eq(W.popup.text, "Dismiss every inbox waypoint in Elwynn Forest?")
	W.popup.accept()
	eq(count(W.db.inbox), 0)
end)

test("save and edit from the inbox", function()
	local W = fresh()
	W.tomtomWay(1429, 0.421, 0.653, "Goldshire inn")
	open(W)
	rowTitled(W, "Goldshire inn"):Click("RightButton")
	menus[#menus]:find("Save and edit..."):a()
	local editor = _G.WaywardEditor
	assert(editor:IsShown())
	local boxes = {}
	for _, f in ipairs(W.created) do
		if f.template == "InputBoxTemplate" then boxes[#boxes + 1] = f end
	end
	eq(#boxes, 3)
	eq(boxes[1]:GetText(), "Goldshire inn")
	boxes[1]:SetText("Lion's Pride Inn")
	boxes[2]:SetText("Hearth here")
	boxes[3]:SetText("inn, food")
	boxes[1]._scripts.OnTabPressed(boxes[1])
	boxes[3]._scripts.OnEnterPressed(boxes[3])
	assert(not editor:IsShown())
	local entry = select(2, next(W.db.book))
	eq(entry.title, "Lion's Pride Inn")
	eq(entry.note, "Hearth here")
	eq(W.ns.TagText(entry), "inn, food")
end)

test("book tab groups by zone and collapses", function()
	local W = fresh()
	W.ns.SlashCommand("Elwynn 42 65 Inn")
	W.ns.SlashCommand("Elwynn 30 30 Mill")
	W.ns.SlashCommand("Westfall 56 47 Hill")
	open(W, "book")
	frameTick(W)
	eq(W.tabs.selected, 2)
	local r = rows(W)
	eq(#r, 5)
	eq(r[1].template, "WaywardHeaderTemplate")
	eq(r[1].data.zone, "Elwynn Forest")
	r[1].frame:Click()
	frameTick(W)
	eq(#rows(W), 3)
	eq(W.tabs.buttons[2].label, "Book (3)")
end)

test("book row buttons edit and delete", function()
	local W = fresh()
	W.ns.SlashCommand("Elwynn 42 65 Inn")
	open(W, "book")
	frameTick(W)
	local row = rowTitled(W, "Inn")
	row.first:Click()
	assert(_G.WaywardEditor:IsShown())
	row.second:Click()
	eq(W.popup.text, "Delete Inn (Elwynn Forest 42.0, 65.0) from your book?")
	W.popup.accept()
	eq(count(W.db.book), 0)
	row:Click("RightButton")
	assert(menus[#menus]:find("Edit..."))
end)

test("search narrows the list", function()
	local W = fresh()
	W.tomtomWay(1429, 0.421, 0.653, "Goldshire inn")
	W.tomtomWay(1436, 0.56, 0.47, "Sentinel Hill")
	open(W)
	W.search:SetText("sentinel")
	eq(#rows(W), 1)
	W.search:SetText("")
	eq(#rows(W), 2)
end)

test("filter menu builds and filters", function()
	local W = fresh()
	W.tomtomWay(1429, 0.421, 0.653, "Goldshire inn")
	W.tomtomWay(1436, 0.56, 0.47, "Sentinel Hill")
	open(W)
	local menu = W.filter:Open()
	local zone = menu:find("Zone").sub
	eq(zone:find("Westfall").b(), 2)
	eq(#rows(W), 1)
	assert(not W.ns.IsDefaultFilters("inbox"))
	menu:find("Source").sub:find("/way").b()
	eq(#rows(W), 0)
	menu:find("Group by zone").b()
	menu:find("Last set").sub:find("Last 7 days").b()
	menu:find("Character").sub:find("Only Aldric").b()
	W.ns.ResetFilters("inbox")
	W.ns.Refresh()
	eq(#rows(W), 4) -- Resetting filters keeps grouping: two zone headers, two waypoints.

	W.ns.SaveToBook(W.db.inbox[W.ns.Key(1429, 0.421, 0.653)])
	W.ns.UpdateEntry(select(2, next(W.db.book)), { title = "Inn", tags = "food" })
	W.ns.ShowWindow("book")
	local bookMenu = W.filter:Open()
	assert(bookMenu:find("Tag") and bookMenu:find("Saved"))
end)

test("footer buttons ask first", function()
	local W = fresh()
	W.tomtomWay(1429, 0.421, 0.653, "A")
	W.tomtomWay(1436, 0.56, 0.47, "B")
	open(W)
	local buttons = {}
	for _, f in ipairs(W.created) do
		if f.template == "UIPanelButtonTemplate" then buttons[f._text] = f end
	end
	buttons["Save all"]:Click()
	eq(W.popup.text, "Save 2 waypoints to your book?")
	W.popup.accept()
	eq(count(W.db.book), 2)
	W.ns.ShowWindow("book")
	W.targetName = "Marshal Dughan"
	buttons["Add my location"]:Click()
	eq(count(W.db.book), 3)
	assert(_G.WaywardEditor:IsShown())
end)

test("inbox tab shows a notification for new waypoints", function()
	local W = fresh()
	open(W, "book")
	local notified
	W.tabs.buttons[1].SetTabNotification = function(_, on) notified = on end
	W.tomtomWay(1429, 0.5, 0.5)
	frameTick(W)
	eq(notified, true)
	W.ns.ShowWindow("inbox")
	eq(notified, false)
end)

test("closing hides the editor and toggles", function()
	local W = fresh()
	W.ns.SlashCommand("Elwynn 42 65 Inn")
	open(W, "book")
	W.ns.OpenEditor(select(2, next(W.db.book)))
	W.ns.ToggleWindow()
	assert(not WaywardFrame:IsShown())
	assert(not _G.WaywardEditor:IsShown())
	Wayward_Toggle()
	assert(WaywardFrame:IsShown())
end)

print("Options and compartment")

test("every option is registered with its default", function()
	local W = fresh()
	for _, key in ipairs({ "catchWay", "catchWayback", "catchPins", "catchAddons", "skipSaved", "inboxLimit",
		"announce", "wwSetsWaypoint", "tooltips" }) do
		assert(W.settings[key], key .. " missing")
	end
	W.db.inboxLimit = 50
	for i = 1, 60 do W.tomtomWay(1429, i / 100, 0.5) end
	eq(count(W.db.inbox), 50)
	W.db.inboxLimit = 10
	W.settings.inboxLimit.onChange()
	eq(count(W.db.inbox), 10)
end)

test("option buttons", function()
	local W = fresh()
	W.tomtomWay(1429, 0.5, 0.5)
	for _, init in ipairs(W.layout.initializers) do
		if init.name == "Clear inbox" then init.onClick() end
		if init.name == "Open Wayward" then init.onClick() end
	end
	W.popup.accept()
	eq(count(W.db.inbox), 0)
	assert(WaywardFrame:IsShown())
	W.ns.SlashCommand("options")
	eq(W.openedCategory, 77)
end)

test("compartment", function()
	local W = fresh()
	Wayward_OnCompartmentEnter(nil, widget("Button"))
	Wayward_OnCompartmentLeave()
	Wayward_OnCompartmentClick(nil, "LeftButton")
	assert(WaywardFrame:IsShown())
	Wayward_OnCompartmentClick(nil, "RightButton")
	eq(W.openedCategory, 77)
	W.ns.SlashCommand("")
	assert(not WaywardFrame:IsShown())
	W.ns.SlashCommand("help")
end)

print(("\n%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
