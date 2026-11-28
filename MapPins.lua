-- Book (and optionally inbox) waypoints on the world map, through the map's
-- own data provider and pin system, plus a Wayward button on the map.
-- The pin template is in MapPins.xml, which loads after this file so the
-- mixin exists when the template names it.
local _, ns = ...

local PIN_TEMPLATE = "WaywardMapPinTemplate"
local PIN_SIZE = 18

local provider

-- The pin mixin. MapCanvasPinMixin (SetPosition, scaling and the rest) is
-- merged in when the map loads, since it can load after Wayward.
WaywardMapPinMixin = {}

function WaywardMapPinMixin:OnLoad()
	self:SetSize(PIN_SIZE, PIN_SIZE)
	if self.UseFrameLevelType then self:UseFrameLevelType("PIN_FRAME_LEVEL_AREA_POI") end
	if self.SetScalingLimits then self:SetScalingLimits(1, 1.0, 1.2) end
	self.icon = self:CreateTexture(nil, "ARTWORK")
	self.icon:SetAllPoints()
	self.highlight = self:CreateTexture(nil, "HIGHLIGHT")
	self.highlight:SetAllPoints()
	self.highlight:SetColorTexture(1, 1, 1, 0.25)
end

function WaywardMapPinMixin:OnAcquired(entry, x, y, inInbox)
	self.entry, self.inInbox = entry, inInbox
	self:SetPosition(x, y)
	ns.EntryTexture(self.icon, entry, inInbox)
	self.icon:SetAlpha(inInbox and 0.7 or 1)
end

function WaywardMapPinMixin:OnReleased()
	self.entry = nil
	if MapCanvasPinMixin and MapCanvasPinMixin.OnReleased then MapCanvasPinMixin.OnReleased(self) end
end

-- Pins pass right-clicks through to the map (to zoom out) by default, set
-- with SetPassThroughButtons, which is protected: from an addon it's blocked
-- in combat. Wayward's pins keep their right-click for their menu, so skip it.
function WaywardMapPinMixin:CheckMouseButtonPassthrough() end

function WaywardMapPinMixin:ShouldMouseButtonBePassthrough()
	return false
end

function WaywardMapPinMixin:OnMouseEnter()
	if not self.entry then return end
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	ns.FillTooltip(GameTooltip, self.entry, {
		{ "Click", "Set waypoint" },
		{ "Shift-click", "Link in chat" },
		{ "Right-click", "More" },
	})
	GameTooltip:AddLine(self.inInbox and "In your Wayward inbox" or "In your Wayward book", 0.5, 0.5, 0.5)
	GameTooltip:Show()
end

function WaywardMapPinMixin:OnMouseLeave()
	GameTooltip:Hide()
end

local function pinMenu(pin)
	local entry, inInbox = pin.entry, pin.inInbox
	MenuUtil.CreateContextMenu(pin, function(_, root)
		root:CreateTitle(entry.title or entry.zone or "Waypoint")
		root:CreateButton("Set waypoint", function() ns.Actions.go(entry) end)
		if inInbox then
			root:CreateButton("Save to book", function()
				ns.SaveMany({ entry })
				ns.Print(("Saved %s to your book."):format(ns.Describe(entry)))
			end)
		else
			root:CreateButton("Edit...", function() ns.OpenEditor(entry) end)
		end
		root:CreateButton("Link in chat", function() ns.LinkInChat(entry) end)
		root:CreateButton("Open in Wayward", function()
			ns.ShowWindow(inInbox and "inbox" or "book")
		end)
		root:CreateDivider()
		if inInbox then
			root:CreateButton("Dismiss", function()
				ns.Dismiss(entry.key)
				ns.Print(("Dismissed %s. /ww undo brings it back."):format(ns.Describe(entry)))
			end)
		else
			root:CreateButton(RED_FONT_COLOR:WrapTextInColorCode("Delete"), function()
				ns.Delete(entry.key)
				ns.Print(("Deleted %s. /ww undo brings it back."):format(ns.Describe(entry)))
			end)
		end
	end)
end

-- The map's own OnClick calls this, after its global pin handlers.
function WaywardMapPinMixin:OnMouseClickAction(button)
	if not self.entry then return end
	if button == "RightButton" then
		pinMenu(self)
	elseif IsShiftKeyDown() then
		ns.LinkInChat(self.entry)
	else
		ns.Actions.go(self.entry)
	end
end


-- The data provider: one pin per waypoint that falls on the shown map.
local function addPins(map, mapID, list, inInbox)
	for _, entry in pairs(list) do
		local x, y = ns.PositionOnMap(entry, mapID)
		if x then map:AcquirePin(PIN_TEMPLATE, entry, x, y, inInbox) end
	end
end

local function makeProvider()
	local p = CreateFromMixins(MapCanvasDataProviderMixin)
	function p:RemoveAllData()
		self:GetMap():RemoveAllPinsByTemplate(PIN_TEMPLATE)
	end
	function p:RefreshAllData()
		self:RemoveAllData()
		local map = self:GetMap()
		local mapID = map:GetMapID()
		if not mapID then return end
		local info = C_Map.GetMapInfo(mapID)
		-- The whole world is too zoomed out for single spots.
		if info and info.mapType and info.mapType <= (Enum.UIMapType.World or 1) then return end
		if ns.db.mapInboxPins then addPins(map, mapID, ns.db.inbox, true) end
		if ns.db.mapPins then addPins(map, mapID, ns.db.book, false) end
	end
	function p:OnMapChanged()
		self:RefreshAllData()
	end
	return p
