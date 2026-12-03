local _, ns = ...

--[[
	Klassenressource unter der Leiste, gebaut aus Blizzards Einzel-Vorlagen (Blizzard_UnitFrame/
	Mainline). Die Punkte bringen ihre Texturen und Animationen selbst mit; hier stehen nur
	Auswahl, Anordnung und das Füttern mit Werten, nach dem Vorbild der jeweiligen Blizzard-Leiste:

		Schurke       RogueComboPointTemplate     Update(isFull, isCharged)   Abstand 4
		Druide        DruidComboPointTemplate     SetActive (nur in Katzengestalt)  4
		Magier Arkan  ArcaneChargeTemplate        SetActive                   10
		Mönch WW      MonkLightEnergyTemplate     SetActive                   3, ab 6 Chi 2
		Hexenmeister  ShardTemplate               Update(power, isBarFull)    1
		Rufer         EssencePointButtonTemplate  eigene Füll-Logik (s. u.)   -1
		Paladin       RetailUIHolyPowerTemplate (Templates.xml) mit PaladinPowerBarRuneTemplate
		Todesritter   RuneButtonIndividualTemplate ×6, sortiert wie RuneFrameMixin    -1

	Sekundärressourcen sind in Midnight nicht secret (C_Secrets.GetPowerTypeSecrecy:
	NeverSecret). Zur Sicherheit wird bei einem secret Wert trotzdem nicht gerechnet.
]]

local ClassResources = {}
ns.ClassResources = ClassResources

local issecretvalue = ns.issecretvalue
local UNIT = "player"
local PowerType = Enum.PowerType

local SPEC_MAGE_ARCANE = 1
local SPEC_MONK_WINDWALKER = 3
local SPEC_WARLOCK_DESTRUCTION = 3

local holder, settings, enabled
local active          -- Beschreibung der aktiven Ressource (aus CONFIG) oder nil
local points = {}     -- aktive Punkt-Frames in Reihenfolge
local pools = {}      -- [Vorlage] = bereits erzeugte Frames (Frames lassen sich nicht löschen)
local width, height = 0, 0

local function Spec()
	return C_SpecializationInfo.GetSpecialization()
end

-- Wert lesen; secret Werte gelten als „unbekannt“ (nil)
local function Power(powerType, unmodified)
	local value = UnitPower(UNIT, powerType, unmodified)
	if issecretvalue(value) then return nil end
	return value
end

local function MaxPower(powerType)
	local value = UnitPowerMax(UNIT, powerType)
	if issecretvalue(value) then return 0 end
	return value
end

-- --- Punkte ----------------------------------------------------------------------

-- Holt n Frames der Vorlage (wiederverwendet, was schon da ist) und ruft Setup() wie Blizzards Pool
local function AcquirePoints(template, count)
	local pool = pools[template]
	if not pool then
		pool = {}
		pools[template] = pool
	end
	wipe(points)
	for i = 1, count do
		local point = pool[i]
		if not point then
			point = CreateFrame("Frame", nil, holder, template)
			pool[i] = point
		end
		point.layoutIndex = i
		if point.Setup then point:Setup() end
		point:Show()
		points[i] = point
	end
end

local function HideAll()
	for _, pool in pairs(pools) do
		for _, point in ipairs(pool) do
			if point.ResetVisuals then point:ResetVisuals() end
			point:SetScript("OnUpdate", nil)
			point:Hide()
		end
	end
	if holder.holyPower then holder.holyPower:Hide() end
	wipe(points)
end

-- Ordnet die Punkte waagerecht an, mittig im Halter
local function LayoutRow(spacing)
	local total, tallest = 0, 0
	for i, point in ipairs(points) do
		total = total + point:GetWidth() + (i > 1 and spacing or 0)
		tallest = math.max(tallest, point:GetHeight())
	end
	local x = 0
	for i, point in ipairs(points) do
		if i > 1 then x = x + spacing end
		point:ClearAllPoints()
		point:SetPoint("TOPLEFT", holder, "TOPLEFT", x, 0)
		x = x + point:GetWidth()
	end
	width, height = total, tallest
