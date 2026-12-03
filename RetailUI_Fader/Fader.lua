local _, ns = ...
local RUI = _G.RetailUI
local L = RUI.L

--[[
	Modul "Fader" (in den Optionen "Sichtbarkeit"): blendet UI-Elemente je nach Situation
	weich ein und aus.

	Eine Sichtbarkeitsregel hat einen Namen und schaltet eine Gruppe von Elementen
	gemeinsam (gleiche Ziel-Deckkraft, gleiches Ein-/Ausblenden). Ein Element ist ein Frame
	mit globalem Namen (z. B. "MinimapCluster") und gehört zu höchstens einer Regel.
	Die Sichtbarkeit wählt man über mode:
		"always", "never", "combat" (nur im Kampf), "nocombat" (außerhalb des Kampfes),
		"mouseover", "combatmouseover" (im Kampf oder bei Mausberührung) oder
		"custom" (eigene Bedingungen, siehe unten).
	Sichtbar heißt Deckkraft alpha, unsichtbar Deckkraft hiddenAlpha (Standard 0).

	Bei "custom" bestimmt der erste zutreffende Eintrag in conditions die Deckkraft,
	sonst gilt alpha:

		rules["r1"] = {
			name = "Leisten",   -- Anzeigename (frei wählbar)
			elements = { "MultiBarBottomLeft", "MultiBarBottomRight" },
			enabled = true,
			mode = "custom",
			alpha = 1,          -- Deckkraft, wenn keine Bedingung greift
			fadeIn = 0.3,       -- Sekunden für einen vollen Übergang 0 -> 1
			fadeOut = 0.6,      -- Sekunden für einen vollen Übergang 1 -> 0
			fadeOutDelay = 1.5, -- Sekunden Wartezeit, bevor das Ausblenden beginnt (fehlt: 0)
			conditions = {
				{ condition = "combat", alpha = 0 },
				{ condition = "instance", value = "raid", negate = true, alpha = 0.5 },
			},
		}

	Eine Bedingung gilt für die Regel, wenn sie für irgendein Element der Regel zutrifft.
	Bei "Maus über einem der Elemente" blendet also das Berühren eines Elements die ganze
	Gruppe ein.

	Verzögertes Ausblenden (fadeOutDelay, je Regel): Sinkt die Ziel-Deckkraft der Regel, hält
	die Gruppe zunächst ihre bisherige Deckkraft und blendet erst nach fadeOutDelay Sekunden
	aus. Steigt das Ziel in der Wartezeit wieder auf mindestens die gehaltene Deckkraft, fällt
	das Ausblenden weg. Ändert sich das Ziel in der Wartezeit nur auf einen anderen niedrigeren
	Wert, läuft die Wartezeit weiter (kein Neustart, sonst könnte ein ständig wechselnder
	Zustand das Ausblenden endlos aufschieben); nach Ablauf gilt das dann aktuelle Ziel.
	Neu gestartet wird die Wartezeit nur, wenn das Ziel erneut unter die gehaltene Deckkraft
	fällt. Einblenden geschieht immer sofort. Ein Zeitgeber je Regel, nicht je Frame.

	Der Fader ändert nur die Deckkraft (SetAlpha), das ist auch im Kampf erlaubt.
	Ausgeblendete Elemente bleiben daher anklickbar.

	Blöcke (Addon RetailUI_Blocks, nur wenn geladen): Ein Element "RetailUIBlock_<id>" steht
	für alle Mitglieder des Blocks. Ausgeblendet werden die Mitglieder, nicht der (unsichtbare)
	Block-Frame; der zählt nur beim Prüfen der Bedingungen mit, damit die Maus auch in den
	Lücken zwischen den Mitgliedern als "über dem Block" gilt. Vorrang: Steckt ein Mitglied
	selbst in einer eingeschalteten Regel, folgt es dieser und nicht der Regel des Blocks.
	Für jeden neuen Block legt der Fader einmal eine Regel an (Modus "immer", rule.block = id,
	rule.blockName = Blockname beim letzten Abgleich); löscht man sie, kommt sie nicht wieder.
	Ohne das Addon gelten Block-Elemente als fehlende Frames.
]]

