local _, ns = ...
local RUI = ns.RUI
local UI = RUI.UI

--[[
	Zeichnet Optionstabellen im AceConfig-Format mit den Blizzard-Stil-Bausteinen.

	So bleiben die GetOptions()-Funktionen der Module unverändert (auch AceDBOptions für die
	Profilverwaltung funktioniert), nur die Darstellung ist eigen:
	- Gruppen der obersten Ebene werden Einträge in der Seitenleiste,
	  nicht-eingebettete Untergruppen eingerückte Unterpunkte.
	- inline-Gruppen werden auf der Seite als Abschnitt mit Überschrift gezeichnet.
	- Unterstützte Typen: group, header, description, toggle, range, select, input, execute.
	- get/set/func/values/hidden/disabled/validate/confirm dürfen Funktionen oder Methodennamen
	  (handler) sein, und erben wie bei AceConfig von übergeordneten Gruppen.

	Aufteilung einer Seite (Fließlayout im Raster):
	- Eine Seite bzw. ein Abschnitt hat zwei Spalten (Breite aus dem verfügbaren Platz), jede
	  Spalte zwei Plätze. Einträge stehen in ihrer order-Reihenfolge von links nach rechts und
	  brechen um, wenn die Zeile voll ist; versteckte Einträge lassen keine Lücke.
	- width wie bei AceConfig: "full" eigene Zeile, "double" zwei Spalten, "normal" eine Spalte,
	  "half" halbe Spalte, Zahl = Vielfaches der AceConfig-Grundbreite (1 = eine Spalte).
	- Ohne width: Überschrift, Beschreibung, mehrzeilige Eingabe und Abschnitt eigene Zeile;
	  Häkchen eine halbe Spalte (bei langer Beschriftung eine Spalte oder die ganze Zeile);
	  Auswahl, Eingabe und Regler eine Spalte; Knöpfe so breit wie ihre Beschriftung,
	  aufeinanderfolgende Knöpfe stehen nebeneinander.
	- Die Einträge einer Zeile werden an der Mitte ihrer Bedienelemente ausgerichtet (ein Knopf
	  neben einer Auswahl steht auf Höhe der Auswahl, nicht ihrer Beschriftung).

		RUI.UI:OpenConfig("RetailUI", "Retail UI", function() return optionsTable end, ...)
]]

local windows = {} -- [appName] = Fenster

local INHERITED = { "handler", "get", "set", "disabled", "func", "validate", "confirm" }

-- Raster
local GAP = 24          -- Abstand zwischen Spalten und Plätzen
local BUTTON_GAP = 8    -- Abstand zwischen nebeneinanderliegenden Knöpfen
local ROW_GAP = 8       -- Abstand zwischen zwei Zeilen
local HEADER_GAP = 6    -- Abstand unter einer Überschrift
local SECTION_GAP = 18  -- Abstand vor einer Überschrift und nach einem Abschnitt
local INDENT = 12       -- Einrückung je Abschnittsebene
local MIN_COLUMN = 200  -- schmaler als zwei solche Spalten: nur eine Spalte
local RIGHT_MARGIN = 8  -- Abstand zur Bildlaufleiste

local WIDGET_KINDS = {
	header = true, description = true, toggle = true, range = true,
	select = true, input = true, execute = true,
}

local function SortedArgs(args)
	local list = {}
	for key, option in pairs(args or {}) do
		table.insert(list, { key = key, option = option })
	end
	table.sort(list, function(a, b)
		local oa, ob = a.option.order or 100, b.option.order or 100
		if oa ~= ob then return oa < ob end
		return tostring(a.key) < tostring(b.key)
	end)
	return list
end

-- info-Tabelle wie AceConfig sie an get/set übergibt
local function MakeInfo(window, path, option, inherited)
	local info = {}
	for i, key in ipairs(path) do info[i] = key end
	info.options = window.root
	info.option = option
	info.arg = option.arg
	info.handler = option.handler or inherited.handler
	info.type = option.type
	info.uiType = "dialog"
	info.uiName = window.appName
	info.appName = window.appName
	return info
end

local function Resolve(value, info, ...)
	if type(value) == "function" then
		return value(info, ...)
	elseif type(value) == "string" and info.handler and type(info.handler[value]) == "function" then
		return info.handler[value](info.handler, info, ...)
	end
	return value
end