end

-- --- Einfache Punktleisten (Combo Points, Arkane Ladungen, Chi) --------------------

local function UpdateSimple(cfg)
	local value = Power(cfg.powerType, cfg.unmodified)
	if not value then return end
	for i, point in ipairs(points) do
		point:SetActive(i <= value)
	end
end

local function UpdateRogue(cfg)
	local value = Power(cfg.powerType)
	if not value then return end
	local charged = GetUnitChargedPowerPoints and GetUnitChargedPowerPoints(UNIT)
	if issecretvalue(charged) then charged = nil end
	for i, point in ipairs(points) do
		point:Update(i <= value, charged and tContains(charged, i) or false)
	end
end

-- --- Seelensplitter ----------------------------------------------------------------

local function UpdateShards(cfg)
	local raw = Power(cfg.powerType, true)
	if not raw then return end
	local mod = UnitPowerDisplayMod(cfg.powerType)
	local shards = (mod ~= 0) and (raw / mod) or 0
	-- Nur Zerstörung zeigt angebrochene Splitter (wie bei Blizzard)
	if Spec() ~= SPEC_WARLOCK_DESTRUCTION then
		shards = math.floor(shards)
	end
	local full = false
	if UnitAffectingCombat(UNIT) then
		full = shards >= MaxPower(cfg.powerType)
	end
	for _, point in ipairs(points) do
		point:Update(shards, full)
	end
end

-- --- Essenz ----------------------------------------------------------------------
-- Blizzards EssencePointButtonMixin:AnimIn setzt ein OnUpdate, das jeden Frame
-- GetPowerRegenForPowerType liest und vergleicht. Das kann secret sein (Stat-Einschränkung),
-- daher hier dieselbe Füll-Animation mit abgesicherter Regenerationsrate.

local ESSENCE_FILL_TIME = 5.0 -- Länge der Füll-Animation in der Vorlage

local function EssenceSpeed()
	local regen = GetPowerRegenForPowerType(PowerType.Essence)
	if issecretvalue(regen) or not regen or regen == 0 then
		regen = 0.2
	end
	return ESSENCE_FILL_TIME * regen
end

local function EssenceOnUpdate(point)
	local speed = EssenceSpeed()
	point.EssenceFilling.FillingAnim:SetAnimationSpeedMultiplier(speed)
	point.EssenceFilling.CircleAnim:SetAnimationSpeedMultiplier(speed)
end

local function EssenceAnimIn(point, speed, portion)
	local filling = point.EssenceFilling
	filling.FillingAnim:SetAnimationSpeedMultiplier(speed)
	filling.CircleAnim:SetAnimationSpeedMultiplier(speed)
	point:SetScript("OnUpdate", EssenceOnUpdate)
	filling:Show()
	filling.FillingAnim:Play(false, portion * filling.FillingAnim:GetDuration())
	filling.CircleAnim:Play(false, portion * filling.CircleAnim:GetDuration())
	point.EssenceDepleting:Hide()
	point.EssenceEmpty:Hide()
	point.EssenceFillDone:Hide()
	point.EssenceFull:Hide()
end

local function UpdateEssence(cfg)
	local value = Power(cfg.powerType)
	if not value then return end
	local maxValue = MaxPower(cfg.powerType)
	local count = #points
	for i = 1, math.min(value, count) do
		points[i]:SetEssennceFull() -- (sic) so heißt die Methode bei Blizzard
	end
	for i = value + 2, count do
		points[i]:AnimOut()
	end

	local filling = points[value + 1]
	if value >= maxValue or not filling then return end
	local partial = UnitPartialPower(UNIT, PowerType.Essence)
	if issecretvalue(partial) then partial = 0 end
	local portion = partial / 1000

	local anim = filling.EssenceFilling.FillingAnim
	local isFilling = anim:IsPlaying() or filling.EssenceFull:IsShown()
	local outdated = isFilling and math.abs(portion - anim:GetProgress()) > 0.1
	if not isFilling or outdated then
		if not isFilling then
			anim:Stop()
			filling.EssenceFilling.CircleAnim:Stop()
		end
		EssenceAnimIn(filling, EssenceSpeed(), portion)
	end
