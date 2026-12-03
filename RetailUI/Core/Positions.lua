local _, ns = ...
local RUI = ns.RUI
local L = RUI.L

--[[
	Positionen der eigenen UI-Elemente der Suite.

	Ein Modul meldet jedes Element einmal an (nachdem der Frame erstellt ist):

		RUI.Positions:Register("Bars.cast", frame,
			function() return Bars.db.profile.cast.position end, -- Tabelle im aktiven Profil
			{ point = "BOTTOM", x = 0, y = 190 },                  -- Standardposition
			{
				label = L["Cast bar"],                             -- Name im Edit Mode
				scale = {                                          -- optional: Regler im Edit Mode
					get = function() return ... end, set = function(value) ... end,
					min = 0.5, max = 2, step = 0.05, default = 1,
				},
			})

	Danach setzt RUI.Positions:Apply(key) die gespeicherte Position (z. B. nach einem
	Profilwechsel), und RUI.Positions:GetOptionsArgs(key) liefert AceConfig-Einträge für die
	Optionen: Ankerpunkt, X- und Y-Regler, „Position zurücksetzen“.

	Gespeichert wird { point, x, y } relativ zu UIParent (Ankerpunkt des Elements = Ankerpunkt
	am Bildschirm), x/y in der Skalierung des Elements. Die Tabelle liegt in der AceDB der Suite
	(RetailUIDB), daher nimmt auch die Admin-Voreinstellung die Positionen mit.

	Dieselbe Tabelle bedienen die Regler im Optionsfenster und der Edit Mode (über LibEditMode:
	Ziehen, Koordinaten-Dialog, „Position zurücksetzen“, Skalierung). Edit-Mode-Layouts werden
	bewusst ignoriert: Es gibt eine Position pro Suite-Profil, egal welches Layout aktiv ist.

	Die getter-Funktion statt einer festen Tabelle ist nötig, weil AceDB beim Profilwechsel
	eine andere Profiltabelle liefert.

	label darf auch eine Funktion sein (z. B. umbenennbare Blöcke): Dann bekommt LibEditMode
	keinen festen Namen, sondern liest frame.editModeName, das Positions aus der Funktion
	setzt (beim Anmelden, bei RefreshLabel(key) und bevor die Auswahl im Edit Mode erscheint).

	Besitzer (Blöcke, RetailUI_Blocks): Positions:SetOwner(key, owner) übergibt die
	Positionierung eines Elements an einen anderen Teil der Suite.
		owner = { Apply = function(key) ... end, label = "Name" oder function() return ... end }
	Solange ein Besitzer gesetzt ist,
	- ruft Apply(key) statt der eigenen Verankerung owner.Apply(key) auf (die Module rufen
	  Apply nach SetScale usw. weiter wie gewohnt auf, der Besitzer ordnet dann neu an),
	- bleibt die Auswahl des Elements im Edit Mode verborgen (nicht einzeln verschiebbar;
	  außer mit keepSelection, siehe unten),
	- sind die Regler aus GetOptionsArgs gesperrt, mit dem Hinweis „Positioniert durch <label>“.
	SetOwner(key, nil) gibt das Element frei und setzt es wieder auf seine gespeicherte Position.
	Die gespeicherte Position bleibt dabei unberührt.

	Optional im owner (Block, der an einen anderen Frame gehängt ist):
		keepSelection = true                 -- Auswahl im Edit Mode bleibt sichtbar (Dialog)
		OnMoved = function(key, point, x, y) -- statt Speichern nach dem Ziehen/Koordinaten-Dialog
	LibEditMode hat den Frame dann schon an UIParent verankert; OnMoved rechnet die neue Stelle
	selbst um und verankert neu (Apply). Positions:GetCurrentOffsets(key, point) liefert den
	Versatz, mit dem das Element an seiner jetzigen Stelle bliebe (z. B. beim Lösen).

	Nach jedem Register wird die Nachricht RUI.MSG_POSITION_REGISTERED (key, frame) gesendet,
	damit z. B. Blöcke später angemeldete Elemente übernehmen können.
]]

local Positions = {}
RUI.Positions = Positions

-- Nachricht an die Module, wenn der Edit Mode betreten (true) oder verlassen (false) wird
RUI.MSG_EDIT_MODE = "RETAILUI_EDIT_MODE"
-- Nachricht nach jeder Anmeldung eines Elements: (key, frame)
RUI.MSG_POSITION_REGISTERED = "RETAILUI_POSITION_REGISTERED"

