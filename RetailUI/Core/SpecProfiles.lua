local _, ns = ...
local RUI = ns.RUI
local L = RUI.L

--[[
	Automatischer Profilwechsel je Spezialisierung und PvP-Modus.

	Einstellungen pro Charakter (RUI.db.char, nicht pro Profil, sonst würde jedes Profil
	seine eigene Zuordnung mitbringen):
		specProfiles = { enabled = bool, [Spec-Schlüssel] = { normal = Profil, pvp = Profil } }
		pvpMode      = { battleground = bool, warMode = bool, pvpFlag = bool }

	Spec-Schlüssel: WoW Retail (camelot) hat pro Klasse nur eine Spezialisierung, gewechselt
	wird über die beiden Talentgruppen (Dualspezialisierung, C_SpecializationInfo.*SpecGroup).
	Dort ist der Schlüssel der Index der Talentgruppe (1, 2). Hat eine Klasse mehrere
	Spezialisierungen (Mainline), ist es die Spec-ID; die liegt immer weit über 2.

	Gewechselt wird nur, wenn sich der Zustand (Spec + PvP ja/nein) ändert, und beim Login.
	Ein Profil, das der Spieler von Hand wählt, bleibt also bis zur nächsten Änderung.
	Im Kampf wartet der Wechsel bis zum Kampfende (Module fassen geschützte Frames an).
]]

local SP = {}
RUI.SpecProfiles = SP

local OPTIONS_APP = "RetailUI"
local SHOWN_GROUPS = 2      -- die Talentansicht von camelot zeigt immer zwei Talentgruppen
local DEBOUNCE = 0.2       -- mehrere Ereignisse auf einmal (Login, Zonenwechsel) zusammenfassen
local INIT_RETRIES = 10    -- Specdaten beim Login noch nicht da: so oft je 1 s später erneut

local lastState            -- zuletzt ausgewerteter Zustand, z. B. "1:normal" oder "2:pvp"
local scheduled = false
local pendingForce = false
local waitingForCombat = false
local retries = 0
local warned = {}          -- [Profilname] = true, Warnung „Profil fehlt“ nur einmal

local eventFrame = CreateFrame("Frame")

local function RegisterEventSafe(event)
	if C_EventUtils and C_EventUtils.IsEventValid and not C_EventUtils.IsEventValid(event) then
		return
	end
	pcall(eventFrame.RegisterEvent, eventFrame, event)
end

local function RefreshOptions()
	if RUI.UI and RUI.UI.RefreshConfig then
		RUI.UI:RefreshConfig(OPTIONS_APP)
	end
end

local function Settings()
	return RUI.db.char.specProfiles
end

local function ProfileExists(name)
	for _, existing in ipairs(RUI.db:GetProfiles()) do
		if existing == name then return true end
	end
	return false
end

---------------------------------------------------------------------------
-- Spezialisierung / Talentgruppe
---------------------------------------------------------------------------

local SpecInfo = C_SpecializationInfo

-- true, wenn die Klasse echte Spezialisierungen zum Wählen hat (Mainline). camelot: nein,
-- dort gibt es nur eine Spec je Klasse (Spec-IDs 1482-1491) und den Wechsel über Talentgruppen.
local function UsesSpecIDs()
	if WOW_PROJECT_CAMELOT and WOW_PROJECT_ID == WOW_PROJECT_CAMELOT then return false end
	if not (SpecInfo and SpecInfo.GetNumSpecializationsForClassID) then return false end
	local classID = select(3, UnitClass("player"))
	local count = classID and SpecInfo.GetNumSpecializationsForClassID(classID) or 0
	return (count or 0) > 1
end

local function NumGroups()
	if GetNumSpecGroups then
		return GetNumSpecGroups() or 1
	end
	return 1
end

local function ActiveGroup()
	if SpecInfo and SpecInfo.GetActiveSpecGroup then
		return SpecInfo.GetActiveSpecGroup()
	end
	return 1
end