end

-- --- Holy Power ----------------------------------------------------------------------

local HOLY_POWER_READY = 3 -- ab hier sind die meisten Holy-Power-Zauber bereit (Blizzard)
local VisualState = { Inactive = 1, Active = 2, SpellReady = 3 }

local function HolyReadyLoop(self, animGroup)
	animGroup:SetScript("OnFinished", nil)
	if self.visualState == VisualState.SpellReady then
		self.readyLoopAnim:Restart()
	end
end

local function HolyResetVisuals(frame)
	frame.activateAnim:Stop()
	frame.readyAnim:Stop()
	frame.readyLoopAnim:Stop()
	frame.depleteAnim:Stop()
	frame.ActiveTexture:SetAlpha(0)
	frame.ThinGlow:SetAlpha(0)
	frame.Glow:SetAlpha(0)
end

-- Zustand des Halters, wie PaladinPowerBar:UpdateVisualState
local function HolySetState(frame, state, power)
	if state == frame.visualState and power == frame.lastPower then return end
	local oldState, oldPower = frame.visualState, frame.lastPower or 0
	frame.visualState, frame.lastPower = state, power

	if state ~= oldState then HolyResetVisuals(frame) end

	if state == VisualState.Inactive then
		if state ~= oldState then frame.depleteAnim:Restart() end
	elseif state == VisualState.Active then
		if oldState == VisualState.SpellReady or power < oldPower then
			frame.ActiveTexture:SetAlpha(1)
			frame.depleteAnim:Restart()
		else
			frame.activateAnim:Restart()
		end
	else
		frame.ActiveTexture:SetAlpha(1)
		frame.readyAnim:Stop()
		frame.readyLoopAnim:Stop()
		if power < oldPower then
			frame.depleteAnim:SetScript("OnFinished", frame.playReadyLoop)
			frame.depleteAnim:Restart()
		else
			frame.readyAnim:SetScript("OnFinished", frame.playReadyLoop)
			frame.readyAnim:Restart()
		end
	end
end

local function CreateHolyPower()
	if holder.holyPower then return holder.holyPower end
	local frame = CreateFrame("Frame", nil, holder, "RetailUIHolyPowerTemplate")
	frame.playReadyLoop = GenerateClosure(HolyReadyLoop, frame)
	HolyResetVisuals(frame)
	holder.holyPower = frame
	return frame
end

local function UpdateHolyPower(cfg)
	local frame = holder.holyPower
	local value = Power(cfg.powerType)
	if not (frame and value) then return end
	local maxValue = MaxPower(cfg.powerType)
	local ready = value >= HOLY_POWER_READY
	for i = 1, 5 do
		local rune = frame["rune" .. i]
		rune:SetShown(i <= maxValue)
		local state = VisualState.Inactive
		if i <= value then
			state = ready and VisualState.SpellReady or VisualState.Active
		end
		rune:SetVisualState(state)
	end
	local holderState = VisualState.Inactive
	if value > 0 then
		holderState = ready and VisualState.SpellReady or VisualState.Active
	end
	HolySetState(frame, holderState, value)
end

-- --- Runen ---------------------------------------------------------------------------

local runeOrder = {}

