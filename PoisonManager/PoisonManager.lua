-- Poison Manager (WoW Forever)
-- One icon: each click puts the next poison on the next weapon that needs it.
-- If that poison isn't in your bags, the click opens Poisons and the next
-- click crafts a batch.  Event-driven, no always-on OnUpdate.

local ADDON = ...

local SLOTS      = { "mh", "oh" }
local SLOT_ID    = { mh = 16, oh = 17 }
local SLOT_LABEL = { mh = "Main Hand", oh = "Off Hand" }
local SLOT_SHORT = { mh = "MH", oh = "OH" }
local POISONS_SPELL = 2842          -- the Poisons tradeskill
local PENDING_TIME  = 5             -- seconds a slot is skipped after a click applies to it
local DEFAULT_ICON  = "Interface\\Icons\\Ability_Poisons"

local DEFAULTS = {
    mh = 8927,          -- Instant Poison V
    oh = 8985,          -- Deadly Poison IV
    refresh = 5,        -- minutes left before a poison counts as "needs refreshing"
    batch = 5,          -- how many to craft per craft click
    autoClose = true,   -- close the Poisons window when the batch finishes
    shown = true,
    locked = false,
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
    if DB and DB.debug then print("|cff88ccffPoisonMgr debug:|r", ...) end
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
    return BY_ID[id] and BY_ID[id].name or ("item " .. id)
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
    return (not has) or left < DB.refresh * 60
end

local function FormatLeft(sec)
    if sec >= 60 then return math.floor(sec / 60) .. "m" end
    return math.floor(sec) .. "s"
end

---------------------------------------------------------------------------
-- Tradeskill (Poisons window)
---------------------------------------------------------------------------
local tradeOpen = false
local craft = { left = 0, name = nil, weOpened = false }

local function PoisonsOpen()
    return tradeOpen and GetTradeSkillLine and GetTradeSkillLine() == POISONS_NAME
end

-- index and number craftable of the recipe that makes itemID
local function FindRecipe(itemID)
    if not GetNumTradeSkills then return nil end
    if ExpandTradeSkillSubClass then ExpandTradeSkillSubClass(0) end
    local name = ItemName(itemID)
    for i = 1, GetNumTradeSkills() do
        local rName, kind, avail = GetTradeSkillInfo(i)
        if kind ~= "header" then
            local link = GetTradeSkillItemLink and GetTradeSkillItemLink(i)
            local made = link and tonumber(link:match("item:(%d+)"))
            if made == itemID or rName == name then return i, avail or 0 end
        end
    end
end

local function ReportMissingReagents(index, itemID)
    local missing = {}
    for r = 1, (GetTradeSkillNumReagents(index) or 0) do
        local rName, _, need, have = GetTradeSkillReagentInfo(index, r)
        if rName and need and (have or 0) < need then
            missing[#missing + 1] = string.format("%s (%d/%d)", rName, have or 0, need)
        end
    end
    Print("Not enough reagents for " .. ItemName(itemID) .. ": " ..
        (#missing > 0 and table.concat(missing, ", ") or "check the Poisons window"))
end

local function CraftPoison(itemID)
    local index, avail = FindRecipe(itemID)
    if not index then
        Print("Couldn't find " .. ItemName(itemID) .. " in Poisons. You may not know it yet, " ..
            "or a search/filter in the Poisons window is hiding it.")
        return
    end
    if avail < 1 then ReportMissingReagents(index, itemID) return end
    local n = math.min(DB.batch, avail)
    craft.left, craft.name = n, ItemName(itemID)
    Print(string.format("Crafting %d x %s. Click again when it's done to apply.", n, craft.name))
    DoTradeSkill(index, n)
end

---------------------------------------------------------------------------
-- Deciding the next click
---------------------------------------------------------------------------
-- { kind = "apply"|"open"|"craft"|"none", key = slot, id = itemID }
local function NextAction(force)
    local key
    for _, k in ipairs(SLOTS) do
        if NeedsPoison(k) then key = k break end
    end
    if not key and force then          -- shift-click: refresh the one with least time left
        local best
        for _, k in ipairs(SLOTS) do
            local equipped, _, left = SlotState(k)
            if DB[k] and equipped and pending[k] <= GetTime() and (not best or left < best) then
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
-- The icon (secure button)
---------------------------------------------------------------------------
local button, current
local OpenPicker, ToggleConfig      -- defined further down

local function UpdateLook()
    if not button then return end
    local a = current or { kind = "none" }
    local id = a.id or DB.mh or DB.oh
    button.icon:SetTexture(ItemIcon(id))
    button.icon:SetDesaturated(a.kind == "none")
    button.count:SetText(a.id and ItemCount(a.id) or "")
    local mark = { open = "|cffffd100Open|r", craft = "|cffffd100Craft|r" }
    button.state:SetText(mark[a.kind] or "")
    local parts = {}
    for _, k in ipairs(SLOTS) do
        if DB[k] then
            local equipped, has, left = SlotState(k)
            if equipped then
                local color = (not has) and "ff4444" or (left < DB.refresh * 60 and "ffd100" or "66dd66")
                parts[#parts + 1] = string.format("|cff%s%s %s|r", color, SLOT_SHORT[k],
                    has and FormatLeft(left) or "--")
            end
        end
    end
    button.timers:SetText(table.concat(parts, "  "))
end

-- Sets what the next left-click will do.  Only possible out of combat;
-- in combat the button keeps whatever was set last.
local function Recompute(force)
    if not button or not DB then return end
    if InCombatLockdown() then UpdateLook() return end   -- keep the plan the button already has
    current = NextAction(force)
    local a = current
    if a.kind == "apply" then
        button:SetAttribute("type", "macro")
        button:SetAttribute("macrotext", "/use item:" .. a.id .. "\n/use " .. SLOT_ID[a.key])
    elseif a.kind == "open" then
        button:SetAttribute("type", "spell")
        button:SetAttribute("spell", POISONS_NAME)
    else
        button:SetAttribute("type", "none")       -- craft runs in PostClick
    end
    UpdateLook()
end

local function ShowTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Poison Manager")
    for _, k in ipairs(SLOTS) do
        local equipped, has, left = SlotState(k)
        local status
        if not DB[k] then status = "|cff888888not set|r"
        elseif not equipped then status = "|cff888888no weapon|r"
        elseif has then status = FormatLeft(left) .. " left"
        else status = "|cffff4444no poison|r" end
        GameTooltip:AddDoubleLine(SLOT_LABEL[k] .. ": " .. ItemName(DB[k]),
            status .. (DB[k] and ("  (" .. ItemCount(DB[k]) .. " in bags)") or ""), 1, 1, 1, 1, 1, 1)
    end
    local a = current or { kind = "none" }
    local nextText = {
        apply = a.id and ("Apply " .. ItemName(a.id) .. " to " .. SLOT_LABEL[a.key]),
        open  = a.id and ("None in bags: open " .. POISONS_NAME .. " to craft " .. ItemName(a.id)),
        craft = a.id and ("Craft " .. ItemName(a.id)),
        none  = "Both weapons are poisoned",
    }
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click: " .. (nextText[a.kind] or "nothing"), 0.4, 0.87, 0.4, true)
    GameTooltip:AddLine("Shift-click: refresh the poison with least time left", 0.7, 0.7, 0.7)
    GameTooltip:AddLine("Right-click: choose poisons", 0.7, 0.7, 0.7)
    if not DB.locked then GameTooltip:AddLine("Drag to move", 0.7, 0.7, 0.7) end
    if a.kind == "apply" and a.replace then
        GameTooltip:AddLine("If the game asks to replace the current poison, click Yes.", 1, 0.82, 0, true)
    end
    GameTooltip:Show()
end

local function CreateButton()
    local b = CreateFrame("Button", "PoisonManagerButton", UIParent, "SecureActionButtonTemplate")
    b:SetSize(40, 40)
    b:SetPoint(DB.point or "CENTER", UIParent, DB.relPoint or "CENTER", DB.x or 0, DB.y or -150)
    b:SetMovable(true)
    b:SetClampedToScreen(true)
    b:RegisterForClicks("AnyUp")
    b:RegisterForDrag("LeftButton")
    b:SetAttribute("*type2", "none")           -- right-click never casts anything

    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")

    b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    b.count:SetPoint("BOTTOMRIGHT", -2, 2)
    b.state = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.state:SetPoint("TOP", 0, -2)
    b.timers = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.timers:SetPoint("TOP", b, "BOTTOM", 0, -2)

    b:SetScript("PreClick", function(self, mouse)
        if mouse == "LeftButton" and not InCombatLockdown() then
            Recompute(IsShiftKeyDown())
        end
    end)
    b:SetScript("PostClick", function(self, mouse)
        if mouse == "RightButton" then ToggleConfig() return end
        local a = current
        if not a then return end
        if a.kind == "apply" then
            pending[a.key] = GetTime() + PENDING_TIME
            Debug("applying", ItemName(a.id), "to", a.key)
        elseif a.kind == "open" then
            craft.weOpened = true
            Print("No " .. ItemName(a.id) .. " in your bags. Opening " .. POISONS_NAME ..
                ", click again to craft.")
        elseif a.kind == "craft" and not InCombatLockdown() then
            CraftPoison(a.id)
        elseif a.kind == "none" then
            Print("Both weapons are poisoned. Shift-click to refresh anyway.")
        end
        if C_Timer then C_Timer.After(0.2, function() Recompute() end) end
    end)
    b:SetScript("OnDragStart", function(self)
        if not DB.locked and not InCombatLockdown() then self:StartMoving() end
    end)
    b:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        DB.point, DB.relPoint, DB.x, DB.y = point, relPoint, x, y
    end)
    b:SetScript("OnEnter", ShowTooltip)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    button = b
end

local function SetShown(show)
    DB.shown = show
    if InCombatLockdown() then
        Print("Can't show or hide the icon in combat, try again after.")
        return
    end
    if show then button:Show() else button:Hide() end
end

---------------------------------------------------------------------------
-- Settings window and poison picker
---------------------------------------------------------------------------
local config, picker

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

local function Stepper(parent, label, y, get, set, min, max, suffix)
    local text = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    text:SetPoint("TOPLEFT", 16, y)
    text:SetText(label)
    local value = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    value:SetPoint("TOPRIGHT", -46, y)
    local function Show() value:SetText(get() .. (suffix or "")) end
    local function Btn(txt, delta, x)
        local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
        b:SetSize(22, 20)
        b:SetPoint("TOPRIGHT", x, y + 3)
        b:SetText(txt)
        b:SetScript("OnClick", function()
            set(math.max(min, math.min(max, get() + delta)))
            Show()
            Recompute()
        end)
    end
    Btn("-", -1, -102)
    Btn("+", 1, -18)
    Show()
    return Show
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
    config = MakeFrame("PoisonManagerConfig", 300, 270, "Poison Manager")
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
    local refreshShow = Stepper(config, "Refresh under", y,
        function() return DB.refresh end, function(v) DB.refresh = v end, 0, 30, " min")
    y = y - 30
    local batchShow = Stepper(config, "Craft per click", y,
        function() return DB.batch end, function(v) DB.batch = v end, 1, 20)
    y = y - 30
    local checks = {
        Check(config, "Show icon", y, function() return DB.shown end, SetShown),
        Check(config, "Lock icon position", y - 26,
            function() return DB.locked end, function(v) DB.locked = v end),
        Check(config, "Close Poisons window after crafting", y - 52,
            function() return DB.autoClose end, function(v) DB.autoClose = v end),
    }

    config.Refresh = function()
        for k, b in pairs(config.slotButtons) do
            b:SetText(ItemName(DB[k]))
            b.iconTex:SetTexture(DB[k] and ItemIcon(DB[k]) or nil)
        end
        refreshShow()
        batchShow()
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
        picker = MakeFrame("PoisonManagerPicker", 250, (#POISONS + 1) * ROW + 40, "Choose poison")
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
        Print(string.format("%s: %s (%d in bags) - %s", SLOT_LABEL[k], ItemName(DB[k]), ItemCount(DB[k]),
            not equipped and "no weapon" or (has and (FormatLeft(left) .. " left") or "no poison")))
    end
end

local function Help()
    Print("commands (/poison or /pmgr):")
    print("  /poison - open settings (or right-click the icon)")
    print("  /poison mh <poison>, /poison oh <poison> - e.g. /poison mh instant 5, /poison oh deadly 4, /poison oh none")
    print("  /poison status - what's on each weapon")
    print("  /poison show | hide | lock | unlock | reset (moves the icon back to the middle)")
    print("  /poison debug - toggle debug messages")
    print("  Keybind: make a macro with /click PoisonManagerButton")
end

SLASH_POISONMANAGER1 = "/poison"
SLASH_POISONMANAGER2 = "/pmgr"
SlashCmdList.POISONMANAGER = function(msg)
    if not DB then return end
    local cmd, rest = strtrim(msg or ""):match("^(%S*)%s*(.-)$")
    cmd = cmd:lower()
    if cmd == "" or cmd == "config" then ToggleConfig()
    elseif cmd == "mh" or cmd == "oh" then
        if rest:lower() == "none" then SetPoison(cmd, nil) Print(SLOT_LABEL[cmd] .. ": None") return end
        local id = MatchPoison(rest)
        if id then
            SetPoison(cmd, id)
            Print(SLOT_LABEL[cmd] .. ": " .. ItemName(id))
        else
            Print("Didn't recognise \"" .. rest .. "\". Try e.g. \"instant 5\" or \"Deadly Poison IV\".")
        end
    elseif cmd == "status" then PrintStatus()
    elseif cmd == "show" then SetShown(true)
    elseif cmd == "hide" then SetShown(false)
    elseif cmd == "lock" then DB.locked = true Print("Icon locked.")
    elseif cmd == "unlock" then DB.locked = false Print("Icon unlocked, drag to move.")
    elseif cmd == "reset" then
        if InCombatLockdown() then Print("Not in combat.") return end
        DB.point, DB.relPoint, DB.x, DB.y = nil, nil, nil, nil
        button:ClearAllPoints()
        button:SetPoint("CENTER", UIParent, "CENTER", 0, -150)
    elseif cmd == "debug" then
        DB.debug = not DB.debug
        Print("debug " .. (DB.debug and "on" or "off"))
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
        local _, class = UnitClass("player")
        if class ~= "ROGUE" then return end         -- nothing to do for other classes
        CreateButton()
        if not DB.shown then button:Hide() end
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
        tradeOpen, craft.weOpened, craft.left = false, false, 0
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        if not BY_ID[arg1] then return end
        if config and config:IsShown() then config.Refresh() end
    elseif event == "UNIT_INVENTORY_CHANGED" then
        if arg1 ~= "player" then return end
        for _, k in ipairs(SLOTS) do           -- poison landed: stop skipping that slot
            local _, has, left = SlotState(k)
            if has and left > DB.refresh * 60 then pending[k] = 0 end
        end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" or event == "UNIT_SPELLCAST_INTERRUPTED" then
        if arg1 ~= "player" or craft.left <= 0 then return end
        if SpellName(arg3) ~= craft.name then return end
        craft.left = (event == "UNIT_SPELLCAST_SUCCEEDED") and craft.left - 1 or 0
        if craft.left <= 0 and event == "UNIT_SPELLCAST_SUCCEEDED" then
            Print("Done crafting " .. craft.name .. ".")
            if DB.autoClose and craft.weOpened and CloseTradeSkill then CloseTradeSkill() end
        end
    end
    SoonRecompute()
end)
