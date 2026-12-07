-- Poison Manager (WoW Forever)
-- One action bar macro (PoisonMgr): each press puts the next poison on the
-- weapon that needs it (or refreshes the one with least time left).  If that
-- poison isn't in your bags, the press opens Poisons and the next press crafts
-- one.  Event-driven, no always-on OnUpdate.

local ADDON = ...

local SLOTS      = { "mh", "oh" }
local SLOT_ID    = { mh = 16, oh = 17 }
local SLOT_LABEL = { mh = "Main Hand", oh = "Off Hand" }
local POISONS_SPELL = 2842          -- the Poisons tradeskill
local PENDING_TIME  = 5             -- seconds a slot is skipped after a click applies to it
local DEFAULT_ICON  = "Interface\\Icons\\Ability_Poisons"

local DEFAULTS = {
    mh = 8927,          -- Instant Poison V
    oh = 8985,          -- Deadly Poison IV
    autoClose = true,   -- close the Poisons window after crafting
    angle = 200,        -- minimap button position (degrees)
    hideMinimap = false,
    debug = false,
}

---------------------------------------------------------------------------
-- Poison data (Classic item IDs; rank I has no numeral in its name)
---------------------------------------------------------------------------
local ROMAN = { "", " II", " III", " IV", " V", " VI" }
local FAMILIES = {
    { "Instant Poison",      { 6947, 6949, 6950, 8926, 8927, 8928 } },
    { "Deadly Poison",       { 2892, 2893, 8984, 8985, 20844 } },
    { "Crippling Poison",    { 3775, 3776 } },
    { "Mind-numbing Poison", { 5237, 6951, 9186 } },
    { "Wound Poison",        { 10918, 10920, 10921, 10922 } },
}
local POISONS = {}      -- ordered list { id = , name = (English) }
local BY_ID = {}
for _, fam in ipairs(FAMILIES) do
    for rank, id in ipairs(fam[2]) do
        local p = { id = id, name = fam[1] .. ROMAN[rank] }
        POISONS[#POISONS + 1] = p
        BY_ID[id] = p
    end
end

---------------------------------------------------------------------------
-- API wrappers (work on both the old and the C_ namespaced calls)
---------------------------------------------------------------------------
local DB
local GetTime, InCombatLockdown = GetTime, InCombatLockdown

local function Print(...) print("|cff66dd66Poison Manager:|r", ...) end
local function Debug(...)
    if DB and DB.debug then print("|cff88ccffPoison Manager (debug):|r", ...) end
end

local function SpellName(id)
    if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
    return GetSpellInfo and (GetSpellInfo(id))
end
local POISONS_NAME = SpellName(POISONS_SPELL) or "Poisons"

local function ItemInfo(id)
    if C_Item and C_Item.GetItemInfo then return C_Item.GetItemInfo(id) end
    return GetItemInfo(id)
end

local function ItemName(id)
    if not id then return "None" end
    local name = ItemInfo(id)
    if name then return name end
    if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
    return BY_ID[id] and BY_ID[id].name or ("Item " .. id)
end

local function ItemIcon(id)
    if not id then return DEFAULT_ICON end
    local icon
    if C_Item and C_Item.GetItemIconByID then icon = C_Item.GetItemIconByID(id)
    elseif GetItemIcon then icon = GetItemIcon(id) end
    return icon or DEFAULT_ICON
end

local function ItemCount(id)
    if not id then return 0 end
    if C_Item and C_Item.GetItemCount then return C_Item.GetItemCount(id) or 0 end
    return GetItemCount(id) or 0
end

local function IsWeapon(itemID)
    local getInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not getInstant then return true end
    local _, _, _, _, _, classID = getInstant(itemID)
    return classID == nil or classID == 2            -- 2 = Weapon
end

---------------------------------------------------------------------------
-- Weapon state
---------------------------------------------------------------------------
local pending = { mh = 0, oh = 0 }   -- slot -> time until which it's skipped
local pendingLeft = { mh = 0, oh = 0 } -- seconds left on the slot when we clicked

-- returns: equipped weapon?, has a temporary enchant?, seconds left
local function SlotState(key)
    local item = GetInventoryItemID("player", SLOT_ID[key])
    if not item or not IsWeapon(item) then return false, false, 0 end
    local hasMH, mhExp, _, _, hasOH, ohExp = GetWeaponEnchantInfo()
    if key == "mh" then return true, hasMH and true or false, (mhExp or 0) / 1000 end
    return true, hasOH and true or false, (ohExp or 0) / 1000
end

local function NeedsPoison(key)
    if not DB[key] then return false end
    local equipped, has, left = SlotState(key)
    if not equipped then return false end
    if pending[key] > GetTime() then return false end
    return not has
end

local function FormatLeft(sec)
    if sec >= 60 then return math.floor(sec / 60) .. " min" end
    return math.floor(sec) .. " sec"
end

---------------------------------------------------------------------------
-- Tradeskill (Poisons window)
---------------------------------------------------------------------------
local tradeOpen = false
local problem                       -- last reason a craft click couldn't craft (shown in tooltip)
local craft = { left = 0, name = nil, weOpened = false }

local TS = C_TradeSkillUI
local legacyTS = GetNumTradeSkills and GetTradeSkillInfo and DoTradeSkill and true

local function TradeLine()
    if GetTradeSkillLine then return GetTradeSkillLine() end
    if TS and TS.GetBaseProfessionInfo then
        local info = TS.GetBaseProfessionInfo()
        return info and info.professionName
    end
end

local function PoisonsOpen()
    if not tradeOpen then return false end
    local line = TradeLine()
    return line == nil or line == POISONS_NAME
end

-- recipe handle and number craftable for the recipe that makes itemID
local function FindRecipe(itemID)
    local name = ItemName(itemID)
    if legacyTS then
        if ExpandTradeSkillSubClass then ExpandTradeSkillSubClass(0) end
        for i = 1, GetNumTradeSkills() do
            local rName, kind, avail = GetTradeSkillInfo(i)
            if kind ~= "header" then
                local link = GetTradeSkillItemLink and GetTradeSkillItemLink(i)
                local made = link and tonumber(link:match("item:(%d+)"))
                if made == itemID or rName == name then return i, avail or 0 end
            end
        end
    elseif TS and TS.GetAllRecipeIDs then
        for _, rid in ipairs(TS.GetAllRecipeIDs() or {}) do
            local info = TS.GetRecipeInfo(rid)
            if info and info.name == name then return rid, info.numAvailable or 0 end
        end
    end
    Debug("Recipe not found. Classic crafting API: " .. (legacyTS and "yes" or "no") ..
        ", C_TradeSkillUI: " .. (TS and "yes" or "no") .. ".")
end

local function ReportMissingReagents(index, itemID)
    local missing = {}
    if legacyTS and GetTradeSkillNumReagents then
        for r = 1, (GetTradeSkillNumReagents(index) or 0) do
            local rName, _, need, have = GetTradeSkillReagentInfo(index, r)
            if rName and need and (have or 0) < need then
                missing[#missing + 1] = string.format("%s (%d/%d)", rName, have or 0, need)
            end
        end
    end
    problem = "Not enough reagents for " .. ItemName(itemID) .. ": " ..
        (#missing > 0 and (table.concat(missing, ", ") .. ".") or "check the Poisons window.")
    Debug(problem)
end

local function CraftPoison(itemID)
    local index, avail = FindRecipe(itemID)
    if not index then
        problem = "Couldn't find " .. ItemName(itemID) .. " in Poisons. You may not know it yet, " ..
            "or a search or filter in the Poisons window is hiding it."
        Debug(problem)
        return
    end
    if avail < 1 then ReportMissingReagents(index, itemID) return end
    local n = 1                                  -- one per click
    craft.left, craft.name = n, ItemName(itemID)
    problem = nil
    Debug("Crafting " .. craft.name .. " (" .. (legacyTS and "DoTradeSkill" or "C_TradeSkillUI.CraftRecipe") ..
        ", recipe " .. index .. ").")
    if legacyTS then DoTradeSkill(index, n) else TS.CraftRecipe(index, n) end
end

---------------------------------------------------------------------------
-- Deciding the next click
---------------------------------------------------------------------------
-- { kind = "apply"|"open"|"craft"|"none", key = slot, id = itemID }
local function NextAction()
    local key
    for _, k in ipairs(SLOTS) do       -- a weapon with no poison comes first (crafts if needed)
        if NeedsPoison(k) then key = k break end
    end
    if not key then                    -- both poisoned: refresh the one with least time left,
        local best                     -- as long as its poison is in your bags
        for _, k in ipairs(SLOTS) do
            local equipped, _, left = SlotState(k)
            if DB[k] and equipped and pending[k] <= GetTime() and ItemCount(DB[k]) > 0
                and (not best or left < best) then
                key, best = k, left
            end
        end
    end
    if not key then return { kind = "none" } end
    local id = DB[key]
    local has = SlotState(key) and select(2, SlotState(key))
    if ItemCount(id) > 0 then return { kind = "apply", key = key, id = id, replace = has } end
    if PoisonsOpen() then return { kind = "craft", key = key, id = id } end
    return { kind = "open", key = key, id = id }
end

---------------------------------------------------------------------------
-- The action bar macro
-- The addon rewrites the PoisonMgr macro's text (out of combat) so the macro
-- always does the next step: /use the poison on a weapon, /cast Poisons, or
-- craft one.  Every version ends with /run PoisonManager.Run() for bookkeeping.
---------------------------------------------------------------------------
local current                        -- what the macro does next (from NextAction)
local OpenPicker, ToggleConfig, PickupPoisonMacro   -- defined further down
local MACRO_NAME = "PoisonMgr"

local function MacroBody(a)
    local run = "/run PoisonManager.Run()"
    if a.kind == "apply" then
        return "/use item:" .. a.id .. "\n/use " .. SLOT_ID[a.key] .. "\n" .. run
    elseif a.kind == "open" then
        return "/cast " .. POISONS_NAME .. "\n" .. run
    end
    return run
end

local function SyncMacro()
    if InCombatLockdown() or not current or not GetMacroIndexByName then return end
    local index = GetMacroIndexByName(MACRO_NAME)
    if not index or index == 0 then return end
    local body = MacroBody(current)
    if GetMacroBody and GetMacroBody(index) == body then return end
    local _, icon = GetMacroInfo(index)
    EditMacro(index, MACRO_NAME, icon, body)
    Debug("Macro updated: " .. (body:gsub("\n", " | ")))
end

-- Works out the next step and updates the macro.  Macros can't be changed in
-- combat, so in combat the macro keeps the step it had when combat started.
local function Recompute()
    if not DB or InCombatLockdown() then return end
    current = NextAction()
    SyncMacro()
end

-- Runs at the end of the macro, after its /use or /cast lines.
local function AfterRun()
    local a = current
    if a.kind == "apply" then
        pending[a.key] = GetTime() + PENDING_TIME
        pendingLeft[a.key] = select(3, SlotState(a.key))
        Debug("Applying " .. ItemName(a.id) .. " to " .. SLOT_LABEL[a.key] .. ".")
    elseif a.kind == "open" then
        craft.weOpened = true
        Debug("No " .. ItemName(a.id) .. " in your bags. Opening " .. POISONS_NAME .. "; press again to craft.")
    elseif a.kind == "craft" and not InCombatLockdown() then
        CraftPoison(a.id)
    elseif a.kind == "none" then
        Debug("Nothing to do: both weapons are poisoned and there's no poison in your bags to refresh with.")
    end
    if C_Timer then C_Timer.After(0.2, function() Recompute() end) end
end

PoisonManager = { Run = function() if DB and current then AfterRun() end end }

local function ShowStatus(tt)
    tt:AddLine("Poison Manager")
    for _, k in ipairs(SLOTS) do
        local equipped, has, left = SlotState(k)
        local status
        if not DB[k] then status = "|cff888888Not set|r"
        elseif not equipped then status = "|cff888888No weapon|r"
        elseif has then status = FormatLeft(left) .. " left"
        else status = "|cffff4444No poison|r" end
        tt:AddDoubleLine(SLOT_LABEL[k] .. ": " .. ItemName(DB[k]),
            status .. (DB[k] and ("  (" .. ItemCount(DB[k]) .. " in bags)") or ""), 1, 1, 1, 1, 1, 1)
    end
    local a = current or { kind = "none" }
    local nextText = {
        apply = a.id and ("Apply " .. ItemName(a.id) .. " to " .. SLOT_LABEL[a.key]),
        open  = a.id and ("Open " .. POISONS_NAME .. " to craft " .. ItemName(a.id) .. " (none in bags)"),
        craft = a.id and ("Craft " .. ItemName(a.id)),
        none  = "Nothing (no poison in your bags to refresh with)",
    }
    tt:AddLine(" ")
    tt:AddLine("Next press: " .. (nextText[a.kind] or "Nothing"), 0.4, 0.87, 0.4, true)
    if problem and a.kind == "craft" then tt:AddLine(problem, 1, 0.3, 0.3, true) end
    if a.kind == "apply" and a.replace then
        tt:AddLine("If the game asks to replace the current poison, click Yes.", 1, 0.82, 0, true)
    end
end

---------------------------------------------------------------------------
-- Minimap button (no libraries)
---------------------------------------------------------------------------
local mini

local function PositionMini()
    local r = math.rad(DB.angle)
    local radius = (Minimap:GetWidth() / 2) + 5
    mini:ClearAllPoints()
    mini:SetPoint("CENTER", Minimap, "CENTER", math.cos(r) * radius, math.sin(r) * radius)
end

local function DragMini()
    local mx, my = Minimap:GetCenter()
    local cx, cy = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    DB.angle = math.deg(math.atan2(cy / scale - my, cx / scale - mx))
    PositionMini()
end

local function CreateMinimapButton()
    mini = CreateFrame("Button", "PoisonManagerMinimapButton", Minimap)
    mini:SetSize(31, 31)
    mini:SetFrameStrata("MEDIUM")
    mini:SetFrameLevel(8)
    mini:RegisterForClicks("LeftButtonUp")
    mini:RegisterForDrag("LeftButton")
    mini:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local bg = mini:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetSize(20, 20)
    bg:SetPoint("CENTER")

    local icon = mini:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(DEFAULT_ICON)
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local mask = mini:CreateMaskTexture()
    mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask",
        "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(icon)
    icon:AddMaskTexture(mask)

    local border = mini:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")

    mini:SetScript("OnClick", function() ToggleConfig() end)
    mini:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", DragMini) end)
    mini:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    mini:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        ShowStatus(GameTooltip)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Left-click: Open settings", 0.7, 0.7, 0.7)
        GameTooltip:AddLine("Drag: Move this button", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    mini:SetScript("OnLeave", function() GameTooltip:Hide() end)
    PositionMini()
    if DB.hideMinimap then mini:Hide() end
end

local function SetMinimapShown(show)
    DB.hideMinimap = not show
    if not mini then return end
    if show then mini:Show() else mini:Hide() end
end

---------------------------------------------------------------------------
-- Settings window and poison picker
---------------------------------------------------------------------------
local config, picker

-- Creates (or updates) the per-character PoisonMgr macro and puts
-- it on the cursor so it can be dropped on an action bar.
function PickupPoisonMacro()
    if InCombatLockdown() then Print("Can't create the macro in combat. Try again after combat.") return end
    Recompute()
    local body = MacroBody(current or { kind = "none" })
    local index = GetMacroIndexByName(MACRO_NAME)
    if index and index > 0 then
        local _, icon = GetMacroInfo(index)
        EditMacro(index, MACRO_NAME, icon, body)
    else
        local ok, made = pcall(CreateMacro, MACRO_NAME, "Ability_Poisons", body, true)
        if not ok or not made then
            ok, made = pcall(CreateMacro, MACRO_NAME, "INV_MISC_QUESTIONMARK", body, true)
        end
        if not ok or not made then
            Print("Couldn't create the macro. Your character-specific macro slots may be full.")
            return
        end
        index = made
    end
    PickupMacro(index)
    Debug("The " .. MACRO_NAME .. " macro is on your cursor.")
end

local function MakeFrame(name, w, h, title)
    local ok, f = pcall(CreateFrame, "Frame", name, UIParent, "BasicFrameTemplateWithInset")
    if not ok then
        f = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
        f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true, tileSize = 32, edgeSize = 24,
            insets = { left = 6, right = 6, top = 6, bottom = 6 } })
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -2, -2)
    end
    f:SetSize(w, h)
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    local t = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    t:SetPoint("TOP", 0, -6)
    t:SetText(title)
    f:Hide()
    return f
end

local function Check(parent, label, y, get, set)
    local c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    c:SetPoint("TOPLEFT", 12, y)
    c:SetSize(24, 24)
    local fs = c.Text or c.text
    if type(fs) ~= "table" then
        fs = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        fs:SetPoint("LEFT", c, "RIGHT", 2, 0)
    end
    fs:SetText(label)
    c:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) end)
    c.Refresh = function() c:SetChecked(get()) end
    c.Refresh()
    return c
