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
    "SLASH_POISONMANAGER1", "SLASH_POISONMANAGER2", "SlashCmdList",
}

-- WoW API and UI globals the addon reads
read_globals = {
    -- Lua helpers WoW adds
    "strtrim", "tinsert",
    -- namespaces
    "C_Item", "C_Spell", "C_Timer",
    -- functions
    "CreateFrame", "GetTime", "InCombatLockdown", "IsShiftKeyDown", "UnitClass",
    "GetInventoryItemID", "GetWeaponEnchantInfo", "GetSpellInfo",
    "GetItemCount", "GetItemIcon", "GetItemInfo", "GetItemInfoInstant",
    "GetTradeSkillLine", "GetNumTradeSkills", "GetTradeSkillInfo", "GetTradeSkillItemLink",
    "GetTradeSkillNumReagents", "GetTradeSkillReagentInfo", "ExpandTradeSkillSubClass",
    "DoTradeSkill", "CloseTradeSkill",
    -- frames and tables
    "GameTooltip", "UIParent", "UISpecialFrames",
}
