local _, ns = ...
local Fader = ns.Fader
local L = _G.RetailUI.L

-- Eingebaute Bedingungen. Weitere Addons können über ns.Fader:RegisterCondition eigene ergänzen.
-- test(value, frame) wird je Element einer Regel aufgerufen; trifft es für eines zu, gilt
-- die Bedingung für die ganze Regel.

-- "Sturmwind, Eisenschmiede" -> passt, wenn text einer der Namen ist
local function MatchesNameList(list, text)
	if type(list) ~= "string" or not text or text == "" then return false end
	for name in list:gmatch("[^,]+") do
		if strtrim(name) == text then
			return true
		end
	end
	return false
end

local ZONE_EVENTS = { "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA" }

Fader:RegisterCondition("combat", {
	name = L["In combat"],
	events = { "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" },
	test = function() return UnitAffectingCombat("player") or InCombatLockdown() end,
})

Fader:RegisterCondition("resting", {
	name = L["Resting"],
	events = { "PLAYER_UPDATE_RESTING" },
	test = function() return IsResting() end,
})

Fader:RegisterCondition("instance", {
	name = L["Instance type"],
	events = { "ZONE_CHANGED_NEW_AREA" },
	value = "select",
	values = {
		none = L["Open world"],
		party = L["Dungeon"],
		raid = L["Raid"],
		pvp = L["Battleground"],
		arena = L["Arena"],
		scenario = L["Scenario"],
	},
	test = function(value)
		local _, instanceType = IsInInstance()
		return instanceType == value
	end,
})

Fader:RegisterCondition("zone", {
	name = L["Zone"],
	events = ZONE_EVENTS,
	value = "text",
	current = function() return GetRealZoneText() end,
	test = function(value) return MatchesNameList(value, GetRealZoneText()) end,
})

Fader:RegisterCondition("subzone", {
	name = L["Subzone"],
	events = ZONE_EVENTS,
	value = "text",
	current = function() return GetSubZoneText() end,
	test = function(value) return MatchesNameList(value, GetSubZoneText()) end,
})

Fader:RegisterCondition("indoors", {
	name = L["Indoors"],
	events = { "ZONE_CHANGED_INDOORS" },
	test = function() return IsIndoors() end,
})

Fader:RegisterCondition("mounted", {
	name = L["Mounted"],
	events = { "PLAYER_MOUNT_DISPLAY_CHANGED" },
	test = function() return IsMounted() end,
})

Fader:RegisterCondition("flying", {
	name = L["Flying"],
	poll = true,
	test = function() return IsFlying() end,
})

Fader:RegisterCondition("swimming", {
	name = L["Swimming"],
	poll = true,
	test = function() return IsSwimming() end,
})

Fader:RegisterCondition("moving", {
	name = L["Moving"],
	poll = true,
	test = function() return GetUnitSpeed("player") > 0 end,
})

Fader:RegisterCondition("group", {
	name = L["In a group"],
	events = { "GROUP_ROSTER_UPDATE" },
	test = function() return IsInGroup() end,
})

Fader:RegisterCondition("raid", {
	name = L["In a raid group"],
	events = { "GROUP_ROSTER_UPDATE" },
	test = function() return IsInRaid() end,
})

Fader:RegisterCondition("target", {
	name = L["Has a target"],
	events = { "PLAYER_TARGET_CHANGED" },
	test = function() return UnitExists("target") end,
})

Fader:RegisterCondition("dead", {
	name = L["Dead or ghost"],
	events = { "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST" },
	test = function() return UnitIsDeadOrGhost("player") end,
})

Fader:RegisterCondition("vehicle", {
	name = L["In a vehicle"],
	events = { "UNIT_ENTERED_VEHICLE", "UNIT_EXITED_VEHICLE" },
	test = function() return UnitInVehicle("player") or UnitHasVehicleUI("player") end,
})

Fader:RegisterCondition("stealth", {
	name = L["Stealthed"],
	events = { "UPDATE_STEALTH" },
	test = function() return IsStealthed() end,
})

Fader:RegisterCondition("afk", {
	name = L["Away (AFK)"],
	events = { "PLAYER_FLAGS_CHANGED" },
	test = function() return UnitIsAFK("player") end,
})

-- Der Fader prüft jedes Element der Regel: die Maus über einem davon blendet die ganze Gruppe ein
Fader:RegisterCondition("mouseover", {
	name = L["Mouse over one of the elements"],
	poll = true,
	test = function(_, frame) return frame and frame:IsVisible() and frame:IsMouseOver() end,
})

Fader:RegisterCondition("petbattle", {
	name = L["Pet battle"],
	events = { "PET_BATTLE_OPENING_START", "PET_BATTLE_CLOSE" },
	test = function() return C_PetBattles ~= nil and C_PetBattles.IsInBattle() end,
})
