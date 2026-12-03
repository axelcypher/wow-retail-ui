-- luacheck für Retail UI (CI-Standard WoW). Lokal: luacheck . (oder per Docker, siehe README)
std = "lua51"
max_line_length = false
codes = true

exclude_files = {
	"**/Libs/**",
	".release/**",
	"tools/.cache/**",
}

-- Globale Namen des Spiel-Clients (Retail), erzeugt aus Ketho/BlizzardInterfaceResources (Branch
-- live) mit tools/luacheck/update-wow-globals.py. Dazu einige Namen, die dort fehlen.
local wow = dofile("tools/luacheck/wow_globals.lua")
for _, name in ipairs({
	"LibStub", "EventRegistry", "Settings", "Menu", "MenuResponse", "UISpecialFrames",
	"issecretvalue", "PowerBarColor",
	-- nur abgesichert aufgerufen (in Retail entfernt oder umbenannt)
	"GetMouseFocus", "StaticPopup_Resize",
}) do
	wow[#wow + 1] = name
end
read_globals = wow

-- Globale Namen, die die Suite selbst setzt
globals = {
	"RetailUI",
	"RetailUI_OnAddonCompartmentClick",
	"StaticPopupDialogs",
	"SlashCmdList",
}

ignore = {
	"212",           -- unbenutzte Argumente (Callbacks mit fester Signatur)
	"213",           -- unbenutzte Schleifenvariablen
	"231",           -- gesetzt, aber nie gelesen
	"311",           -- Wert vor Gebrauch überschrieben
	"43.",           -- Verdecken von Upvalues
	"211/^ns$",      -- local _, ns = ... in jeder Datei
	"211/^RUI$",
	"113/^[A-Z][A-Z0-9_]+$",       -- GlobalStrings und Konstanten (z. B. CANCEL)
	"111/^SLASH_[A-Z0-9_]+$",      -- Slash-Befehle
	"111/^BINDING_[A-Z0-9_]+$",    -- Tastenbelegungen
}

files["tools/tests/**"] = { std = "+max", ignore = { "1..", "4.." } }