local Fader = RUI:NewSuiteModule("Fader", "AceEvent-3.0")
Fader.title = L["Visibility"]
Fader.description = L["Fades UI elements in and out depending on the situation (combat, zone, resting, ...)."]
ns.Fader = Fader

-- Einfache Sichtbarkeits-Modi; "custom" nutzt die Bedingungen der Regel
Fader.MODES = {
	always = {},
	never = { hidden = true },
	combat = { conditions = { "combat" } },
	nocombat = { conditions = { "combat" }, negate = true },
	mouseover = { conditions = { "mouseover" } },
	combatmouseover = { conditions = { "combat", "mouseover" } },
}
Fader.MODE_ORDER = { "always", "never", "combat", "nocombat", "mouseover", "combatmouseover", "custom" }

local POLL_INTERVAL = 0.2

-- Version des Datenformats im Namespace. 1 (bzw. fehlend): ein Eintrag je Frame unter
-- profile.elements. 2: benannte Regeln mit Elementlisten unter profile.rules.
local DATA_VERSION = 2

-- Kein Standardwert für version: ein fehlender Wert heißt "altes Format, umwandeln".
local defaults = {
	profile = {
		rules = {},
	},
}

-- Bedingungen: Conditions.lua meldet sie über RegisterCondition an
Fader.conditions = {}
Fader.conditionOrder = {}

--[[
	def = {
		name = "Im Kampf",                 -- Anzeigename
		events = { "PLAYER_REGEN_DISABLED" }, -- Ereignisse, nach denen neu geprüft wird
		poll = false,                      -- true: alle POLL_INTERVAL Sekunden prüfen (kein passendes Ereignis)
		value = nil | "text" | "select",   -- braucht die Bedingung einen Wert?
		values = { key = "Anzeige" },      -- bei value = "select"
		current = function() end,          -- optional: aktueller Wert für "Aktuellen übernehmen"
		test = function(value, frame) return bool end,
	}
	test wird für jedes Element der Regel aufgerufen, bis es einmal true liefert.
]]
function Fader:RegisterCondition(key, def)
	if not self.conditions[key] then
		table.insert(self.conditionOrder, key)
	end
	self.conditions[key] = def
end

-- --- Datenformat und Umwandlung --------------------------------------------------

-- Freie Regel-ID ("r1", "r2", ...)
local function FreeRuleId(rules)
	local index = 1
	while rules["r" .. index] ~= nil do
		index = index + 1
	end
	return "r" .. index
end

-- Wandelt ein Profil des alten Formats (profile.elements[frameName] = Einstellungen) in
-- Regeln um: eine Regel je Element, benannt nach dem Frame, mit gleichem Verhalten.
-- Arbeitet auf der rohen Profiltabelle und darf beliebig oft laufen.
local function MigrateProfile(profile)
	if type(profile) ~= "table" then return end
	local old = rawget(profile, "elements")
	if (tonumber(rawget(profile, "version")) or 0) >= DATA_VERSION and old == nil then return end

	local rules = rawget(profile, "rules")
	if type(rules) ~= "table" then
		rules = {}
		profile.rules = rules
	end

	if type(old) == "table" then
		-- Frames, die schon in einer Regel stecken, behalten diese Regel
		local assigned = {}
		for _, rule in pairs(rules) do
			for _, name in ipairs(type(rule) == "table" and rule.elements or {}) do
				assigned[name] = true
			end
		end

		local names = {}
		for name, element in pairs(old) do
			if type(name) == "string" and type(element) == "table" and not assigned[name] then
				table.insert(names, name)
			end
		end
		table.sort(names)

		for _, name in ipairs(names) do
			local element = old[name]
			local rule = {}
			for key, value in pairs(element) do
				rule[key] = value
			end
			-- Elemente ohne mode stammen aus der Zeit, als es nur eigene Regeln gab
			rule.mode = element.mode or "custom"
			rule.conditions = type(element.rules) == "table" and element.rules or {}
			rule.rules = nil
			if rule.alpha == nil then rule.alpha = 1 end
			if rule.fadeIn == nil then rule.fadeIn = 0.3 end
			if rule.fadeOut == nil then rule.fadeOut = 0.5 end
			rule.name = name
			rule.elements = { name }
			rules[FreeRuleId(rules)] = rule
		end
	end

	profile.elements = nil
	profile.version = DATA_VERSION