-- Fehlt die Bibliothek (z. B. Libs nicht geholt), bleiben die Regler in den Optionen.
local LEM = LibStub("LibEditMode", true)

local OPTIONS_APP = "RetailUI" -- appName des Optionsfensters (RetailUI_Options)

local POINTS = {
	"TOPLEFT", "TOP", "TOPRIGHT",
	"LEFT", "CENTER", "RIGHT",
	"BOTTOMLEFT", "BOTTOM", "BOTTOMRIGHT",
}

local POINT_NAMES = {
	TOPLEFT = L["Top left"],
	TOP = L["Top"],
	TOPRIGHT = L["Top right"],
	LEFT = L["Left"],
	CENTER = L["Center"],
	RIGHT = L["Right"],
	BOTTOMLEFT = L["Bottom left"],
	BOTTOM = L["Bottom"],
	BOTTOMRIGHT = L["Bottom right"],
}

local elements = {} -- [key] = { frame, getPosition, default, label, scale, owner }
local pending = {}  -- [key] = true: im Kampf aufgeschoben

local function Round(value)
	return math.floor(value + 0.5)
end

-- Lage eines Ankerpunkts je Achse: -1 links/unten, 0 Mitte, 1 rechts/oben
local function PointSides(point)
	local horizontal = point:find("LEFT") and -1 or (point:find("RIGHT") and 1 or 0)
	local vertical = point:find("BOTTOM") and -1 or (point:find("TOP") and 1 or 0)
	return horizontal, vertical
end

local function Pick(low, high, side)
	if side < 0 then return low end
	if side > 0 then return high end
	return (low + high) / 2
end

-- Verhältnis der Skalierung des Elements zu UIParent (x/y sind in Einheiten des Elements)
local function ScaleRatio(frame)
	return frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
end

-- Versatz, den frame mit diesem Ankerpunkt bräuchte, um an seiner jetzigen Stelle zu bleiben
local function OffsetsFor(frame, point)
	local left, right, top, bottom = frame:GetLeft(), frame:GetRight(), frame:GetTop(), frame:GetBottom()
	if not (left and right and top and bottom) then return nil end
	local ratio = ScaleRatio(frame)
	local width, height = UIParent:GetWidth() / ratio, UIParent:GetHeight() / ratio
	local horizontal, vertical = PointSides(point)
	local x = Pick(left, right, horizontal) - Pick(0, width, horizontal)
	local y = Pick(bottom, top, vertical) - Pick(0, height, vertical)
	return Round(x), Round(y)
end

-- Geschützte Frames dürfen im Kampf nicht verankert werden (unsere sind es nicht, aber sicher ist sicher)
local function CanPosition(frame)
	return not (InCombatLockdown() and frame:IsProtected())
end

local regenFrame = CreateFrame("Frame")
regenFrame:SetScript("OnEvent", function(self)
	self:UnregisterEvent("PLAYER_REGEN_ENABLED")
	local keys = {}
	for key in pairs(pending) do table.insert(keys, key) end
	wipe(pending)
	for _, key in ipairs(keys) do Positions:Apply(key) end
end)

-- Offenes Optionsfenster neu zeichnen (z. B. nach dem Ziehen im Edit Mode)
local function NotifyOptions()
	if RUI.UI and RUI.UI.RefreshConfig then
		RUI.UI:RefreshConfig(OPTIONS_APP)
	end
end

-- Offenen Edit-Mode-Dialog des Elements auffrischen, wenn die Optionen die Position ändern.
-- Nicht bei Änderungen aus dem Edit Mode selbst: Der Dialog baut dabei seine Regler neu auf.
local function RefreshEditModeDialog(frame)
	if LEM and LEM:IsInEditMode() then
		LEM:RefreshFrameSettings(frame)
	end
end

-- Alte Positionen mit eigenem relativePoint (früheres Verschieben per Griff) umrechnen
local function Migrate(frame, position)
	local relativePoint = position.relativePoint
	if relativePoint == nil then return end
	if relativePoint ~= position.point then
		frame:ClearAllPoints()
		frame:SetPoint(position.point, UIParent, relativePoint, position.x, position.y)
		local x, y = OffsetsFor(frame, position.point)
		if x then position.x, position.y = x, y end
	end
	position.relativePoint = nil
end

