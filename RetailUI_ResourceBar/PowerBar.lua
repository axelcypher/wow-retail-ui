local _, ns = ...

--[[
	Primärressource im Stil der Manaleiste des PlayerFrames (Blizzard_UnitFrame/Mainline/
	PlayerFrame.xml, ManaBarArea.ManaBar):
		- Füllung: Atlas "UI-HUD-UnitFrame-Player-PortraitOn-Bar-<atlasElementName>" aus
		  PowerBarColor (Mana, Wut, Energie, Fokus, Runenmacht), sonst PowerBarColor[...].atlas
		  (Wahnsinn, Mahlstrom, Zorn, Astrale Macht, Schmerz).
		- Maske "UI-HUD-UnitFrame-Player-PortraitOn-Bar-Mana-Mask" (abgerundete Enden) auf
		  Füllung, Hintergrund, Spark und Aufleuchten.
		- Spark (PowerBarColor[...].spark) am rechten Rand der Füllung.
		- BuilderSpenderFrame: Aufleuchten bei Gewinn und Verbrauch (CVars showBuilderFeedback
		  und showSpenderFeedback wie bei Blizzard).
		- FullResourcePulseFrame: Puls, solange die Ressource im Kampf voll ist (nur Ressourcen
		  mit fullPowerAnim).

	Secret values (Midnight): UnitPower kann für Primärressourcen secret sein. Dann
		- bekommt die Leiste den Wert direkt (SetValue nimmt secrets an),
		- laufen Spark-Sichtbarkeit und Voll-Puls über Kurven: UnitPowerPercent wertet eine
		  Stufenkurve aus und liefert ein (secret) Alpha, das SetAlpha annimmt,
		- entfällt das Builder/Spender-Aufleuchten, weil es die Differenz zum alten Wert braucht,
		- zeigt der Text den Wert über AbbreviateLargeNumbers bzw. SetFormattedText.
	Ist der Wert nicht secret (z. B. außerhalb des Kampfes), läuft alles wie bei Blizzard.
]]

local PowerBar = {}
ns.PowerBar = PowerBar

local issecretvalue = ns.issecretvalue

local UNIT = "player"
local NATIVE_WIDTH, NATIVE_HEIGHT = 124, 10
local BAR_PREFIX = "UI-HUD-UnitFrame-Player-PortraitOn-Bar-"
local MASK_ATLAS = "UI-HUD-UnitFrame-Player-PortraitOn-Bar-Mana-Mask"
local BACKGROUND_ATLAS = "UI-HUD-UnitFrame-Player-PortraitOn-Bar-Mana-Status"
-- Die Maske ist größer als die Leiste und sitzt bei Blizzard 2 px links und oben versetzt
local MASK_WIDTH, MASK_HEIGHT, MASK_X, MASK_Y = 128, 16, -2, 2

local bar, settings, enabled
local curves = {}

-- --- Kurven ----------------------------------------------------------------------

local function StepCurve(points)
	if not (C_CurveUtil and C_CurveUtil.CreateCurve) then return nil end
	local curve = C_CurveUtil.CreateCurve()
	curve:SetType(Enum.LuaCurveType.Step)
	for _, point in ipairs(points) do
		curve:AddPoint(point[1], point[2])
	end
	return curve
end

local function InitCurves()
	if curves.ready then return end
	curves.ready = true
	-- Eingang ist der Anteil 0..1
	curves.full = StepCurve({ { 0, 0 }, { 1, 1 } })
	curves.sparkAtMax = StepCurve({ { 0, 0 }, { 0.001, 1 } })
	curves.spark = StepCurve({ { 0, 0 }, { 0.001, 1 }, { 1, 0 } })
	if C_CurveUtil and C_CurveUtil.CreateCurve then
		local percent = C_CurveUtil.CreateCurve()
		percent:SetType(Enum.LuaCurveType.Linear)
		percent:AddPoint(0, 0)
		percent:AddPoint(1, 100)
		curves.percent = percent
	end