end

-- Alle gespeicherten Profile des Namespaces umwandeln (auch nicht aktive)
function Fader:MigrateAllProfiles()
	local sv = self.db and self.db.sv
	for _, profile in pairs(sv and sv.profiles or {}) do
		MigrateProfile(profile)
	end
end

-- Aktuelles Profil, bei Bedarf vorher umgewandelt. Fängt auch Daten ab, die erst nach
-- dem Laden ins Profil kamen (z. B. eine Voreinstellung im alten Format).
function Fader:GetProfile()
	local profile = self.db.profile
	MigrateProfile(profile)
	return profile
end

function Fader:GetRules()
	return self:GetProfile().rules
end

function Fader:GetRule(id)
	return self:GetRules()[id]
end

function Fader:GetRuleName(rule)
	if type(rule.name) == "string" and rule.name ~= "" then return rule.name end
	return rule.elements[1] and self:GetElementLabel(rule.elements[1]) or "?"
end

-- --- Blöcke (Addon RetailUI_Blocks) ---------------------------------------------
-- RUI.Blocks gibt es nur, wenn das Addon geladen ist; ohne es sind Block-Elemente
-- gewöhnliche (fehlende) Frame-Namen.

-- Block-ID eines Elementnamens "RetailUIBlock_<id>" (auch für Blöcke, die es im aktiven
-- Profil nicht gibt), sonst nil
local function GetBlockId(name)
	local Blocks = RUI.Blocks
	return Blocks and Blocks:GetBlockIdForFrameName(name) or nil
end

-- Block-ID, wenn name der Frame eines Blocks im aktiven Profil ist
function Fader:GetExistingBlockId(name)
	local id = GetBlockId(name)
	if id and RUI.Blocks:GetBlock(id) then return id end
end

-- Anzeigename eines Elements: "Block: <Name>" für Blöcke, sonst der Frame-Name
function Fader:GetElementLabel(name)
	if RUI.Blocks then
		return (RUI.Blocks:GetDisplayName(name))
	end
	return name
end

-- Regel, zu der ein Frame gehört: id, rule, Position in rule.elements
function Fader:FindRuleOf(frameName)
	for id, rule in pairs(self:GetRules()) do
		for index, name in ipairs(rule.elements) do
			if name == frameName then
				return id, rule, index
			end
		end
	end
end

-- --- Animation -------------------------------------------------------------------

local animations = {} -- [frame] = { from, to, elapsed, duration }

local driver = CreateFrame("Frame")
driver:Hide()
driver:SetScript("OnUpdate", function(self, elapsed)
	local active = false
	for frame, anim in pairs(animations) do
		anim.elapsed = anim.elapsed + elapsed
		local progress = anim.duration > 0 and math.min(anim.elapsed / anim.duration, 1) or 1
		frame:SetAlpha(anim.from + (anim.to - anim.from) * progress)
		if progress >= 1 then
			animations[frame] = nil
		else
			active = true
		end
	end
	if not active then
		self:Hide()
	end
end)

-- duration gilt für einen vollen Übergang; kürzere Wege gehen anteilig schneller
local function FadeTo(frame, target, duration)
	local anim = animations[frame]
	if anim and anim.to == target then return end

	local current = frame:GetAlpha()
	if not anim and math.abs(current - target) < 0.01 then return end

	animations[frame] = {
		from = current,
		to = target,
		elapsed = 0,
		duration = (duration or 0) * math.abs(target - current),
	}
	driver:Show()
end

-- --- Verwaltete Frames -----------------------------------------------------------

local originals = {} -- [frame] = Deckkraft vor der ersten Übernahme
local targets = {}   -- [frame] = zuletzt berechnete Ziel-Deckkraft
local hooked = {}

