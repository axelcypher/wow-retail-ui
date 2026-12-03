-- Offline-Smoke-Test der Ressourcenleiste (RetailUI_ResourceBar) mit nachgebildeter WoW-API.
-- Lädt die Moduldateien für jede Klasse neu, spielt Ereignisse durch und prüft dabei, dass mit
-- „secret“ Werten (Midnight) nicht gerechnet oder verglichen wird: Ein secret Wert ist hier eine
-- Tabelle, deren Rechen- und Vergleichsoperatoren einen Fehler werfen.
--
--   lua tools/tests/resourcebar_test.lua   (aus dem Repo-Wurzelordner, Lua 5.1 oder neuer)

local unpack = unpack or table.unpack -- luacheck: ignore 143

-- --- secret values -------------------------------------------------------------------

local function SecretError() error("secret value used in arithmetic or comparison", 2) end
local secretMeta = {
	__add = SecretError, __sub = SecretError, __mul = SecretError, __div = SecretError,
	__mod = SecretError, __pow = SecretError, __unm = SecretError, __lt = SecretError,
	__le = SecretError, __concat = SecretError, __len = SecretError,
}
local function Secret() return setmetatable({}, secretMeta) end
local function IsSecret(v) return type(v) == "table" and getmetatable(v) == secretMeta end

-- --- Zustand des nachgebildeten Clients ----------------------------------------------

local state
local function ResetState(class, spec)
	state = {
		class = class, spec = spec or 1, level = 80, combat = false, secret = false, dead = false,
		powerType = 0, powerToken = "MANA", power = {}, maxPower = {}, charged = nil,
		frames = {},
	}
end

-- --- Frames ----------------------------------------------------------------------------

-- Großgeschriebene Schlüssel (Methoden und parentKeys der Vorlagen) entstehen beim ersten
-- Zugriff von selbst; kleingeschriebene Felder bleiben nil, solange niemand sie setzt.
local NUMBERS = {
	GetWidth = 20, GetHeight = 20, GetProgress = 0, GetDuration = 1, GetElapsed = 0,
	GetFrameLevel = 1, GetScale = 1, GetAnimationSpeedMultiplier = 1, GetValue = 0,
}
local FALSE = { IsPlaying = true }

local NewObject
local function Method(key)
	if NUMBERS[key] then return function() return NUMBERS[key] end end
	if FALSE[key] then return function() return false end end
	if key == "GetSize" then return function() return 20, 20 end end
	if key == "GetMinMaxValues" then return function() return 0, 1 end end
	if key == "GetCooldownTimes" then return function() return 0, 0 end end
	-- Sichtbarkeit merken (ohne Hide/SetShown gilt ein Frame wie im Spiel als sichtbar)
	if key == "IsShown" or key == "IsVisible" then
		return function(self) return rawget(self, "__shown") ~= false end
	end
	if key == "Show" then return function(self) rawset(self, "__shown", true) end end
	if key == "Hide" then return function(self) rawset(self, "__shown", false) end end
	if key == "SetShown" then return function(self, shown) rawset(self, "__shown", not not shown) end end
	if key == "SetScript" then
		return function(self, name, fn) rawset(self, "__script_" .. name, fn) end
	end
	if key == "RegisterEvent" or key == "RegisterUnitEvent" then
		return function(self, event)
			state.frames[self] = state.frames[self] or {}
			state.frames[self][event] = true
		end
	end
	if key == "UnregisterAllEvents" then
		return function(self) state.frames[self] = nil end
	end
	return nil
end

local objectMeta
objectMeta = {
	__index = function(t, key)
		if type(key) ~= "string" or not key:match("^[A-Z]") then return nil end
		local value = Method(key)
		if not value then
			-- Kind-Objekt, das zugleich als Methode aufgerufen werden kann
			value = NewObject()
		end
		rawset(t, key, value)
		return value
	end,
	__call = function() return NewObject() end,
}
NewObject = function() return setmetatable({}, objectMeta) end

