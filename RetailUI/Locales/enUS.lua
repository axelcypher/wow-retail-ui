local addonName = ...
local L = LibStub("AceLocale-3.0"):NewLocale(addonName, "enUS", true)

-- Core
L["Commands:"] = true
L["%s - open the options"] = true
L["Options could not be loaded: %s"] = true
L["Open options"] = true
L["Version: %s"] = true

-- General
L["Not available in combat."] = true

-- Options (RetailUI_Options)
L["General"] = true
L["Modules"] = true
L["No modules loaded."] = true
L["Duplicate"] = true
L["Copies the active profile with all module settings into a new profile and switches to it."] = true
L["Duplicate profile \"%s\" as:"] = true
L["%s (copy)"] = true
L["%s (copy %d)"] = true
L["Enter a name for the new profile."] = true
L["A profile with this name already exists."] = true
L["Profile \"%s\" created and activated."] = true
L["Automatic profile switching"] = true
L["Switch profile automatically"] = true
L["Switches the suite profile when you change your talent group or PvP mode starts or ends. Settings apply to this character."] = true
L["A profile you pick by hand stays until the next change of talent group or PvP mode. In combat the switch waits until combat ends."] = true
L["PvP mode is on if any of these applies (currently %s):"] = true
L["active"] = true
L["inactive"] = true
L["Battleground or arena"] = true
L["You are in a battleground or an arena."] = true
L["War Mode"] = true
L["War Mode is turned on."] = true
L["PvP flag"] = true
L["You are flagged for PvP (e.g. turned on in the menu of your player frame)."] = true
L["Profile per talent group; while PvP mode is on, the PvP profile is used if one is set. \"Keep current\" leaves the profile unchanged."] = true
L["- keep current -"] = true
L["- same as normal -"] = true
L["not unlocked"] = true
L["Profile for this talent group."] = true
L["PvP profile"] = true
L["Profile for this talent group while PvP mode is on."] = true

-- Automatic profile switching (Core/SpecProfiles.lua)
L["Talent group %d"] = true
L["PvP"] = true
L["Profile \"%s\" activated (%s)."] = true
L["Profile \"%s\" for automatic switching no longer exists."] = true

-- Presets and config window
L["Are you sure?"] = true

-- Visibility (RetailUI_Fader)
L["Visibility"] = true
L["Always visible"] = true
L["Always hidden"] = true
L["Only in combat"] = true
L["Only out of combat"] = true
L["On mouseover"] = true
L["In combat or on mouseover"] = true
L["Custom conditions"] = true
L["Opacity when visible"] = true
L["Opacity when hidden"] = true
L["Fades UI elements in and out depending on the situation (combat, zone, resting, ...)."] = true
L["In combat"] = true
L["Resting"] = true
L["Instance type"] = true
L["Open world"] = true
L["Dungeon"] = true
L["Raid"] = true
L["Battleground"] = true
L["Arena"] = true
L["Scenario"] = true
L["Zone"] = true
L["Subzone"] = true
L["Indoors"] = true
L["Mounted"] = true
L["Flying"] = true
L["Swimming"] = true
L["Moving"] = true
L["In a group"] = true
L["In a raid group"] = true
L["Has a target"] = true
L["Dead or ghost"] = true
L["In a vehicle"] = true
L["Stealthed"] = true
L["Away (AFK)"] = true
L["Mouse over one of the elements"] = true
L["Pet battle"] = true
L["No named frame here"] = true
L["Enter: add  |  Up/Down: parent/child frame  |  Esc: cancel"] = true
L["Pick a frame with the mouse"] = true
L["Works for Blizzard and addon windows. Hover over the window and press Enter."] = true
L["Common frames"] = true
L["Frame name"] = true
L["Global name of the frame. /fstack shows names in the game."] = true
L["Add"] = true
L["Frame %s not found."] = true
L["Only the opacity changes, so hidden elements can still be clicked."] = true
L["Enabled"] = true
L["Not found right now (addon not loaded?): %s"] = true
L["Default opacity"] = true
L["Opacity when no condition applies."] = true
L["Fade in (seconds)"] = true
L["Fade out (seconds)"] = true
L["Fade-out delay (seconds)"] = true
L["Waits this long before fading out, e.g. after the mouse leaves an element. If the elements should become visible again in the meantime, they simply stay visible."] = true
L["Conditions"] = true
L["The first matching condition decides the opacity."] = true
L["Add condition"] = true
L["Condition"] = true
L["Value"] = true
L["Names separated by commas, exactly as shown in the game."] = true
L["Use current"] = true
L["Negate"] = true
L["Applies when the condition is NOT met."] = true
L["Opacity"] = true
L["Up"] = true
L["Remove"] = true
-- Visibility rules with several elements
L["Each rule switches all of its elements together. Choose a frame to create a new rule, then add more frames on the rule's page."] = true
L["Create rule"] = true
L["New rule %d"] = true
L["Name"] = true
L["Elements"] = true
L["Remove %s"] = true
L["Removes the frame from this rule and restores its opacity."] = true
L["This rule has no elements yet. Its settings are kept until you delete it."] = true
L["Add element"] = true
L["A frame can only belong to one rule. Adding it here moves it from its old rule."] = true
L["Delete rule"] = true
L["Delete the rule %s? Its frames get their original opacity back."] = true
L["%s already belongs to the rule %s."] = true
L["%s was moved from the rule %s."] = true
L["%s is controlled by the rule %s."] = true

-- Positions (Core/Positions.lua)
L["Top left"] = true
L["Top"] = true
L["Top right"] = true
L["Left"] = true
L["Center"] = true
L["Right"] = true
L["Bottom left"] = true
L["Bottom"] = true
L["Bottom right"] = true
L["Anchor point"] = true
L["Point of the screen the element is anchored to. Changing it keeps the element in place."] = true
L["Horizontal position"] = true
L["Vertical position"] = true
L["Reset position"] = true
L["Positioned by %s."] = true

-- Bars (RetailUI_Bars)
L["Scale"] = true
L["Cast bar"] = true


-- Resource bar (RetailUI_ResourceBar)
L["Resource bar"] = true
L["Shows your power and class resource in the style of the player frame."] = true
L["Move the bar with the sliders below or in Edit Mode (Esc > Edit Mode)."] = true
L["In combat the game hides primary resources from addons. The bar still shows them, but the gain and spend flash only appears while the value is visible."] = true
L["Size"] = true
L["Width"] = true
L["Height"] = true
L["Primary resource"] = true
L["Show"] = true
L["Text"] = true
L["None"] = true
L["Percent"] = true
L["Value and percent"] = true
L["Smooth fill"] = true
L["The fill glides to the new value. The player frame jumps straight to it."] = true
L["Background opacity"] = true
L["Class resource"] = true
L["Combo points, holy power, runes, essence, soul shards, arcane charges or chi, depending on class and specialization."] = true
L["Gap to the bar"] = true
L["Position"] = true