local function Manage(frame)
	if originals[frame] == nil then
		originals[frame] = frame:GetAlpha()
	end
	-- Manche Blizzard-Frames setzen ihre Deckkraft beim Einblenden zurück
	if not hooked[frame] and frame.HookScript then
		hooked[frame] = true
		frame:HookScript("OnShow", function(self)
			if targets[self] and Fader:IsEnabled() then
				animations[self] = nil
				self:SetAlpha(targets[self])
			end
		end)
	end
end

local function Restore(frame)
	animations[frame] = nil
	targets[frame] = nil
	if originals[frame] ~= nil then
		frame:SetAlpha(originals[frame])
		originals[frame] = nil
	end
end

local function GetFrame(name)
	local frame = _G[name]
	if type(frame) == "table" and type(frame.SetAlpha) == "function" and type(frame.GetAlpha) == "function" then
		return frame
	end
end

-- --- Auswertung ------------------------------------------------------------------

-- Trifft die Bedingung für eines der Elemente zu?
local function TestCondition(key, value, frames)
	local condition = Fader.conditions[key]
	if not condition then return false end
	for _, frame in ipairs(frames) do
		local ok, result = pcall(condition.test, value, frame)
		if ok and result then return true end
	end
	return false
end

local function EntryMatches(entry, frames)
	return TestCondition(entry.condition, entry.value, frames) ~= (entry.negate and true or false)
end

function Fader:GetMode(rule)
	return rule.mode or "custom"
end

-- Ziel-Deckkraft einer Regel; frames sind ihre vorhandenen Frames
function Fader:EvaluateRule(rule, frames)
	local alpha = rule.alpha or 1
	local definition = self.MODES[self:GetMode(rule)]
	if definition then
		local hiddenAlpha = rule.hiddenAlpha or 0
		if definition.hidden then return hiddenAlpha end
		if not definition.conditions then return alpha end
		local active = false
		for _, key in ipairs(definition.conditions) do
			if TestCondition(key, nil, frames) then
				active = true
				break
			end
		end
		if definition.negate then active = not active end
		return active and alpha or hiddenAlpha
	end

	for _, entry in ipairs(rule.conditions or {}) do
		if EntryMatches(entry, frames) then
			return entry.alpha or alpha
		end
	end
	return alpha
end

-- Braucht die Regel regelmäßiges Prüfen (Maus, Fliegen, Bewegung ...)?
function Fader:NeedsPolling(rule)
	local definition = self.MODES[self:GetMode(rule)]
	local keys = {}
	if definition then
		keys = definition.conditions or {}
	else
		for _, entry in ipairs(rule.conditions or {}) do table.insert(keys, entry.condition) end
	end
	for _, key in ipairs(keys) do
		local condition = self.conditions[key]
		if condition and condition.poll then return true end
	end
	return false
end

-- Wartezeit vor dem Ausblenden in Sekunden; Regeln von vor dieser Einstellung haben keine (0)
function Fader:GetFadeOutDelay(rule)
	local delay = tonumber(rule.fadeOutDelay) or 0
	return delay > 0 and delay or 0
end

-- --- Verzögertes Ausblenden (je Regel) --------------------------------------------

local ALPHA_EPSILON = 0.001
local ruleTargets = {} -- [Regel-ID] = Deckkraft, die die Gruppe gerade ansteuert bzw. hält
local pending = {}     -- [Regel-ID] = { timer, due }: laufende Wartezeit vor dem Ausblenden

local function CancelPending(id)
	local entry = pending[id]
	if entry then
		entry.timer:Cancel()
		pending[id] = nil
	end
end

-- Vergisst den Zustand einer Regel (Zeitgeber und gehaltene Deckkraft)
local function ForgetRule(id)
	CancelPending(id)
	ruleTargets[id] = nil
end

local function ForgetAllRules()
	for id in pairs(pending) do
		CancelPending(id)
	end
	wipe(ruleTargets)
end