local TEMPLATE_SETUP = {
	FullResourcePulseFrame = function(frame)
		frame.Initialize = function(self, active) self.active = active end
		frame.SetMaxValue = function(self, value) self.maxValue = value end
		frame.StartAnimIfFull = function(self, value)
			assert(not IsSecret(value) and not IsSecret(self.maxValue), "StartAnimIfFull mit secret Wert")
		end
	end,
	BuilderSpenderFrame = function(frame)
		frame.Initialize = function(self) self.maxValue = 100 end
		frame.SetMaxValue = function(self, value) self.maxValue = value end
		frame.StartFeedbackAnim = function(self, old, new)
			assert(not IsSecret(old) and not IsSecret(new), "StartFeedbackAnim mit secret Wert")
			self.updatingGain = new > old or nil
		end
	end,
	RetailUIHolyPowerTemplate = function(frame)
		for _, key in ipairs({ "activateAnim", "readyAnim", "readyLoopAnim", "depleteAnim" }) do
			frame[key] = NewObject()
		end
		for i = 1, 5 do frame["rune" .. i] = NewObject() end
	end,
}

local function CreateFrame(_, _, _, template)
	local frame = NewObject()
	for name in tostring(template or ""):gmatch("[^,%s]+") do
		if TEMPLATE_SETUP[name] then TEMPLATE_SETUP[name](frame) end
	end
	return frame
end

