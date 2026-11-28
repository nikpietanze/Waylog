-- Options under Esc > Options > AddOns > Wayward, built from Blizzard's
-- native settings controls so they're searchable and have a Defaults button.
local _, ns = ...

local category, layout

local function register(key, varType, name, default, onChange)
	local setting = Settings.RegisterAddOnSetting(category, "Wayward_" .. key, key, ns.db, varType, name, default)
	if onChange then
		Settings.SetOnValueChangedCallback("Wayward_" .. key, onChange)
	end
	return setting
end

local function checkbox(key, name, tooltip, default, onChange)
	local setting = register(key, Settings.VarType.Boolean, name, default, onChange)
	return Settings.CreateCheckbox(category, setting, tooltip)
end

-- format is a format string, or a function from the value to its label.
local function slider(key, name, default, min, max, step, format, tooltip, onChange)
	local setting = register(key, Settings.VarType.Number, name, default, onChange)
	local options = Settings.CreateSliderOptions(min, max, step)
	options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(value)
		if type(format) == "function" then return format(value) end
		return format:format(value)
	end)
	return Settings.CreateSlider(category, setting, options, tooltip)
end

local function header(text)
	layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(text))
end

local function button(name, text, onClick, tooltip)
	layout:AddInitializer(CreateSettingsButtonInitializer(name, text, onClick, tooltip, true))
end

ns.OnLoad(function()
	category, layout = Settings.RegisterVerticalLayoutCategory("Wayward")
	layout = layout or SettingsPanel:GetLayout(category)

	header("Catch waypoints from")

	checkbox("catchWay", "/way",
		"Put every waypoint you set with /way in the inbox. Works with TomTom, and with other addons that answer /way.",
		true)
	checkbox("catchWayback", "/wayb",
		"Put waypoints you drop where you stand with /wayb in the inbox.", true)
	checkbox("catchPins", "Map pins",
		"Put the map pins you place on Blizzard's world map in the inbox.", true)
	checkbox("catchAddons", "Other addons",
		"Put waypoints other addons set through TomTom in the inbox, like quest guides and treasure finders. "
			.. "These can be many.", false)

	header("Inbox")

	checkbox("skipSaved", "Skip waypoints already in your book",
		"Don't put a waypoint in the inbox when the same spot is already saved.", true)
	checkbox("mergeNearby", "Merge nearby waypoints",
		"Count a waypoint within 10 yards of one you already have as the same spot, "
			.. "instead of adding another row.", true)
	slider("inboxLimit", "Inbox size", 300, 50, 1000, 50, "%d",
		"How many waypoints the inbox keeps. The oldest fall off when it's full.", function()
			ns.TrimInbox()
		end)
	slider("inboxMaxDays", "Clear old waypoints after", 0, 0, 90, 1, function(days)
		if days == 0 then return "Never" end
		return days == 1 and "1 day" or ("%d days"):format(days)
	end, "Clear inbox waypoints you haven't set again in this many days, at login and when you open Wayward. "
		.. "They stay dismissed if TomTom restores them.")
	checkbox("announce", "Announce in chat",
		"Print a line in chat each time a new waypoint lands in the inbox.", false)

	header("World map")

	local function refreshMap() if ns.RefreshMap then ns.RefreshMap() end end
	checkbox("mapPins", "Show your book",
		"Put your saved waypoints on the world map. Click a pin to set it, right-click for more.", true, refreshMap)
	checkbox("mapInboxPins", "Show your inbox",
		"Put inbox waypoints on the world map too, a little fainter.", false, refreshMap)
	checkbox("mapButton", "Wayward button",
		"A button on the world map that opens Wayward. Right-click it to choose what the map shows.", true,
		refreshMap)

	header("Window")

	checkbox("wwSetsWaypoint", "/ww also sets the waypoint",
		"When you save with /ww, also point your arrow at it, like /way does.", true)
	checkbox("tooltips", "Tooltips", "Show details and click hints when you point at a waypoint.", true)

	button("Open Wayward", "Open", function()
		-- The options panel sits above the window, so close it first.
		if SettingsPanel and SettingsPanel:IsShown() then HideUIPanel(SettingsPanel) end
		ns.ShowWindow()
	end, "Open the Wayward window. Same as typing /ww.")
	button("Clear inbox", "Clear", function()
		StaticPopup_Show("WAYWARD_CONFIRM", "Dismiss every waypoint in your inbox?", nil, function()
			local list = {}
			for _, entry in pairs(ns.db.inbox) do list[#list + 1] = entry end
			ns.DismissMany(list)
			ns.Print("Cleared your inbox. /ww undo brings it back.")
		end)
	end, "Dismiss every waypoint in the inbox. Your book isn't touched.")
	button("Import waypoints", "Import", function()
		if SettingsPanel and SettingsPanel:IsShown() then HideUIPanel(SettingsPanel) end
		ns.OpenImport()
	end, "Paste a Wayward string or a list of /way lines, from a guide or a friend. Same as /ww import.")

	Settings.RegisterAddOnCategory(category)
end)

function ns.OpenOptions()
	if category then
		Settings.OpenToCategory(category:GetID())
	end
end