-- Deckkraft, die die Gruppe jetzt ansteuern soll: desired sofort, außer es geht nach unten
-- und die Regel hat eine Wartezeit; dann bleibt die bisherige Deckkraft, bis der Zeitgeber
-- abläuft (siehe Kopfkommentar).
local function ResolveRuleTarget(id, rule, frames, desired)
	local held = ruleTargets[id]
	if held == nil then
		-- Erste Auswertung (Laden, Profilwechsel, Regel wieder aktiv): Ausgangspunkt ist die
		-- aktuelle Deckkraft der Frames
		held = 0
		for _, frame in ipairs(frames) do
			held = math.max(held, frame:GetAlpha())
		end
	end

	local delay = Fader:GetFadeOutDelay(rule)
	local entry = pending[id]
	if delay > 0 and desired < held - ALPHA_EPSILON and not (entry and entry.due) then
		if not entry then
			entry = {}
			entry.timer = C_Timer.NewTimer(delay, function()
				if pending[id] ~= entry then return end
				entry.due = true
				Fader:UpdateAll()
			end)
			pending[id] = entry
		end
		return held
	end

	CancelPending(id)
	return desired
end

function Fader:UpdateAll()
	if not self:IsEnabled() then return end
	local needsPoll = false
	local handled = {} -- [frame] = true, in diesem Durchlauf von einer Regel gesteuert
	local active = {}  -- [Regel-ID] = true, in diesem Durchlauf ausgewertet
	local rules = self:GetRules()
	-- [Regel-ID] = { frames = Frames zum Ausblenden, testFrames = Frames zum Prüfen der
	-- Bedingungen (frames + Block-Frames), blocks = Namen der Block-Elemente }
	local work = {}

	-- Durchgang 1: direkte Elemente aller eingeschalteten Regeln. Sie haben Vorrang vor
	-- Blöcken: ein Frame mit eigener Regel folgt dieser, auch wenn er in einem Block steckt.
	for id, rule in pairs(rules) do
		if rule.enabled then
			local entry = { frames = {}, blocks = {} }
			work[id] = entry
			for _, name in ipairs(rule.elements) do
				if GetBlockId(name) then
					table.insert(entry.blocks, name)
				else
					local frame = GetFrame(name)
					if frame and not handled[frame] then
						handled[frame] = true
						table.insert(entry.frames, frame)
					end
				end
			end
		end
	end

	-- Durchgang 2: Blöcke durch ihre Mitglieder ersetzen (ohne Frames aus Durchgang 1).
	-- Der Block-Frame selbst wird nie ausgeblendet, zählt aber beim Prüfen mit (Maus über
	-- den Lücken zwischen den Mitgliedern).
	for _, entry in pairs(work) do
		local testFrames = {}
		for _, frame in ipairs(entry.frames) do
			table.insert(testFrames, frame)
		end
		for _, name in ipairs(entry.blocks) do
			for _, frame in ipairs(RUI.Blocks:GetMemberFrames(name) or {}) do
				if not handled[frame] then
					handled[frame] = true
					table.insert(entry.frames, frame)
					table.insert(testFrames, frame)
				end
			end
			local blockFrame = GetFrame(name)
			if blockFrame then
				table.insert(testFrames, blockFrame)
			end
		end
		entry.testFrames = testFrames
	end

	for id, entry in pairs(work) do
		local rule, frames = rules[id], entry.frames
		if #frames > 0 then
			active[id] = true
			if self:NeedsPolling(rule) then
				needsPoll = true
			end
			local target = ResolveRuleTarget(id, rule, frames, self:EvaluateRule(rule, entry.testFrames))
			ruleTargets[id] = target
			for _, frame in ipairs(frames) do
				Manage(frame)
				targets[frame] = target
				local duration = target > frame:GetAlpha() and rule.fadeIn or rule.fadeOut
				FadeTo(frame, target, duration)
			end
		end
	end

	-- Regeln, die nichts mehr steuern (gelöscht, abgeschaltet, keine vorhandenen Frames):
	-- Zeitgeber anhalten, gehaltene Deckkraft vergessen
	for id in pairs(ruleTargets) do
		if not active[id] then ForgetRule(id) end
	end
	for id in pairs(pending) do
		if not active[id] then CancelPending(id) end
	end

	-- Frames ohne (aktive) Regel bekommen ihre alte Deckkraft zurück: entfernte Elemente,
	-- gelöschte oder abgeschaltete Regeln, Profilwechsel
	for frame in pairs(originals) do
		if not handled[frame] then
			Restore(frame)
		end
	end

	self:SetPolling(needsPoll)
