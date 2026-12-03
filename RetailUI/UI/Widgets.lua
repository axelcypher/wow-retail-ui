local _, ns = ...
local RUI = ns.RUI

--[[
	Bausteine für Fenster im Blizzard-Stil (Goldrahmen, dunkler Stein, Blizzard-Schriften).
	Alles basiert auf Blizzards eigenen Vorlagen aus Blizzard_SharedXML (Branch "live"):
	ButtonFrameTemplate, InsetFrameTemplate, ScrollFrameTemplate, UICheckButtonTemplate,
	MinimalSliderWithSteppersTemplate (Regler der Spieleinstellungen), WowStyle1DropdownTemplate,
	InputBoxTemplate, UIPanelButtonTemplate.

	Die Bedienelemente werden in Pools wiederverwendet, damit beim Neuzeichnen einer Seite
	keine Frames verloren gehen.
]]

local UI = {}
RUI.UI = UI

UI.SIDEBAR_WIDTH = 190
UI.ROW_GAP = 10
UI.CONTROL_WIDTH = 240
UI.LABEL_HEIGHT = 18      -- Beschriftung über Auswahl, Eingabe und Regler
UI.TOGGLE_TEXT_OFFSET = 30 -- Häkchen plus Abstand bis zur Beschriftung
UI.BUTTON_MIN_WIDTH = 120

local function AtlasExists(atlas)
	return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) ~= nil
end

local function ShowTooltip(owner, title, text)
	if not title and not text then return end
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:SetText(title or "", 1, 0.82, 0)
	if text and text ~= "" then
		GameTooltip:AddLine(text, 1, 1, 1, true)
	end
	GameTooltip:Show()
end
UI.ShowTooltip = ShowTooltip

-- --- Fenster ---------------------------------------------------------------------