local function UpdateRunes(cfg, specChanged)
	local spec = Spec()
	local depleted = 0
	for _, rune in ipairs(points) do
		if specChanged then rune:UpdateSpec(spec) end
		rune:UpdateState()
		if rune.isNewlyDepleted then depleted = depleted + 1 end
	end
	-- Sortierung wie RuneFrameMixin: bereite Runen links, dann nach Restzeit
	wipe(runeOrder)
	for i = 1, #points do runeOrder[i] = points[i] end
	table.sort(runeOrder, RuneButtonMixin.CompareRuneButtons)
	local moved = false
	for index, rune in ipairs(runeOrder) do
		if rune:UpdateLayoutIndex(index) then moved = true end
		if depleted > 0 and rune.visualState ~= RuneButtonMixin.VisualState.Ready then
			rune:PlayDepleteVisuals()
			depleted = depleted - 1
		end
	end
	if moved then
		local x, spacing = 0, cfg.spacing
		for index, rune in ipairs(runeOrder) do
			if index > 1 then x = x + spacing end
			rune:ClearAllPoints()
			rune:SetPoint("TOPLEFT", holder, "TOPLEFT", x, 0)
			x = x + rune:GetWidth()
		end
	end
end

local function SetupRunes(cfg)
	local pool = pools.RuneButtonIndividualTemplate
	if not pool then
		pool = {}
		pools.RuneButtonIndividualTemplate = pool
	end
	wipe(points)
	for i = 1, 6 do
		local rune = pool[i]
		if not rune then
			rune = CreateFrame("Frame", nil, holder, "RuneButtonIndividualTemplate")
			rune.runeIndex = i
			pool[i] = rune
		end
		rune.layoutIndex = nil
		rune:Show()
		points[i] = rune
	end
	LayoutRow(cfg.spacing)
	UpdateRunes(cfg, true)
end

-- --- Beschreibung je Klasse --------------------------------------------------------

local CONFIG = {
	ROGUE = {
		powerType = PowerType.ComboPoints, template = "RogueComboPointTemplate", spacing = 4,
		update = UpdateRogue, charged = true,
	},
	DRUID = {
		powerType = PowerType.ComboPoints, template = "DruidComboPointTemplate", spacing = 4,
		update = UpdateSimple,
		-- Combo Points nur in Katzengestalt (Primärressource Energie), wie bei Blizzard
		shouldShow = function() return UnitPowerType(UNIT) == PowerType.Energy end,
	},
	MAGE = {
		powerType = PowerType.ArcaneCharges, template = "ArcaneChargeTemplate", spacing = 10,
		update = UpdateSimple, unmodified = true, spec = SPEC_MAGE_ARCANE,
	},
	MONK = {
		powerType = PowerType.Chi, template = "MonkLightEnergyTemplate", spacing = 3,
		tightSpacing = 2, tightAt = 6, update = UpdateSimple, spec = SPEC_MONK_WINDWALKER,
	},
	WARLOCK = {
		powerType = PowerType.SoulShards, template = "ShardTemplate", spacing = 1,
		update = UpdateShards, level = 10, combatEvents = true,
	},
	EVOKER = {
		powerType = PowerType.Essence, template = "EssencePointButtonTemplate", spacing = -1,
		update = UpdateEssence,
	},
	PALADIN = {
		powerType = PowerType.HolyPower, update = UpdateHolyPower, holyPower = true,
	},
	DEATHKNIGHT = {
		runes = true, spacing = -1,
	},
}

local function CurrentConfig()
	local _, class = UnitClass(UNIT)
	local cfg = CONFIG[class]
	if not cfg then return nil end
	if cfg.spec and Spec() ~= cfg.spec then return nil end
	if cfg.level and UnitLevel(UNIT) < cfg.level then return nil end
	if cfg.shouldShow and not cfg.shouldShow() then return nil end
	if UnitHasVehicleUI and UnitHasVehicleUI(UNIT) then return nil end
	return cfg
end

-- --- Aufbau und Aktualisierung -------------------------------------------------------