-- Wert eines Feldes, mit Vererbung (für get/set/disabled ...)
local function Field(option, inherited, key)
	local value = option[key]
	if value == nil then value = inherited[key] end
	return value
end

local function Text(value, info)
	if type(value) == "function" then return value(info) end
	return value
end

local function IsHidden(option, info)
	return (Resolve(option.hidden, info) or Resolve(option.guiHidden, info) or Resolve(option.dialogHidden, info))
		and true or false
end

local function IsDisabled(option, inherited, info)
	return (Resolve(Field(option, inherited, "disabled"), info) or inherited.parentDisabled) and true or false
end

local function Inherit(inherited, option, info)
	local result = {}
	for _, key in ipairs(INHERITED) do
		result[key] = option[key]
		if result[key] == nil then result[key] = inherited[key] end
	end
	result.parentDisabled = inherited.parentDisabled or (info and Resolve(option.disabled, info) and true)
	return result
end

-- --- Seitenleiste ----------------------------------------------------------------

-- Liste der Navigationspunkte: { path = {...}, label, level }
local function CollectNav(window)
	local list = {}
	local function walk(group, path, inherited, level)
		for _, entry in ipairs(SortedArgs(group.args)) do
			local option = entry.option
			if option.type == "group" and not option.inline then
				local childPath = { unpack(path) }
				table.insert(childPath, entry.key)
				local info = MakeInfo(window, childPath, option, inherited)
				if not IsHidden(option, info) then
					table.insert(list, { path = childPath, label = Text(option.name, info), level = level })
					if level < 2 then
						walk(option, childPath, Inherit(inherited, option, info), level + 1)
					end
				end
			end
		end
	end
	walk(window.root, {}, Inherit({}, window.root), 1)
	return list
end

local function PathKey(path)
	return table.concat(path, "\001")
end

-- --- Änderungen --------------------------------------------------------------------

local function Refresh(window) window:Render() end

-- Neu zeichnen, aber nicht während ein Regler gezogen wird
local function RequestRefresh(window)
	if window.refreshPending then return end
	window.refreshPending = true
	local function try()
		if IsMouseButtonDown("LeftButton") then
			C_Timer.After(0.1, try)
			return
		end
		window.refreshPending = false
		if window:IsShown() then window:Render() end
	end
	C_Timer.After(0, try)
end

-- confirm wie bei AceConfig: true, Text oder Funktion (bekommt bei Werten auch den neuen Wert)
local function RunWithConfirm(window, option, inherited, info, func, ...)
	local confirm = Field(option, inherited, "confirm")
	if confirm then
		local text = option.confirmText
		if type(confirm) == "function" or type(confirm) == "string" then
			local result = Resolve(confirm, info, ...)
			if type(result) == "string" then text = result elseif not result then func() return end
		end
		UI:Confirm(text or RUI.L["Are you sure?"], func)
		-- Solange die Abfrage offen ist, zeigt die Seite weiter den alten Wert
		if select("#", ...) > 0 then RequestRefresh(window) end
	else
		func()
	end
end

-- Neuen Wert eines Eintrags setzen: erst validate (wie AceConfigDialog: true oder ein Wert, der
-- kein Text ist, heißt gültig), bei Einzeländerungen dann confirm, zuletzt set.
-- after läuft nach dem Setzen (z. B. Neuzeichnen).
local function Commit(window, option, inherited, info, value, withConfirm, after)
	local validate = Field(option, inherited, "validate")
	if validate then
		local result = Resolve(validate, info, value)
		if not result or type(result) == "string" then
			local message = type(result) == "string" and result or option.usage
			if message and message ~= "" then RUI:Print(message) end
			RequestRefresh(window) -- Anzeige auf den gespeicherten Wert zurücksetzen
			return
		end
	end
	local function apply()
		Resolve(Field(option, inherited, "set"), info, value)
		if after then after() end
	end
	if withConfirm then
		RunWithConfirm(window, option, inherited, info, apply, value)
	else
		apply()
	end
end

-- --- Raster ------------------------------------------------------------------------
-- Ein Raster beschreibt die Fläche einer Seite oder eines Abschnitts. Plätze sind halbe
-- Spalten; grid.row sammelt die Einträge der aktuellen Zeile, bis sie voll ist.