-- Anzeigename eines Elements (label darf eine Funktion sein)
local function ResolveLabel(element)
	local label = element.label
	if type(label) == "function" then
		local ok, result = pcall(label)
		label = ok and result or nil
	end
	if type(label) ~= "string" or label == "" then
		label = element.frame:GetName() or element.key
	end
	return label
end

-- Name des Besitzers für den Hinweis in den Optionen
local function OwnerLabel(owner)
	local label = owner and owner.label
	if type(label) == "function" then
		local ok, result = pcall(label)
		label = ok and result or nil
	end
	return type(label) == "string" and label or "?"
end

-- Verbirgt dieser Besitzer die Auswahl im Edit Mode? (nicht mit keepSelection)
local function HidesSelection(owner)
	return owner ~= nil and not owner.keepSelection
end

-- Auswahl im Edit Mode an den Besitz anpassen: mit Besitzer verborgen, sonst wie gewohnt.
-- previous: alter Besitzer (nur wenn er die Auswahl verborgen hat, wird sie wieder gezeigt;
-- eine sichtbare, evtl. gerade gewählte Auswahl bleibt unangetastet)
local function UpdateSelection(element, previous)
	local selection = LEM and LEM.frameSelections and LEM.frameSelections[element.frame]
	if not selection then return end
	if HidesSelection(element.owner) then
		if selection.isSelected then
			-- Offenen Dialog des Elements schließen (öffentlicher Weg aller Edit-Mode-Addons)
			EventRegistry:TriggerEvent("EditModeExternal.hideDialog")
		end
		selection:Hide()
	elseif HidesSelection(previous) and LEM:IsInEditMode() and selection.ShowHighlighted then
		selection:ShowHighlighted()
	end
end

-- --- Schnittstelle ----------------------------------------------------------------

function Positions:IsRegistered(key)
	return elements[key] ~= nil
end

function Positions:IsEditing()
	return LEM ~= nil and LEM:IsInEditMode()
end

-- Gespeicherte Position (mit Standardwerten aufgefüllt)
function Positions:Get(key)
	local element = elements[key]
	local position = element.getPosition()
	return position.point or element.default.point, position.x or element.default.x, position.y or element.default.y
end

-- Setzt das Element auf seine gespeicherte Position. Hat es einen Besitzer, ordnet
-- stattdessen dieser an (siehe Kopfkommentar).
function Positions:Apply(key)
	local element = elements[key]
	if not element then return end
	if element.owner then
		element.owner.Apply(key)
		return
	end
	local frame = element.frame
	if not CanPosition(frame) then
		pending[key] = true
		regenFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
		return
	end
	Migrate(frame, element.getPosition())
	local point, x, y = self:Get(key)
	frame:ClearAllPoints()
	frame:SetPoint(point, UIParent, point, x, y)
end

-- Speichert eine neue Position und wendet sie an
function Positions:Set(key, point, x, y)
	local element = elements[key]
	if not element then return end
	local position = element.getPosition()
	position.point, position.x, position.y = point, Round(x), Round(y)
	position.relativePoint = nil
	self:Apply(key)
end

function Positions:Reset(key)
	local element = elements[key]
	if not element then return end
	self:Set(key, element.default.point, element.default.x, element.default.y)
end

-- Übergibt die Positionierung an einen Besitzer oder gibt sie mit owner = nil zurück
-- (siehe Kopfkommentar). Der Besitzer ordnet nach dem Übernehmen selbst an; beim Freigeben
-- kommt das Element sofort (bzw. nach dem Kampf) auf seine gespeicherte Position.
-- Rückgabe: false, wenn das Element nicht angemeldet ist.
function Positions:SetOwner(key, owner)
	local element = elements[key]
	if not element then return false end
	if element.owner == owner then return true end
	local previous = element.owner
	element.owner = owner
	UpdateSelection(element, previous)
	if not owner then
		self:Apply(key)
	end
	NotifyOptions()
	return true
end

function Positions:GetOwner(key)
	local element = elements[key]
	return element and element.owner
end

-- Versatz zu UIParent, mit dem das Element mit diesem Ankerpunkt an seiner jetzigen Stelle
-- bliebe (in Einheiten des Elements). nil, wenn es gerade keine Lage hat.
function Positions:GetCurrentOffsets(key, point)
	local element = elements[key]
	if not element then return nil end
	return OffsetsFor(element.frame, point or (self:Get(key)))
end

-- Schlüssel eines angemeldeten Frames (oder nil)
function Positions:FindKey(frame)
	if not frame then return nil end
	for key, element in pairs(elements) do
		if element.frame == frame then return key end
	end
