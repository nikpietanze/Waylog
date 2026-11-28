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
	local w = setmetatable({ _kind = kind, _parent = parent, _scripts = {}, _text = "", _shown = true, _events = {} }, Widget)
	-- The fake client's W.fire reads these names.
	w.events, w.scripts = w._events, w._scripts
	return w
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
local fonts = {} -- Every font string made, to find the footer's status text.
function Widget:CreateFontString(_, _, font)
	local w = widget("FontString", self)
	w._font = font
	fonts[#fonts + 1] = w
	return w
end
function Widget:Click(button) self._scripts.OnClick(self, button or "LeftButton") end
function Widget:SetChecked(on) self._checked = on and true or false end
function Widget:GetChecked() return self._checked or false end
function Widget:GetParent() return self._parent end
function Widget:HighlightText() self._highlighted = true end
function Widget:SetFocus() self._focused = true end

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
	function d:SetEnabled(on) self.enabled = on end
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
	_G.YES, _G.NO, _G.SAVE, _G.CANCEL, _G.ACCEPT, _G.CLOSE = "Yes", "No", "Save", "Cancel", "Accept", "Close"
	_G.ChatFontNormal = {}
	_G.IsControlKeyDown = function() return W.ctrl end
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
		W.popup = {
			which = which,
			text = text,
			accept = function(typed)
				local box = widget("EditBox")
				box._text = typed or ""
				_G.StaticPopupDialogs[which].OnAccept({ editBox = box }, data)
			end,
		}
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
		CreateSliderOptions = function()
			return {
				SetLabelFormatter = function(_, _, fn)
					assert(type(fn(0)) == "string" and type(fn(1)) == "string")
				end,
			}
		end,
		RegisterAddOnCategory = noop,
		OpenToCategory = function(id) W.openedCategory = id end,
	}
	_G.MinimalSliderWithSteppersMixin = { Label = { Right = 1 } }
	_G.CreateSettingsListSectionHeaderInitializer = function(text) return { header = text } end
	_G.CreateSettingsButtonInitializer = function(name, text, onClick) return { name = name, onClick = onClick } end

	-- The world map's canvas: data providers and a pin pool.
	_G.CreateFromMixins = function(...)
		local out = {}
		for i = 1, select("#", ...) do
			for k, v in pairs((select(i, ...))) do out[k] = v end
		end
		return out
	end
	_G.MapCanvasDataProviderMixin = {
		GetMap = function(self) return self.owningMap end,
		OnMapChanged = function(self) self:RefreshAllData() end,
	}
	_G.MapCanvasPinMixin = {
		SetPosition = function(self, x, y) self.mapX, self.mapY = x, y end,
		OnReleased = function() end,
		CheckMouseButtonPassthrough = function(self) self:SetPassThroughButtons() end,
		SetPassThroughButtons = function() error("protected") end,
	}
	local map = widget("Frame")
	map.mapID = 1429
	map.pins = {}
	map.overlayFrames = {}
	map.ScrollContainer = widget("Frame", map)
	function map:AddDataProvider(provider)
		provider.owningMap = self
		self.provider = provider
	end
	function map:GetMapID() return self.mapID end
	function map:SetMapID(id)
		self.mapID = id
		self.provider:OnMapChanged()
	end
	function map:AcquirePin(template, ...)
		assert(template == "WaywardMapPinTemplate")
		local pin = widget("Frame", self)
		for k, v in pairs(_G.WaywardMapPinMixin) do pin[k] = v end
		pin:OnLoad()
		pin:OnAcquired(...)
		self.pins[#self.pins + 1] = pin
		return pin
	end
	function map:RemoveAllPinsByTemplate() self.pins = {} end
	_G.WorldMapFrame = map
	W.worldMap = map

end

local ALL_FILES = {}
for _, f in ipairs(mock.FILES) do ALL_FILES[#ALL_FILES + 1] = f end
for _, f in ipairs({ "UI.lua", "Editor.lua", "Share.lua", "MapPins.lua", "Options.lua" }) do ALL_FILES[#ALL_FILES + 1] = f end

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
	eq(count(W.db.inbox), 0)
	eq(W.popup, nil) -- No "are you sure?": it can be undone.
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

local function buttonsByText(W)
	local buttons = {}
	for _, f in ipairs(W.created) do
		if f.template == "UIPanelButtonTemplate" then buttons[#buttons + 1] = f end
	end
	return function(text)
		local hidden
		for _, b in ipairs(buttons) do
			if b._text == text then
				if b:IsShown() and b._parent:IsShown() then return b end
				hidden = hidden or b
			end
		end
		return hidden
	end
end

local function statusLine()
	for i = #fonts, 1, -1 do
		local f = fonts[i]
		if f._parent == WaywardFrame and f._font == "GameFontDisableSmall" then return f._text end
	end
end

test("footer buttons act at once and can be undone", function()
	local W = fresh()
	W.tomtomWay(1429, 0.421, 0.653, "A")
	W.tomtomWay(1436, 0.56, 0.47, "B")
	open(W)
	local button = buttonsByText(W)
	button("Save all"):Click()
	eq(W.popup, nil)
	eq(count(W.db.book), 2)
	local undo = button("Undo")
	assert(undo:IsShown(), "undo button")
	undo:Click()
	eq(count(W.db.book), 0)
	eq(count(W.db.inbox), 2)
	button("Dismiss all"):Click()
	eq(count(W.db.inbox), 0)
	W.ns.SlashCommand("undo")
	eq(count(W.db.inbox), 2)
	W.advance(11)
	assert(not undo:IsShown(), "undo hides after a while")

	W.ns.ShowWindow("book")
	W.targetName = "Marshal Dughan"
	W.x, W.y = 0.8, 0.2
	button("Add my location"):Click()
	eq(count(W.db.book), 1)
	assert(_G.WaywardEditor:IsShown())
end)

test("ctrl-click selects, shift-click selects a range, the footer acts on the selection", function()
	local W = fresh()
	W.ns.Filters("inbox").sort = "name"
	for i, name in ipairs({ "A", "B", "C", "D" }) do W.tomtomWay(1429, i / 10, 0.5, name) end
	open(W)
	W.ctrl = true
	rowTitled(W, "A"):Click()
	W.ctrl = false
	W.shift = true
	rowTitled(W, "C"):Click()
	W.shift = false
	eq(W.chat, nil) -- Shift-click selected instead of linking.
	local button = buttonsByText(W)
	assert(button("Save 3"), "footer counts the selection")
	assert(rowTitled(W, "B").selectedTexture:IsShown())
	assert(not rowTitled(W, "D").selectedTexture:IsShown())

	rowTitled(W, "B"):Click("RightButton")
	local menu = menus[#menus]
	eq(menu.items[1].text, "3 waypoints selected")
	menu:find("Save 3 to book").a()
	eq(count(W.db.book), 3)
	frameTick(W)
	assert(button("Save all"), "selection clears when its rows leave")
end)

test("selecting doesn't move the list; Clear clears it", function()
	local W = fresh()
	W.tomtomWay(1429, 0.1, 0.5, "A")
	W.tomtomWay(1429, 0.2, 0.5, "B")
	open(W)
	W.ctrl = true
	rowTitled(W, "A"):Click()
	W.ctrl = false
	for _, f in ipairs(W.created) do
		if f.text and f.clear then assert(not f:IsShown(), "no chip for a selection") end
	end
	local clear = buttonsByText(W)("Clear")
	assert(clear:IsShown())
	assert(statusLine(W):find("1 of 2 selected"), statusLine(W))
	clear:Click()
	assert(not rowTitled(W, "A").selectedTexture:IsShown())
	assert(not clear:IsShown())
end)

test("a shift-click range starts from the ctrl-clicked row after the list re-sorts", function()
	local W = fresh()
	W.ns.Filters("inbox").sort = "name"
	for i, name in ipairs({ "A", "B", "C", "D" }) do W.tomtomWay(1429, i / 10, 0.5, name) end
	open(W)
	W.ctrl = true
	rowTitled(W, "C"):Click()
	W.ctrl = false
	W.tomtomWay(1429, 0.05, 0.5, "0 first") -- Pushes every row down one.
	frameTick(W)
	W.shift = true
	rowTitled(W, "D"):Click()
	W.shift = false
	assert(rowTitled(W, "C").selectedTexture:IsShown())
	assert(rowTitled(W, "D").selectedTexture:IsShown())
	assert(not rowTitled(W, "B").selectedTexture:IsShown())
end)

test("old inbox waypoints clear when the window opens, with undo", function()
	local W = fresh()
	W.tomtomWay(1429, 0.1, 0.5, "Old")
	W.advance(3 * 86400)
	W.db.inboxMaxDays = 2
	open(W)
	eq(count(W.db.inbox), 0)
	assert(statusLine(W):find("Cleared 1 old waypoint not set in 2 days"), statusLine(W))
	buttonsByText(W)("Undo"):Click()
	eq(count(W.db.inbox), 1)
end)

test("filter chips show what's on and clear it", function()
	local W = fresh()
	W.tomtomWay(1429, 0.1, 0.5, "A")
	W.tomtomWay(1436, 0.5, 0.5, "B")
	open(W)
	local f = W.ns.Filters("inbox")
	f.zone = "Westfall"
	f.age = "week"
	W.ns.Refresh()
	eq(#rows(W), 1)
	local labels, byLabel = {}, {}
	for _, c in ipairs(W.created) do
		if c.text and c.clear and c:IsShown() then
			labels[#labels + 1] = c.text._text
			byLabel[c.text._text] = c
		end
	end
	eq(table.concat(labels, ","), "Westfall,Last 7 days,Clear all")
	byLabel["Westfall"]:Click()
	eq(#rows(W), 2)
	eq(f.age, "week")
	assert(byLabel["Clear all"])
end)

test("sort menu and distances", function()
	local W = fresh()
	W.tomtomWay(1429, 0.9, 0.9, "Far")
	W.tomtomWay(1429, 0.43, 0.66, "Close")
	open(W)
	local menu = W.filter:Open()
	menu:find("Sort by").sub:find("Nearest").b()
	eq(rows(W)[1].data.entry.title, "Close")
	assert(rowTitled(W, "Close").detail._text:find("^%d+ yd"), rowTitled(W, "Close").detail._text)
	-- Walk over to the far one: the list re-sorts by itself.
	W.x, W.y = 0.89, 0.89
	W.advance(1)
	eq(rows(W)[1].data.entry.title, "Far")
end)

test("enter in the search box sets the top waypoint", function()
	local W = fresh()
	W.tomtomWay(1429, 0.421, 0.653, "Goldshire inn")
	W.tomtomWay(1436, 0.56, 0.47, "Sentinel Hill")
	open(W)
	W.search:SetText("tag:none")
	eq(#rows(W), 0)
	W.search:SetText("from:way sentinel")
	local added = #W.tomtomAdded
	W.search._scripts.OnEnterPressed(W.search)
	eq(#W.tomtomAdded, added + 1)
	eq(W.tomtomAdded[#W.tomtomAdded][1], 1436)
	W.search._scripts.OnEnter(W.search)
end)

test("more menu: import, export, route, undo", function()
	local W = fresh()
	W.tomtomWay(1429, 0.421, 0.653, "Goldshire inn")
	open(W)
	local more
	for _, f in ipairs(W.created) do
		if f._kind == "Button" and f.icon and f.highlight and f._parent == WaywardFrame and not f.template then more = f end
	end
	assert(more, "more button")
	more._scripts.OnEnter(more)
	more:Click()
	local menu = menus[#menus]
	eq(menu:find("Undo").sub.enabled, false)
	local added = #W.tomtomAdded
	menu:find("Set 1 shown as TomTom route").a()
	eq(#W.tomtomAdded, added + 1)

	menu:find("Export 1 shown...").a()
	local share = _G.WaywardShare
	assert(share:IsShown())
	local box, asLines
	for _, f in ipairs(W.created) do
		if f._kind == "EditBox" and f._parent and f._parent.template == "UIPanelScrollFrameTemplate" then box = f end
		if f.template == "UICheckButtonTemplate" and f._scripts.OnClick and f:IsShown() then asLines = f end
	end
	assert(box:GetText():find("^!WW1!"), "a Wayward string by default")
	asLines:SetChecked(true)
	asLines:Click()
	eq(box:GetText(), "/way Elwynn Forest 42.1 65.3 Goldshire inn")
	asLines:SetChecked(false)
	asLines:Click()
	local exported = box:GetText()
	share:Hide()
	assert(menu:find("Export whole book (0)...").sub.enabled == false)

	menu:find("Import...").a()
	assert(share:IsShown())
	box:SetText("/way Westfall 56 47 Sentinel Hill\n/way 40 40 Mill\nnonsense")
	buttonsByText(W)("Import"):Click()
	eq(count(W.db.inbox), 3)
	assert(share:IsShown(), "stays open to show what failed")
	more:Click()
	menu = menus[#menus]
	eq(menu:find("Undo: imported 2 waypoints").sub.enabled, true)
	menu:find("Undo: imported 2 waypoints").a()
	eq(count(W.db.inbox), 1)
end)

test("the Book tab's Import and Export buttons open the dialog", function()
	local W = fresh()
	W.ns.SlashCommand("Elwynn 42 65 Inn")
	W.ns.SlashCommand("Westfall 56 47 Hill")
	open(W, "inbox")
	local button = buttonsByText(W)
	assert(not button("Import"):IsShown(), "not on the inbox")
	W.ns.ShowWindow("book")
	frameTick(W)
	assert(button("Import"):IsShown() and button("Export"):IsShown())
	button("Export")._scripts.OnEnter(button("Export"))

	button("Export"):Click()
	local box
	for _, f in ipairs(W.created) do
		if f._kind == "EditBox" and f._parent and f._parent.template == "UIPanelScrollFrameTemplate" then box = f end
	end
	assert(_G.WaywardShare:IsShown())
	assert(box:GetText():find("^!WW1!"))
	assert(box._focused and box._highlighted, "ready to Ctrl-C")
	eq(#W.ns.ReadWaywardString(1, box:GetText():match("^!WW1!(.*)$")), 2)

	W.search:SetText("hill")
	button("Export"):Click()
	eq(#W.ns.ReadWaywardString(1, box:GetText():match("^!WW1!(.*)$")), 1) -- Just what's shown.
	W.search:SetText("")

	button("Import"):Click()
	assert(_G.WaywardShare:IsShown())
	eq(box:GetText(), "")
	assert(box._focused)

	W.ctrl = true
	rowTitled(W, "Inn"):Click()
	W.ctrl = false
	assert(not button("Import"):IsShown(), "selection buttons take their place")
end)

test("pasting a Wayward string ticks Save straight to my book", function()
	local W = fresh()
	local text = W.ns.ExportString({ { map = 1436, x = 0.5, y = 0.5, key = "k", title = "Hill", icon = "rare" } })
	W.ns.OpenImport()
	local box, check
	for _, f in ipairs(W.created) do
		if f._kind == "EditBox" and f._parent and f._parent.template == "UIPanelScrollFrameTemplate" then box = f end
		if f.template == "UICheckButtonTemplate" and f:IsShown() then check = f end
	end
	assert(not check:GetChecked())
	box._text = text
	box._scripts.OnTextChanged(box, true)
	box._scripts.OnTextChanged(box, true) -- A paste fires it more than once.
	frameTick(W)
	assert(check:GetChecked(), "ticked for a Wayward string")
	buttonsByText(W)("Import"):Click()
	eq(W.db.book[W.ns.Key(1436, 0.5, 0.5)].icon, "rare")

	-- Unticked by hand, it stays unticked.
	W.ns.OpenImport()
	check:SetChecked(true)
	check:Click()
	check:SetChecked(false)
	check:Click()
	box._text = text
	box._scripts.OnTextChanged(box, true)
	frameTick(W)
	assert(not check:GetChecked())
end)

test("import straight to the book with tags", function()
	local W = fresh()
	W.ns.OpenImport()
	local box, check, tags
	for _, f in ipairs(W.created) do
		if f._kind == "EditBox" and f._parent and f._parent.template == "UIPanelScrollFrameTemplate" then box = f end
		if f.template == "UICheckButtonTemplate" and f:IsShown() then check = f end
		if f.template == "InputBoxTemplate" and f._parent == _G.WaywardShare.Inset then tags = f end
	end
	box:SetText("/way Westfall 56 47 Sentinel Hill /way 40 40 Mill")
	check:SetChecked(true)
	check:Click()
	tags:SetText("westfall, todo")
	tags._scripts.OnEnterPressed(tags)
	eq(count(W.db.book), 2)
	eq(W.ns.TagText(W.db.book[W.ns.Key(1436, 0.4, 0.4)]), "westfall, todo")
	assert(not _G.WaywardShare:IsShown())
	assert(WaywardFrame:IsShown())
	eq(W.db.tab, "book")
end)

test("bulk tags and icons in the book", function()
	local W = fresh()
	W.ns.SlashCommand("Elwynn 42 65 Inn")
	W.ns.SlashCommand("Elwynn 30 30 Mill")
	open(W, "book")
	frameTick(W)
	W.ctrl = true
	rowTitled(W, "Inn"):Click()
	rowTitled(W, "Mill"):Click()
	W.ctrl = false
	local button = buttonsByText(W)
	button("Tag 2..."):Click()
	W.popup.accept("food, rest")
	eq(W.ns.TagText(W.db.book[W.ns.Key(1429, 0.42, 0.65)]), "food, rest")
	rowTitled(W, "Inn"):Click("RightButton")
	local menu = menus[#menus]
	menu:find("Icon").sub:find("|T" .. W.ns.Icon("herb").file .. ":14:14|t Herb").b()
	eq(W.db.book[W.ns.Key(1429, 0.3, 0.3)].icon, "herb")
	local bookMenu = W.filter:Open()
	assert(bookMenu:find("Icon"), "icon filter appears once icons are used")
	button("Delete 2"):Click()
	eq(count(W.db.book), 0)
	button("Undo"):Click()
	eq(count(W.db.book), 2)
end)

test("editor picks an icon", function()
	local W = fresh()
	W.ns.SlashCommand("Elwynn 42 65 Inn")
	local entry = select(2, next(W.db.book))
	W.ns.OpenEditor(entry)
	local picks = {}
	for _, f in ipairs(W.created) do
		if f._kind == "Button" and f.selected and f._parent == _G.WaywardEditor.Inset then picks[#picks + 1] = f end
	end
	eq(#picks, #W.ns.ICONS + 1)
	picks[3]:Click() -- The second icon: circle.
	picks[3]._scripts.OnEnter(picks[3])
	local boxes = {}
	for _, f in ipairs(W.created) do
		if f.template == "InputBoxTemplate" and f._parent == _G.WaywardEditor.Inset then boxes[#boxes + 1] = f end
	end
	boxes[1]._scripts.OnEnterPressed(boxes[1])
	eq(entry.icon, "circle")
	W.ns.OpenEditor(entry)
	picks[1]:Click()
	boxes[1]._scripts.OnEnterPressed(boxes[1])
	eq(entry.icon, nil)
end)

print("World map")

test("book waypoints are pins on their zone and continent", function()
	local W = fresh()
	W.ns.SlashCommand("Elwynn 42 65 Inn")
	W.ns.SlashCommand("Westfall 56 47 Hill")
	W.tomtomWay(1429, 0.1, 0.1, "Inbox one")
	local map = W.worldMap
	map:SetMapID(1429)
	eq(#map.pins, 1)
	eq(map.pins[1].mapX, 0.42)
	map:SetMapID(1415)
	eq(#map.pins, 2) -- Both zones are on Eastern Kingdoms.
	map:SetMapID(1414)
	eq(#map.pins, 0)
	W.db.mapInboxPins = true
	map:SetMapID(1429)
	eq(#map.pins, 2)
	W.db.mapPins = false
	W.ns.RefreshMap()
	eq(#map.pins, 1)
end)

test("map pins set waypoints, link and open menus", function()
	local W = fresh()
	W.ns.SlashCommand("Elwynn 42 65 Inn")
	local map = W.worldMap
	map:SetMapID(1429)
	local pin = map.pins[1]
	eq(pin:ShouldMouseButtonBePassthrough("RightButton"), false) -- Right-click is the pin's menu.
	pin:CheckMouseButtonPassthrough("RightButton") -- Must not touch the protected SetPassThroughButtons.
	pin:OnMouseEnter()
	pin:OnMouseLeave()
	local added = #W.tomtomAdded
	pin:OnMouseClickAction("LeftButton")
	eq(#W.tomtomAdded, added + 1)
	W.shift = true
	pin:OnMouseClickAction("LeftButton")
	W.shift = false
	eq(W.chat, "/way Elwynn Forest 42.0 65.0 Inn")
	pin:OnMouseClickAction("RightButton")
	local menu = menus[#menus]
	menu:find("Delete").a()
	eq(count(W.db.book), 0)
	frameTick(W)
	eq(#map.pins, 0)
	W.ns.SlashCommand("undo")
	frameTick(W)
	eq(#map.pins, 1)
end)

test("the map button opens Wayward and picks what the map shows", function()
	local W = fresh()
	local button = _G.WaywardWorldMapButton
	assert(button, "map button")
	button._scripts.OnEnter(button)
	button:Click("LeftButton")
	assert(WaywardFrame:IsShown())
	button:Click("RightButton")
	menus[#menus]:find("Inbox").b()
	eq(W.db.mapInboxPins, true)
	W.db.mapButton = false
	W.ns.UpdateMapButton()
	assert(not button:IsShown())
end)

test("show on world map from a row", function()
	local W = fresh()
	W.ns.SlashCommand("Westfall 56 47 Hill")
	open(W, "book")
	frameTick(W)
	_G.OpenWorldMap = function(id)
		W.worldMap:Show()
		W.worldMap:SetMapID(id)
	end
	W.worldMap:Hide()
	rowTitled(W, "Hill"):Click("RightButton")
	menus[#menus]:find("Show on world map").a()
	eq(W.worldMap.mapID, 1436)
	assert(W.worldMap:IsShown())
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
	for _, key in ipairs({ "catchWay", "catchWayback", "catchPins", "catchAddons", "skipSaved", "mergeNearby",
		"inboxLimit", "inboxMaxDays", "announce", "mapPins", "mapInboxPins", "mapButton", "wwSetsWaypoint",
		"tooltips" }) do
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
		if init.name == "Import waypoints" then init.onClick() end
	end
	assert(_G.WaywardShare:IsShown())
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
