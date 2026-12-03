local _, ns = ...
local Fader = ns.Fader
local RUI = _G.RetailUI
local L = RUI.L

-- Optionen des Faders. Wird erst aufgerufen, wenn RetailUI_Options geladen ist.
-- Die Übersichtsseite legt neue Regeln an, jede Regel hat eine eigene Seite in der
-- Seitenleiste (Schlüssel "rule_<id>", z. B. RUI:ShowOptions("module_Fader", "rule_r1")).

local APP = "RetailUI"

-- Häufige Blizzard-Frames; angezeigt werden nur die, die es im Client gibt.
-- Fenster anderer Addons wählt man über "Frame mit der Maus wählen".
local COMMON_FRAMES = {
	"MainActionBar", "MainMenuBar", "MultiBarBottomLeft", "MultiBarBottomRight",
	"MultiBarRight", "MultiBarLeft", "MultiBar5", "MultiBar6", "MultiBar7",
	"StanceBar", "PetActionBar", "MicroMenuContainer", "BagsBar",
	"MinimapCluster", "ObjectiveTrackerFrame", "PlayerFrame", "TargetFrame",
	"FocusFrame", "PartyFrame", "BuffFrame", "DebuffFrame", "ChatFrame1",
	"GeneralDockManager", "StatusTrackingBarManager",
	-- Eigene Elemente der Suite
	"RetailUIResourceBar",
}

local MODE_LABELS = {
	always = L["Always visible"],
	never = L["Always hidden"],
	combat = L["Only in combat"],
	nocombat = L["Only out of combat"],
	mouseover = L["On mouseover"],
	combatmouseover = L["In combat or on mouseover"],
	custom = L["Custom conditions"],
}

local newRuleFrameName = "" -- Eingabe auf der Übersichtsseite
local newElementNames = {}  -- [Regel-ID] = Eingabe auf der Seite der Regel

local function Refresh()
	local registry = LibStub("AceConfigRegistry-3.0", true)
	if registry then
		registry:NotifyChange(APP)
	end
	Fader:RequestUpdate()
end

local function ShowRule(id)
	RUI:ShowOptions("module_Fader", "rule_" .. id)
end

local function ConditionValues()
	local values = {}
	for key, condition in pairs(Fader.conditions) do
		values[key] = condition.name
	end
	return values
end

-- Häufige Frames, die es gibt, und Blöcke (als "Block: <Name>", Wert ist der Block-Frame);
-- bei Elementen einer anderen Regel steht deren Name dahinter.
-- exceptRuleId: Elemente dieser Regel weglassen.
local function CommonFrameValues(exceptRuleId)
	local values = {}
	local function Add(name, label)
		local id, rule = Fader:FindRuleOf(name)
		if not id then
			values[name] = label
		elseif id ~= exceptRuleId then
			values[name] = ("%s |cff999999(%s)|r"):format(label, Fader:GetRuleName(rule))
		end
	end
	for _, name in ipairs(COMMON_FRAMES) do
		if Fader:FrameExists(name) then
			Add(name, name)
		end
	end
	if RUI.Blocks then
		for blockId in RUI.Blocks:IterateBlocks() do
			local name = RUI.Blocks:GetBlockFrameName(blockId)
			Add(name, Fader:GetElementLabel(name))
		end
	end
	return values
end

-- Mitglieder der Blöcke dieser Regel, die eine andere eingeschaltete Regel direkt steuert
-- (direkte Regeln haben Vorrang vor Blöcken): Hinweiszeilen
local function OverriddenMemberLines(id, rule)
	local lines = {}
	if not RUI.Blocks then return lines end
	for _, name in ipairs(rule.elements) do
		for _, frame in ipairs(RUI.Blocks:GetMemberFrames(name) or {}) do
			local memberName = frame.GetName and frame:GetName()
			local otherId, other = nil, nil
			if memberName then otherId, other = Fader:FindRuleOf(memberName) end
			if otherId and otherId ~= id and other.enabled then
				local label = RUI.Blocks.GetFrameLabel and RUI.Blocks:GetFrameLabel(memberName) or memberName
				table.insert(lines, L["%s is controlled by the rule %s."]:format(label, Fader:GetRuleName(other)))
			end
		end
	end
	return lines
end

local function CheckFrame(name)
	if not name or name == "" then return false end
	if not Fader:FrameExists(name) then
		RUI:Print(L["Frame %s not found."]:format(name))
		return false
	end
	return true
end

