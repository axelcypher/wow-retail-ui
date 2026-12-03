local _, ns = ...
local RUI = ns.RUI
local L = RUI.L

local defaults = {
	profile = {
		-- Ein-/Aus-Zustand der Module, standardmäßig alle an
		modules = { ["*"] = true },
	},
	char = {
		-- Automatischer Profilwechsel (Core/SpecProfiles.lua), pro Charakter:
		-- [Spec-Schlüssel] = { normal = Profilname, pvp = Profilname }
		specProfiles = { enabled = false },
		-- Was als PvP-Modus zählt (angeboten wird nur, was der Client kennt)
		pvpMode = { battleground = true, warMode = true, pvpFlag = false },
	},
}

function RUI:OnInitialize()
	self.db = LibStub("AceDB-3.0"):New("RetailUIDB", defaults, true)
	self.db.RegisterCallback(self, "OnProfileChanged", "RefreshModules")
	self.db.RegisterCallback(self, "OnProfileCopied", "RefreshModules")
	self.db.RegisterCallback(self, "OnProfileReset", "RefreshModules")

	self:ApplyModuleStates()
	self:RegisterSettingsCategory()

	self:RegisterChatCommand("rui", "HandleSlashCommand")
	self:RegisterChatCommand("retailui", "HandleSlashCommand")
end

-- Unterbefehle von /rui, die Module anmelden (z. B. "/rui navi"). handler bekommt den Rest der
-- Eingabe hinter dem Unterbefehl; help ist die Zeile für die Befehlsübersicht.
RUI.slashCommands = {}
RUI.slashCommandOrder = {}

function RUI:RegisterSlashCommand(name, handler, help)
	name = name:lower()
	if not self.slashCommands[name] then
		table.insert(self.slashCommandOrder, name)
	end
	self.slashCommands[name] = { handler = handler, help = help }
end

function RUI:HandleSlashCommand(input)
	local command = self:GetArgs(input, 1)
	command = command and command:lower()
	local registered = command and self.slashCommands[command]

	if command == nil or command == "config" then
		self:OpenOptions()
	elseif registered then
		registered.handler(input:match("^%s*%S+%s*(.-)%s*$") or "")
	else
		self:Print(L["Commands:"])
		print("  " .. L["%s - open the options"]:format("/rui"))
		for _, name in ipairs(self.slashCommandOrder) do
			local help = self.slashCommands[name].help
			if help then
				print("  " .. help)
			end
		end
	end
end

-- Die Optionen liegen im eigenen Addon RetailUI_Options und werden erst bei Bedarf geladen.
function RUI:OpenOptions(...)
	if not C_AddOns.IsAddOnLoaded(self.OPTIONS_ADDON) then
		local loaded, reason = C_AddOns.LoadAddOn(self.OPTIONS_ADDON)
		if not loaded then
			local text = reason and _G["ADDON_" .. reason] or tostring(reason)
			self:Print(L["Options could not be loaded: %s"]:format(text))
			return
		end
	end
	if self.ShowOptions then
		self:ShowOptions(...)
	end
end

-- Eintrag unter Esc > Optionen > AddOns, der nur das (nachladbare) Optionsfenster öffnet
function RUI:RegisterSettingsCategory()
	if not (Settings and Settings.RegisterCanvasLayoutCategory) then return end

	local panel = CreateFrame("Frame")

	local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 16, -16)
	title:SetText("Retail UI")

	local version = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	version:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
	version:SetText(L["Version: %s"]:format(self.version))

	local button = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	button:SetSize(180, 24)
	button:SetPoint("TOPLEFT", version, "BOTTOMLEFT", 0, -12)
	button:SetText(L["Open options"])
	button:SetScript("OnClick", function()
		if SettingsPanel and SettingsPanel:IsShown() then
			HideUIPanel(SettingsPanel)
		end
		self:OpenOptions()
	end)

	local category = Settings.RegisterCanvasLayoutCategory(panel, "Retail UI")
	Settings.RegisterAddOnCategory(category)
end

-- In der TOC als AddonCompartmentFunc eingetragen (Addon-Knopf an der Minimap)
function RetailUI_OnAddonCompartmentClick()
	RUI:OpenOptions()
end
