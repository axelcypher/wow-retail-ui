local _, ns = ...
local RUI = _G.RetailUI
local L = RUI.L

--[[
	Modul "ResourceBar": eigene Ressourcenleiste im Stil des Retail-PlayerFrames.

	Aufbau (alles in einem Container, den man im Edit Mode verschiebt):
		- Primärressource (PowerBar.lua): dieselben Atlanten, Maske, Spark, Builder/Spender-
		  Aufleuchten und „Voll“-Puls wie die Manaleiste des PlayerFrames.
		- Klassenressource (ClassResources.lua): Combo Points, Holy Power, Runen, Essenz,
		  Seelensplitter, Arkane Ladungen, Chi, jeweils aus Blizzards Einzel-Vorlagen
		  (RogueComboPointTemplate usw.) mit deren Animationen.

	Blizzards komplette Klassenleisten (ClassResourceBarTemplate, PaladinPowerBarFrameTemplate,
	RuneFrameTemplate) werden bewusst nicht benutzt: Sie melden sich beim PlayerFrame an
	(PlayerFrame.classPowerBar, PlayerBottomManagedFrameTemplate) und würden ihn tainten.

	Midnight (12.x): Primärressourcen (Mana, Wut, Energie ...) können für Addons „secret“ sein.
	Die Leiste bekommt die Werte trotzdem (SetValue, SetText und SetAlpha nehmen secrets an),
	aber rechnen und vergleichen geht nur, solange der Wert nicht secret ist. Siehe PowerBar.lua.
]]

local ResourceBar = RUI:NewSuiteModule("ResourceBar", "AceEvent-3.0")
ns.ResourceBar = ResourceBar
ResourceBar.title = L["Resource bar"]
ResourceBar.description = L["Shows your power and class resource in the style of the player frame."]

ns.POSITION_KEY = "ResourceBar.main"

-- Fallbacks, falls ein Client-Stand die Midnight-Funktionen nicht kennt
ns.issecretvalue = _G.issecretvalue or function() return false end

ns.defaults = {
	profile = {
		position = { point = "CENTER", x = 0, y = -180 },
		scale = 1.5,
		width = 124,
		height = 10,
		power = {
			enabled = true,
			-- "none", "value", "percent" oder "both"
			text = "none",
			-- weiches Nachlaufen der Füllung (Blizzard: aus)
			smooth = false,
			-- Deckkraft der dunklen Fläche hinter der Füllung
			background = 0.6,
		},
		class = {
			enabled = true,
			-- Abstand der Klassenressource unter der Leiste (in Einheiten der Leiste)
			gap = 2,
		},
	},
}

-- --- Container -----------------------------------------------------------------

function ResourceBar:CreateContainer()
	if self.frame then return self.frame end
	local frame = CreateFrame("Frame", "RetailUIResourceBar", UIParent)
	frame:SetSize(124, 10)
	frame:SetFrameStrata("MEDIUM")
	self.frame = frame

	ns.PowerBar:Create(frame)
	ns.ClassResources:Create(frame)

	local profile = self.db.profile
	frame:SetScale(profile.scale)
	RUI.Positions:Register(ns.POSITION_KEY, frame,
		function() return ResourceBar.db.profile.position end,
		ns.defaults.profile.position,
		{
			label = "Retail UI: " .. L["Resource bar"],
			scale = {
				get = function() return ResourceBar.db.profile.scale end,
				set = function(value)
					ResourceBar.db.profile.scale = value
					ResourceBar:Refresh()
				end,
				min = 0.5, max = 3, step = 0.05,
				default = ns.defaults.profile.scale,
			},
		})
	return frame
end

-- Ordnet Leiste und Klassenressource an und passt die Größe des Containers an, damit die
-- Auswahl im Edit Mode beides umfasst.
function ResourceBar:Layout()
	local frame = self.frame
	if not frame then return end
	local profile = self.db.profile

	local width, height = profile.width, profile.height
	local powerShown = ns.PowerBar:IsShown()
	local classWidth, classHeight = ns.ClassResources:GetSize()
	local classShown = classWidth > 0

	local totalWidth = math.max(powerShown and width or 0, classWidth, 1)
	local totalHeight = 0
	if powerShown then totalHeight = height end
	if classShown then
		totalHeight = totalHeight + classHeight + (powerShown and profile.class.gap or 0)
	end
	frame:SetSize(totalWidth, math.max(totalHeight, 1))

	ns.PowerBar:SetPoint("TOP", frame, "TOP", 0, 0)
	if powerShown then
		ns.ClassResources:SetPoint("TOP", frame, "TOP", 0, -(height + profile.class.gap))
	else
		ns.ClassResources:SetPoint("TOP", frame, "TOP", 0, 0)
	end
end

function ResourceBar:Refresh()
	if not self.frame then return end
	self.frame:SetScale(self.db.profile.scale)
	ns.PowerBar:ApplySettings(self.db.profile)
	ns.ClassResources:ApplySettings(self.db.profile)
	self:Layout()
	RUI.Positions:Apply(ns.POSITION_KEY)
end

-- --- Lebenszyklus ----------------------------------------------------------------

function ResourceBar:OnInitialize()
	self.db = RUI.db:RegisterNamespace("ResourceBar", ns.defaults)
	RUI.db.RegisterCallback(self, "OnProfileChanged", "Refresh")
	RUI.db.RegisterCallback(self, "OnProfileCopied", "Refresh")
	RUI.db.RegisterCallback(self, "OnProfileReset", "Refresh")
end

function ResourceBar:OnEnable()
	self:CreateContainer()
	self.frame:Show()
	ns.PowerBar:Enable()
	ns.ClassResources:Enable()
	self:RegisterMessage(RUI.MSG_EDIT_MODE, "OnEditMode")
	self:Refresh()
end

function ResourceBar:OnDisable()
	ns.PowerBar:Disable()
	ns.ClassResources:Disable()
	if self.frame then self.frame:Hide() end
end

function ResourceBar:OnEditMode(_, editing)
	ns.ClassResources:SetEditMode(editing)
	self:Layout()
end
