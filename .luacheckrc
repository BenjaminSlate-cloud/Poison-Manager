-- luacheck config for Poison Manager (WoW Forever, Lua 5.1)
-- Only global-variable checks are enabled: they catch misspelled names and
-- local functions used before they're defined, which break the addon in game.
-- Style warnings (unused variables, line length) never block a release.
std = "lua51"
max_line_length = false
only = { "1" }

-- Globals the addon creates
globals = {
    "PoisonManagerDB",
    "PoisonManager",        -- PoisonManager.Run() is called by the action bar macro
    "SLASH_POISONMANAGER1", "SLASH_POISONMANAGER2", "SlashCmdList",
}

-- WoW API and UI globals the addon reads
read_globals = {
    -- Lua helpers WoW adds
    "strtrim", "tinsert",
    -- namespaces
    "C_Item", "C_Spell", "C_Timer", "C_TradeSkillUI",
    -- functions
    "CreateFrame", "GetCursorPosition", "GetTime", "InCombatLockdown", "UnitClass",
    "GetInventoryItemID", "GetWeaponEnchantInfo", "GetSpellInfo",
    "GetItemCount", "GetItemIcon", "GetItemInfo", "GetItemInfoInstant",
    "GetTradeSkillLine", "GetNumTradeSkills", "GetTradeSkillInfo", "GetTradeSkillItemLink",
    "GetTradeSkillNumReagents", "GetTradeSkillReagentInfo", "ExpandTradeSkillSubClass",
    "DoTradeSkill", "CloseTradeSkill",
    "CreateMacro", "EditMacro", "GetMacroBody", "GetMacroIndexByName", "GetMacroInfo", "PickupMacro",
    -- frames and tables
    "GameTooltip", "Minimap", "UIParent", "UISpecialFrames",
}