end

function Positions:GetFrame(key)
	local element = elements[key]
	return element and element.frame
end

-- Anzeigename (wie im Edit Mode)
function Positions:GetLabel(key)
	local element = elements[key]
	return element and ResolveLabel(element)
end

-- Einstellung für die Skalierung ({ get, set, min, max, step, default }) oder nil
function Positions:GetScaleSetting(key)
	local element = elements[key]
	return element and element.scale
end

-- Name im Edit Mode neu aus der label-Funktion lesen (z. B. nach dem Umbenennen)
function Positions:RefreshLabel(key)
	local element = elements[key]
	if not element or type(element.label) ~= "function" then return end
	element.frame.editModeName = ResolveLabel(element)
	local selection = LEM and LEM.frameSelections and LEM.frameSelections[element.frame]
	if selection and selection:IsShown() and selection.ShowHighlighted and not selection.isSelected then
		selection:ShowHighlighted() -- zeichnet die Beschriftung neu
	end
	RefreshEditModeDialog(element.frame)
end

-- Alle angemeldeten Elemente, nach Schlüssel sortiert: for key, frame, label in IterateElements()
function Positions:IterateElements()
	local keys = {}
	for key in pairs(elements) do table.insert(keys, key) end
	table.sort(keys)
	local index = 0
	return function()
		index = index + 1
		local key = keys[index]
		if key == nil then return nil end
		local element = elements[key]
		return key, element.frame, ResolveLabel(element)
	end
end

-- Meldet ein Element an. getPosition: Funktion, die die Positionstabelle im aktiven Profil
-- liefert (oder direkt die Tabelle, wenn sie sich nie ändert). default: { point, x, y }.
-- extra (optional): { label = Name im Edit Mode (Text oder Funktion),
--                     scale = { get, set, min, max, step, default } }
function Positions:Register(key, frame, getPosition, default, extra)
	if elements[key] then return end
	extra = extra or {}
	if type(getPosition) == "table" then
		local tbl = getPosition
		getPosition = function() return tbl end
	end
	local element = {
		key = key,
		frame = frame,
		getPosition = getPosition,
		default = { point = default.point, x = default.x, y = default.y },
		label = extra.label or frame:GetName() or key,
		scale = extra.scale,
	}
	elements[key] = element
	frame:SetClampedToScreen(true)
	self:Apply(key)

	if LEM then
		self:RegisterEditMode(key, element)
	end

	RUI:SendMessage(RUI.MSG_POSITION_REGISTERED, key, frame)
end

-- Edit-Mode-Anbindung eines frisch angemeldeten Elements (nur mit LibEditMode)
function Positions:RegisterEditMode(key, element)
	local frame = element.frame

	-- Feste Namen bekommt LibEditMode direkt; bei einer Funktion liest es frame.editModeName
	local name = element.label
	if type(name) == "function" then
		name = nil
		frame.editModeName = ResolveLabel(element)
	end

	-- Ziehen im Edit Mode: LibEditMode hat den Frame schon neu verankert, wir speichern nur
	-- (gerundet) in dieselbe Tabelle, die auch die Regler benutzen. Layout-Name wird ignoriert.
	-- Ein Besitzer mit OnMoved (angehängter Block) rechnet die neue Stelle selbst um.
	LEM:AddFrame(frame, function(_, _, point, x, y)
		if frame:IsMovable() then
			frame:SetUserPlaced(false) -- Position speichern wir selbst, nicht Blizzards Layout-Cache
		end
		local owner = element.owner
		if owner and type(owner.OnMoved) == "function" then
			owner.OnMoved(key, point, x, y)
		else
			Positions:Set(key, point, x, y)
		end
		NotifyOptions()
	end, CopyTable(element.default), name)

	-- LibEditMode kennt kein Abmelden oder Sperren: Elemente mit Besitzer verstecken ihre
	-- Auswahl, sobald sie erscheint (beim Betreten des Edit Mode, nach einem Systemwechsel ...)
	local selection = LEM.frameSelections and LEM.frameSelections[frame]
	if selection then
		selection:HookScript("OnShow", function(shown)
			if HidesSelection(element.owner) then
				shown:Hide()
			elseif type(element.label) == "function" then
				frame.editModeName = ResolveLabel(element)
			end
		end)
	end

	local scale = element.scale
	if scale then
		LEM:AddFrameSettings(frame, {
			{
				kind = LEM.SettingType.Slider,
				name = L["Scale"],
				default = scale.default or 1,
				get = function() return scale.get() end,
				set = function(_, value)
					scale.set(value)
					NotifyOptions()
				end,
				minValue = scale.min or 0.5,
				maxValue = scale.max or 2,
				valueStep = scale.step or 0.05,
				formatter = function(value) return ("%d %%"):format(Round(value * 100)) end,
			},
		})
	end
