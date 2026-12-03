local RUI = _G.RetailUI
local L = RUI.L

-- Die Optionen sind AceConfig-Tabellen; gezeichnet werden sie vom Kern im Blizzard-Stil
-- (RetailUI/UI/ConfigWindow.lua), nicht von AceConfigDialog.
local AceConfigRegistry = LibStub("AceConfigRegistry-3.0")
local AceDBOptions = LibStub("AceDBOptions-3.0")

local APP = "RetailUI"

-- Profilverwaltung der Suite (AceDB), einmal erzeugt
local dbProfilesOptions = AceDBOptions:GetOptionsTable(RUI.db)
dbProfilesOptions.order = 100

---------------------------------------------------------------------------
-- Profil duplizieren
---------------------------------------------------------------------------

local function Trim(text)
	return (tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function ProfileExists(name)
	for _, existing in ipairs(RUI.db:GetProfiles()) do
		if existing == name then return true end
	end
	return false
end

-- Grund, warum ein Name nicht geht (nil = Name ist in Ordnung)
local function NameProblem(name)
	if name == "" then
		return L["Enter a name for the new profile."]
	elseif ProfileExists(name) then
		return L["A profile with this name already exists."]
	end
end

-- Vorschlag "<aktuell> (Kopie)", bei Bedarf "<aktuell> (Kopie 2)", "(Kopie 3)" ...
local function SuggestName(current)
	local name = L["%s (copy)"]:format(current)
	local n = 1
	while ProfileExists(name) do
		n = n + 1
		name = L["%s (copy %d)"]:format(current, n)
	end
	return name
end

-- Neuere Clients (GameDialog) haben Zugriffsmethoden, ältere nur Felder
local function DialogEditBox(dialog)
	return dialog.GetEditBox and dialog:GetEditBox() or dialog.editBox
end

local function DialogButton1(dialog)
	return dialog.GetButton1 and dialog:GetButton1() or dialog.button1
end

local function SetDialogText(dialog, text)
	if dialog.GetTextFontString and dialog.SetText then
		dialog:SetText(text)
		if dialog.Resize then dialog:Resize() end
	elseif dialog.text then
		dialog.text:SetText(text)
		if StaticPopup_Resize then StaticPopup_Resize(dialog, dialog.which) end
	end
end

-- Knopf "Annehmen" nur bei gültigem Namen; sonst den Grund unter dem Titel zeigen
local function ValidateDialog(dialog, data)
	local editBox = DialogEditBox(dialog)
	local problem = editBox and NameProblem(Trim(editBox:GetText()))
	local button1 = DialogButton1(dialog)
	if button1 then button1:SetEnabled(editBox ~= nil and problem == nil) end
	if data and data.problem ~= problem then
		data.problem = problem
		SetDialogText(dialog, problem and (data.text .. "\n|cffff2020" .. problem .. "|r") or data.text)
	end
end

local function DeepCopy(source)
	local copy = {}
	for key, value in pairs(source) do
		copy[key] = type(value) == "table" and DeepCopy(value) or value
	end
	return copy
end

-- Kopiert die gespeicherten Tabellen eines Profils unter einen neuen Namen, wie
-- AceDB:CopyProfile, aber ohne das aktive Profil zu wechseln. Die SavedVariables der
-- Namespaces liegen in sv.namespaces[name]; geladene Namespaces (db.children) nutzen
-- genau diese Tabelle als ihr sv, daher deckt eine Schleife geladene und nicht geladene ab.
-- Hat das alte Profil (noch) keine Tabelle, bleibt die neue leer: SetProfile legt sie
-- dann mit den Voreinstellungen an.
local function CopyStoredProfile(oldName, newName)
	local sv = RUI.db.sv
	local profiles = sv.profiles
	if profiles and type(profiles[oldName]) == "table" then
		profiles[newName] = DeepCopy(profiles[oldName])
	end
	if sv.namespaces then
		for _, data in pairs(sv.namespaces) do
			if type(data) == "table" and data.profiles then
				local source = data.profiles[oldName]
				data.profiles[newName] = type(source) == "table" and DeepCopy(source) or nil
			end
		end
	end
end

local function DuplicateProfile(oldName, newName)
	if InCombatLockdown() then
		RUI:Print(L["Not available in combat."])
		return false
	end
	newName = Trim(newName)
	local problem = NameProblem(newName)
	if problem then
		RUI:Print(problem)
		return false
	end
	-- Erst die gespeicherten Daten kopieren, dann genau einmal wechseln. So feuert nur
	-- OnProfileChanged, und kein im alten Profil ausgeschaltetes Modul geht kurz an
	-- (SetProfile + CopyProfile würde zweimal mit erst leerem Profil auffrischen).
	CopyStoredProfile(oldName, newName)
	RUI.db:SetProfile(newName)
	AceConfigRegistry:NotifyChange(APP)
	RUI:Print(L["Profile \"%s\" created and activated."]:format(newName))
	return true
end

StaticPopupDialogs["RETAILUI_DUPLICATE_PROFILE"] = {
	text = "%s",
	button1 = ACCEPT,
	button2 = CANCEL,
	hasEditBox = true,
	maxLetters = 64,
	OnShow = function(dialog, data)
		local editBox = DialogEditBox(dialog)
		if editBox then
			editBox:SetText(data.suggestion)
			editBox:HighlightText()
			editBox:SetFocus()
		end
		data.problem = nil
		ValidateDialog(dialog, data)
	end,
	OnAccept = function(dialog, data)
		local editBox = DialogEditBox(dialog)
		-- true lässt den Dialog offen, falls der Name doch nicht geht
		return not DuplicateProfile(data.oldName, editBox and editBox:GetText())
	end,
	EditBoxOnTextChanged = function(editBox, data)
		ValidateDialog(editBox:GetParent(), data)
	end,
	EditBoxOnEnterPressed = function(editBox)
		local button1 = DialogButton1(editBox:GetParent())
		if button1 and button1:IsEnabled() then
			button1:Click()
		end
	end,
	EditBoxOnEscapePressed = function(editBox)
		editBox:GetParent():Hide()
	end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	preferredIndex = 3,
}

local duplicateOption = {
	type = "execute",
	-- direkt hinter der Auswahl "Vorhandene Profile" (order 40, danach copydesc mit 50)
	order = 45,
	name = L["Duplicate"],
	desc = L["Copies the active profile with all module settings into a new profile and switches to it."],
	func = function()
		if InCombatLockdown() then
			RUI:Print(L["Not available in combat."])
			return
		end
		local current = RUI.db:GetCurrentProfile()
		local text = L["Duplicate profile \"%s\" as:"]:format(current)
		StaticPopup_Show("RETAILUI_DUPLICATE_PROFILE", text, nil, {
			oldName = current,
			suggestion = SuggestName(current),
			text = text,
		})
	end,
}

-- Unsichtbarer Platzhalter neben "Neues Profil" (order 30): so beginnt "Vorhandene Profile"
-- (order 40) eine neue Zeile und "Duplizieren" steht direkt rechts daneben.
-- Niedriger als das Eingabefeld, macht die Zeile also nicht höher.
local chooseBreakOption = {
	type = "description",
	order = 35,
	width = "normal",
	name = "",
}

---------------------------------------------------------------------------
-- Automatischer Profilwechsel je Spec und PvP (Logik in RetailUI/Core/SpecProfiles.lua)
---------------------------------------------------------------------------

-- Eintrag „aktuelles behalten“ in den Profillisten; kein gültiger Profilname
local KEEP = "\001keep"

local function SpecSettings()
	return RUI.db.char.specProfiles
end

local function AutoSwitchOff()
	return not SpecSettings().enabled
end

-- Werte und Reihenfolge der Profilauswahl, bei jedem Zeichnen frisch (neue/gelöschte Profile)
local function ProfileChoices(keepLabel)
	local values = { [KEEP] = keepLabel }
	local sorting = { KEEP }
	local names = RUI.db:GetProfiles()
	table.sort(names)
	for _, name in ipairs(names) do
		values[name] = name
		table.insert(sorting, name)
	end
	return values, sorting
end

local function GetMapping(key, field)
	local entry = SpecSettings()[key]
	return type(entry) == "table" and entry[field] or KEEP
end

local function SetMapping(key, field, value)
	local settings = SpecSettings()
	local entry = type(settings[key]) == "table" and settings[key] or {}
	entry[field] = value ~= KEEP and value or nil
	settings[key] = next(entry) and entry or nil
	-- Gilt die geänderte Zeile gerade, sofort anwenden; andere Specs erst beim Wechsel
	local SP = RUI.SpecProfiles
	if key == SP:GetCurrentKey() then SP:Request(true) end
end

local function AutoSwitchOptions()
	local SP = RUI.SpecProfiles
	local values, sorting = ProfileChoices(L["- keep current -"])
	local pvpValues, pvpSorting = ProfileChoices(L["- same as normal -"])
	local args = {
		enabled = {
			type = "toggle",
			order = 1,
			width = "full",
			name = L["Switch profile automatically"],
			desc = L["Switches the suite profile when you change your talent group or PvP mode starts or ends. Settings apply to this character."],
			get = function() return SpecSettings().enabled end,
			set = function(_, value)
				SpecSettings().enabled = value
				if value then SP:Request(true) end
			end,
		},
		note = {
			type = "description",
			order = 2,
			name = L["A profile you pick by hand stays until the next change of talent group or PvP mode. In combat the switch waits until combat ends."],
		},
		pvpDesc = {
			type = "description",
			order = 10,
			name = function()
				local state = SP:IsPvPActive() and L["active"] or L["inactive"]
				return L["PvP mode is on if any of these applies (currently %s):"]:format(state)
			end,
		},
		battleground = {
			type = "toggle",
			order = 11,
			name = L["Battleground or arena"],
			desc = L["You are in a battleground or an arena."],
			disabled = AutoSwitchOff,
			get = function() return RUI.db.char.pvpMode.battleground end,
			set = function(_, value) RUI.db.char.pvpMode.battleground = value; SP:Request(false) end,
		},
		warMode = {
			type = "toggle",
			order = 12,
			name = L["War Mode"],
			desc = L["War Mode is turned on."],
			hidden = function() return not SP:HasWarMode() end,
			disabled = AutoSwitchOff,
			get = function() return RUI.db.char.pvpMode.warMode end,
			set = function(_, value) RUI.db.char.pvpMode.warMode = value; SP:Request(false) end,
		},
		pvpFlag = {
			type = "toggle",
			order = 13,
			name = L["PvP flag"],
			desc = L["You are flagged for PvP (e.g. turned on in the menu of your player frame)."],
			disabled = AutoSwitchOff,
			get = function() return RUI.db.char.pvpMode.pvpFlag end,
			set = function(_, value) RUI.db.char.pvpMode.pvpFlag = value; SP:Request(false) end,
		},
		specDesc = {
			type = "description",
			order = 20,
			name = L["Profile per talent group; while PvP mode is on, the PvP profile is used if one is set. \"Keep current\" leaves the profile unchanged."],
		},
	}

	-- Je Spec eine Zeile: [Spec – Profil][PvP-Profil] (zwei Auswahlen = zwei Spalten)
	for index, spec in ipairs(SP:GetSpecs()) do
		local key = spec.key
		local label = spec.name
		if spec.icon then
			label = ("|T%s:16:16:0:0|t %s"):format(spec.icon, label)
		end
		if spec.active then
			label = label .. " |cff20ff20(" .. L["active"] .. ")|r"
		elseif spec.locked then
			label = label .. " |cff808080(" .. L["not unlocked"] .. ")|r"
		end
		args["spec" .. index .. "Normal"] = {
			type = "select",
			order = 20 + index * 2 - 1,
			name = label,
			desc = L["Profile for this talent group."],
			values = values,
			sorting = sorting,
			disabled = AutoSwitchOff,
			get = function() return GetMapping(key, "normal") end,
			set = function(_, value) SetMapping(key, "normal", value) end,
		}
		args["spec" .. index .. "PvP"] = {
			type = "select",
			order = 20 + index * 2,
			name = L["PvP profile"],
			desc = L["Profile for this talent group while PvP mode is on."],
			values = pvpValues,
			sorting = pvpSorting,
			disabled = AutoSwitchOff,
			get = function() return GetMapping(key, "pvp") end,
			set = function(_, value) SetMapping(key, "pvp", value) end,
		}
	end

	return {
		type = "group",
		inline = true,
		-- hinter allen Einträgen von AceDBOptions (zuletzt „Profil löschen“ mit 80)
		order = 90,
		name = L["Automatic profile switching"],
		args = args,
	}
end

-- AceDBOptions verwendet dieselbe args-Tabelle für alle Addons, die die Bibliothek nutzen.
-- Darum eine flache Kopie der Gruppe mit eigenen args, statt die der Bibliothek zu ändern.
local function ProfileOptions()
	local group = {}
	for key, value in pairs(dbProfilesOptions) do
		group[key] = value
	end
	local args = {}
	for key, option in pairs(dbProfilesOptions.args) do
		args[key] = option
	end
	args.duplicate = duplicateOption
	args.chooseBreak = chooseBreakOption
	args.autoSwitch = AutoSwitchOptions()
	group.args = args
	return group
end

local function ModuleArgs()
	local args = {}
	local order = 0
	for name, module in RUI:IterateModules() do
		order = order + 1
		args[name] = {
			type = "toggle",
			order = order,
			width = "normal", -- zwei Module je Zeile
			name = module.title or name,
			desc = module.description,
			get = function() return RUI:IsModuleEnabledInProfile(name) end,
			set = function(_, value) RUI:SetModuleEnabled(name, value) end,
		}
	end
	if order == 0 then
		args.none = { type = "description", name = L["No modules loaded."] }
	end
	return args
end

-- Module mit eigener GetOptions()-Funktion bekommen einen eigenen Reiter "module_<Name>"
local function AddModuleTabs(args)
	local order = 10
	for name, module in RUI:IterateModules() do
		if type(module.GetOptions) == "function" then
			order = order + 1
			local ok, group = pcall(module.GetOptions, module)
			if ok and type(group) == "table" then
				group.order = order
				group.name = group.name or module.title or name
				group.disabled = function() return not module:IsEnabled() end
				args["module_" .. name] = group
			elseif not ok then
				geterrorhandler()(group)
			end
		end
	end
end

-- Als Funktion registriert, damit Module und Profile aus später geladenen
-- Suite-Addons beim nächsten Öffnen automatisch auftauchen.
local function GetOptions()
	local options = {
		type = "group",
		name = "Retail UI",
		childGroups = "tab",
		args = {
			general = {
				type = "group",
				order = 1,
				name = L["General"],
				args = {
					version = {
						type = "description",
						order = 1,
						name = L["Version: %s"]:format(RUI.version),
					},
					modules = {
						type = "group",
						inline = true,
						order = 2,
						name = L["Modules"],
						args = ModuleArgs(),
					},
				},
			},
			profiles = ProfileOptions(),
		},
	}
	AddModuleTabs(options.args)
	return options
end

-- Wird vom Kern über RUI:OpenOptions() aufgerufen; ... wählt optional eine Seite,
-- z. B. RUI:ShowOptions("module_Fader", "rule_r1")
function RUI:ShowOptions(...)
	RUI.UI:OpenConfig(APP, "Retail UI", GetOptions, ...)
end

function RUI:CloseOptions()
	RUI.UI:CloseConfig(APP)
end