-- Neue Regel mit diesem Frame. Gehört er schon zu einer Regel, wird stattdessen diese
-- geöffnet (verschoben wird nur über "Element hinzufügen" auf der Seite einer Regel).
local function CreateRuleAndShow(name)
	if not CheckFrame(name) then return end
	local id, rule = Fader:FindRuleOf(name)
	if id then
		RUI:Print(L["%s already belongs to the rule %s."]:format(Fader:GetElementLabel(name), Fader:GetRuleName(rule)))
	else
		id = Fader:CreateRule(name)
	end
	ShowRule(id)
	Refresh()
end

-- Frame zur Regel hinzufügen; aus einer anderen Regel wird er verschoben
local function AddToRule(id, name)
	if not CheckFrame(name) then return end
	local movedFrom = Fader:AddElementToRule(id, name)
	if movedFrom then
		RUI:Print(L["%s was moved from the rule %s."]:format(Fader:GetElementLabel(name), movedFrom))
	end
	Refresh()
end

-- Schaltflächen und Felder zum Hinzufügen eines Frames. onFrame(name) übernimmt ihn,
-- getText/setText speichern die Eingabe im Namensfeld.
local function AddFrameArgs(onFrame, exceptRuleId, getText, setText, reopen, addLabel)
	return {
		pick = {
			type = "execute",
			order = 1,
			name = L["Pick a frame with the mouse"],
			desc = L["Works for Blizzard and addon windows. Hover over the window and press Enter."],
			func = function()
				RUI:CloseOptions()
				Fader:StartFramePicker(function(name)
					reopen()
					onFrame(name)
				end)
			end,
		},
		common = {
			type = "select",
			order = 2,
			name = L["Common frames"],
			values = function() return CommonFrameValues(exceptRuleId) end,
			get = function() return nil end,
			set = function(_, value) onFrame(value) end,
		},
		frameName = {
			type = "input",
			order = 3,
			name = L["Frame name"],
			desc = L["Global name of the frame. /fstack shows names in the game."],
			get = function() return getText() end,
			set = function(_, value) setText(strtrim(value)) end,
		},
		add = {
			type = "execute",
			order = 4,
			width = "half",
			name = addLabel,
			func = function()
				local name = getText()
				setText("")
				onFrame(name)
			end,
		},
	}
end

local function ConditionArgs(rule, entry, index)
	local condition = Fader.conditions[entry.condition]
	return {
		condition = {
			type = "select",
			order = 1,
			name = L["Condition"],
			values = ConditionValues,
			sorting = Fader.conditionOrder,
			get = function() return entry.condition end,
			set = function(_, value)
				entry.condition = value
				entry.value = nil
				Refresh()
			end,
		},
		valueSelect = {
			type = "select",
			order = 2,
			name = L["Value"],
			hidden = function() return not condition or condition.value ~= "select" end,
			values = function() return condition and condition.values or {} end,
			get = function() return entry.value end,
			set = function(_, value) entry.value = value; Refresh() end,
		},
		valueText = {
			type = "input",
			order = 2,
			name = L["Value"],
			desc = L["Names separated by commas, exactly as shown in the game."],
			hidden = function() return not condition or condition.value ~= "text" end,
			get = function() return entry.value end,
			set = function(_, value) entry.value = value; Refresh() end,
		},
		useCurrent = {
			type = "execute",
			order = 3,
			name = L["Use current"],
			hidden = function() return not condition or not condition.current end,
			func = function()
				entry.value = condition.current()
				Refresh()
			end,
		},
		negate = {
			type = "toggle",
			order = 4,
			name = L["Negate"],
			desc = L["Applies when the condition is NOT met."],
			get = function() return entry.negate end,
			set = function(_, value) entry.negate = value or nil; Refresh() end,
		},
		alpha = {
			type = "range",
			order = 5,
			name = L["Opacity"],
			min = 0, max = 1, step = 0.05, isPercent = true,
			get = function() return entry.alpha end,
			set = function(_, value) entry.alpha = value; Refresh() end,
		},
		moveUp = {
			type = "execute",
			order = 6,
			width = "half",
			name = L["Up"],
			disabled = index == 1,
			func = function()
				rule.conditions[index], rule.conditions[index - 1] = rule.conditions[index - 1], rule.conditions[index]
				Refresh()
			end,
		},
		remove = {
			type = "execute",
			order = 7,
			width = "half",
			name = L["Remove"],
			func = function()
				table.remove(rule.conditions, index)
				Refresh()
			end,
		},
	}
