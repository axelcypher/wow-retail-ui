local _, ns = ...
local RUI = ns.RUI

--[[
	Module der Suite. Jedes Suite-Addon (z. B. RetailUI_Skins) legt sein Modul so an:

		local Skins = RetailUI:NewSuiteModule("Skins", "AceEvent-3.0")
		Skins.title = "Skins"            -- Anzeigename in den Optionen
		Skins.description = "..."        -- Tooltip in den Optionen

	Ob ein Modul läuft, steht im aktiven Profil unter db.profile.modules[name].
	Die Suite-Addons laden nach dem Kern (## Dependencies: RetailUI), daher ist
	RUI.db hier normalerweise schon vorhanden.
]]
function RUI:NewSuiteModule(name, ...)
	local module = self:NewModule(name, ...)
	if self.db then
		module:SetEnabledState(self.db.profile.modules[name])
	end
	return module
end

function RUI:IsModuleEnabledInProfile(name)
	return self.db.profile.modules[name]
end

function RUI:SetModuleEnabled(name, enabled)
	self.db.profile.modules[name] = enabled
	local module = self:GetModule(name, true)
	if not module then return end
	if enabled then
		module:Enable()
	else
		module:Disable()
	end
end

-- Beim Start: Zustand für Module setzen, die schon vor der Datenbank existierten
function RUI:ApplyModuleStates()
	for name, module in self:IterateModules() do
		module:SetEnabledState(self.db.profile.modules[name])
	end
end

-- Nach einem Profilwechsel: Module an das neue Profil anpassen
function RUI:RefreshModules()
	for name, module in self:IterateModules() do
		if self.db.profile.modules[name] then
			module:Enable()
		else
			module:Disable()
		end
	end
end
