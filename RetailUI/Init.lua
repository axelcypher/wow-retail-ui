local addonName, ns = ...

-- Das Kern-Addon. Die anderen Addons der Suite greifen über _G.RetailUI darauf zu.
local RUI = LibStub("AceAddon-3.0"):NewAddon(addonName, "AceConsole-3.0", "AceEvent-3.0")
ns.RUI = RUI
_G.RetailUI = RUI

RUI.L = LibStub("AceLocale-3.0"):GetLocale(addonName)

-- Aus dem Quellcode gestartet steht hier noch der Platzhalter des Packagers.
local version = C_AddOns.GetAddOnMetadata(addonName, "Version") or ""
if version == "" or version:find("@", 1, true) then
	version = "dev"
end
RUI.version = version

RUI.OPTIONS_ADDON = "RetailUI_Options"