local function NewGrid(left, width)
	local columns = width >= 2 * MIN_COLUMN + GAP and 2 or 1
	local column = (width - GAP * (columns - 1)) / columns
	local half = (column - GAP) / 2
	return {
		left = left,
		width = width,
		columns = columns,
		column = column,
		half = half,
		pitch = half + GAP,
		slots = columns * 2,
	}
end

local function SlotWidth(grid, slots)
	return slots * grid.half + (slots - 1) * GAP
end

-- Zeile abschließen: Einträge an der Mitte ihrer Bedienelemente ausrichten und setzen
local function FlushRow(state, grid)
	local row = grid.row
	grid.row = nil
	if not row or #row.items == 0 then return end

	local isHeader = false
	local center = 0
	for _, item in ipairs(row.items) do
		center = math.max(center, item.center)
		if item.isHeader then isHeader = true end
	end

	if state.last == "header" then
		state.y = state.y - HEADER_GAP
	elseif state.last and (isHeader or state.last == "section") then
		state.y = state.y - SECTION_GAP
	elseif state.last then
		state.y = state.y - ROW_GAP
	end

	local height = 0
	for _, item in ipairs(row.items) do
		local offset = center - item.center
		item.widget:SetPoint("TOPLEFT", state.page, "TOPLEFT", grid.left + item.x, state.y - offset)
		height = math.max(height, offset + item.height)
	end
	state.y = state.y - height
	state.last = isHeader and "header" or "row"
end

-- Eintrag in die aktuelle Zeile setzen, bei Bedarf in eine neue Zeile umbrechen.
-- item.slots: am Raster ausrichten (ab einer Spalte Breite an Spaltenanfängen);
-- ohne slots (Knöpfe in Beschriftungsbreite) direkt hinter den vorigen Eintrag.
local function PlaceItem(state, grid, item)
	local row = grid.row
	if not row then
		row = { items = {}, x = 0 }
		grid.row = row
	end
	local x = row.x
	if item.slots then
		local index = math.ceil(x / grid.pitch - 0.01)
		if item.slots >= 2 and index % 2 == 1 then index = index + 1 end
		x = index * grid.pitch
	end
	if #row.items > 0 and x + item.width > grid.width + 0.5 then
		FlushRow(state, grid)
		row = { items = {}, x = 0 }
		grid.row = row
		x = 0
	end
	item.x = x
	table.insert(row.items, item)
	row.x = x + item.width + (item.slots and GAP or BUTTON_GAP)
end

-- Breite eines Eintrags in Plätzen; nil = Knopf in Breite seiner Beschriftung
local function Slots(option, grid, label)
	local kind = option.type
	if kind == "header" then return grid.slots end
	local width = option.width
	if width == "full" then return grid.slots end
	if width == "double" then return math.min(4, grid.slots) end
	if width == "half" then return 1 end
	if type(width) == "number" then
		-- AceConfig-Grundbreite 1 = "normal" = eine Spalte
		return math.max(1, math.min(grid.slots, math.floor(width * 2 + 0.5)))
	end
	if width ~= nil then return math.min(2, grid.slots) end -- "normal" (und Unbekanntes wie AceConfigDialog)

	if kind == "description" then return grid.slots end
	if kind == "execute" then return nil end
	if kind == "input" and option.multiline then return grid.slots end
	if kind == "toggle" then
		local needed = UI:MeasureText(label or "", "GameFontHighlight") + UI.TOGGLE_TEXT_OFFSET + 4
		if needed <= grid.half then return 1 end
		if needed <= grid.column then return math.min(2, grid.slots) end
		return grid.slots
	end
	return math.min(2, grid.slots)
end

-- --- Seite zeichnen --------------------------------------------------------------