end

-- Viele Ereignisse kommen gebündelt; ausgewertet wird einmal im nächsten Frame.
function Fader:RequestUpdate()
	if self.updatePending then return end
	self.updatePending = true
	C_Timer.After(0, function()
		self.updatePending = false
		self:UpdateAll()
	end)
end

function Fader:SetPolling(enabled)
	if enabled and not self.ticker then
		self.ticker = C_Timer.NewTicker(POLL_INTERVAL, function() self:UpdateAll() end)
	elseif not enabled and self.ticker then
		self.ticker:Cancel()
		self.ticker = nil
	end
end

-- --- Regeln verwalten ------------------------------------------------------------

-- Neue Regel, optional gleich mit einem ersten Frame (dessen Name wird der Regelname).
-- Gibt id, rule zurück.
function Fader:CreateRule(frameName)
	local rules = self:GetRules()
	local id = FreeRuleId(rules)
	local rule = {
		enabled = true, mode = "always", alpha = 1, hiddenAlpha = 0, fadeIn = 0.3, fadeOut = 0.5,
		fadeOutDelay = 0, conditions = {}, elements = {},
	}
	-- IDs werden nach dem Löschen wieder vergeben: keinen Zustand einer alten Regel erben
	ForgetRule(id)
	rules[id] = rule
	if frameName then
		self:AddElementToRule(id, frameName)
	end
	rule.name = self:DefaultRuleName(id)
	self:RequestUpdate()
	return id, rule
end

-- Name des ersten Frames (bei Blöcken "Block: <Name>"), sonst "Neue Regel N"
function Fader:DefaultRuleName(id)
	local rule = self:GetRule(id)
	if rule and rule.elements[1] then return self:GetElementLabel(rule.elements[1]) end
	return L["New rule %d"]:format(tonumber(tostring(id):match("%d+")) or 1)
end

-- Leerer Name: zurück zum Standardnamen
function Fader:RenameRule(id, name)
	local rule = self:GetRule(id)
	if not rule then return end
	name = strtrim(name or "")
	rule.name = name ~= "" and name or self:DefaultRuleName(id)
end

-- Löscht die Regel; ihre Frames bekommen beim nächsten Durchlauf die alte Deckkraft zurück
function Fader:DeleteRule(id)
	self:GetRules()[id] = nil
	ForgetRule(id)
	self:RequestUpdate()
end

-- Fügt einen Frame zur Regel hinzu. Steckt er schon in einer anderen Regel, wird er
-- dorthin verschoben; Rückgabe ist dann der Name der alten Regel.
function Fader:AddElementToRule(id, frameName)
	local rule = self:GetRule(id)
	if not rule or not frameName or frameName == "" then return end
	local otherId, other, index = self:FindRuleOf(frameName)
	if otherId == id then return end
	if other then
		table.remove(other.elements, index)
	end
	table.insert(rule.elements, frameName)
	self:RequestUpdate()
	return other and self:GetRuleName(other)
end

-- Entfernt einen Frame aus der Regel; die (dann leere) Regel bleibt bestehen
function Fader:RemoveElementFromRule(id, frameName)
	local rule = self:GetRule(id)
	if not rule then return end
	for index = #rule.elements, 1, -1 do
		if rule.elements[index] == frameName then
			table.remove(rule.elements, index)
		end
	end
	self:RequestUpdate()
end

function Fader:AddCondition(rule)
	rule.conditions = rule.conditions or {}
	table.insert(rule.conditions, { condition = "combat", alpha = 1 })
	self:RequestUpdate()
end