end

local function BuildConfig()
    config = MakeFrame("PoisonManagerConfig", 300, 250, "Poison Manager")
    config:SetPoint("CENTER")
    tinsert(UISpecialFrames, "PoisonManagerConfig")
    config.slotButtons = {}

    local y = -36
    for _, k in ipairs(SLOTS) do
        local label = config:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        label:SetPoint("TOPLEFT", 16, y)
        label:SetText(SLOT_LABEL[k])
        local b = CreateFrame("Button", nil, config, "UIPanelButtonTemplate")
        b:SetSize(170, 24)
        b:SetPoint("TOPRIGHT", -16, y + 5)
        b:SetScript("OnClick", function(self) OpenPicker(k, self) end)
        local icon = b:CreateTexture(nil, "OVERLAY")
        icon:SetSize(18, 18)
        icon:SetPoint("LEFT", 4, 0)
        b.iconTex = icon
        config.slotButtons[k] = b
        y = y - 32
    end

    y = y - 6
    local checks = {
        Check(config, "Close the Poisons window after crafting", y,
            function() return DB.autoClose end, function(v) DB.autoClose = v end),
        Check(config, "Show minimap button", y - 26,
            function() return not DB.hideMinimap end, SetMinimapShown),
    }

    local mb = CreateFrame("Button", nil, config, "UIPanelButtonTemplate")
    mb:SetSize(180, 24)
    mb:SetPoint("TOP", 0, y - 62)
    mb:SetText("Get Action Bar Macro")
    mb:SetScript("OnClick", PickupPoisonMacro)
    local hint = config:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("TOP", mb, "BOTTOM", 0, -6)
    hint:SetWidth(260)
    hint:SetText("Puts the PoisonMgr macro on your cursor. Drop it on an action bar " ..
        "and bind a key to that slot.")

    config.Refresh = function()
        for k, b in pairs(config.slotButtons) do
            b:SetText(ItemName(DB[k]))
            b.iconTex:SetTexture(DB[k] and ItemIcon(DB[k]) or nil)
        end
        for _, c in ipairs(checks) do c.Refresh() end
    end
    config:SetScript("OnShow", config.Refresh)
    config:SetScript("OnHide", function() if picker then picker:Hide() end end)