local function AddControl(window, state, grid, key, option, path, inherited)
	local kind = option.type
	if not WIDGET_KINDS[kind] then return end
	local childPath = { unpack(path) }
	table.insert(childPath, key)
	local info = MakeInfo(window, childPath, option, inherited)
	if IsHidden(option, info) then return end

	local page = window.page
	local label = Text(option.name, info)
	local slots = Slots(option, grid, label)
	local cellWidth = slots and SlotWidth(grid, slots)
	local def = {
		label = label,
		desc = Text(option.desc, info),
		disabled = IsDisabled(option, inherited, info),
		width = cellWidth,
	}
	local get = Field(option, inherited, "get")
	local function Changed() RequestRefresh(window) end
	local widget

	if kind == "header" then
		def.small = true
		widget = UI:Widget("header", page, def)
	elseif kind == "description" then
		local fonts = { medium = "GameFontHighlightMedium", large = "GameFontHighlightLarge" }
		def.fontObject = fonts[option.fontSize] or "GameFontHighlight"
		widget = UI:Widget("description", page, def)
	elseif kind == "toggle" then
		def.get = function() return Resolve(get, info) end
		def.set = function(value)
			Commit(window, option, inherited, info, value and true or false, true, Changed)
		end
		widget = UI:Widget("toggle", page, def)
	elseif kind == "range" then
		def.min, def.max = option.softMin or option.min or 0, option.softMax or option.max or 1
		def.hardMin, def.hardMax = option.min, option.max
		def.step, def.bigStep = option.step, option.bigStep
		def.isPercent = option.isPercent
		def.get = function() return Resolve(get, info) end
		-- discrete: Eingabe im Wertfeld (mit confirm und Neuzeichnen); Ziehen und Pfeile
		-- zeichnen erst beim Loslassen neu (onRelease)
		def.set = function(value, discrete)
			Commit(window, option, inherited, info, value, discrete, discrete and Changed or nil)
		end
		def.onRelease = Changed
		widget = UI:Widget("range", page, def)
	elseif kind == "select" then
		local values = Resolve(option.values, info) or {}
		def.values = values
		def.sorting = type(option.sorting) == "table" and option.sorting or nil
		def.get = function() return Resolve(get, info) end
		def.set = function(value)
			Commit(window, option, inherited, info, value, true, Changed)
		end
		widget = UI:Widget("select", page, def)
	elseif kind == "input" then
		def.get = function() return Resolve(get, info) end
		def.set = function(value)
			Commit(window, option, inherited, info, value, true, Changed)
		end
		widget = UI:Widget("input", page, def)
	elseif kind == "execute" then
		local func = Field(option, inherited, "func")
		def.width = nil
		def.func = function()
			RunWithConfirm(window, option, inherited, info, function()
				Resolve(func, info)
				Changed()
			end)
		end
		widget = UI:Widget("execute", page, def)
		-- Mit width bestimmt die Zelle den Umbruch; der Knopf selbst wird höchstens eine
		-- Spalte breit (außer seine Beschriftung braucht mehr)
		local buttonWidth = widget:GetWidth()
		if cellWidth then
			buttonWidth = math.max(buttonWidth, math.min(cellWidth, grid.column))
		end
		buttonWidth = math.min(buttonWidth, grid.width)
		widget:SetWidth(buttonWidth)
		cellWidth = math.max(cellWidth or 0, buttonWidth)
	end

	PlaceItem(state, grid, {
		widget = widget,
		width = cellWidth,
		slots = slots,
		center = widget.center or widget:GetHeight() / 2,
		height = widget:GetHeight(),
		isHeader = kind == "header",
	})
end

local function RenderGroup(window, state, grid, group, path, inherited)
	for _, entry in ipairs(SortedArgs(group.args)) do
		local option = entry.option
		if option.type == "group" then
			if option.inline then
				local childPath = { unpack(path) }
				table.insert(childPath, entry.key)
				local info = MakeInfo(window, childPath, option, inherited)
				if not IsHidden(option, info) then
					-- Abschnitt: Überschrift als eigene Zeile, darunter ein eigenes Raster
					FlushRow(state, grid)
					local header = UI:Widget("header", window.page, {
						label = Text(option.name, info), small = true, width = grid.width,
					})
					PlaceItem(state, grid, {
						widget = header, width = grid.width, slots = grid.slots,
						center = header.center, height = header:GetHeight(), isHeader = true,
					})
					FlushRow(state, grid)
					local inner = NewGrid(grid.left + INDENT, grid.width - INDENT)
					RenderGroup(window, state, inner, option, childPath, Inherit(inherited, option, info))
					FlushRow(state, inner)
					state.last = "section"
				end
			end
		else
			AddControl(window, state, grid, entry.key, option, path, inherited)
		end
	end
end

-- Gruppe und vererbte Felder zu einem Pfad finden
local function FindGroup(window, path)
	local group, inherited = window.root, Inherit({}, window.root)
	local walked = {}
	for _, key in ipairs(path) do
		local child = group.args and group.args[key]
		if not child or child.type ~= "group" then return nil end
		table.insert(walked, key)
		local info = MakeInfo(window, walked, child, inherited)
		inherited = Inherit(inherited, child, info)
		group = child
	end
	return group, inherited