end

-- Wertet eine Kurve über den Füllstand aus. Ohne Kurven-API (älterer Client) wird aus
-- nicht-secret Werten selbst gerechnet.
local function Evaluate(curve, fallback)
	if curve and UnitPowerPercent then
		return UnitPowerPercent(UNIT, bar.powerType, false, curve)
	end
	return fallback()
end

local function Fraction()
	local value, maxValue = UnitPower(UNIT, bar.powerType), UnitPowerMax(UNIT, bar.powerType)
	if issecretvalue(value) or issecretvalue(maxValue) or maxValue <= 0 then return 0 end
	return value / maxValue
end

-- --- Aufbau ----------------------------------------------------------------------

local function SetMaskAtlas(mask)
	local info = C_Texture.GetAtlasInfo(MASK_ATLAS)
	local file = info and (info.file or info.filename)
	if file then
		mask:SetTexture(file, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
		mask:SetTexCoord(info.leftTexCoord, info.rightTexCoord, info.topTexCoord, info.bottomTexCoord)
	else
		mask:SetAtlas(MASK_ATLAS)
	end
end

local function NoSnap(texture)
	texture:SetTexelSnappingBias(0)
	texture:SetSnapToPixelGrid(false)
end

function PowerBar:Create(parent)
	if bar then return bar end
	InitCurves()

	bar = CreateFrame("StatusBar", nil, parent)
	bar:SetSize(NATIVE_WIDTH, NATIVE_HEIGHT)
	bar:SetStatusBarTexture(BAR_PREFIX .. "Mana")
	bar:SetMinMaxValues(0, 1)
	bar:SetValue(0)

	local mask = bar:CreateMaskTexture(nil, "OVERLAY", nil, 3)
	SetMaskAtlas(mask)
	NoSnap(mask)
	bar.Mask = mask

	local fill = bar:GetStatusBarTexture()
	fill:AddMaskTexture(mask)
	NoSnap(fill)

	local background = bar:CreateTexture(nil, "BACKGROUND")
	background:SetAtlas(BACKGROUND_ATLAS)
	background:SetAllPoints()
	background:SetVertexColor(0, 0, 0)
	background:AddMaskTexture(mask)
	NoSnap(background)
	bar.Background = background

	-- Aufleuchten bei Gewinn/Verbrauch (Blizzard-Vorlage, eigene OnUpdate, siehe unten)
	local feedback = CreateFrame("Frame", nil, bar, "BuilderSpenderFrame")
	feedback:SetAllPoints()
	feedback:SetFrameLevel(bar:GetFrameLevel())
	feedback:AddMaskTexture(mask)
	bar.FeedbackFrame = feedback

	-- „Voll“-Puls
	local full = CreateFrame("Frame", nil, bar, "FullResourcePulseFrame")
	full:SetPoint("TOPRIGHT")
	full:SetAlpha(0)
	bar.FullPowerFrame = full

	local spark = bar:CreateTexture(nil, "OVERLAY", nil, 2)
	spark:SetBlendMode("ADD")
	spark:AddMaskTexture(mask)
	NoSnap(spark)
	spark:Hide()
	bar.Spark = spark

	local text = bar:CreateFontString(nil, "OVERLAY", "TextStatusBarText", 1)
	text:SetPoint("CENTER")
	bar.Text = text

	bar:SetScript("OnEvent", function(_, event, ...) PowerBar:OnEvent(event, ...) end)
	bar:Hide()
	return bar
end

function PowerBar:SetPoint(...)
	bar:ClearAllPoints()
	bar:SetPoint(...)
end

function PowerBar:IsShown()
	return bar and enabled and settings and settings.power.enabled and bar.visible
end

function PowerBar:ApplySettings(profile)
	settings = profile
	local width, height = profile.width, profile.height
	bar:SetSize(width, height)

	-- Maske, Puls und Spark mit der Leistengröße mitskalieren
	local sx, sy = width / NATIVE_WIDTH, height / NATIVE_HEIGHT
	bar.Mask:ClearAllPoints()
	bar.Mask:SetPoint("TOPLEFT", MASK_X * sx, MASK_Y * sy)
	bar.Mask:SetSize(MASK_WIDTH * sx, MASK_HEIGHT * sy)
	bar.FullPowerFrame:SetSize(width, height)
	bar.FullPowerFrame.SpikeFrame:SetSize(width, height)
	bar.FullPowerFrame.PulseFrame:SetSize(width, height)

	bar.Background:SetAlpha(profile.power.background)
	self:UpdateType()
	self:UpdateShown()
end

-- --- Typ (Atlas, Spark, Puls) ------------------------------------------------------

local function PowerInfo(powerType, powerToken, altR, altG, altB)
	local info = PowerBarColor[powerToken]
	if info then return info end
	if altR then
		return { r = altR, g = altG, b = altB, custom = true }
	end
	return PowerBarColor[powerType] or PowerBarColor.MANA
end

function PowerBar:UpdateType()
	if not bar then return end
	local powerType, powerToken, altR, altG, altB = UnitPowerType(UNIT)
	local info = PowerInfo(powerType, powerToken, altR, altG, altB)

	local atlas
	if info.atlasElementName then
		atlas = BAR_PREFIX .. info.atlasElementName
	elseif info.atlas then
		atlas = info.atlas
	end

	if atlas then
		bar:SetStatusBarTexture(atlas)
		bar:SetStatusBarColor(1, 1, 1)
	else
		-- Unbekannte Ressource: einfärbbare Füllung in der Farbe des Spiels
		atlas = BACKGROUND_ATLAS
		bar:SetStatusBarTexture(atlas)
		bar:SetStatusBarColor(info.r or 1, info.g or 1, info.b or 1)
	end
	local fill = bar:GetStatusBarTexture()
	fill:AddMaskTexture(bar.Mask)
	NoSnap(fill)

	-- Tot oder Geist: entsättigt und halb durchsichtig wie bei Blizzard
	local dead = UnitIsDeadOrGhost(UNIT)
	fill:SetDesaturated(dead)
	fill:SetAlpha(dead and 0.5 or 1)

	local typeChanged = bar.powerType ~= powerType
	bar.powerType = powerType
	bar.info = info

	bar.FeedbackFrame:Initialize({ atlas = atlas }, UNIT, powerType)
	bar.FullPowerFrame:Initialize(info.fullPowerAnim)
	self:SetSparkVisuals(info.spark)

	if typeChanged then
		bar.FullPowerFrame:RemoveAnims()
		bar.FeedbackFrame:StopFeedbackAnim()
		bar.FeedbackFrame:SetScript("OnUpdate", nil)
		bar.currValue = nil
	end
	self:UpdateMax()
end

function PowerBar:SetSparkVisuals(visual)
	local spark = bar.Spark
	bar.sparkInfo = visual
	if not (visual and visual.atlas) then
		spark:Hide()
		return
	end
	spark:ClearAllPoints()
	spark:SetPoint("RIGHT", bar:GetStatusBarTexture(), "RIGHT", visual.xOffset or 0, 0)
	spark:SetAtlas(visual.atlas, true)
	local scale = 1
	if visual.barHeight and visual.barHeight > 0 then
		scale = bar:GetHeight() / visual.barHeight
	end
	spark:SetScale(scale > 0 and scale or 1)
	spark:Show()
end

-- --- Werte ---------------------------------------------------------------------------

function PowerBar:UpdateMax()
	local maxValue = UnitPowerMax(UNIT, bar.powerType)
	bar:SetMinMaxValues(0, maxValue)
	if not issecretvalue(maxValue) then
		bar.maxValue = maxValue
		bar.FullPowerFrame:SetMaxValue(maxValue)
		bar.FeedbackFrame:SetMaxValue(maxValue)
	else
		bar.maxValue = nil
	end
	self:UpdateShown()
	self:UpdateValue(true)
end

-- Sichtbar, solange der Spieler die Ressource überhaupt hat (Maximum > 0)
function PowerBar:UpdateShown()
	local maxValue = UnitPowerMax(UNIT, bar.powerType)
	local visible = issecretvalue(maxValue) or maxValue > 0
	bar.visible = visible
	bar:SetShown(enabled and settings and settings.power.enabled and visible)
	if ns.ResourceBar.frame then ns.ResourceBar:Layout() end
end

local FEEDBACK_THRESHOLD = 0.1 -- wie Blizzard: nur bei mehr als 10 % Änderung

-- Ersatz für BuilderSpender_OnUpdateFeedback: Blizzards Gewinn-Animation liest jeden Frame
-- UnitPower und vergleicht – das scheitert, sobald der Wert mitten in der Animation secret
-- wird. Hier kommt der neue Wert stattdessen aus OnValue (nur nicht-secret Werte).
local function FeedbackOnUpdate(self)
	if self.updatingGain then
		local duration = 0.5
		local elapsed = GetTime() - self.animGainStartTime
		if elapsed > duration then
			self:EndFeedbackGain()
		else
			local maxValue = self.maxValue
			if not maxValue or maxValue <= 0 then maxValue = 1 end
			local current = self.oldValue + (self.newValue - self.oldValue) * (elapsed / duration)
			local left = current / maxValue * self:GetParent():GetWidth()
			local width = (self.newValue - current) / maxValue * self:GetWidth()
			if width < 0.5 then
				self.GainGlowTexture:Hide()
				self.updatingGain = false
			else
				local glow = self.GainGlowTexture
				glow:ClearAllPoints()
				glow:SetPoint("TOPLEFT", left, 0)
				glow:SetHeight(self:GetHeight())
				glow:SetWidth(width)
				glow:SetTexCoord(Clamp(current / maxValue, 0, 1), Clamp(self.newValue / maxValue, 0, 1), 0, 1)
				glow:Show()
			end
		end
	end
	if self.updatingLoss then
		BuilderSpender_OnUpdateFeedbackLoss(self)
	end
	if not self.updatingGain and not self.updatingLoss then
		self:SetScript("OnUpdate", nil)
	end
end

local function StartFeedback(oldValue, newValue)
	local feedback = bar.FeedbackFrame
	local maxValue = bar.maxValue -- nil, solange das Maximum secret ist
	if not maxValue or maxValue == 0 then return end
	if math.abs(newValue - oldValue) / maxValue <= FEEDBACK_THRESHOLD then return end
	feedback:StartFeedbackAnim(oldValue, newValue)
	if feedback.updatingGain or feedback.updatingLoss then
		feedback:SetScript("OnUpdate", FeedbackOnUpdate)
	end
end

-- Puls bei voller Ressource. Nicht secret: Blizzards eigene Logik (Spike beim Erreichen,
-- Puls solange voll, Ausblenden danach). Secret: Puls läuft im Kampf durch, die Kurve
-- blendet ihn nur bei voller Ressource ein (der Spike beim Erreichen fällt weg).
local function UpdateFullPulse(value)
	local full = bar.FullPowerFrame
	if not full.active then
		if bar.pulseSecret then
			full.PulseFrame:SetAlpha(1)
			full.SpikeFrame:SetAlpha(1)
			bar.pulseSecret = nil
		end
		return
	end
	if not issecretvalue(value) and bar.maxValue then
		if bar.pulseSecret then
			full:RemoveAnims()
			full.PulseFrame:SetAlpha(1)
			full.SpikeFrame:SetAlpha(1)
			full.SpikeFrame.AlertSpikeStay:SetAlpha(0)
			bar.pulseSecret = nil
		end
		full:StartAnimIfFull(value)
		return
	end

	bar.pulseSecret = true
	if not UnitAffectingCombat(UNIT) then return end -- Ausblenden übernimmt Blizzards OnEvent
	local alpha = Evaluate(curves.full, function() return Fraction() >= 1 and 1 or 0 end)
	full.FadeoutAnim:Stop()
	full:SetAlpha(1)
	full.SpikeFrame.SpikeAnim:Stop()
	full.SpikeFrame.BigSpikeGlow:SetAlpha(0)
	full.SpikeFrame.AlertSpikeStay:SetAlpha(1)
	full.SpikeFrame:SetAlpha(alpha)
	full.PulseFrame:SetAlpha(alpha)
	if not full.PulseFrame.PulseAnim:IsPlaying() then
		full.PulseFrame.PulseAnim:Play()
	end
end

local function UpdateSpark()
	local info = bar.sparkInfo
	if not (info and info.atlas) then return end
	local curve = info.showAtMax and curves.sparkAtMax or curves.spark
	bar.Spark:SetAlpha(Evaluate(curve, function()
		local f = Fraction()
		return (f > 0 and (f < 1 or info.showAtMax)) and 1 or 0
	end))
end

local function UpdateText(value)
	local mode = settings and settings.power.text or "none"
	local text = bar.Text
	if mode == "none" then
		text:Hide()
		return
	end
	text:Show()
	if mode == "value" then
		text:SetText(AbbreviateLargeNumbers(value))
		return
	end
	local percent = Evaluate(curves.percent, function() return Fraction() * 100 end)
	if mode == "percent" then
		text:SetFormattedText("%.0f%%", percent)
	else
		text:SetFormattedText("%s (%.0f%%)", AbbreviateLargeNumbers(value), percent)
	end
end

function PowerBar:UpdateValue(force)
	if not bar or not bar.powerType then return end
	local value = UnitPower(UNIT, bar.powerType)
	local secret = issecretvalue(value)

	if not secret then
		local old = bar.currValue
		if not issecretvalue(old) and old ~= nil then
			if not force and old == value then return end
			StartFeedback(old, value)
		end
		local feedback = bar.FeedbackFrame
		if feedback.updatingGain and value > (feedback.newValue or 0) then
			feedback.newValue = value
		end
	end
	bar.currValue = value

	local interpolation = Enum.StatusBarInterpolation and (settings and settings.power.smooth
		and Enum.StatusBarInterpolation.ExponentialEaseOut or Enum.StatusBarInterpolation.Immediate)
	if interpolation then
		bar:SetValue(value, interpolation)
	else
		bar:SetValue(value)
	end

	UpdateFullPulse(value)
	UpdateSpark()
	UpdateText(value)
end

-- --- Ereignisse ----------------------------------------------------------------------

local EVENTS = {
	"PLAYER_ENTERING_WORLD", "PLAYER_REGEN_DISABLED", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST",
}
local UNIT_EVENTS = {
	"UNIT_POWER_FREQUENT", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER",
}

function PowerBar:OnEvent(event, ...)
	if event == "UNIT_POWER_FREQUENT" then
		self:UpdateValue()
	elseif event == "UNIT_MAXPOWER" then
		self:UpdateMax()
	elseif event == "PLAYER_REGEN_DISABLED" then
		self:UpdateValue(true)
	else
		self:UpdateType()
	end
end

function PowerBar:Enable()
	enabled = true
	for _, event in ipairs(EVENTS) do bar:RegisterEvent(event) end
	for _, event in ipairs(UNIT_EVENTS) do bar:RegisterUnitEvent(event, UNIT) end
end

function PowerBar:Disable()
	enabled = false
	bar:UnregisterAllEvents()
	bar.FullPowerFrame:RemoveAnims()
	bar.FeedbackFrame:StopFeedbackAnim()
	bar:Hide()
end
