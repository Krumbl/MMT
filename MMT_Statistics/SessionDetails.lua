-- MMT Statistics: Session Details, opened from MMT Live Statistics. Every event of
-- a session (LiveData.lua), newest first, in two tabs:
--   Items/Gold:     Time | Source | Source Name | Item or coins | Worth | Character
--   XP/Reputation:  Time | Type | Source | Source Name | Gained | Faction | Character
-- Filters: source, type and character. A dropdown picks the period: the running
-- session, this character's other sessions of the day, or an earlier day (30 days).
-- Worth: greys their vendor price, other items the looter's worth (its Auctionator
-- price, else the vendor price), else the recipient's, else this client's. Character: who got it (with master loot: the character the master
-- looter gave it to).

local _, mod = ...
local MMT = MMT
local M = mod.M
local A = { 0.31, 0.70, 1.00 }
local EV = mod.EV

local win
local ROW_H, ROWS = 16, 18
local WIN_W = 790

local state = { tab = "ITEMS", period = "cur", src = "ALL", kind = "ALL", char = "ALL", rarity = "ALL", offset = 0 }

-- columns per tab: { title, x, width, justify }
local COLS = {
    ITEMS = {
        { "Time", 8, 58 }, { "Source", 70, 62 }, { "Source Name", 136, 170 }, { "Item", 310, 270 },
        { "Worth", 584, 80, "RIGHT" }, { "Character", 676, 106 },
    },
    XP = {
        { "Time", 8, 58 }, { "Type", 70, 34 }, { "Source", 108, 62 }, { "Source Name", 174, 214 },
        { "Gained", 392, 80, "RIGHT" }, { "Faction", 486, 186 }, { "Character", 676, 106 },
    },
}
local MAX_COLS = 7

local function Num(n)
    n = math.floor((n or 0) + 0.5)
    local s = tostring(math.abs(n))
    local k
    repeat s, k = s:gsub("^(%d+)(%d%d%d)", "%1,%2") until k == 0
    return (n < 0 and "-" or "") .. s
end

local function Period()
    for _, e in ipairs(mod.LivePeriods()) do
        if e.key == state.period then return e.period, e end
    end
    state.period = "cur"
    return mod.LiveCurrentPeriod()
end

local function Matches(ev)
    local k = ev[EV.K]
    if state.char ~= "ALL" and ev[EV.C] ~= state.char then return false end
    if state.src ~= "ALL" and ev[EV.S] ~= state.src then return false end
    if state.tab == "ITEMS" then
        if k ~= "i" and k ~= "m" then return false end
        -- a rarity: items of that quality only (no coins)
        if state.rarity ~= "ALL" then
            if k ~= "i" then return false end
            local q = mod.LiveItemOf(ev)
            if q ~= state.rarity then return false end
        end
        if state.kind == "MONEY" then return k == "m" end
        if state.kind == "EQUIP" or state.kind == "OTHER" then
            if k ~= "i" then return false end
            local _, _, equip = mod.LiveItemOf(ev)
            return (equip and true or false) == (state.kind == "EQUIP")
        end
        return true
    end
    if k ~= "x" and k ~= "r" then return false end
    if state.kind == "XP" then return k == "x" end
    if state.kind == "REP" then return k == "r" end
    return true
end

-- the shown events, newest first
local function Rows()
    local list = mod.LiveEvents(Period(), Matches)
    local out = {}
    for i = #list, 1, -1 do out[#out + 1] = list[i] end
    table.sort(out, function(a, b) return a[EV.T] > b[EV.T] end)
    return out
end