end

local function SetPoison(key, id)
    DB[key] = id
    if config and config:IsShown() then config.Refresh() end
    Recompute()
end

local ROW = 20
function OpenPicker(key, anchor)
    if not picker then
        picker = MakeFrame("PoisonManagerPicker", 250, (#POISONS + 1) * ROW + 40, "Choose Poison")
        picker.rows = {}
        local function Row(i, id)
            local r = CreateFrame("Button", nil, picker)
            r:SetSize(226, ROW)
            r:SetPoint("TOPLEFT", 12, -26 - (i - 1) * ROW)
            r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
            r.icon = r:CreateTexture(nil, "ARTWORK")
            r.icon:SetSize(16, 16)
            r.icon:SetPoint("LEFT", 2, 0)
            r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            r.text:SetPoint("LEFT", 22, 0)
            r.count = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            r.count:SetPoint("RIGHT", -4, 0)
            r.id = id
            r:SetScript("OnClick", function(self)
                SetPoison(picker.key, self.id)
                picker:Hide()
            end)
            picker.rows[i] = r
        end
        Row(1, nil)
        for i, p in ipairs(POISONS) do Row(i + 1, p.id) end
    end
    picker.key = key
    for _, r in ipairs(picker.rows) do
        r.icon:SetTexture(r.id and ItemIcon(r.id) or nil)
        local selected = (r.id == DB[key]) and "|cff66dd66> |r" or ""
        r.text:SetText(selected .. (r.id and ItemName(r.id) or "None"))
        r.count:SetText(r.id and ItemCount(r.id) > 0 and ItemCount(r.id) or "")
    end
    picker:ClearAllPoints()
    picker:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 8, 0)
    picker:Show()
end

function ToggleConfig()
    if not config then BuildConfig() end
    if config:IsShown() then config:Hide() else config:Show() end
end

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------
local ARABIC = { ["1"] = "", ["2"] = " ii", ["3"] = " iii", ["4"] = " iv", ["5"] = " v", ["6"] = " vi" }

-- "deadly 4", "Deadly Poison IV", "instant poison v" -> item ID
local function MatchPoison(text)
    local q = strtrim(text):lower():gsub("%s+(%d)$", function(d) return ARABIC[d] or (" " .. d) end)
    q = q:gsub("%s+i$", "")                    -- "rank I" has no numeral
    local found
    for _, p in ipairs(POISONS) do
        local en, loc = p.name:lower(), ItemName(p.id):lower()
        if q == en or q == loc then return p.id end
    end
    -- "deadly iv" -> "deadly poison iv": match family start + same rank suffix
    for _, p in ipairs(POISONS) do
        local family, rank = p.name:lower():match("^(.-) poison(.*)$")
        local qFamily, qRank = q:match("^(%S+)(.*)$")
        qRank = (qRank or ""):gsub("^ poison", "")
        if family and qFamily and family:find(qFamily, 1, true) == 1 and qRank == rank then
            if found then return nil end      -- ambiguous
            found = p.id
        end
    end
    return found
end

local function PrintStatus()
    for _, k in ipairs(SLOTS) do
        local equipped, has, left = SlotState(k)
        local state
        if not DB[k] then state = "no poison chosen"
        elseif not equipped then state = "no weapon equipped"
        elseif has then state = FormatLeft(left) .. " left"
        else state = "no poison applied" end
        local bags = DB[k] and string.format(" (%d in bags)", ItemCount(DB[k])) or ""
        Print(string.format("%s: %s%s, %s.", SLOT_LABEL[k], ItemName(DB[k]), bags, state))
    end
end

local function Help()
    Print("Commands (/poison or /pmgr):")
    print("  /poison - Open settings (or left-click the minimap button)")
    print("  /poison mh <poison> or /poison oh <poison> - Choose a weapon's poison, e.g. /poison mh instant 5, /poison oh deadly 4, /poison oh none")
    print("  /poison status - Show each weapon's poison, time left and bag count")
    print("  /poison macro - Put the PoisonMgr macro on your cursor")
    print("  /poison minimap - Show or hide the minimap button")
    print("  /poison debug - Turn troubleshooting messages on or off (off by default)")
end

SLASH_POISONMANAGER1 = "/poison"
SLASH_POISONMANAGER2 = "/pmgr"
SlashCmdList.POISONMANAGER = function(msg)
    if not DB then return end
    local cmd, rest = strtrim(msg or ""):match("^(%S*)%s*(.-)$")
    cmd = cmd:lower()
    if cmd == "" or cmd == "config" then ToggleConfig()
    elseif cmd == "mh" or cmd == "oh" then
        if rest:lower() == "none" then SetPoison(cmd, nil) Print(SLOT_LABEL[cmd] .. " poison cleared.") return end
        local id = MatchPoison(rest)
        if id then
            SetPoison(cmd, id)
            Print(SLOT_LABEL[cmd] .. " poison set to " .. ItemName(id) .. ".")
        else
            Print("Didn't recognize \"" .. rest .. "\". Try something like \"instant 5\" or \"Deadly Poison IV\".")
        end
    elseif cmd == "status" then PrintStatus()
    elseif cmd == "macro" then PickupPoisonMacro()
    elseif cmd == "minimap" then
        SetMinimapShown(DB.hideMinimap)
        Print("Minimap button " .. (DB.hideMinimap and "hidden." or "shown."))
    elseif cmd == "debug" then
        DB.debug = not DB.debug
        Print("Debug messages " .. (DB.debug and "on." or "off."))
    else Help() end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
local queued = false
local function SoonRecompute()          -- coalesces bursts of BAG_UPDATE
    if queued then return end
    queued = true
    C_Timer.After(0.3, function() queued = false Recompute() end)
end

ev:RegisterEvent("ADDON_LOADED")
ev:SetScript("OnEvent", function(self, event, arg1, _, arg3)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        self:UnregisterEvent("ADDON_LOADED")
        PoisonManagerDB = PoisonManagerDB or {}
        DB = PoisonManagerDB
        for k, v in pairs(DEFAULTS) do if DB[k] == nil then DB[k] = v end end
        DB.shown, DB.locked, DB.point, DB.relPoint, DB.x, DB.y = nil   -- old icon settings (v1.1 tests)
        local _, class = UnitClass("player")
        if class ~= "ROGUE" then return end         -- nothing to do for other classes
        CreateMinimapButton()
        for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "BAG_UPDATE",
            "UNIT_INVENTORY_CHANGED", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_REGEN_ENABLED",
            "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE", "TRADE_SKILL_UPDATE",
            "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_INTERRUPTED", "GET_ITEM_INFO_RECEIVED" }) do
            pcall(self.RegisterEvent, self, e)        -- skip any event this client lacks
        end
        C_Timer.NewTicker(15, function() Recompute() end)   -- poison timers tick down
        return
    end

    if event == "TRADE_SKILL_SHOW" then tradeOpen = true
    elseif event == "TRADE_SKILL_CLOSE" then
        tradeOpen, craft.weOpened, craft.left, problem = false, false, 0, nil
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        if not BY_ID[arg1] then return end
        if config and config:IsShown() then config.Refresh() end
    elseif event == "UNIT_INVENTORY_CHANGED" then
        if arg1 ~= "player" then return end
        for _, k in ipairs(SLOTS) do           -- poison landed: stop skipping that slot
            local _, has, left = SlotState(k)
            if has and left > pendingLeft[k] + 5 then pending[k], pendingLeft[k] = 0, left end
        end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" or event == "UNIT_SPELLCAST_INTERRUPTED" then
        if arg1 ~= "player" or craft.left <= 0 then return end
        if SpellName(arg3) ~= craft.name then return end
        craft.left = (event == "UNIT_SPELLCAST_SUCCEEDED") and craft.left - 1 or 0
        if craft.left <= 0 and event == "UNIT_SPELLCAST_SUCCEEDED" then
            Debug("Done crafting " .. craft.name .. ".")
            if DB.autoClose and craft.weOpened and CloseTradeSkill then CloseTradeSkill() end
        end
    end
    SoonRecompute()
end)