-- Fenster mit Titel, Seitenleiste links und scrollbarem Inhalt rechts
function UI:CreateWindow(name, title, width, height)
	local frame = CreateFrame("Frame", name, UIParent, "ButtonFrameTemplate")
	if ButtonFrameTemplate_HidePortrait then
		ButtonFrameTemplate_HidePortrait(frame)
	end
	frame:SetTitle(title)
	frame:SetSize(width, height)
	frame:SetPoint("CENTER")
	frame:SetFrameStrata("HIGH")
	frame:SetToplevel(true)
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
	frame:Hide()
	if frame.Inset then frame.Inset:Hide() end
	table.insert(UISpecialFrames, name) -- mit Esc schließbar

	local sidebar = CreateFrame("Frame", nil, frame, "InsetFrameTemplate")
	sidebar:SetPoint("TOPLEFT", 6, -26)
	sidebar:SetPoint("BOTTOMLEFT", 6, 26)
	sidebar:SetWidth(self.SIDEBAR_WIDTH)
	frame.sidebar = sidebar

	local content = CreateFrame("Frame", nil, frame, "InsetFrameTemplate")
	content:SetPoint("TOPLEFT", sidebar, "TOPRIGHT", 4, 0)
	content:SetPoint("BOTTOMRIGHT", -6, 26)
	frame.contentInset = content

	local scroll = CreateFrame("ScrollFrame", nil, content, "ScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 12, -12)
	scroll:SetPoint("BOTTOMRIGHT", -28, 10)
	local child = CreateFrame("Frame", nil, scroll)
	child:SetSize(width - self.SIDEBAR_WIDTH - 70, 1)
	scroll:SetScrollChild(child)
	frame.scroll = scroll
	frame.page = child
	frame.pageWidth = child:GetWidth()

	frame.footer = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	frame.footer:SetPoint("BOTTOMLEFT", 12, 9)

	return frame
end

-- Eintrag in der Seitenleiste; level 2 = eingerückter Unterpunkt
function UI:CreateNavButton(parent)
	local button = CreateFrame("Button", nil, parent)
	button:SetHeight(22)

	button.selected = button:CreateTexture(nil, "BACKGROUND")
	button.selected:SetAllPoints()
	button.selected:SetTexture("Interface\\QuestFrame\\UI-QuestLogTitleHighlight")
	button.selected:SetBlendMode("ADD")
	button.selected:SetVertexColor(1, 0.82, 0, 0.55)
	button.selected:Hide()

	button:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")

	button.text = button:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	button.text:SetJustifyH("LEFT")
	button.text:SetWordWrap(false)

	function button:Setup(text, level, isSelected)
		self.text:SetText(text)
		self.text:ClearAllPoints()
		self.text:SetPoint("LEFT", 10 + (level - 1) * 14, 0)
		self.text:SetPoint("RIGHT", -6, 0)
		self.text:SetFontObject(level > 1 and "GameFontHighlightSmall" or "GameFontNormal")
		self.selected:SetShown(isSelected)
		if isSelected then self.text:SetTextColor(1, 1, 1) end
	end
	return button
end

-- --- Pools -----------------------------------------------------------------------

local factories = {}
local pools = {}

local function Acquire(kind, parent)
	pools[kind] = pools[kind] or { free = {}, used = {} }
	local pool = pools[kind]
	local widget = table.remove(pool.free)
	if not widget then
		widget = factories[kind](parent)
		widget.poolKind = kind
	end
	widget:SetParent(parent)
	widget:ClearAllPoints()
	widget:Show()
	pool.used[widget] = true
	return widget
end

-- Gibt alle Bausteine einer Seite frei
function UI:ReleaseAll(parent)
	for _, pool in pairs(pools) do
		for widget in pairs(pool.used) do
			if widget:GetParent() == parent then
				widget:Hide()
				widget:ClearAllPoints()
				pool.used[widget] = nil
				table.insert(pool.free, widget)
			end
		end
	end
end

-- --- Bausteine -------------------------------------------------------------------
-- Jeder Baustein hat :Setup(def) und liefert seine Höhe über :GetHeight().
-- def: label, desc, disabled, width (Breite der Zelle), get, set, plus typabhängige Felder.
-- frame.center ist der Abstand von der Oberkante bis zur Mitte des eigentlichen Bedienelements;
-- daran richtet das Optionsfenster die Bausteine einer Zeile aneinander aus.

-- Breite eines Textes in einer Schrift (z. B. um kurze Häkchen nebeneinander zu setzen)
local measureFrame = CreateFrame("Frame")
measureFrame:Hide()
local measureText = measureFrame:CreateFontString(nil, "ARTWORK", "GameFontHighlight")

function UI:MeasureText(text, fontObject)
	measureText:SetFontObject(fontObject or "GameFontHighlight")
	measureText:SetText(text or "")
	if measureText.GetUnboundedStringWidth then
		return measureText:GetUnboundedStringWidth()
	end
	return measureText:GetStringWidth()
end

-- Beschriftung über einem Bedienelement (Auswahl, Eingabe, Regler)
local function CreateTopLabel(frame)
	local label = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	label:SetPoint("TOPLEFT", 0, 0)
	label:SetJustifyH("LEFT")
	label:SetWordWrap(false)
	return label
end

local function SetupTopLabel(label, def)
	label:SetWidth(def.width)
	label:SetText(def.label)
	label:SetFontObject(def.disabled and "GameFontDisable" or "GameFontNormal")
end

factories.header = function(parent)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetHeight(30)
	frame.text = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	frame.text:SetPoint("TOPLEFT", 0, -4)
	frame.line = frame:CreateTexture(nil, "ARTWORK")
	frame.line:SetPoint("BOTTOMLEFT", 0, 2)
	frame.line:SetPoint("BOTTOMRIGHT", 0, 2)
	if AtlasExists("Options_HorizontalDivider") then
		frame.line:SetAtlas("Options_HorizontalDivider")
		frame.line:SetHeight(2)
	else
		frame.line:SetColorTexture(1, 0.82, 0, 0.35)
		frame.line:SetHeight(1)
	end
	function frame:Setup(def)
		self.text:SetFontObject(def.small and "GameFontNormal" or "GameFontNormalLarge")
		self.text:SetText(def.label)
		self:SetHeight(def.small and 24 or 30)
		if def.width then self:SetWidth(def.width) end
		self.center = self:GetHeight() / 2
	end
	return frame
end

factories.description = function(parent)
	local frame = CreateFrame("Frame", nil, parent)
	frame.text = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	frame.text:SetPoint("TOPLEFT")
	frame.text:SetJustifyH("LEFT")
	frame.text:SetJustifyV("TOP")
	function frame:Setup(def)
		self.text:SetFontObject(def.fontObject or "GameFontHighlight")
		self.text:SetWidth(def.width)
		self.text:SetText(def.label or "")
		self:SetSize(def.width, math.max(12, self.text:GetStringHeight()))
		-- Mitte der ersten Zeile, damit ein Text neben einem Knopf auf dessen Höhe steht
		local _, size = self.text:GetFont()
		self.center = math.floor((size or 12) / 2 + 1)
	end
	return frame
end

factories.toggle = function(parent)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetHeight(26)
	frame.center = 13
	frame.check = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
	frame.check:SetSize(26, 26)
	frame.check:SetPoint("TOPLEFT")
	frame.label = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	frame.label:SetPoint("TOPLEFT", UI.TOGGLE_TEXT_OFFSET, -7)
	frame.label:SetJustifyH("LEFT")
	frame.label:SetJustifyV("TOP")
	function frame:Setup(def)
		self.def = def
		self:SetWidth(def.width)
		self.label:SetFontObject(def.disabled and "GameFontDisable" or "GameFontHighlight")
		self.label:SetWidth(math.max(1, def.width - UI.TOGGLE_TEXT_OFFSET))
		self.label:SetText(def.label)
		-- Lange Beschriftungen brechen um, das Häkchen bleibt neben der ersten Zeile
		self:SetHeight(math.max(26, 12 + self.label:GetStringHeight()))
		self.check:SetChecked(def.get() and true or false)
		self.check:SetEnabled(not def.disabled)
		self.check:SetScript("OnClick", function(button) def.set(button:GetChecked()) end)
		self.check:SetScript("OnEnter", function(button) ShowTooltip(button, def.label, def.desc) end)
		self.check:SetScript("OnLeave", GameTooltip_Hide)
	end
	return frame
end

-- --- Regler mit Feineinstellung ----------------------------------------------------
-- Regler wie in Blizzards Spieleinstellungen: Pfeilknöpfe links und rechts
-- (MinimalSliderWithSteppersTemplate) und ein Eingabefeld für den genauen Wert.
-- Ziehen nutzt def.bigStep (grob), die Pfeile def.step (fein); gedrückt halten wiederholt.
-- def: min/max (Reglerbereich, softMin/softMax), hardMin/hardMax (harte Grenzen für Pfeile
-- und Eingabe), step, bigStep, isPercent, get, set(value, discrete), onRelease.

local STEPPER_TEMPLATE = "MinimalSliderWithSteppersTemplate"
local EDIT_WIDTH = 56
local REPEAT_DELAY = 0.4     -- Sekunden bis zur ersten Wiederholung beim Halten
local REPEAT_INTERVAL = 0.05 -- Sekunden zwischen zwei Wiederholungen

local function TemplateExists(name)
	return C_XMLUtil ~= nil and C_XMLUtil.GetTemplateInfo ~= nil and C_XMLUtil.GetTemplateInfo(name) ~= nil
end

local function PlayClick()
	if SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON then
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
	end
end

-- Anzahl Nachkommastellen, mit der sich ein Schritt genau darstellen lässt (höchstens 3)
local function Decimals(step)
	for decimals = 0, 3 do
		local scaled = step * 10 ^ decimals
		if math.abs(scaled - math.floor(scaled + 0.5)) < 1e-6 then return decimals end
	end
	return 3
end

-- Rahmen mit .Slider, .Back und .Forward; ohne Blizzards Vorlage einfache Knöpfe "-"/"+"
local function CreateSliderWithSteppers(parent)
	if TemplateExists(STEPPER_TEMPLATE) then
		local frame = CreateFrame("Frame", nil, parent, STEPPER_TEMPLATE)
		-- Die Vorlage schreitet mit dem Raster des Reglers (beim Ziehen grob); die Knöpfe
		-- steuern wir selbst mit dem feinen Schritt.
		frame.Back:SetScript("OnClick", nil)
		frame.Forward:SetScript("OnClick", nil)
		return frame
	end
	local frame = CreateFrame("Frame", nil, parent)
	frame.Slider = CreateFrame("Slider", nil, frame, "UISliderTemplate")
	frame.Slider:SetPoint("LEFT", 24, 0)
	frame.Slider:SetPoint("RIGHT", -24, 0)
	frame.Slider:SetHeight(17)
	frame.Back = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	frame.Back:SetSize(20, 20)
	frame.Back:SetText("-")
	frame.Back:SetPoint("LEFT")
	frame.Forward = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	frame.Forward:SetSize(20, 20)
	frame.Forward:SetText("+")
	frame.Forward:SetPoint("RIGHT")
	return frame
end

local function SetStepperEnabled(button, enabled)
	button:SetEnabled(enabled)
	button:SetAlpha(enabled and 1 or 0.5)
	if button.DesaturateHierarchy then
		button:DesaturateHierarchy(enabled and 0 or 1)
	end
end

-- Halten eines Pfeils: nach kurzer Pause wiederholen, bis die Maustaste losgelassen wird
local function StopRepeat(button, released)
	if not button:GetScript("OnUpdate") then return end
	button:SetScript("OnUpdate", nil)
	local def = button.owner.def
	if released and def and def.onRelease then def.onRelease() end
end

local function StepperOnUpdate(button, elapsed)
	button.wait = button.wait - elapsed
	if button.wait > 0 then return end
	if not IsMouseButtonDown("LeftButton") or not button:IsEnabled() then
		StopRepeat(button, true)
		return
	end
	button.wait = REPEAT_INTERVAL
	button.owner:Step(button.direction)
end

local function SetupStepper(button, owner, direction)
	button.owner = owner
	button.direction = direction
	button:SetScript("OnMouseDown", function(self, mouseButton)
		if mouseButton ~= "LeftButton" or not self:IsEnabled() then return end
		PlayClick()
		self.owner:Step(self.direction)
		self.wait = REPEAT_DELAY
		self:SetScript("OnUpdate", StepperOnUpdate)
	end)
	button:SetScript("OnMouseUp", function(self) StopRepeat(self, true) end)
	button:SetScript("OnHide", function(self) StopRepeat(self, false) end)
	button:SetScript("OnEnter", function(self)
		local def = self.owner.def
		if def then ShowTooltip(self, def.label, def.desc) end
	end)
	button:SetScript("OnLeave", GameTooltip_Hide)
end

factories.range = function(parent)
	local frame = CreateFrame("Frame", nil, parent)
	frame.label = CreateTopLabel(frame)

	local steppers = CreateSliderWithSteppers(frame)
	steppers:SetPoint("TOPLEFT", 0, -UI.LABEL_HEIGHT)
	steppers:SetHeight(24)
	frame.steppers = steppers
	local slider = steppers.Slider
	frame.slider = slider
	slider:SetObeyStepOnDrag(true)

	frame.edit = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
	frame.edit:SetSize(EDIT_WIDTH, 20)
	frame.edit:SetPoint("LEFT", steppers, "RIGHT", 12, 0)
	frame.edit:SetAutoFocus(false)
	frame.edit:SetJustifyH("CENTER")

	frame:SetHeight(UI.LABEL_HEIGHT + 24)
	frame.center = UI.LABEL_HEIGHT + 12

	-- Wert an step runden (von der unteren Grenze aus, wie AceConfigDialog) und begrenzen
	function frame:Snap(value)
		local def = self.def
		local low = def.hardMin or def.min
		local high = def.hardMax or def.max
		if def.step and def.step > 0 then
			value = low + math.floor((value - low) / def.step + 0.5) * def.step
		end
		value = math.floor(value * 1e6 + 0.5) / 1e6 -- Rundungsreste wie 0.15000000002
		return math.max(low, math.min(high, value))
	end

	function frame:Format(value)
		local def = self.def
		if def.isPercent then
			return ("%." .. Decimals(def.fineStep * 100) .. "f %%"):format(value * 100)
		end
		return ("%." .. Decimals(def.fineStep) .. "f"):format(value)
	end

	function frame:Parse(text)
		text = (text or ""):gsub("%%", ""):gsub("%s", ""):gsub(",", ".")
		local value = tonumber(text)
		if value and self.def.isPercent then value = value / 100 end
		return value
	end

	function frame:CurrentValue()
		return tonumber(self.def.get()) or self.def.min
	end

	function frame:UpdateSteppers(value)
		local def = self.def
		if def.disabled then
			SetStepperEnabled(steppers.Back, false)
			SetStepperEnabled(steppers.Forward, false)
			return
		end
		local half = def.fineStep * 0.5
		SetStepperEnabled(steppers.Back, value > (def.hardMin or def.min) + half)
		SetStepperEnabled(steppers.Forward, value < (def.hardMax or def.max) - half)
	end

	-- Anzeige auf einen Wert setzen; moveSlider = false, solange der Regler gezogen wird
	function frame:ShowValue(value, moveSlider)
		if moveSlider ~= false then
			self.updating = true
			slider:SetValue(value)
			self.updating = false
		end
		if not self.edit:HasFocus() then
			self.edit:SetText(self:Format(value))
		end
		self:UpdateSteppers(value)
	end

	-- Neuen Wert übernehmen (set des Eintrags) und anzeigen, was danach gespeichert ist
	function frame:Commit(value, discrete, moveSlider)
		self.def.set(value, discrete)
		self:ShowValue(self:CurrentValue(), moveSlider)
	end

	function frame:Step(direction)
		local def = self.def
		if not def or def.disabled then return end
		local current = self:CurrentValue()
		local value = self:Snap(current + direction * def.fineStep)
		if value ~= current then
			self:Commit(value, false)
		end
	end

	slider:SetScript("OnValueChanged", function(_, value, userInput)
		if frame.updating or not userInput or not frame.def or frame.def.disabled then return end
		value = frame:Snap(value)
		if value ~= frame:CurrentValue() then
			frame:Commit(value, false, false)
		end
	end)
	-- Erst beim Loslassen neu zeichnen, nicht bei jedem Zwischenwert
	slider:HookScript("OnMouseUp", function()
		local def = frame.def
		if def and def.onRelease then def.onRelease() end
	end)
	slider:HookScript("OnEnter", function(self)
		local def = frame.def
		if def then ShowTooltip(self, def.label, def.desc) end
	end)
	slider:HookScript("OnLeave", GameTooltip_Hide)

	SetupStepper(steppers.Back, frame, -1)
	SetupStepper(steppers.Forward, frame, 1)

	-- Eingabefeld: Enter übernimmt (gerundet und begrenzt), Esc stellt den Wert wieder her
	frame.edit:SetScript("OnEnterPressed", function(edit)
		local value = frame:Parse(edit:GetText())
		edit:ClearFocus()
		if value and frame.def and not frame.def.disabled then
			value = frame:Snap(value)
			if value ~= frame:CurrentValue() then
				frame:Commit(value, true)
				return
			end
		end
		frame:ShowValue(frame:CurrentValue())
	end)
	frame.edit:SetScript("OnEscapePressed", function(edit)
		edit:ClearFocus()
	end)
	frame.edit:HookScript("OnEditFocusLost", function()
		if frame.def then frame:ShowValue(frame:CurrentValue()) end
	end)
	frame.edit:SetScript("OnEnter", function(edit)
		local def = frame.def
		if def then ShowTooltip(edit, def.label, def.desc) end
	end)
	frame.edit:SetScript("OnLeave", GameTooltip_Hide)

	function frame:Setup(def)
		self.def = def
		if not def.min or not def.max or def.max <= def.min then
			def.min, def.max = def.min or 0, math.max((def.min or 0) + 1, def.max or 1)
		end
		local step = def.step and def.step > 0 and def.step or nil
		def.step = step
		def.fineStep = step or def.bigStep or (def.max - def.min) / 100
		local dragStep = def.bigStep or step or def.fineStep

		self:SetWidth(def.width)
		SetupTopLabel(self.label, def)
		steppers:SetWidth(math.max(80, def.width - EDIT_WIDTH - 16))

		self.updating = true
		slider:SetMinMaxValues(def.min, def.max)
		slider:SetValueStep(dragStep)
		self.updating = false

		if def.disabled then slider:Disable() else slider:Enable() end
		local thumb = slider:GetThumbTexture()
		if thumb then thumb:SetAlpha(def.disabled and 0.5 or 1) end
		if def.disabled then self.edit:Disable() else self.edit:Enable() end
		self.edit:SetTextColor(def.disabled and 0.5 or 1, def.disabled and 0.5 or 1, def.disabled and 0.5 or 1)

		self:ShowValue(self:CurrentValue())
	end
	return frame
end

factories.select = function(parent)
	local frame = CreateFrame("Frame", nil, parent)
	frame.label = CreateTopLabel(frame)
	frame.dropdown = CreateFrame("DropdownButton", nil, frame, "WowStyle1DropdownTemplate")
	frame.dropdown:SetPoint("TOPLEFT", 0, -UI.LABEL_HEIGHT)
	function frame:Setup(def)
		self.def = def
		self:SetWidth(def.width)
		SetupTopLabel(self.label, def)
		self.dropdown:SetWidth(math.min(def.width, 400))
		local dropdownHeight = self.dropdown:GetHeight()
		self:SetHeight(UI.LABEL_HEIGHT + dropdownHeight)
		self.center = UI.LABEL_HEIGHT + dropdownHeight / 2
		local keys = def.sorting
		if not keys then
			keys = {}
			for key in pairs(def.values) do table.insert(keys, key) end
			table.sort(keys, function(a, b) return tostring(def.values[a]) < tostring(def.values[b]) end)
		end
		self.dropdown:SetupMenu(function(_, root)
			for _, key in ipairs(keys) do
				if def.values[key] ~= nil then
					root:CreateRadio(tostring(def.values[key]),
						function() return def.get() == key end,
						function() def.set(key) end)
				end
			end
		end)
		local current = def.get()
		if current == nil or def.values[current] == nil then
			self.dropdown:SetDefaultText(def.placeholder or "-")
		end
		self.dropdown:SetEnabled(not def.disabled)
		self.dropdown:SetScript("OnEnter", function(dropdown) ShowTooltip(dropdown, def.label, def.desc) end)
		self.dropdown:SetScript("OnLeave", GameTooltip_Hide)
	end
	return frame
end

factories.input = function(parent)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetHeight(UI.LABEL_HEIGHT + 24)
	frame.center = UI.LABEL_HEIGHT + 12
	frame.label = CreateTopLabel(frame)
	frame.edit = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
	frame.edit:SetPoint("TOPLEFT", 6, -(UI.LABEL_HEIGHT + 1))
	frame.edit:SetHeight(22)
	frame.edit:SetAutoFocus(false)
	function frame:Setup(def)
		self.def = def
		self:SetWidth(def.width)
		SetupTopLabel(self.label, def)
		self.edit:SetWidth(math.max(40, def.width - 12))
		self.edit:SetText(def.get() or "")
		if def.disabled then self.edit:Disable() else self.edit:Enable() end
		self.edit:SetScript("OnEnterPressed", function(edit)
			edit:ClearFocus()
			def.set(edit:GetText())
		end)
		self.edit:SetScript("OnEscapePressed", function(edit)
			edit:SetText(def.get() or "")
			edit:ClearFocus()
		end)
		self.edit:SetScript("OnEnter", function(edit) ShowTooltip(edit, def.label, def.desc) end)
		self.edit:SetScript("OnLeave", GameTooltip_Hide)
	end
	return frame
end

-- Knopf; Breite nach Beschriftung (das Optionsfenster kann sie danach mit SetWidth ändern)
factories.execute = function(parent)
	local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	button:SetHeight(24)
	button.center = 12
	function button:Setup(def)
		self:SetText(def.label)
		self:SetWidth(math.max(UI.BUTTON_MIN_WIDTH, self:GetFontString():GetStringWidth() + 36))
		self:SetEnabled(not def.disabled)
		self:SetScript("OnClick", function() def.func() end)
		self:SetScript("OnEnter", function(b) ShowTooltip(b, def.label, def.desc) end)
		self:SetScript("OnLeave", GameTooltip_Hide)
	end
	return button
end

-- Bausteine anfordern: UI:Widget("toggle", parent, def)
function UI:Widget(kind, parent, def)
	local widget = Acquire(kind, parent)
	widget:Setup(def)
	return widget
end

-- Sicherheitsabfrage im Blizzard-Stil
StaticPopupDialogs["RETAILUI_CONFIRM"] = {
	text = "%s",
	button1 = YES,
	button2 = NO,
	OnAccept = function(_, data) if data and data.func then data.func() end end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	preferredIndex = 3,
}

function UI:Confirm(text, func)
	StaticPopup_Show("RETAILUI_CONFIRM", text, nil, { func = func })
end