local function Fire(event, ...)
	local targets = {}
	for frame, events in pairs(state.frames) do
		if events[event] then targets[#targets + 1] = frame end
	end
	for _, frame in ipairs(targets) do
		local script = rawget(frame, "__script_OnEvent")
		if script then script(frame, event, ...) end
	end
end

-- --- WoW-API -----------------------------------------------------------------------------

local PowerType = {
	Mana = 0, Rage = 1, Focus = 2, Energy = 3, ComboPoints = 4, Runes = 5, RunicPower = 6,
	SoulShards = 7, LunarPower = 8, HolyPower = 9, Maelstrom = 11, Chi = 12, Insanity = 13,
	ArcaneCharges = 16, Fury = 17, Pain = 18, Essence = 19,
}
local PRIMARY = { [0] = true, [1] = true, [2] = true, [3] = true, [6] = true, [8] = true,
	[11] = true, [13] = true, [17] = true, [18] = true }

local function Power(powerType)
	if state.secret and PRIMARY[powerType] then return Secret() end
	return state.power[powerType] or 0
end

local function InstallAPI()
	local env = _G
	env.CreateFrame = CreateFrame
	env.UIParent = NewObject()
	env.Enum = {
		PowerType = PowerType,
		LuaCurveType = { Linear = 0, Step = 1 },
		StatusBarInterpolation = { Immediate = 0, ExponentialEaseOut = 1 },
	}
	env.PowerBarColor = {
		MANA = { atlasElementName = "Mana" },
		ENERGY = { atlasElementName = "Energy", fullPowerAnim = true },
		FURY = { atlas = "Unit_DemonHunter_Fury_Fill", fullPowerAnim = true,
			spark = { atlas = "Unit_DemonHunter_Fury_EndCap", xOffset = 1, barHeight = 10, showAtMax = true } },
		RUNIC_POWER = { atlasElementName = "RunicPower", fullPowerAnim = true },
	}
	env.PowerBarColor[0] = env.PowerBarColor.MANA
	env.C_Texture = { GetAtlasInfo = function()
		return { file = 1, leftTexCoord = 0, rightTexCoord = 1, topTexCoord = 0, bottomTexCoord = 1 }
	end }
	env.C_CurveUtil = { CreateCurve = function() return NewObject() end }
	env.C_SpecializationInfo = { GetSpecialization = function() return state.spec end }
	env.issecretvalue = IsSecret
	env.UnitPower = function(_, powerType) return Power(powerType) end
	env.UnitPowerMax = function(_, powerType) return state.maxPower[powerType] or 0 end
	env.UnitPowerType = function() return state.powerType, state.powerToken end
	env.UnitPowerPercent = function(_, powerType)
		if state.secret and PRIMARY[powerType] then return Secret() end
		return 0.5
	end
	env.UnitPowerDisplayMod = function() return 10 end
	env.UnitPartialPower = function() return 400 end
	env.GetPowerRegenForPowerType = function() return state.secret and Secret() or 0.25 end
	env.GetUnitChargedPowerPoints = function() return state.charged end
	env.UnitClass = function() return state.class, state.class end
	env.UnitLevel = function() return state.level end
	env.UnitIsDeadOrGhost = function() return state.dead end
	env.UnitAffectingCombat = function() return state.combat end
	env.UnitHasVehicleUI = function() return false end
	env.GetTime = function() return 100 end
	env.Clamp = function(v, lo, hi) return math.min(math.max(v, lo), hi) end
	env.tContains = function(t, v)
		for _, x in ipairs(t) do if x == v then return true end end
		return false
	end
	env.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
	env.GenerateClosure = function(fn, ...)
		local args = { ... }
		return function(...) return fn(unpack(args), ...) end
	end
	env.AbbreviateLargeNumbers = function(v) return IsSecret(v) and v or tostring(v) end
	env.BuilderSpender_OnUpdateFeedbackLoss = function() end
	env.RuneButtonMixin = {
		VisualState = { Empty = 1, OnCooldown = 2, CooldownEnding = 3, Ready = 4 },
		CompareRuneButtons = function(a, b) return a.runeIndex < b.runeIndex end,
	}

	-- Kern der Suite, soweit das Modul ihn braucht
	local L = setmetatable({}, { __index = function(_, k) return k end })
	local function DeepCopy(t)
		if type(t) ~= "table" then return t end
		local c = {}
		for k, v in pairs(t) do c[k] = DeepCopy(v) end
		return c
	end
	local RUI = {
		L = L,
		MSG_EDIT_MODE = "RETAILUI_EDIT_MODE",
		db = {
			RegisterNamespace = function(_, _, defaults) return { profile = DeepCopy(defaults.profile) } end,
			RegisterCallback = function() end,
		},
		Positions = {
			Register = function(_, key, frame, getter, default)
				assert(type(key) == "string" and frame and type(getter) == "function" and default.point)
			end,
			Apply = function() end,
			IsRegistered = function() return true end,
			GetOptionsArgs = function() return {} end,
		},
	}
	function RUI.NewSuiteModule(_, name)
		local module = { name = name }
		function module.RegisterMessage() end
		return module
	end
	env.RetailUI = RUI
end

-- --- Ablauf ----------------------------------------------------------------------------

local FILES = { "ResourceBar.lua", "PowerBar.lua", "ClassResources.lua", "ResourceBarOptions.lua" }

local function Load()
	InstallAPI()
	local ns = {}
	for _, file in ipairs(FILES) do
		local chunk = assert(loadfile("RetailUI_ResourceBar/" .. file))
		chunk("RetailUI_ResourceBar", ns)
	end
	return ns
end

-- Ruft alle get/set der Optionen einmal auf
local function ExerciseOptions(module)
	local function Walk(group)
		for _, option in pairs(group.args or {}) do
			if option.type == "group" then
				Walk(option)
			elseif option.get and option.set then
				option.set(nil, option.get())
			end
		end
	end
	Walk(module:GetOptions())
	module.db.profile.power.text = "both"
	module:Refresh()
end

local SCENARIOS = {
	{ "WARRIOR", 1, { powerType = 1, powerToken = "RAGE" }, {} },
	{ "ROGUE", 1, { powerType = 3, powerToken = "ENERGY" }, { [PowerType.ComboPoints] = { 3, 7 } } },
	{ "DRUID", 2, { powerType = 3, powerToken = "ENERGY" }, { [PowerType.ComboPoints] = { 2, 5 } } },
	{ "MAGE", 1, { powerType = 0, powerToken = "MANA" }, { [PowerType.ArcaneCharges] = { 2, 4 } } },
	{ "MONK", 3, { powerType = 3, powerToken = "ENERGY" }, { [PowerType.Chi] = { 4, 6 } } },
	{ "WARLOCK", 3, { powerType = 0, powerToken = "MANA" }, { [PowerType.SoulShards] = { 35, 5 } } },
	{ "EVOKER", 1, { powerType = 0, powerToken = "MANA" }, { [PowerType.Essence] = { 3, 6 } } },
	{ "PALADIN", 3, { powerType = 0, powerToken = "MANA" }, { [PowerType.HolyPower] = { 4, 5 } } },
	{ "DEATHKNIGHT", 1, { powerType = 6, powerToken = "RUNIC_POWER" }, {} },
	{ "DEMONHUNTER", 1, { powerType = 17, powerToken = "FURY" }, {} },
}

local failures = 0
for _, scenario in ipairs(SCENARIOS) do
	local class, spec, primary, secondary = unpack(scenario)
	local ok, err = pcall(function()
		ResetState(class, spec)
		state.powerType, state.powerToken = primary.powerType, primary.powerToken
		state.power[primary.powerType], state.maxPower[primary.powerType] = 50, 100
		for powerType, values in pairs(secondary) do
			state.power[powerType], state.maxPower[powerType] = values[1], values[2]
		end
		state.charged = { 2 }

		local ns = Load()
		local module = ns.ResourceBar
		module:OnInitialize()
		module:OnEnable()
		Fire("PLAYER_ENTERING_WORLD")
		assert(ns.PowerBar:IsShown(), "Primärleiste nicht sichtbar")
		if next(secondary) or class == "DEATHKNIGHT" then
			local w = ns.ClassResources:GetSize()
			assert(w > 0, "Klassenressource ohne Breite")
		end

		-- Werte ändern sich (nicht secret): Builder/Spender, Voll-Puls
		state.combat = true
		Fire("PLAYER_REGEN_DISABLED")
		state.power[primary.powerType] = 100
		Fire("UNIT_POWER_FREQUENT", "player", primary.powerToken)
		state.power[primary.powerType] = 10
		Fire("UNIT_POWER_FREQUENT", "player", primary.powerToken)

		-- Kampf mit secret Primärressource
		state.secret = true
		Fire("UNIT_POWER_FREQUENT", "player", primary.powerToken)
		Fire("UNIT_MAXPOWER", "player", primary.powerToken)
		Fire("UNIT_POWER_POINT_CHARGE", "player")
		Fire("RUNE_POWER_UPDATE", 1)
		module.db.profile.power.text = "both"
		module:Refresh()
		Fire("UNIT_POWER_FREQUENT", "player", primary.powerToken)

		-- zurück auf nicht secret, Kampfende, Gestaltwechsel, Spezialisierung
		state.secret = false
		state.combat = false
		Fire("PLAYER_REGEN_ENABLED")
		Fire("UNIT_POWER_FREQUENT", "player", primary.powerToken)
		Fire("UNIT_DISPLAYPOWER", "player")
		Fire("PLAYER_SPECIALIZATION_CHANGED", "player")
		state.dead = true
		Fire("PLAYER_DEAD")

		ExerciseOptions(module)
		module:OnEditMode(nil, true)
		module:OnDisable()
		module:OnEnable()
	end)
	if ok then
		print("ok   " .. class)
	else
		failures = failures + 1
		print("FAIL " .. class .. ": " .. tostring(err))
	end
end

if failures > 0 then
	error(failures .. " Szenario(s) fehlgeschlagen")
end
print("Alle Szenarien bestanden.")