function ClassResources:Setup()
	HideAll()
	width, height = 0, 0
	active = nil
	local cfg = enabled and settings and settings.class.enabled and CurrentConfig()
	if cfg then
		active = cfg
		if cfg.runes then
			SetupRunes(cfg)
		elseif cfg.holyPower then
			local frame = CreateHolyPower()
			frame.visualState, frame.lastPower = nil, nil
			HolyResetVisuals(frame)
			frame:Show()
			-- Der Halter hat oben und unten je 7 px leeren Rand (HitRectInsets bei Blizzard);
			-- der Rand zählt nicht zur Größe, damit der Abstand zur Leiste stimmt.
			local inset = 7
			frame:ClearAllPoints()
			frame:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, inset)
			width, height = frame:GetWidth(), frame:GetHeight() - 2 * inset
		else
			local count = MaxPower(cfg.powerType)
			if count > 0 then
				AcquirePoints(cfg.template, count)
				local spacing = cfg.spacing
				if cfg.tightAt and count >= cfg.tightAt then spacing = cfg.tightSpacing end
				LayoutRow(spacing)
			end
		end
	end
	holder:SetSize(math.max(width, 1), math.max(height, 1))
	holder:SetShown(active ~= nil and width > 0)
	self:Update()
	if ns.ResourceBar.frame then ns.ResourceBar:Layout() end
end

function ClassResources:Update(specChanged)
	if not active then return end
	if active.runes then
		UpdateRunes(active, specChanged)
	elseif active.update then
		active.update(active)
	end
end

function ClassResources:GetSize()
	if not (holder and holder:IsShown()) then return 0, 0 end
	return width, height
end

function ClassResources:SetPoint(...)
	holder:ClearAllPoints()
	holder:SetPoint(...)
end

function ClassResources:ApplySettings(profile)
	settings = profile
	self:Setup()
end

function ClassResources:SetEditMode(editing)
	self.editing = editing
end

-- --- Ereignisse ----------------------------------------------------------------------

local function OnEvent(_, event, unit, powerToken)
	if event == "UNIT_POWER_FREQUENT" or event == "UNIT_POWER_POINT_CHARGE" then
		if active and not active.runes then ClassResources:Update() end
	elseif event == "RUNE_POWER_UPDATE" then
		if active and active.runes then ClassResources:Update() end
	elseif event == "UNIT_MAXPOWER" then
		ClassResources:Setup()
	elseif event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_REGEN_DISABLED" then
		-- Hexenmeister: „voll“-Optik nur im Kampf
		if active and active.combatEvents then ClassResources:Update() end
	elseif event == "PLAYER_SPECIALIZATION_CHANGED" then
		ClassResources:Setup()
		if active and active.runes then ClassResources:Update(true) end
	else
		-- PLAYER_ENTERING_WORLD, UNIT_DISPLAYPOWER (Druidengestalt), Fahrzeuge, Stufenaufstieg
		ClassResources:Setup()
	end
end

local EVENTS = {
	"PLAYER_ENTERING_WORLD", "PLAYER_SPECIALIZATION_CHANGED", "PLAYER_LEVEL_UP",
	"PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "RUNE_POWER_UPDATE",
}
local UNIT_EVENTS = {
	"UNIT_POWER_FREQUENT", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER", "UNIT_POWER_POINT_CHARGE",
	"UNIT_ENTERED_VEHICLE", "UNIT_EXITED_VEHICLE",
}

function ClassResources:Create(parent)
	if holder then return holder end
	holder = CreateFrame("Frame", nil, parent)
	holder:SetSize(1, 1)
	holder:SetScript("OnEvent", OnEvent)
	holder:Hide()
	return holder
end

function ClassResources:Enable()
	enabled = true
	for _, event in ipairs(EVENTS) do
		pcall(holder.RegisterEvent, holder, event)
	end
	for _, event in ipairs(UNIT_EVENTS) do
		pcall(holder.RegisterUnitEvent, holder, event, UNIT)
	end
end

function ClassResources:Disable()
	enabled = false
	holder:UnregisterAllEvents()
	HideAll()
	holder:Hide()
end