end

function ns.RefreshMap()
	if provider and WorldMapFrame and WorldMapFrame:IsShown() then
		provider:RefreshAllData()
	end
	if ns.UpdateMapButton then ns.UpdateMapButton() end
end

-- Opens the world map on an entry's zone.
function ns.ShowOnMap(entry)
	if OpenWorldMap then
		OpenWorldMap(entry.map)
	elseif WorldMapFrame then
		ShowUIPanel(WorldMapFrame)
		WorldMapFrame:SetMapID(entry.map)
	end
end

-- The button on the map, under the map's own buttons in its top-right
-- corner (tracking options and the map pin button, 32 pixels apart).
local mapButton
local BUTTON_STEP = 32

local function placeMapButton()
	local below = 0
	for _, key in ipairs({ "WorldMapTrackingOptionsButton", "WorldMapTrackingPinButton" }) do
		if WorldMapFrame[key] then below = below + 1 end
	end
	mapButton:ClearAllPoints()
	mapButton:SetPoint("TOPRIGHT", WorldMapFrame.ScrollContainer or WorldMapFrame, "TOPRIGHT", -4, -2 - below * BUTTON_STEP)
end

function ns.UpdateMapButton()
	if not mapButton then return end
	mapButton:SetShown(ns.db.mapButton)
	if ns.db.mapButton then placeMapButton() end
end

local function createMapButton()
	-- Like the map's own corner buttons: a child of the map, in the HIGH strata.
	mapButton = CreateFrame("Button", "WaywardWorldMapButton", WorldMapFrame)
	mapButton:SetSize(32, 32)
	mapButton:SetFrameStrata("HIGH")
	mapButton.background = mapButton:CreateTexture(nil, "BACKGROUND")
	mapButton.background:SetPoint("TOPLEFT", 2, -4)
	mapButton.background:SetSize(25, 25)
	mapButton.background:SetTexture([[Interface\Minimap\UI-Minimap-Background]])
	mapButton.icon = mapButton:CreateTexture(nil, "ARTWORK")
	mapButton.icon:SetPoint("TOPLEFT", 7, -6)
	mapButton.icon:SetSize(17, 17)
	mapButton.icon:SetTexture([[Interface\Icons\INV_Misc_Map_01]])
	mapButton.border = mapButton:CreateTexture(nil, "OVERLAY")
	mapButton.border:SetPoint("TOPLEFT")
	mapButton.border:SetSize(54, 54)
	mapButton.border:SetTexture([[Interface\Minimap\MiniMap-TrackingBorder]])
	mapButton:SetHighlightTexture([[Interface\Minimap\UI-Minimap-ZoomButton-Highlight]], "ADD")
	mapButton:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	mapButton:SetScript("OnClick", function(_, button)
		if button == "RightButton" then
			MenuUtil.CreateContextMenu(mapButton, function(_, root)
				root:CreateTitle("Wayward on the map")
				root:CreateCheckbox("Book", function() return ns.db.mapPins end, function()
					ns.db.mapPins = not ns.db.mapPins
					ns.RefreshMap()
					return MenuResponse.Refresh
				end)
				root:CreateCheckbox("Inbox", function() return ns.db.mapInboxPins end, function()
					ns.db.mapInboxPins = not ns.db.mapInboxPins
					ns.RefreshMap()
					return MenuResponse.Refresh
				end)
			end)
		else
			ns.ToggleWindow()
		end
	end)
	mapButton:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Wayward")
		GameTooltip:AddDoubleLine("Click", "Open Wayward", 1, 0.82, 0, 1, 1, 1)
		GameTooltip:AddDoubleLine("Right-click", "Choose what the map shows", 1, 0.82, 0, 1, 1, 1)
		GameTooltip:Show()
	end)
	mapButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
	WorldMapFrame:HookScript("OnShow", ns.UpdateMapButton)
	ns.UpdateMapButton()
end

local function attach()
	if provider or not WorldMapFrame or not WorldMapFrame.AddDataProvider or not MapCanvasDataProviderMixin then
		return
	end
	for key, value in pairs(MapCanvasPinMixin or {}) do
		if WaywardMapPinMixin[key] == nil then WaywardMapPinMixin[key] = value end
	end
	provider = makeProvider()
	WorldMapFrame:AddDataProvider(provider)
	createMapButton()
end

ns.OnLogin(function()
	if WorldMapFrame then
		attach()
	else
		local events = CreateFrame("Frame")
		events:RegisterEvent("ADDON_LOADED")
		events:SetScript("OnEvent", function(self, _, name)
			if name == "Blizzard_WorldMap" then
				self:UnregisterEvent("ADDON_LOADED")
				attach()
			end
		end)
	end
end)

function ns.MapProvider()
	return provider
end