end

-- Breite des Inhalts aus dem Bildlaufbereich (passt sich an, falls sich das Fenster ändert)
local function ContentWidth(window)
	local width = window.scroll:GetWidth()
	if not width or width < 200 then width = window.pageWidth end
	return math.floor(width)
end

local function Render(window)
	window.root = window.getOptions()
	UI:ReleaseAll(window.page)
	for _, button in ipairs(window.navButtons) do button:Hide() end

	local pageWidth = ContentWidth(window)
	window.page:SetWidth(pageWidth)
	window.renderedWidth = pageWidth

	-- Seitenleiste
	local nav = CollectNav(window)
	local selectedKey = window.selected and PathKey(window.selected)
	local found = false
	for _, item in ipairs(nav) do
		if PathKey(item.path) == selectedKey then found = true end
	end
	if not found and nav[1] then
		window.selected = nav[1].path
		selectedKey = PathKey(window.selected)
	end

	local y = -8
	for index, item in ipairs(nav) do
		local button = window.navButtons[index] or UI:CreateNavButton(window.sidebar)
		window.navButtons[index] = button
		button:ClearAllPoints()
		button:SetPoint("TOPLEFT", window.sidebar, "TOPLEFT", 4, y)
		button:SetPoint("RIGHT", window.sidebar, "RIGHT", -4, 0)
		button:Setup(item.label or "?", item.level, PathKey(item.path) == selectedKey)
		button:SetScript("OnClick", function()
			window.selected = item.path
			window.scroll:SetVerticalScroll(0)
			Refresh(window)
		end)
		button:Show()
		y = y - (item.level > 1 and 20 or 24)
	end

	-- Inhalt der gewählten Seite
	local state = { y = 0, page = window.page }
	local group, inherited = FindGroup(window, window.selected or {})
	if group then
		local info = MakeInfo(window, window.selected, group, inherited)
		local title = UI:Widget("header", window.page, { label = Text(group.name, info), width = pageWidth })
		title:SetPoint("TOPLEFT", window.page, "TOPLEFT", 0, 0)
		state.y = -title:GetHeight()
		state.last = "header"
		if group.desc then
			local desc = UI:Widget("description", window.page, {
				label = Text(group.desc, info), width = pageWidth - RIGHT_MARGIN, fontObject = "GameFontHighlightSmall",
			})
			desc:SetPoint("TOPLEFT", window.page, "TOPLEFT", 0, state.y - 6)
			state.y = state.y - 6 - desc:GetHeight()
			state.last = "row"
		end
		local grid = NewGrid(0, pageWidth - RIGHT_MARGIN)
		RenderGroup(window, state, grid, group, window.selected, inherited)
		FlushRow(state, grid)
	end
	window.page:SetHeight(math.max(1, -state.y + 20))
end

-- Öffnet (oder erstellt) das Fenster einer Optionstabelle. path wählt optional eine Seite.
function UI:OpenConfig(appName, title, getOptions, ...)
	local window = windows[appName]
	if not window then
		window = self:CreateWindow("RetailUIConfig_" .. appName, title, 900, 620)
		window.appName = appName
		window.navButtons = {}
		window.Render = Render
		window.footer:SetText(RUI.L["Version: %s"]:format(RUI.version))
		windows[appName] = window

		-- Andere Teile melden Änderungen über AceConfigRegistry (NotifyChange)
		local registry = LibStub("AceConfigRegistry-3.0", true)
		if registry then
			registry.RegisterCallback(window, "ConfigTableChange", function(_, changedApp)
				if changedApp == appName then RequestRefresh(window) end
			end)
		end

		-- Neu aufteilen, wenn sich die Breite des Inhalts ändert
		window.scroll:HookScript("OnSizeChanged", function(_, width)
			if window:IsShown() and window.renderedWidth and width and width >= 200
				and math.abs(math.floor(width) - window.renderedWidth) >= 1 then
				RequestRefresh(window)
			end
		end)
	end
	window.getOptions = getOptions
	if select("#", ...) > 0 then
		window.selected = { ... }
	end
	window:Show()
	window:Raise()
	window:Render()
	return window
end

function UI:CloseConfig(appName)
	if windows[appName] then windows[appName]:Hide() end
end

function UI:RefreshConfig(appName)
	if windows[appName] then RequestRefresh(windows[appName]) end
end
