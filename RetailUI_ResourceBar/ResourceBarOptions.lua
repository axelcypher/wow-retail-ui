local _, ns = ...
local ResourceBar = ns.ResourceBar
local RUI = _G.RetailUI
local L = RUI.L

-- Optionen der Ressourcenleiste (aufgerufen von RetailUI_Options)

local function Get(group, key)
	return function()
		if key then return ResourceBar.db.profile[group][key] end
		return ResourceBar.db.profile[group]
	end
end

local function Set(group, key)
	return function(_, value)
		if key then
			ResourceBar.db.profile[group][key] = value
		else
			ResourceBar.db.profile[group] = value
		end
		ResourceBar:Refresh()
	end
end

function ResourceBar:GetOptions()
	return {
		type = "group",
		name = self.title,
		args = {
			intro = {
				type = "description",
				order = 0,
				name = L["Move the bar with the sliders below or in Edit Mode (Esc > Edit Mode)."],
			},
			secret = {
				type = "description",
				order = 0.5,
				name = "|cff999999" .. L["In combat the game hides primary resources from addons. The bar still shows them, but the gain and spend flash only appears while the value is visible."] .. "|r",
			},
			size = {
				type = "group",
				inline = true,
				order = 10,
				name = L["Size"],
				args = {
					scale = {
						type = "range", order = 1, name = L["Scale"],
						min = 0.5, max = 3, step = 0.05,
						get = Get("scale"), set = Set("scale"),
					},
					width = {
						type = "range", order = 2, name = L["Width"],
						min = 60, max = 400, step = 1,
						get = Get("width"), set = Set("width"),
					},
					height = {
						type = "range", order = 3, name = L["Height"],
						min = 6, max = 40, step = 1,
						get = Get("height"), set = Set("height"),
					},
				},
			},
			power = {
				type = "group",
				inline = true,
				order = 20,
				name = L["Primary resource"],
				args = {
					enabled = {
						type = "toggle", order = 1, name = L["Show"],
						get = Get("power", "enabled"), set = Set("power", "enabled"),
					},
					text = {
						type = "select", order = 2, name = L["Text"],
						values = {
							none = L["None"],
							value = L["Value"],
							percent = L["Percent"],
							both = L["Value and percent"],
						},
						sorting = { "none", "value", "percent", "both" },
						get = Get("power", "text"), set = Set("power", "text"),
					},
					smooth = {
						type = "toggle", order = 3, name = L["Smooth fill"],
						desc = L["The fill glides to the new value. The player frame jumps straight to it."],
						get = Get("power", "smooth"), set = Set("power", "smooth"),
					},
					background = {
						type = "range", order = 4, name = L["Background opacity"],
						min = 0, max = 1, step = 0.05, isPercent = true,
						get = Get("power", "background"), set = Set("power", "background"),
					},
				},
			},
			class = {
				type = "group",
				inline = true,
				order = 30,
				name = L["Class resource"],
				args = {
					enabled = {
						type = "toggle", order = 1, name = L["Show"],
						desc = L["Combo points, holy power, runes, essence, soul shards, arcane charges or chi, depending on class and specialization."],
						get = Get("class", "enabled"), set = Set("class", "enabled"),
					},
					gap = {
						type = "range", order = 2, name = L["Gap to the bar"],
						min = -20, max = 40, step = 1,
						get = Get("class", "gap"), set = Set("class", "gap"),
					},
				},
			},
			position = {
				type = "group",
				inline = true,
				order = 40,
				name = L["Position"],
				hidden = function() return not RUI.Positions:IsRegistered(ns.POSITION_KEY) end,
				args = RUI.Positions:GetOptionsArgs(ns.POSITION_KEY, 1),
			},
		},
	}
end