local function SourceChoices()
    local l = { { value = "ALL", text = "All" }, { value = "C", text = "Corpse" }, { value = "Q", text = "Quest" } }
    if state.tab == "ITEMS" then
        for _, v in ipairs({ { "G", "Gathered" }, { "V", "Vendor" }, { "T", "Trade" }, { "M", "Mail" }, { "A", "Auction" } }) do
            l[#l + 1] = { value = v[1], text = v[2] }
        end
    end
    l[#l + 1] = { value = "O", text = "Other" }
    return l
end
local function KindChoices()
    if state.tab == "ITEMS" then
        return { { value = "ALL", text = "All" }, { value = "MONEY", text = "Money" },
                 { value = "EQUIP", text = "Equipment" }, { value = "OTHER", text = "Other Items" } }
    end
    return { { value = "ALL", text = "All" }, { value = "XP", text = "Experience" }, { value = "REP", text = "Reputation" } }
end
local RARITY = { { 0, "Poor" }, { 1, "Common" }, { 2, "Uncommon" }, { 3, "Rare" }, { 4, "Epic" }, { 5, "Legendary" } }
local function RarityChoices()
    local l = { { value = "ALL", text = "All" } }
    for _, r in ipairs(RARITY) do
        local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[r[1]]
        l[#l + 1] = { value = r[1], text = c and c.hex and (c.hex .. r[2] .. "|r") or r[2] }
    end
    return l
end
local function CharChoices()
    local p = Period()
    local seen, keys = {}, {}
    for _, key in ipairs(mod.LivePeriodChars(p)) do seen[key] = true keys[#keys + 1] = key end
    for _, ev in ipairs(mod.LiveEvents(p)) do
        local key = ev[EV.C]
        if key and not seen[key] then seen[key] = true keys[#keys + 1] = key end
    end
    local l = { { value = "ALL", text = "ALL" } }
    local named = {}
    for _, key in ipairs(keys) do named[#named + 1] = { value = key, text = MMT.ShownName(key) } end
    table.sort(named, function(a, b) return a.text < b.text end)
    for _, e in ipairs(named) do l[#l + 1] = e end
    return l
end
local function PeriodChoices()
    local l = {}
    for _, e in ipairs(mod.LivePeriods()) do l[#l + 1] = { value = e.key, text = e.text } end
    return l
end

function mod.PlaceSessionDetails()
    if not win then return end
    win:ClearAllPoints()
    local pos = M.db.sessionDetailsPos
    if pos then win:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else win:SetPoint("CENTER", 0, 80) end
end

local function Header(i, col)
    local fs = win.head[i]
    fs:ClearAllPoints()
    if not col then fs:SetText("") return end
    fs:SetPoint("TOPLEFT", win, "TOPLEFT", col[2], win.headY)
    fs:SetWidth(col[3])
    fs:SetJustifyH(col[4] or "LEFT")
    fs:SetText(col[1])
end

local function PlaceCells()
    local cols = COLS[state.tab]
    for i = 1, MAX_COLS do Header(i, cols[i]) end
    for _, row in ipairs(win.rows) do
        for i = 1, MAX_COLS do
            local fs, col = row.cells[i], cols[i]
            fs:ClearAllPoints()
            if col then
                fs:SetPoint("LEFT", row, "LEFT", col[2] - 4, 0)
                fs:SetWidth(col[3])
                fs:SetJustifyH(col[4] or "LEFT")
                fs:Show()
            else
                fs:Hide()
            end
        end
    end
end

local function SetTab(tab)
    if state.tab == tab then return end
    state.tab, state.src, state.kind, state.rarity, state.offset = tab, "ALL", "ALL", "ALL", 0
    PlaceCells()
    mod.RedrawSessionDetails()
end

local function Build()
    if win then return win end
    local UI = MMT.UI
    win = CreateFrame("Frame", "MMTSessionDetails", UIParent)
    win:SetSize(WIN_W, 120 + ROW_H * (ROWS + 1))
    win:SetFrameStrata("DIALOG")
    win:SetClampedToScreen(true)
    win:SetMovable(true)
    win:EnableMouse(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", win.StartMoving)
    win:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p, _, rp, x, y = self:GetPoint()
        M.db.sessionDetailsPos = { p, rp, x, y }
    end)
    mod.PlaceSessionDetails()
    UI.Fill(win, 0.05, 0.05, 0.06, 0.94)
    UI.Border(win, A[1], A[2], A[3], 0.45)
    if UI.CloseOnEscape then UI.CloseOnEscape(win) end

    local title = UI.Label(win, "Session Details", "GameFontNormal")
    title:SetPoint("TOPLEFT", 10, -9)
    title:SetTextColor(A[1], A[2], A[3])
    local x = UI.Button(win, 20, "x", function() win:Hide() end)
    x:SetPoint("TOPRIGHT", -6, -5)
    win.period = UI.Dropdown(win, 330, "Period", PeriodChoices, function() return state.period end,
        function(v) state.period, state.char, state.offset = v, "ALL", 0 mod.RedrawSessionDetails() end)
    win.period:SetPoint("RIGHT", x, "LEFT", -8, 0)
    UI.Tooltip(win.period, "Period", "The running session, this character's other sessions of the day, or an earlier day (the sessions of a day that is over are one). Kept for 30 days.")

    -- tabs
    win.tabs = {}
    for i, t in ipairs({ { "ITEMS", "Items/Gold" }, { "XP", "XP/Reputation" } }) do
        local b = CreateFrame("Button", nil, win)
        b:SetSize(110, 20)
        b:SetPoint("TOPLEFT", 8 + (i - 1) * 114, -32)
        b.bg = b:CreateTexture(nil, "BACKGROUND")
        b.bg:SetAllPoints()
        b.line = b:CreateTexture(nil, "BORDER")
        b.line:SetPoint("BOTTOMLEFT") b.line:SetPoint("BOTTOMRIGHT")
        b.line:SetHeight(2)
        b.line:SetColorTexture(A[1], A[2], A[3], 1)
        b.text = UI.Label(b, t[2])
        b.text:SetPoint("CENTER")
        b.key = t[1]
        b:SetScript("OnClick", function() SetTab(t[1]) end)
        win.tabs[i] = b
    end
    local tabLine = win:CreateTexture(nil, "BORDER")
    tabLine:SetColorTexture(1, 1, 1, 0.12)
    tabLine:SetHeight(1)
    tabLine:SetPoint("TOPLEFT", 6, -52) tabLine:SetPoint("TOPRIGHT", -6, -52)

    -- filters
    win.fSrc = UI.Dropdown(win, 170, "Source", SourceChoices, function() return state.src end,
        function(v) state.src, state.offset = v, 0 mod.RedrawSessionDetails() end)
    win.fSrc:SetPoint("TOPLEFT", 8, -58)
    win.fKind = UI.Dropdown(win, 180, "Type", KindChoices, function() return state.kind end,
        function(v) state.kind, state.offset = v, 0 mod.RedrawSessionDetails() end)
    win.fKind:SetPoint("LEFT", win.fSrc, "RIGHT", 8, 0)
    win.fChar = UI.Dropdown(win, 190, "Character", CharChoices, function() return state.char end,
        function(v) state.char, state.offset = v, 0 mod.RedrawSessionDetails() end)
    win.fChar:SetPoint("LEFT", win.fKind, "RIGHT", 8, 0)
    win.fRarity = UI.Dropdown(win, 190, "Rarity", RarityChoices, function() return state.rarity end,
        function(v) state.rarity, state.offset = v, 0 mod.RedrawSessionDetails() end)
    win.fRarity:SetPoint("LEFT", win.fChar, "RIGHT", 8, 0)
    UI.Tooltip(win.fRarity, "Rarity", "Items of one quality only (Poor = grey, Common = white, Uncommon = green, Rare = blue, Epic = purple). Coins don't show then.")
    UI.Tooltip(win.fSrc, "Source", "Corpse: looted from an NPC (or its experience / reputation). Quest: quest rewards. Gathered: nodes, chests, skinning and fishing. Other: where it came from is not known (e.g. containers, exploring).")
    UI.Tooltip(win.fKind, "Type", "Items/Gold: money, equipment (anything that goes in an equipment slot, usable by the class or not) or other items. XP/Reputation: experience or reputation.")

    -- table
    win.headY = -88
    win.head = {}
    for i = 1, MAX_COLS do
        local h = UI.Label(win, "", "GameFontNormalSmall")
        h:SetTextColor(A[1], A[2], A[3])
        h:SetWordWrap(false)
        win.head[i] = h
    end
    win.rows = {}
    for r = 1, ROWS do
        local y = win.headY - ROW_H * r
        local row = CreateFrame("Button", nil, win)
        row:SetPoint("TOPLEFT", 4, y + 2)
        row:SetSize(WIN_W - 8, ROW_H)
        row.bg = row:CreateTexture(nil, "BACKGROUND", nil, 1)
        row.bg:SetAllPoints()
        row.bg:SetColorTexture(1, 1, 1, r % 2 == 0 and 0.03 or 0)
        row.cells = {}
        for i = 1, MAX_COLS do
            local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            fs:SetWordWrap(false)
            row.cells[i] = fs
        end
        row:SetScript("OnEnter", function(self)
            local ev = self.ev
            if not ev then return end
            GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
            local link = ev[EV.L] and ev[EV.K] == "i" and ev[EV.L]:match("|H(item:[^|]+)|h")
            if link then
                GameTooltip:SetHyperlink(link)
                local w, how, byLooter = mod.LiveItemWorth(ev)
                if w then
                    GameTooltip:AddLine(("Worth: %s (%s%s)"):format(mod.Money(w), how == "vendor" and "vendor price" or "Auctionator",
                        byLooter and ", by the looter" or ""), 1, 1, 1)
                end
            else
                GameTooltip:SetText(date("%Y-%m-%d %H:%M:%S", ev[EV.T]))
                GameTooltip:AddLine(MMT.ShownName(ev[EV.C] or "?"), 1, 1, 1)
            end
            if ev[EV.NC] then
                local why = ({ V = "Vendor sales: the items were counted with their worth when looted.",
                    T = "From a team member: counted where it came from.", M = "From a team member: counted where it came from.",
                    A = type(ev[EV.CA]) == "number" and "Auction sale: only the price minus the item's worth when looted counts."
                        or "Auction house: not income (bought, returned, outbid - or a sale whose loot MMT doesn't know)." })[ev[EV.S]]
                GameTooltip:AddLine("Not counted. " .. (why or ""), 0.7, 0.7, 0.7, true)
            end
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        row:SetScript("OnClick", function(self)
            -- shift-click: the item into the chat line
            local ev = self.ev
            if ev and ev[EV.K] == "i" and ev[EV.L] and IsModifiedClick and IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then
                ChatEdit_InsertLink(ev[EV.L])
            end
        end)
        row:EnableMouseWheel(false)
        win.rows[r] = row
    end
    local ty = win.headY - ROW_H * (ROWS + 1) - 6
    local line = win:CreateTexture(nil, "BORDER")
    line:SetColorTexture(1, 1, 1, 0.15)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", 6, ty + 3) line:SetPoint("TOPRIGHT", -6, ty + 3)
    win.total = UI.Label(win, "", "GameFontHighlightSmall")
    win.total:SetPoint("TOPLEFT", 10, ty - 2)
    win.total:SetPoint("TOPRIGHT", -10, ty - 2)
    win.total:SetJustifyH("LEFT")
    win.sub = UI.Label(win, "", "GameFontNormalSmall")
    win.sub:SetPoint("LEFT", title, "RIGHT", 10, 0)
    win.sub:SetTextColor(0.6, 0.6, 0.6)

    win:EnableMouseWheel(true)
    win:SetScript("OnMouseWheel", function(_, delta)
        state.offset = math.max(0, state.offset - delta * 3)
        mod.RedrawSessionDetails()
    end)
    PlaceCells()
    win:Hide()
    return win
end

local function CellsFor(ev)
    local t = { date("%H:%M:%S", ev[EV.T]) }
    local k, a = ev[EV.K], ev[EV.A] or 0
    local srcName = ev[EV.N] or "|cff888888unknown|r"
    local char = ev[EV.C] and MMT.ShownName(ev[EV.C]) or "?"
    if state.tab == "ITEMS" then
        local src = ev[EV.S]
        t[2] = mod.SOURCE_NAMES[src] or "Other"
        -- a trade / mail partner of the team: its privacy name
        t[3] = (src == "T" or src == "M") and ev[EV.N] and mod.LiveWho(ev[EV.N]) or srcName
        local nc = ev[EV.NC]
        if k == "m" then
            t[4] = mod.Money(a) .. (ev[EV.CNT] and (" for %d %s"):format(ev[EV.CNT], ev[EV.CNT] == 1 and "item" or "items") or "")
            -- not counted: grey; an auction sale's counted difference in the Worth column
            t[5] = type(ev[EV.CA]) == "number" and ((ev[EV.CA] >= 0 and "+" or "-") .. mod.Money(math.abs(ev[EV.CA]))) or ""
        else
            t[4] = ("%d x %s"):format(a, ev[EV.L] or "?")
            local w, how = mod.LiveItemWorth(ev)
            -- (no worth, or one that can't be sold: "-"; the vendor price in grey)
            t[5] = (w and w > 0) and (how == "vendor" and ("|cffaaaaaa%s|r"):format(mod.Money(w)) or mod.Money(w)) or "-"
            if nc and w and w > 0 then t[5] = ("|cff777777(%s)|r"):format(mod.Money(w)) end
        end
        if nc then
            for i = 2, 4 do t[i] = "|cff888888" .. tostring(t[i]):gsub("|r", "|r|cff888888") .. "|r" end
        end
        t[6] = char
    else
        t[2] = k == "x" and "XP" or "Rep"
        t[3] = mod.SOURCE_NAMES[ev[EV.S]] or "Other"
        t[4] = srcName
        t[5] = (k == "r" and a > 0) and ("+" .. Num(a)) or Num(a)
        t[6] = k == "r" and (ev[EV.L] or "?") or ""
        t[7] = char
    end
    return t
end

function mod.RedrawSessionDetails()
    if not (win and win:IsShown()) then return end
    for _, b in ipairs(win.tabs) do
        local on = b.key == state.tab
        b.bg:SetColorTexture(1, 1, 1, on and 0.08 or 0.03)
        b.line:SetShown(on)
        b.text:SetTextColor(on and A[1] or 0.7, on and A[2] or 0.7, on and A[3] or 0.7)
    end
    win.fRarity:SetShown(state.tab == "ITEMS")
    for _, d in ipairs({ win.period, win.fSrc, win.fKind, win.fChar, win.fRarity }) do d.Refresh() end
    local rows = Rows()
    state.offset = math.max(0, math.min(state.offset, #rows - ROWS))
    for i, row in ipairs(win.rows) do
        local ev = rows[i + state.offset]
        row.ev = ev
        local cells = ev and CellsFor(ev) or {}
        for c = 1, MAX_COLS do row.cells[c]:SetText(cells[c] or "") end
    end
    -- totals of what is shown
    local total
    if state.tab == "ITEMS" then
        -- counted only (as the live window); not counted rows are added up apart
        local copper, items, worth, ncMoney, ncItems = 0, 0, 0, 0, 0
        for _, ev in ipairs(rows) do
            if ev[EV.K] == "m" then
                if ev[EV.NC] then
                    ncMoney = ncMoney + (ev[EV.A] or 0)
                    if type(ev[EV.CA]) == "number" then copper = copper + ev[EV.CA] end
                else copper = copper + (ev[EV.A] or 0) end
            elseif ev[EV.NC] then
                ncItems = ncItems + (ev[EV.A] or 0)
            else
                items = items + (ev[EV.A] or 0)
                worth = worth + (mod.LiveItemWorth(ev) or 0)
            end
        end
        -- Total = Money + Worth: the live window's "Gold" for the same rows
        total = ("%d %s   |cffaaaaaaMoney|r %s   |cffaaaaaaItems|r %s   |cffaaaaaaWorth|r %s   |cffaaaaaaTotal|r %s"):format(#rows, #rows == 1 and "entry" or "entries",
            mod.Money(copper), Num(items), mod.Money(worth), mod.Money(copper + worth))
        if ncMoney > 0 or ncItems > 0 then
            total = total .. ("   |cff888888not counted: %s, %s %s|r"):format(mod.Money(ncMoney), Num(ncItems), ncItems == 1 and "item" or "items")
        end
    else
        local xp, rep = 0, 0
        for _, ev in ipairs(rows) do
            if ev[EV.K] == "x" then xp = xp + (ev[EV.A] or 0) else rep = rep + (ev[EV.A] or 0) end
        end
        total = ("%d %s   |cffaaaaaaExperience|r %s   |cffaaaaaaReputation|r %s"):format(#rows, #rows == 1 and "entry" or "entries", Num(xp), Num(rep))
    end
    if #rows == 0 then total = "|cff999999Nothing in this period yet.|r" end
    win.total:SetText(total)
    win.sub:SetText(#rows > ROWS and ("scroll for more (%d-%d of %d)"):format(state.offset + 1, math.min(#rows, state.offset + ROWS), #rows) or "")
end

-- LiveData.lua / LiveTracker.lua: new events (redrawn twice a second at most), a new session
local redrawSoon = MMT.Coalesce(function() mod.RedrawSessionDetails() end, 0.5)
function mod.SessionDetailsChanged()
    if win and win:IsShown() then redrawSoon() end
end

function mod.ToggleSessionDetails()
    Build()
    if win:IsShown() then win:Hide() else win:Show() mod.RedrawSessionDetails() end
end

-- profile switch / synced positions: the window goes to its saved place
do
    local old = M.OnProfileChanged
    M.OnProfileChanged = function(...)
        if old then old(...) end
        mod.PlaceSessionDetails()
    end
end