-- Block-Elemente gelten als vorhanden, solange es den Block im Profil gibt (auch ohne
-- Mitglieder oder wenn er aus ist); ohne das Addon Blocks fehlen sie
function Fader:FrameExists(name)
	if GetBlockId(name) then
		return self:GetExistingBlockId(name) ~= nil
	end
	return GetFrame(name) ~= nil
end

-- --- Regeln für Blöcke -----------------------------------------------------------

-- Optionsfenster neu aufbauen, falls offen (Regeln oder Blocknamen haben sich geändert)
local function RefreshOptions()
	if RUI.UI and RUI.UI.RefreshConfig then
		RUI.UI:RefreshConfig("RetailUI")
	end
end

-- Legt die Regel für einen Block an, einmal je Block (danach merkt sich der Block das).
-- Steckt der Block schon in einer Regel, entsteht keine zweite. true, wenn etwas geschah.
function Fader:CreateBlockRule(blockId)
	local Blocks = RUI.Blocks
	if not (Blocks and blockId and Blocks:NeedsAutoRule(blockId)) then return false end
	local frameName = Blocks:GetBlockFrameName(blockId)
	if not self:FindRuleOf(frameName) then
		local name = Blocks:GetBlockName(blockId)
		-- Modus "immer": ändert nichts Sichtbares, bis man die Regel einstellt
		local _, rule = self:CreateRule(frameName)
		rule.mode = "always"
		rule.name = name
		rule.block = blockId
		rule.blockName = name
	end
	Blocks:MarkAutoRule(blockId)
	return true
end

-- Block umbenannt: Regeln des Blocks folgen, solange man sie nicht selbst umbenannt hat
-- (ihr Name ist noch der Blockname vom letzten Abgleich oder leer)
function Fader:RenameBlockRules(blockId)
	local Blocks = RUI.Blocks
	if not (Blocks and blockId) then return false end
	local newName = Blocks:GetBlockName(blockId)
	local changed = false
	for _, rule in pairs(self:GetRules()) do
		if rule.block == blockId then
			if type(rule.name) ~= "string" or rule.name == "" or rule.name == rule.blockName then
				rule.name = newName
				changed = true
			end
			rule.blockName = newName
		end
	end
	return changed
end

-- Block gelöscht: sein Element aus allen Regeln entfernen; die Regel des Blocks fällt weg,
-- wenn sie dadurch leer ist, sonst verliert sie nur die Verbindung zum Block (eine neue
-- Block-ID gleichen Namens soll sie nicht umbenennen)
function Fader:RemoveBlockFromRules(blockId)
	if not blockId then return false end
	local frameName = RUI.Blocks and RUI.Blocks:GetBlockFrameName(blockId) or ("RetailUIBlock_" .. tostring(blockId))
	local changed = false
	for id, rule in pairs(self:GetRules()) do
		for index = #rule.elements, 1, -1 do
			if rule.elements[index] == frameName then
				table.remove(rule.elements, index)
				changed = true
			end
		end
		if rule.block == blockId then
			rule.block = nil
			rule.blockName = nil
			changed = true
			if #rule.elements == 0 then
				self:DeleteRule(id) -- Zuweisen von nil während pairs ist erlaubt
			end
		end
	end
	self:RequestUpdate()
	return changed
end

-- Abgleich mit allen Blöcken des Profils (beim Einschalten, nach Profilwechsel): Verweise
-- auf Blöcke, die es nicht mehr gibt (gelöscht, während die Sichtbarkeit aus war), wie
-- beim Löschen entfernen und fehlende Regeln für neue Blöcke anlegen
function Fader:SyncBlocks()
	local Blocks = RUI.Blocks
	if not (Blocks and Blocks.db) then return false end
	local changed = false

	local stale = {}
	for _, rule in pairs(self:GetRules()) do
		for _, name in ipairs(rule.elements) do
			local blockId = Blocks:GetBlockIdForFrameName(name)
			if blockId and not Blocks:GetBlock(blockId) then stale[blockId] = true end
		end
		if rule.block ~= nil and not Blocks:GetBlock(rule.block) then stale[rule.block] = true end
	end
	for blockId in pairs(stale) do
		if self:RemoveBlockFromRules(blockId) then changed = true end
	end

	for blockId in Blocks:IterateBlocks() do
		if self:CreateBlockRule(blockId) then changed = true end
	end
	return changed