end

-- Seite einer Regel
local function RuleGroup(id, rule, order)
	local function IsCustom() return Fader:GetMode(rule) == "custom" end
	rule.conditions = rule.conditions or {}

	local args = {
		name = {
			type = "input",
			order = 2,
			name = L["Name"],
			get = function() return Fader:GetRuleName(rule) end,
			set = function(_, value)
				Fader:RenameRule(id, value)
				Refresh()
			end,
		},
		enabled = {
			type = "toggle",
			order = 1,
			width = "full",
			name = L["Enabled"],
			get = function() return rule.enabled end,
			set = function(_, value) rule.enabled = value; Refresh() end,
		},
		missing = {
			type = "description",
			order = 1.5,
			name = function()
				local missing = {}
				for _, name in ipairs(rule.elements) do
					if not Fader:FrameExists(name) then table.insert(missing, Fader:GetElementLabel(name)) end
				end
				return "|cffff8800" .. L["Not found right now (addon not loaded?): %s"]:format(table.concat(missing, ", ")) .. "|r"
			end,
			hidden = function()
				for _, name in ipairs(rule.elements) do
					if not Fader:FrameExists(name) then return false end
				end
				return true
			end,
		},
		mode = {
			type = "select",
			order = 3,
			name = L["Visibility"],
			values = MODE_LABELS,
			sorting = Fader.MODE_ORDER,
			get = function() return Fader:GetMode(rule) end,
			set = function(_, value) rule.mode = value; Refresh() end,
		},
		alpha = {
			type = "range",
			order = 4,
			name = function()
				return IsCustom() and L["Default opacity"] or L["Opacity when visible"]
			end,
			desc = L["Opacity when no condition applies."],
			hidden = function() return Fader:GetMode(rule) == "never" end,
			min = 0, max = 1, step = 0.05, isPercent = true,
			get = function() return rule.alpha end,
			set = function(_, value) rule.alpha = value; Refresh() end,
		},
		hiddenAlpha = {
			type = "range",
			order = 5,
			name = L["Opacity when hidden"],
			hidden = function()
				local mode = Fader:GetMode(rule)
				return mode == "always" or mode == "custom"
			end,
			min = 0, max = 1, step = 0.05, isPercent = true,
			get = function() return rule.hiddenAlpha or 0 end,
			set = function(_, value) rule.hiddenAlpha = value; Refresh() end,
		},
		-- Unsichtbarer Platzhalter neben dem einzelnen Deckkraft-Regler, wenn der andere
		-- versteckt ist: so rücken die Einblend-Regler nicht in dessen Zeile, die Paare
		-- bleiben erhalten (niedriger als der Regler, macht die Zeile also nicht höher)
		opacityFiller = {
			type = "description",
			order = 5.5,
			width = "normal",
			name = "",
			hidden = function()
				local mode = Fader:GetMode(rule)
				return mode ~= "never" and mode ~= "always" and mode ~= "custom"
			end,
		},
		fadeIn = {
			type = "range",
			order = 6,
			name = L["Fade in (seconds)"],
			min = 0, max = 3, step = 0.05,
			get = function() return rule.fadeIn end,
			set = function(_, value) rule.fadeIn = value end,
		},
		fadeOut = {
			type = "range",
			order = 7,
			name = L["Fade out (seconds)"],
			min = 0, max = 3, step = 0.05,
			get = function() return rule.fadeOut end,
			set = function(_, value) rule.fadeOut = value end,
		},
		-- Eigene Zeile unter dem Einblend-Paar; danach folgen nur noch Einträge mit eigener
		-- Zeile (Überschrift "Bedingungen", Abschnitte), daher kein Platzhalter nötig.
		-- Der Regler zeigt Zahlen ohne Einheit, die Sekunden stehen in der Beschriftung.
		fadeOutDelay = {
			type = "range",
			order = 8,
			name = L["Fade-out delay (seconds)"],
			desc = L["Waits this long before fading out, e.g. after the mouse leaves an element. If the elements should become visible again in the meantime, they simply stay visible."],
			min = 0, max = 10, step = 0.1, bigStep = 0.5,
			get = function() return Fader:GetFadeOutDelay(rule) end,
			set = function(_, value)
				rule.fadeOutDelay = value
				-- Wartezeit auf 0: ein laufendes Ausblenden beginnt sofort
				Fader:RequestUpdate()
			end,
		},
		conditionsHeader = {
			type = "header",
			order = 10,
			name = L["Conditions"],
			hidden = function() return not IsCustom() end,
		},
		conditionsInfo = {
			type = "description",
			order = 11,
			name = L["The first matching condition decides the opacity."],
			hidden = function() return not IsCustom() end,
		},
		addCondition = {
			type = "execute",
			order = 12,
			name = L["Add condition"],
			hidden = function() return not IsCustom() end,
			func = function()
				Fader:AddCondition(rule)
				Refresh()
			end,
		},
		elements = {
			type = "group",
			inline = true,
			order = 500,
			name = L["Elements"],
			args = {
				empty = {
					type = "description",
					order = 1,
					name = L["This rule has no elements yet. Its settings are kept until you delete it."],
					hidden = function() return #rule.elements > 0 end,
				},
				-- Unter den Elementen: Mitglieder der Blöcke, die eine eigene Regel haben
				overridden = {
					type = "description",
					order = 1000,
					name = function()
						return "|cffff8800" .. table.concat(OverriddenMemberLines(id, rule), "\n") .. "|r"
					end,
					hidden = function() return #OverriddenMemberLines(id, rule) == 0 end,
				},
			},
		},
		addElement = {
			type = "group",
			inline = true,
			order = 600,
			name = L["Add element"],
			args = AddFrameArgs(
				function(name) AddToRule(id, name) end,
				id,
				function() return newElementNames[id] or "" end,
				function(value) newElementNames[id] = value end,
				function() ShowRule(id) end,
				L["Add"]
			),
		},
		deleteDivider = {
			type = "header",
			order = 900,
			name = "",
		},
		deleteRule = {
			type = "execute",
			order = 901,
			name = L["Delete rule"],
			confirm = function()
				return L["Delete the rule %s? Its frames get their original opacity back."]:format(Fader:GetRuleName(rule))
			end,
			func = function()
				Fader:DeleteRule(id)
				newElementNames[id] = nil
				-- Zurück zur Übersicht statt zur ersten Seite des Fensters
				RUI:ShowOptions("module_Fader")
				Refresh()
			end,
		},
	}

	args.addElement.args.info = {
		type = "description",
		order = 0,
		name = L["A frame can only belong to one rule. Adding it here moves it from its old rule."],
	}

	for index, frameName in ipairs(rule.elements) do
		args.elements.args["element" .. index] = {
			type = "execute",
			order = 10 + index,
			name = L["Remove %s"]:format(Fader:GetElementLabel(frameName)),
			desc = L["Removes the frame from this rule and restores its opacity."],
			func = function()
				Fader:RemoveElementFromRule(id, frameName)
				Refresh()
			end,
		}
	end

	for index, entry in ipairs(rule.conditions) do
		local condition = Fader.conditions[entry.condition]
		args["condition" .. index] = {
			type = "group",
			inline = true,
			order = 20 + index,
			name = ("%d. %s"):format(index, condition and condition.name or tostring(entry.condition)),
			hidden = function() return not IsCustom() end,
			args = ConditionArgs(rule, entry, index),
		}
	end

	return {
		type = "group",
		order = order,
		name = Fader:GetRuleName(rule),
		args = args,
	}
end

function Fader:GetOptions()
	local args = AddFrameArgs(
		CreateRuleAndShow,
		nil,
		function() return newRuleFrameName end,
		function(value) newRuleFrameName = value end,
		function() RUI:ShowOptions() end,
		L["Create rule"]
	)
	args.intro = {
		type = "description",
		order = 0,
		name = L["Each rule switches all of its elements together. Choose a frame to create a new rule, then add more frames on the rule's page."],
	}
	args.note = {
		type = "description",
		order = 5,
		name = L["Only the opacity changes, so hidden elements can still be clicked."],
	}

	-- Regeln alphabetisch nach Namen in der Seitenleiste
	local rules = self:GetRules()
	local ids = {}
	for id in pairs(rules) do
		table.insert(ids, id)
	end
	table.sort(ids, function(a, b)
		local na, nb = self:GetRuleName(rules[a]):lower(), self:GetRuleName(rules[b]):lower()
		if na ~= nb then return na < nb end
		return tostring(a) < tostring(b)
	end)
	for index, id in ipairs(ids) do
		args["rule_" .. id] = RuleGroup(id, rules[id], 10 + index)
	end

	return {
		type = "group",
		name = self.title,
		childGroups = "tree",
		args = args,
	}
end