end

-- AceConfig-Einträge für die Position eines Elements. Leer, solange es nicht angemeldet ist.
-- order: erste Reihenfolge-Nummer, disabled: optional (Funktion oder Wert wie bei AceConfig)
-- Belegt order bis order + 3, im Raster: [Ankerpunkt][Zurücksetzen] / [Horizontal][Vertikal]
function Positions:GetOptionsArgs(key, order, disabled)
	local element = elements[key]
	if not element then return {} end
	order = order or 1
	local frame = element.frame

	-- Reglerbereich aus der Bildschirmgröße (in Einheiten des Elements), je nach Ankerpunkt:
	-- links verankert 0 bis Breite, rechts -Breite bis 0, mittig ±Breite/2
	local point = self:Get(key)
	local ratio = ScaleRatio(frame)
	local width = math.ceil(UIParent:GetWidth() / ratio)
	local height = math.ceil(UIParent:GetHeight() / ratio)
	local horizontal, vertical = PointSides(point)
	local function Range(size, side)
		if side < 0 then return 0, size end
		if side > 0 then return -size, 0 end
		local half = math.ceil(size / 2)
		return -half, half
	end
	local minX, maxX = Range(width, horizontal)
	local minY, maxY = Range(height, vertical)

	-- Mit Besitzer (z. B. Block) gesperrt, sonst wie vom Aufrufer gewünscht
	local callerDisabled = disabled
	disabled = function(info)
		if element.owner then return true end
		if type(callerDisabled) == "function" then return callerDisabled(info) end
		-- Methodenname am handler (wie bei AceConfig)
		if type(callerDisabled) == "string" and info and info.handler
			and type(info.handler[callerDisabled]) == "function" then
			return info.handler[callerDisabled](info.handler, info)
		end
		return callerDisabled
	end

	return {
		owned = {
			type = "description",
			order = order - 0.5,
			name = function()
				return "|cffff8800" .. L["Positioned by %s."]:format(OwnerLabel(element.owner)) .. "|r"
			end,
			hidden = function() return not element.owner end,
		},
		point = {
			type = "select",
			order = order,
			name = L["Anchor point"],
			desc = L["Point of the screen the element is anchored to. Changing it keeps the element in place."],
			values = POINT_NAMES,
			sorting = POINTS,
			disabled = disabled,
			get = function() return (Positions:Get(key)) end,
			set = function(_, value)
				local x, y = OffsetsFor(frame, value)
				Positions:Set(key, value, x or 0, y or 0)
				RefreshEditModeDialog(frame)
			end,
		},
		x = {
			type = "range",
			order = order + 2,
			name = L["Horizontal position"],
			min = minX, max = maxX, step = 1, bigStep = 5,
			disabled = disabled,
			get = function() return (select(2, Positions:Get(key))) end,
			set = function(_, value)
				local currentPoint, _, y = Positions:Get(key)
				Positions:Set(key, currentPoint, value, y)
				RefreshEditModeDialog(frame)
			end,
		},
		y = {
			type = "range",
			order = order + 3,
			name = L["Vertical position"],
			min = minY, max = maxY, step = 1, bigStep = 5,
			disabled = disabled,
			get = function() return select(3, Positions:Get(key)) end,
			set = function(_, value)
				local currentPoint, x = Positions:Get(key)
				Positions:Set(key, currentPoint, x, value)
				RefreshEditModeDialog(frame)
			end,
		},
		reset = {
			type = "execute",
			order = order + 1,
			name = L["Reset position"],
			disabled = disabled,
			func = function()
				Positions:Reset(key)
				RefreshEditModeDialog(frame)
			end,
		},
	}
end

-- --- Edit Mode --------------------------------------------------------------------

if LEM then
	LEM:RegisterCallback("enter", function()
		RUI:SendMessage(RUI.MSG_EDIT_MODE, true)
	end)
	LEM:RegisterCallback("exit", function()
		RUI:SendMessage(RUI.MSG_EDIT_MODE, false)
	end)
end