end

-- Nachricht RUI.MSG_BLOCKS_CHANGED (action, id) aus RetailUI_Blocks
function Fader:OnBlocksChanged(_, action, blockId)
	if not RUI.Blocks then return end
	if action == "create" then
		self:CreateBlockRule(blockId)
	elseif action == "rename" then
		self:RenameBlockRules(blockId)
	elseif action == "delete" then
		self:RemoveBlockFromRules(blockId)
	elseif action == "all" then
		self:SyncBlocks()
	end
	-- "members" und alle anderen: Mitglieder neu einlesen
	self:RequestUpdate()
	-- Auch ohne Regeländerung: Anzeigenamen "Block: <Name>" und Hinweise können sich ändern
	RefreshOptions()
end

-- Blöcke übernehmen neue Mitglieder in ihrem eigenen Abgleich im nächsten Frame (z. B. nach
-- ADDON_LOADED) und melden das nicht: kurz danach noch einmal auswerten
function Fader:OnLoadEvent()
	self:RequestUpdate()
	if RUI.Blocks and not self.lateUpdatePending then
		self.lateUpdatePending = true
		C_Timer.After(0.1, function()
			self.lateUpdatePending = false
			self:UpdateAll()
		end)
	end
end

-- --- Frame-Auswahl per Maus ------------------------------------------------------
-- Liegt im Kern (RetailUI/UI/FramePicker.lua), damit auch andere Module sie nutzen.

-- callback(name) bekommt den gewählten Frame-Namen oder nil bei Abbruch
function Fader:StartFramePicker(callback)
	RUI.UI:StartFramePicker(callback)
end

-- --- Lebenszyklus ----------------------------------------------------------------

function Fader:OnInitialize()
	self.db = RUI.db:RegisterNamespace("Fader", defaults)
	-- Gespeicherte Daten im alten Format (auch von einer Voreinstellung direkt in die
	-- SavedVariables geschrieben) gleich beim Laden umwandeln
	self:MigrateAllProfiles()
	RUI.db.RegisterCallback(self, "OnProfileChanged", "OnProfileChanged")
	RUI.db.RegisterCallback(self, "OnProfileCopied", "OnProfileChanged")
	RUI.db.RegisterCallback(self, "OnProfileReset", "OnProfileChanged")
end

function Fader:OnEnable()
	local events = {}
	for _, condition in pairs(self.conditions) do
		for _, event in ipairs(condition.events or {}) do
			events[event] = true
		end
	end
	events.ADDON_LOADED, events.PLAYER_ENTERING_WORLD = nil, nil
	for event in pairs(events) do
		-- Unbekannte Ereignisse (anderer Client-Stand) würden sonst einen Fehler werfen
		pcall(self.RegisterEvent, self, event, "RequestUpdate")
	end
	self:RegisterEvent("ADDON_LOADED", "OnLoadEvent")
	self:RegisterEvent("PLAYER_ENTERING_WORLD", "OnLoadEvent")

	-- Blöcke: Nachricht kommt nur, wenn RetailUI_Blocks geladen ist; Regeln für Blöcke,
	-- die entstanden, während die Sichtbarkeit aus war, jetzt anlegen
	self:RegisterMessage(RUI.MSG_BLOCKS_CHANGED or "RETAILUI_BLOCKS_CHANGED", "OnBlocksChanged")
	if self:SyncBlocks() then RefreshOptions() end
	self:RequestUpdate()
end

function Fader:OnDisable()
	self:SetPolling(false)
	ForgetAllRules()
	for frame in pairs(originals) do
		Restore(frame)
	end
end

function Fader:OnProfileChanged()
	-- Ein kopiertes Profil kann noch im alten Format sein
	self:GetProfile()
	-- Regel-IDs gelten nur im jeweiligen Profil
	ForgetAllRules()
	for frame in pairs(originals) do
		Restore(frame)
	end
	self:RequestUpdate()
end
