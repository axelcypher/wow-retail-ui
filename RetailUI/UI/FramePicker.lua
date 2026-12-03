local _, ns = ...
local RUI = ns.RUI
local UI = RUI.UI
local L = RUI.L

--[[
	Frame-Auswahl per Maus, gemeinsam für alle Module (Sichtbarkeit, Blöcke ...).

	Funktioniert für Blizzard- und Addon-Fenster gleichermaßen: Maus über das Fenster,
	Enter übernimmt, Pfeil hoch/runter wechselt zum übergeordneten/untergeordneten
	benannten Frame, Esc bricht ab. Im Kampf wird die Auswahl abgebrochen (die
	Tastatur-Weitergabe ist dann geschützt).

		RUI.UI:StartFramePicker(function(name) ... end, filter)

	callback(name) bekommt den gewählten Frame-Namen oder nil bei Abbruch.
	filter (optional): function(name, frame) -> ok, grund. Lehnt er einen Frame ab, zeigt der
	Tooltip den Grund in Rot, die Markierung wird rot und Enter übernimmt nichts (die Auswahl
	läuft weiter). Ohne filter wird jeder benannte Frame angenommen.
]]

local picker

local function GetMouseFocusFrame()
	if GetMouseFoci then
		local foci = GetMouseFoci()
		return foci and foci[1]
	end
	return GetMouseFocus and GetMouseFocus()
end

-- Alle benannten Frames vom Frame unter der Maus bis hoch zu UIParent
local function CollectNamedAncestors(frame)
	local list = {}
	while frame and frame ~= UIParent and frame ~= WorldFrame do
		local name = frame.GetName and frame:GetName()
		if name and _G[name] == frame then
			table.insert(list, name)
		end
		frame = frame.GetParent and frame:GetParent()
	end
	return list
end

local function CreatePicker()
	local frame = CreateFrame("Frame", nil, UIParent)
	frame:SetFrameStrata("TOOLTIP")
	frame:EnableKeyboard(true)
	frame:Hide()

	local highlight = CreateFrame("Frame", nil, UIParent)
	highlight:SetFrameStrata("TOOLTIP")
	highlight:EnableMouse(false)
	highlight.texture = highlight:CreateTexture(nil, "OVERLAY")
	highlight.texture:SetAllPoints()
	highlight.texture:SetColorTexture(0.25, 0.78, 0.92, 0.35)
	highlight:Hide()
	frame.highlight = highlight

	frame.level = 1
	frame:SetScript("OnUpdate", function(self)
		-- Tastatur-Weitergabe ist im Kampf geschützt: Auswahl dann abbrechen
		if InCombatLockdown() then
			self:Finish(nil)
			return
		end
		local focus = GetMouseFocusFrame()
		if focus ~= self.focus then
			self.focus = focus
			self.candidates = CollectNamedAncestors(focus)
			self.level = 1
		end
		local name = self.candidates and self.candidates[self.level]
		local target = name and _G[name]

		-- Filter des Aufrufers: abgelehnte Frames zeigen, aber nicht übernehmen
		local accepted, reason = true, nil
		if name and self.filter then
			local ok, result, why = pcall(self.filter, name, target)
			accepted = ok and result and true or false
			reason = ok and why or nil
		end
		self.current = accepted and name or nil

		GameTooltip:SetOwner(UIParent, "ANCHOR_CURSOR")
		GameTooltip:SetText(name or L["No named frame here"])
		if name and not accepted and reason then
			GameTooltip:AddLine(reason, 1, 0.25, 0.25, true)
		end
		GameTooltip:AddLine(L["Enter: add  |  Up/Down: parent/child frame  |  Esc: cancel"], 1, 1, 1, true)
		GameTooltip:Show()

		if target and target.GetCenter and target:GetCenter() then
			if accepted then
				highlight.texture:SetColorTexture(0.25, 0.78, 0.92, 0.35)
			else
				highlight.texture:SetColorTexture(0.9, 0.2, 0.2, 0.35)
			end
			highlight:ClearAllPoints()
			highlight:SetAllPoints(target)
			highlight:Show()
		else
			highlight:Hide()
		end
	end)

	frame:SetScript("OnKeyDown", function(self, key)
		if key == "ENTER" then
			self:SetPropagateKeyboardInput(false)
			-- Abgelehnter Frame (oder keiner): weiter auswählen
			if self.current or not self.filter then
				self:Finish(self.current)
			end
		elseif key == "ESCAPE" then
			self:SetPropagateKeyboardInput(false)
			self:Finish(nil)
		elseif key == "UP" and self.candidates and self.level < #self.candidates then
			self:SetPropagateKeyboardInput(false)
			self.level = self.level + 1
		elseif key == "DOWN" and self.level > 1 then
			self:SetPropagateKeyboardInput(false)
			self.level = self.level - 1
		else
			self:SetPropagateKeyboardInput(true)
		end
	end)

	function frame:Finish(name)
		self:Hide()
		highlight:Hide()
		GameTooltip:Hide()
		local callback = self.callback
		self.callback, self.filter, self.focus, self.candidates = nil, nil, nil, nil
		if callback then
			callback(name)
		end
	end

	return frame
end

-- callback(name) bekommt den gewählten Frame-Namen oder nil bei Abbruch;
-- filter (optional) siehe Kopfkommentar
function UI:StartFramePicker(callback, filter)
	if InCombatLockdown() then
		RUI:Print(L["Not available in combat."])
		return
	end
	picker = picker or CreatePicker()
	picker.callback = callback
	picker.filter = filter
	picker:Show()
end