-- Talentbaum mit den meisten verteilten Punkten in einer Talentgruppe (Name, Symbol).
-- camelot zeigt die drei klassischen Bäume als Gruppen eines Talentbaums (C_Traits).
local function TopTree(groupIndex)
	if not (SpecInfo and SpecInfo.GetCombatConfigIDForSpecGroup and C_Traits
		and C_Traits.GetConfigInfo and C_Traits.GetGroupDisplayInfoByTreeID and C_Traits.GetGroupCurrencyInfo) then
		return nil
	end
	local ok, name, icon = pcall(function()
		local configID = SpecInfo.GetCombatConfigIDForSpecGroup(groupIndex)
		local config = configID and C_Traits.GetConfigInfo(configID)
		local treeID = config and config.treeIDs and config.treeIDs[1]
		if not treeID then return nil end
		local displays = C_Traits.GetGroupDisplayInfoByTreeID(treeID) or {}
		local groupIDs = {}
		for _, display in ipairs(displays) do table.insert(groupIDs, display.groupID) end
		local spentByGroup = {}
		for _, info in ipairs(C_Traits.GetGroupCurrencyInfo(configID, groupIDs) or {}) do
			local currency = info.currencyInfos and info.currencyInfos[1]
			spentByGroup[info.traitNodeGroupID] = currency and currency.spent or 0
		end
		local best, bestSpent = nil, 0
		for _, display in ipairs(displays) do
			local spent = spentByGroup[display.groupID] or 0
			if spent > bestSpent then best, bestSpent = display, spent end
		end
		if best then return best.displayName, best.icon end
	end)
	if ok then return name, icon end
end

local function GroupName(index)
	local base = (index == 1 and _G.DUAL_SPEC_PRIMARY) or (index == 2 and _G.DUAL_SPEC_SECONDARY)
	if type(base) ~= "string" or base == "" then
		base = L["Talent group %d"]:format(index)
	end
	return base
end

-- Liste der Specs dieses Charakters: { key, name, icon, active, locked }
function SP:GetSpecs()
	local list = {}
	if UsesSpecIDs() then
		local current = SpecInfo.GetSpecialization and SpecInfo.GetSpecialization()
		local classID = select(3, UnitClass("player"))
		for index = 1, SpecInfo.GetNumSpecializationsForClassID(classID) do
			local specID, name, _, icon = SpecInfo.GetSpecializationInfo(index)
			if specID and specID ~= 0 then
				table.insert(list, { key = specID, name = name or tostring(specID), icon = icon, active = index == current })
			end
		end
	else
		local unlocked = NumGroups()
		local active = ActiveGroup()
		for index = 1, math.max(SHOWN_GROUPS, unlocked) do
			local name = GroupName(index)
			local treeName, icon = TopTree(index)
			if treeName and treeName ~= "" then
				name = ("%s (%s)"):format(name, treeName)
			end
			table.insert(list, { key = index, name = name, icon = icon, active = index == active, locked = index > unlocked })
		end
	end
	return list
end

-- Schlüssel der aktiven Spec; nil, solange die Daten beim Login noch fehlen
function SP:GetCurrentKey()
	if SpecInfo and SpecInfo.IsInitialized and not SpecInfo.IsInitialized() then
		return nil
	end
	if UsesSpecIDs() then
		local index = SpecInfo.GetSpecialization and SpecInfo.GetSpecialization()
		local specID = index and SpecInfo.GetSpecializationInfo(index)
		if specID and specID ~= 0 then return specID end
		return nil
	end
	return ActiveGroup()
end

function SP:GetSpecName(key)
	for _, spec in ipairs(self:GetSpecs()) do
		if spec.key == key then return spec.name end
	end
	return tostring(key)
end

---------------------------------------------------------------------------
-- PvP-Modus
---------------------------------------------------------------------------

-- Kriegsmodus gibt es in camelot nicht (keine PvP-Talente, kein Schalter); nur anbieten,
-- wenn der Client ihn wirklich einschaltet.
function SP:HasWarMode()
	return C_PvP and C_PvP.IsWarModeFeatureEnabled and C_PvP.IsWarModeFeatureEnabled() and true or false
end

local function InBattleground()
	local _, instanceType = IsInInstance()
	if instanceType == "pvp" or instanceType == "arena" then return true end
	if C_PvP then
		if C_PvP.IsBattleground and C_PvP.IsBattleground() then return true end
		if C_PvP.IsArena and C_PvP.IsArena() then return true end
	end
	return false
end

local function WarModeOn()
	if not SP:HasWarMode() then return false end
	if C_PvP.IsWarModeActive and C_PvP.IsWarModeActive() then return true end
	return C_PvP.IsWarModeDesired and C_PvP.IsWarModeDesired() or false
end

function SP:IsPvPActive()
	local mode = RUI.db.char.pvpMode
	if mode.battleground and InBattleground() then return true end
	if mode.warMode and WarModeOn() then return true end
	if mode.pvpFlag and UnitIsPVP("player") then return true end
	return false
end

---------------------------------------------------------------------------
-- Auswerten und wechseln
---------------------------------------------------------------------------

-- force: auch auswerten, wenn sich der Zustand nicht geändert hat (Optionen geändert)
function SP:Evaluate(force)
	if not RUI.db then return end
	local settings = Settings()
	if not settings.enabled then
		lastState = nil
		return
	end

	local key = self:GetCurrentKey()
	if not key then
		-- Specdaten fehlen noch (Login): kurz darauf noch einmal
		if retries < INIT_RETRIES then
			retries = retries + 1
			C_Timer.After(1, function() SP:Request(force) end)
		end
		return
	end
	retries = 0

	local pvp = self:IsPvPActive()
	local state = key .. (pvp and ":pvp" or ":normal")
	if state == lastState and not force then return end

	if InCombatLockdown() then
		pendingForce = pendingForce or force or false
		if not waitingForCombat then
			waitingForCombat = true
			eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
		end
		return
	end
	lastState = state

	local entry = settings[key]
	local target = type(entry) == "table" and ((pvp and entry.pvp) or entry.normal) or nil
	if not target or target == RUI.db:GetCurrentProfile() then return end
	if not ProfileExists(target) then
		if not warned[target] then
			warned[target] = true
			RUI:Print(L["Profile \"%s\" for automatic switching no longer exists."]:format(target))
		end
		return
	end

	RUI.db:SetProfile(target)
	local context = self:GetSpecName(key)
	if pvp then context = context .. ", " .. L["PvP"] end
	RUI:Print(L["Profile \"%s\" activated (%s)."]:format(target, context))
	RefreshOptions()
end

-- Auswertung anfordern; mehrere Anforderungen kurz hintereinander zählen einmal
function SP:Request(force)
	if force then pendingForce = true end
	if scheduled then return end
	scheduled = true
	C_Timer.After(DEBOUNCE, function()
		scheduled = false
		local forceNow = pendingForce
		pendingForce = false
		SP:Evaluate(forceNow)
	end)
end

---------------------------------------------------------------------------
-- Profilverwaltung: Zuordnungen gelöschter Profile entfernen
---------------------------------------------------------------------------

local function ClearMappings(specProfiles, name)
	if type(specProfiles) ~= "table" then return end
	for key, entry in pairs(specProfiles) do
		if type(entry) == "table" then
			if entry.normal == name then entry.normal = nil end
			if entry.pvp == name then entry.pvp = nil end
			if next(entry) == nil then specProfiles[key] = nil end
		end
	end
end

function SP:OnProfileDeleted(_, _, name)
	-- Alle Charaktere: Profile gelten für den ganzen Account
	local chars = RUI.db.sv and RUI.db.sv.char
	if type(chars) == "table" then
		for _, data in pairs(chars) do
			if type(data) == "table" then ClearMappings(data.specProfiles, name) end
		end
	end
	ClearMappings(Settings(), name)
	warned[name] = nil
	RefreshOptions()
end

function SP:OnProfilesChanged()
	RefreshOptions()
end

---------------------------------------------------------------------------
-- Ereignisse
---------------------------------------------------------------------------

eventFrame:SetScript("OnEvent", function(_, event, arg1)
	if event == "PLAYER_LOGIN" then
		-- RUI.db gibt es seit RUI:OnInitialize (ADDON_LOADED)
		RUI.db.RegisterCallback(SP, "OnProfileDeleted", "OnProfileDeleted")
		RUI.db.RegisterCallback(SP, "OnNewProfile", "OnProfilesChanged")
		RUI.db.RegisterCallback(SP, "OnProfileChanged", "OnProfilesChanged")
		RUI.db.RegisterCallback(SP, "OnProfileCopied", "OnProfilesChanged")
		RUI.db.RegisterCallback(SP, "OnProfileReset", "OnProfilesChanged")
		return
	elseif event == "PLAYER_REGEN_ENABLED" then
		eventFrame:UnregisterEvent("PLAYER_REGEN_ENABLED")
		waitingForCombat = false
		SP:Request(false)
		return
	elseif (event == "PLAYER_FLAGS_CHANGED" or event == "UNIT_FACTION" or event == "PLAYER_SPECIALIZATION_CHANGED")
		and arg1 ~= "player" then
		return
	end
	SP:Request(false)
end)

eventFrame:RegisterEvent("PLAYER_LOGIN")
-- Login, Ladebildschirm, Zonenwechsel (Schlachtfeld/Arena betreten oder verlassen)
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
-- Talentgruppe gewechselt (camelot), Talente/Specdaten da oder geändert
RegisterEventSafe("ACTIVE_TALENT_GROUP_CHANGED")
RegisterEventSafe("PLAYER_TALENT_UPDATE")
-- Spezialisierung gewechselt (Mainline)
RegisterEventSafe("PLAYER_SPECIALIZATION_CHANGED")
RegisterEventSafe("ACTIVE_PLAYER_SPECIALIZATION_CHANGED")
-- PvP-Markierung und Kriegsmodus
RegisterEventSafe("PLAYER_FLAGS_CHANGED")
RegisterEventSafe("UNIT_FACTION")
RegisterEventSafe("WAR_MODE_STATUS_UPDATE")
