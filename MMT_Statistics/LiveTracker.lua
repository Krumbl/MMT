-- MMT Statistics: MMT Live Statistics, a small window of its own (option "Show
-- live statistics"): the running session (LiveData.lua) - of the whole team when
-- only team members are in the group, else of the character you play.
--   Simple view:   Session, Kills, XP (or Rep: click it), Gold
--   Extended view: Session, in Combat, Kills (elites), Quests, XP / Rep, XP / Rep
--                  from quests, Gold, Items, Greys, Rares and Epics (with their worth)
-- "Session Details" opens the table of every loot, coin, experience and
-- reputation event (SessionDetails.lua).
-- Redrawn at most once a second after a change, else every second for the clocks.
--
-- With a damage meter of HUF or EllesmereUI loaded, two options make it sit with
-- the meter: liveLook "METER" takes the meter's header band (height, colour, title
-- colour, accent line), background, edge and font, and liveDock ABOVE / BELOW anchors
-- it to a meter window (liveDockWin; LEFT / RIGHT too): above / below it at its width,
-- beside it at its height, following the meter when that is moved, resized or dimmed.
-- liveFill stretches it to line up with the window beside the one it is on (above the
-- right-hand window: up to the top of the left-hand one), so it fills that slot.
-- Dragging it next to a meter window docks it there; dragged away, it is free again. HUF's meter: _G.HUF.db.damageMeter (HUF's public table) and
-- _G.HUF_DamageMeter; EllesmereUI's: _G._EDM_DB.profile.dm, its paint functions
-- (EllesmereUI._ModuleNS.EllesmereUIDamageMeters, so its Style choices carry over) and
-- _G.EllesmereUIDMFrame1. All of it in pcall: anything missing falls back to plain
-- colours / MMT's look.

local _, mod = ...
local MMT = MMT
local M = mod.M

local Safe, IsSecret = MMT.Safe, MMT.IsSecret
local function Plain(v) if v == nil or IsSecret(v) then return nil end return v end
local function Num(f, ...) return tonumber(Plain(Safe(f, ...))) end

local A = { 0.31, 0.70, 1.00 }
local PAD = 4

---------------------------------------------------------------------------
-- The damage meter it can sit with: HUF's (when its meter is on) or EllesmereUI's.
-- Meter() describes it:
--   frames(i)      its window i (HUF_DamageMeter[i] / EllesmereUIDMFrame<i>; nil: not made yet)
--   hdrH, hdr, bg  header band height, its colour and the background's { r, g, b, a }
--   paintHdr / paintBg (optional) the meter's own painters (EllesmereUI: its Style choices)
--   title          title text { r, g, b }; line / border: an accent line under the band /
--                  an edge around the window { r, g, b, a } or nil
--   rowSize, titleSize, Font(fs, size) the meter's font (false: not set)
---------------------------------------------------------------------------
local function HufMeter()
    local H = rawget(_G, "HUF")
    local c = type(H) == "table" and type(H.db) == "table" and H.db.damageMeter
    if type(c) ~= "table" or c.enabled == false then return nil end
    local bg, tc = c.bgColor or { r = 0.04, g = 0.04, b = 0.05 }, c.titleColor or { r = 0.08, g = 0.08, b = 0.09 }
    local ta = (c.titleAlpha or -1) >= 0 and c.titleAlpha or math.min(1, (c.bgAlpha or 0.75) + 0.15)
    local a = type(H.ACCENT) == "table" and H.ACCENT or A
    return {
        kind = "HUF", frames = function(i) return rawget(_G, i == 1 and "HUF_DamageMeter" or ("HUF_DamageMeter" .. i)) end,
        hdrH = c.titleHeight or 20,
        hdr = { tc.r or 0, tc.g or 0, tc.b or 0, ta },
        bg = { bg.r or 0, bg.g or 0, bg.b or 0, c.bgAlpha or 0.75 },
        title = { 1, 1, 1 },
        line = c.titleLine ~= false and { a[1], a[2], a[3], 0.9 } or nil,
        border = c.windowBorder ~= false and { 0.15, 0.15, 0.17, 1 } or nil,
        rowSize = c.fontSize or 12, titleSize = c.titleSize or 11,
        Font = function(fs, size)
            return H.ApplyFont and pcall(H.ApplyFont, fs, c.font, size, c.outline) or false
        end,
    }
end

local function EuiMeter()
    local d = rawget(_G, "_EDM_DB")
    local dm = type(d) == "table" and type(d.profile) == "table" and d.profile.dm
    if type(dm) ~= "table" then return nil end   -- (only made while EllesmereUIDamageMeters is on)
    local eui = rawget(_G, "EllesmereUI")
    local reg = type(eui) == "table" and eui._ModuleNS
    local ns = type(reg) == "table" and reg.EllesmereUIDamageMeters or nil
    local hc = dm.hdrBgColor
    local m = {
        kind = "EUI", frames = function(i) return rawget(_G, "EllesmereUIDMFrame" .. i) end,
        hdrH = dm.hdrHeight or 22,
        hdr = { hc and hc.r or 0x1B / 255, hc and hc.g or 0x1B / 255, hc and hc.b or 0x1B / 255, dm.hdrBgAlpha or 1 },
        bg = { dm.bgR or 0, dm.bgG or 0, dm.bgB or 0, dm.bgAlpha or 0.75 },
        title = { 1, 1, 1 },
        rowSize = dm.fontSize or 11, titleSize = dm.hdrFontSize or 11,
    }
    if ns and ns.DMPaintHeaderBg then m.paintHdr = function(t, c) return pcall(ns.DMPaintHeaderBg, t, c[1], c[2], c[3], c[4]) end end
    if ns and ns.DMPaintWindowBg then m.paintBg = function(t, c) return pcall(ns.DMPaintWindowBg, t, c[1], c[2], c[3], c[4], true, dm.bgTexture) end end
    if dm.hdrTextUseAccent ~= false and ns and ns.DMTitleRGB then
        local ok, r, g, b = pcall(ns.DMTitleRGB)
        if ok and r then m.title = { r, g, b } end
    elseif type(dm.hdrTextColor) == "table" then
        m.title = { dm.hdrTextColor.r or 1, dm.hdrTextColor.g or 1, dm.hdrTextColor.b or 1 }
    end
    m.Font = function(fs, size)
        if type(eui) ~= "table" then return false end
        local ok, path = pcall(eui.GetFontPath, "damageMeters")
        if not ok or type(path) ~= "string" then return false end
        local ok2, flags = pcall(eui.GetFontOutlineFlag, "damageMeters")
        return pcall(fs.SetFont, fs, path, size, (ok2 and type(flags) == "string") and flags or "")
    end
    return m
end

local function Meter() return HufMeter() or EuiMeter() end
local MAX_WINDOWS = 8
-- the meter's windows that are made and shown: { [i] = frame }
local function MeterWindows()
    local m, out = Meter(), {}
    if not m then return out end
    for i = 1, MAX_WINDOWS do
        local w = m.frames(i)
        if w and w.IsShown and w:IsShown() then out[i] = w end
    end
    return out
end
-- the window it docks to (made, even if hidden right now)
local function MeterFrame()
    local m = Meter()
    return m and m.frames(M.db.liveDockWin or 1) or nil
end
function mod.MeterLoaded() return Meter() ~= nil end
local function MeterLook() return M.db.liveLook == "METER" and Meter() or nil end
local SIDES = { ABOVE = true, BELOW = true, LEFT = true, RIGHT = true }
local function DockWanted() return SIDES[M.db.liveDock] == true end
local function Docked() return DockWanted() and MeterFrame() ~= nil end
local function Wide() return M.db.liveDock == "ABOVE" or M.db.liveDock == "BELOW" end   -- the window's width
mod.LiveMeterLook, mod.LiveDocked = MeterLook, Docked


---------------------------------------------------------------------------
local f, rows

local function Thousands(n)
    local s = tostring(math.floor(math.abs(n) + 0.5))
    s = s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return (n < 0 and "-" or "") .. s
end

local function Clock(sec)
    sec = math.max(0, math.floor(sec or 0))
    return ("%02d:%02d"):format(math.floor(sec / 3600), math.floor(sec / 60) % 60)
end

local function SignedMoney(copper)
    if copper < 0 then return "-" .. mod.Money(-copper) end
    return mod.Money(copper)
end

-- the rows' font size: the meter's in its look, else ours
local function Size()
    local m = MeterLook()
    if m then return m.rowSize end
    return M.db.liveSize or 10
end

-- title: the header's size in the meter look
local function Font(fs, scale, title)
    local m = MeterLook()
    if m and m.Font(fs, title and m.titleSize or math.floor(Size() * (scale or 1) + 0.5)) then return end
    MMT.ApplyFont(fs, M.db.liveFont or "Friz Quadrata", math.floor((M.db.liveSize or 10) * (scale or 1) + 0.5), "OUTLINE")
end

-- a frame's edges in the tracker's coordinates (frames may have another scale)
local function Box(w)
    local l, r, t, b = w:GetLeft(), w:GetRight(), w:GetTop(), w:GetBottom()
    if not (l and r and t and b) then return nil end
    local k = (w:GetEffectiveScale() or 1) / (f:GetEffectiveScale() or 1)
    return { l = l * k, r = r * k, t = t * k, b = b * k }
end

-- where it was let go: the meter window edge it is closest to (within SNAP px), as
-- side, window index; nil when no window is that close
local SNAP = 30
function mod.LiveSnap()
    if not f then return nil end
    local me = Box(f)
    if not me then return nil end
    local bestD, bestSide, bestWin
    local function Try(d, side, i)
        if d <= SNAP and (not bestD or d < bestD) then bestD, bestSide, bestWin = d, side, i end
    end
    for i, w in pairs(MeterWindows()) do
        local b = Box(w)
        if b then
            local overlapX = math.min(me.r, b.r) - math.max(me.l, b.l) > 10
            local overlapY = math.min(me.t, b.t) - math.max(me.b, b.b) > 10
            if overlapX then
                Try(math.abs(me.b - b.t), "ABOVE", i)
                Try(math.abs(me.t - b.b), "BELOW", i)
            end
            if overlapY then
                Try(math.abs(me.r - b.l), "LEFT", i)
                Try(math.abs(me.l - b.r), "RIGHT", i)
            end
        end
    end
    -- beside a window, with another meter window under the spot it was let go: on top of
    -- that one instead (its width, filled up to the first one's top: the free slot)
    if bestSide == "LEFT" or bestSide == "RIGHT" then
        local under, underTop
        for i, w in pairs(MeterWindows()) do
            local b = i ~= bestWin and Box(w)
            if b and math.min(me.r, b.r) - math.max(me.l, b.l) > 10 and b.t <= me.t + SNAP
                and (not underTop or b.t > underTop) then
                under, underTop = i, b.t
            end
        end
        if under then return "ABOVE", under end
    end
    return bestSide, bestWin
end

local function SavePoint()
    local point, _, relPoint, x, y = f:GetPoint()
    M.db.livePoint = { point, relPoint, math.floor(x + 0.5), math.floor(y + 0.5) }
end

local function Clock3(sec)
    sec = math.max(0, math.floor(sec or 0))
    return ("%02d:%02d:%02d"):format(math.floor(sec / 3600), math.floor(sec / 60) % 60, sec % 60)
end

-- "GG.SS": gold, then silver
local function GS(copper)
    copper = math.floor(copper or 0)
    local neg = copper < 0
    copper = math.abs(copper)
    return (neg and "-" or "") .. ("%d.%02d"):format(math.floor(copper / 10000), math.floor(copper / 100) % 100)
end
mod.LiveGS = GS

local function Signed(n) return Thousands(n) end

local function Extended() return M.db.liveView == "EXTENDED" end
local function ShowRep() return M.db.liveXPRep == "REP" end

-- the rows of a view, top to bottom
local function RowIds()
    if not Extended() then return { "session", "kills", "xp", "gold", "goldh" } end
    return { "session", "combat", "kills", "quests", "xp", "xpq", "gold", "goldh", "goldraw", "items", "greys", "commons", "rares", "epics" }
end
local MAX_ROWS = 14

local sum, sumAt = nil, 0   -- the last LiveSummary and when it was made
local sumDirty = true
local function Summary()
    if sumDirty or not sum or GetTime() - sumAt > 10 then
        sum = mod.LiveSummary(mod.LiveCurrentPeriod())
        sumAt, sumDirty = GetTime(), false
    end
    return sum
end

local function CharList(p)
    local names = {}
    for _, key in ipairs(mod.LivePeriodChars(p)) do names[#names + 1] = MMT.ShownName(key) end
    table.sort(names)
    return table.concat(names, ", ")
end

-- label, value of a row (t: the summary)
local function RowText(id, t)
    if id == "session" then return "Session", Clock3(t.dur) end
    if id == "combat" then return "in Combat", Clock3(t.combat) end
    if id == "kills" then
        if Extended() then return "Kills", ("%s (%s elites)"):format(Thousands(t.kills), Thousands(t.elites)) end
        return "Kills", Thousands(t.kills)
    end
    if id == "quests" then return "Quests", Thousands(t.quests) end
    if id == "xp" then
        if ShowRep() then return "Rep", Signed(t.rep) end
        return "XP", Thousands(t.xp)
    end
    if id == "xpq" then
        if ShowRep() then return "Rep from Quests", Signed(t.repQ) end
        return "XP from Quests", Thousands(t.xpQ)
    end
    if id == "gold" then return "Gold", GS(t.gold + t.itemV) end
    if id == "goldh" then return "Gold / Hr", t.dur >= 60 and GS((t.gold + t.itemV) / t.dur * 3600) or "-" end
    if id == "goldraw" then return "Gold (raw)", GS(t.goldC) end
    if id == "items" then return "Items", Thousands(t.items) end
    if id == "greys" then return "Greys", Thousands(t.greys) .. " / " .. GS(t.greyV) end
    if id == "commons" then return "Whites & Greens", Thousands(t.commons) .. " / " .. GS(t.commonV) end
    if id == "rares" then return "Rares", Thousands(t.rares) .. " / " .. GS(t.rareV) end
    if id == "epics" then return "Epics", Thousands(t.epics) .. " / " .. GS(t.epicV) end
    return id, ""
end

local function RowTip(id)
    local t = Summary()
    local p = mod.LiveCurrentPeriod()
    GameTooltip:AddLine(RowText(id, t), A[1], A[2], A[3])
    if id == "session" then
        local cur = mod.LiveSession()
        if cur then GameTooltip:AddLine("Since " .. date("%H:%M:%S", cur.s), 1, 1, 1) end
        if mod.LiveOutsider() then
            GameTooltip:AddLine("Someone outside the team is in the group: this character only. A new session starts when they leave.", 1, 1, 1, true)
        else
            GameTooltip:AddLine("Counts: " .. CharList(p), 1, 1, 1, true)
        end
        GameTooltip:AddLine("A session starts at login and /reload, and when someone outside the team joins or leaves the group.", 0.7, 0.7, 0.7, true)
    elseif id == "kills" then
        GameTooltip:AddLine("NPCs killed by this character or its group (the group's kills count once).", 1, 1, 1, true)
        GameTooltip:AddLine("Elites: inside a dungeon or raid an NPC whose kind can't be read counts as elite.", 0.7, 0.7, 0.7, true)
    elseif id == "quests" then
        GameTooltip:AddLine("Quests turned in. One the team turned in together counts once.", 1, 1, 1, true)
    elseif id == "xp" or id == "xpq" then
        if ShowRep() then
            GameTooltip:AddDoubleLine("from kills", Signed(t.repC), 1, 1, 1, 1, 1, 1)
            GameTooltip:AddDoubleLine("from quests", Signed(t.repQ), 1, 1, 1, 1, 1, 1)
            GameTooltip:AddDoubleLine("other", Signed(t.rep - t.repC - t.repQ), 1, 1, 1, 1, 1, 1)
        else
            GameTooltip:AddDoubleLine("from kills", Thousands(t.xpC), 1, 1, 1, 1, 1, 1)
            GameTooltip:AddDoubleLine("from quests", Thousands(t.xpQ), 1, 1, 1, 1, 1, 1)
            GameTooltip:AddDoubleLine("other (exploring)", Thousands(t.xp - t.xpC - t.xpQ), 1, 1, 1, 1, 1, 1)
        end
        if t.dur >= 60 then
            local n = ShowRep() and t.rep or t.xp
            GameTooltip:AddDoubleLine("per hour", Signed(n / t.dur * 3600), 1, 1, 1, 1, 1, 1)
        end
        GameTooltip:AddLine("Click: show " .. (ShowRep() and "experience" or "reputation") .. ".", 0.7, 0.7, 0.7)
    elseif id == "gold" then
        GameTooltip:AddDoubleLine("coins looted", mod.Money(t.gold - t.goldQ - t.goldAH - t.goldTM), 1, 1, 1, 1, 1, 1)
        if t.goldTM ~= 0 then GameTooltip:AddDoubleLine("trades and mail (not from the team)", mod.Money(t.goldTM), 1, 1, 1, 1, 1, 1) end
        if t.goldAH ~= 0 then GameTooltip:AddDoubleLine("auction sales above loot worth", (t.goldAH < 0 and "-" or "") .. mod.Money(math.abs(t.goldAH)), 1, 1, 1, 1, 1, 1) end
        GameTooltip:AddDoubleLine("quest rewards", mod.Money(t.goldQ), 1, 1, 1, 1, 1, 1)
        GameTooltip:AddDoubleLine("items' worth", mod.Money(t.itemV), 1, 1, 1, 1, 1, 1)
        if t.goldNC > 0 then GameTooltip:AddDoubleLine("|cff888888not counted (vendor, team, auction)|r", "|cff888888" .. mod.Money(t.goldNC) .. "|r") end
        if t.dur >= 60 then GameTooltip:AddDoubleLine("per hour", mod.Money(math.floor((t.gold + t.itemV) / t.dur * 3600)), 1, 1, 1, 1, 1, 1) end
        GameTooltip:AddLine("Coins and quest rewards plus the worth of the items: greys their vendor price, other items "
            .. (mod.AuctionatorLoaded() and "Auctionator's price (else the vendor price)." or "their vendor price (Auctionator is not loaded)."), 0.7, 0.7, 0.7, true)
    elseif id == "goldh" then
        GameTooltip:AddLine("Gold (coins, quest rewards and the items' worth) per hour of the session. Shown after the first minute.", 1, 1, 1, true)
    elseif id == "goldraw" then
        GameTooltip:AddLine("Only the coins looted from NPCs: no quest rewards, no items.", 1, 1, 1, true)
        if t.dur >= 60 then GameTooltip:AddDoubleLine("per hour", mod.Money(math.floor(t.goldC / t.dur * 3600)), 1, 1, 1, 1, 1, 1) end
    elseif id == "items" then
        GameTooltip:AddLine("Items looted, gathered, from chests and quest rewards.", 1, 1, 1, true)
    elseif id == "commons" then
        GameTooltip:AddLine("White and green items and their worth: "
            .. (mod.AuctionatorLoaded() and "Auctionator's price (the vendor price for items it has none for)." or "their vendor price (Auctionator is not loaded).")
            .. " Greys, these, rares and epics add up to the items' worth in Gold.", 1, 1, 1, true)
    elseif id == "greys" then
        GameTooltip:AddLine("Grey items and their vendor price.", 1, 1, 1, true)
    elseif id == "rares" or id == "epics" then
        GameTooltip:AddLine((id == "rares" and "Blue" or "Purple") .. " items and their worth: "
            .. (mod.AuctionatorLoaded() and "Auctionator's price (the vendor price for items it has none for)." or "their vendor price (Auctionator is not loaded)."), 1, 1, 1, true)
    end
end

local function FlatButton(text, onClick, tipTitle, tipText)
    local b = CreateFrame("Button", nil, f)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.bg:SetColorTexture(1, 1, 1, 0.06)
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.text:SetPoint("CENTER")
    b.text:SetText(text)
    b:SetScript("OnClick", onClick)
    b:SetScript("OnEnter", function(self)
        self.bg:SetColorTexture(A[1], A[2], A[3], 0.25)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(type(tipTitle) == "function" and tipTitle() or tipTitle)
        GameTooltip:AddLine(type(tipText) == "function" and tipText() or tipText, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function(self) self.bg:SetColorTexture(1, 1, 1, 0.06) GameTooltip:Hide() end)
    return b
end

local Layout

local function Build()
    f = CreateFrame("Frame", "MMTStatsLiveTracker", UIParent)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) if not M.db.liveLocked then self:StartMoving() end end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        -- let go next to a meter window: docked there; anywhere else: free
        local side, win = mod.LiveSnap()
        if side then
            M.db.liveDock, M.db.liveDockWin = side, win
        else
            if DockWanted() then M.db.liveDock = "OFF" end
            SavePoint()
        end
        mod.UpdateLiveTracker()
        if MMT.RefreshConfig then MMT.RefreshConfig() end
    end)
    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints()
    f.bg:SetColorTexture(0, 0, 0, 0.6)
    f.hdr = f:CreateTexture(nil, "BACKGROUND", nil, 1)   -- the meter look's header band
    f.hdr:Hide()
    f.line = f:CreateTexture(nil, "BORDER")
    f.line:SetPoint("TOPLEFT"); f.line:SetPoint("TOPRIGHT")
    f.line:SetHeight(1)
    f.line:SetColorTexture(A[1], A[2], A[3], 0.8)

    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetTexture("Interface\\Icons\\INV_Misc_PocketWatch_01")
    f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.title:SetText("MMT Live Statistics")
    f.title:SetTextColor(A[1], A[2], A[3])
    f.title:SetWordWrap(false)
    f.close = CreateFrame("Button", nil, f)
    f.close.text = f.close:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.close.text:SetPoint("CENTER")
    f.close.text:SetText("x")
    f.close.text:SetTextColor(0.6, 0.6, 0.6)
    f.close:SetScript("OnClick", function() M.db.liveTracker = false mod.UpdateLiveTracker() end)
    f.close:SetScript("OnEnter", function(self)
        self.text:SetTextColor(1, 1, 1)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Hide MMT Live Statistics")
        GameTooltip:AddLine("Turn it on again under Statistics > Settings. The sessions are recorded either way.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    f.close:SetScript("OnLeave", function(self) self.text:SetTextColor(0.6, 0.6, 0.6) GameTooltip:Hide() end)
    -- new session (left of the x), asks first
    f.new = CreateFrame("Button", nil, f)
    f.new.icon = f.new:CreateTexture(nil, "ARTWORK")
    f.new.icon:SetAllPoints()
    f.new.icon:SetTexture("Interface\\Buttons\\UI-RefreshButton")
    f.new.icon:SetVertexColor(0.6, 0.6, 0.6)
    f.new:SetScript("OnClick", function()
        if StaticPopupDialogs and StaticPopup_Show then
            StaticPopupDialogs.MMT_LIVE_NEW_SESSION = StaticPopupDialogs.MMT_LIVE_NEW_SESSION or {
                text = "Start a new session?\nThe running one ends now and stays in Session Details.",
                button1 = YES or "Yes", button2 = NO or "No",
                OnAccept = function() mod.LiveNewSession() end,
                timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
            }
            StaticPopup_Show("MMT_LIVE_NEW_SESSION")
        else
            mod.LiveNewSession()
        end
    end)
    f.new:SetScript("OnEnter", function(self)
        self.icon:SetVertexColor(1, 1, 1)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("New session")
        GameTooltip:AddLine("Ends the running session and starts a new one (asks first). The ended session stays in Session Details and the export.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    f.new:SetScript("OnLeave", function(self) self.icon:SetVertexColor(0.6, 0.6, 0.6) GameTooltip:Hide() end)
    -- the line below the title
    f.sep = f:CreateTexture(nil, "BORDER")
    f.sep:SetHeight(1)
    f.sep:SetColorTexture(A[1], A[2], A[3], 0.45)

    -- simple / extended view, Session Details
    f.view = FlatButton("", function()
        M.db.liveView = Extended() and "SIMPLE" or "EXTENDED"
        Layout()
        mod.RedrawLiveTracker(true)
    end, function() return Extended() and "Simple view" or "Extended view" end,
        function() return Extended() and "Session, kills, XP (or reputation) and gold." or
            "Also time in combat, elites, quests, XP / reputation from quests, items, greys, rares and epics with their worth." end)
    f.details = FlatButton("Session Details", function() if mod.ToggleSessionDetails then mod.ToggleSessionDetails() end end,
        "Session Details", "Every item, coin, experience and reputation the session brought: when, from where, and for whom. Earlier sessions and days (30 days) can be picked there too.")

    rows = {}
    for i = 1, MAX_ROWS do
        local r = CreateFrame("Button", nil, f)
        r.l = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.v = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.l:SetJustifyH("LEFT")
        r.l:SetTextColor(0.75, 0.75, 0.75)
        r.l:SetWordWrap(false)
        r.v:SetJustifyH("RIGHT")
        r.v:SetWordWrap(false)
        r.l:SetPoint("LEFT")
        r.v:SetPoint("RIGHT")
        r:RegisterForClicks("LeftButtonUp")
        r:SetScript("OnClick", function(self)
            if self.id == "xp" or self.id == "xpq" then
                M.db.liveXPRep = ShowRep() and "XP" or "REP"
                mod.RedrawLiveTracker(true)
                if GameTooltip:IsOwned(self) then self:GetScript("OnEnter")(self) end
            end
        end)
        r:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:ClearLines()
            RowTip(self.id)
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        -- dragging a row moves the window
        r:RegisterForDrag("LeftButton")
        r:SetScript("OnDragStart", function() f:GetScript("OnDragStart")(f) end)
        r:SetScript("OnDragStop", function() f:GetScript("OnDragStop")(f) end)
        rows[i] = r
    end
    f:Hide()
end

-- docked with liveFill: the height that lines it up with the window beside its own
-- (above: up to the highest top of a window beside it; below: down to the lowest bottom;
-- left / right: its window's height); nil = no such window
local function FillHeight()
    if not (M.db.liveFill ~= false and Docked()) then return nil end
    local own = Box(MeterFrame())
    if not own then return nil end
    local side = M.db.liveDock
    if side == "LEFT" or side == "RIGHT" then
        -- its window's height, but never over a meter window below it in its column
        local width = f:GetWidth() or 0
        local l = side == "RIGHT" and own.r + 1 or own.l - 1 - width
        local r = l + width
        local floor = own.b
        for _, w in pairs(MeterWindows()) do
            local b = w ~= MeterFrame() and Box(w)
            if b and math.min(r, b.r) - math.max(l, b.l) > 10 and b.t <= own.t then floor = math.max(floor, b.t + 1) end
        end
        return math.max(0, own.t - floor)
    end
    local best
    for _, w in pairs(MeterWindows()) do
        local b = w ~= MeterFrame() and Box(w)
        -- beside it: no horizontal overlap with its window
        if b and (b.l >= own.r - 2 or b.r <= own.l + 2) then
            if side == "ABOVE" and b.t > own.t + 2 then best = math.max(best or 0, b.t - own.t - 1) end
            if side == "BELOW" and b.b < own.b - 2 then best = math.max(best or 0, own.b - b.b - 1) end
        end
    end
    return best
end
mod.LiveFillHeight = FillHeight

-- an edge around the window (the meter look of HUF's meter)
local function Edges()
    if f.edges then return f.edges end
    f.edges = {}
    for i, pts in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
        local t = f:CreateTexture(nil, "BORDER", nil, 2)
        t:SetPoint(pts[1]); t:SetPoint(pts[2])
        if i <= 2 then t:SetHeight(1) else t:SetWidth(1) end
        f.edges[i] = t
    end
    return f.edges
end

-- the look: MMT's (black, accent line and title) or the damage meter's
local function Paint()
    local m = MeterLook()
    local hdrH = m and m.hdrH or 0
    f.icon:SetShown(not m)
    f.hdr:SetShown(m and true or false)
    f.bg:ClearAllPoints()
    f.bg:SetPoint("TOPLEFT", 0, -hdrH)
    f.bg:SetPoint("BOTTOMRIGHT")
    if f.edges or (m and m.border) then
        for _, t in ipairs(Edges()) do
            t:SetShown(m and m.border and true or false)
            if m and m.border then t:SetColorTexture(m.border[1], m.border[2], m.border[3], m.border[4]) end
        end
    end
    f.line:ClearAllPoints()
    if not m then
        -- (back from the meter's paint: plain again)
        f.bg:SetVertexColor(1, 1, 1, 1)
        f.bg:SetTexCoord(0, 1, 0, 1)
        f.bg:SetColorTexture(0, 0, 0, 0.6)
        f.line:SetPoint("TOPLEFT"); f.line:SetPoint("TOPRIGHT")
        f.line:SetColorTexture(A[1], A[2], A[3], 0.8)
        f.line:Show()
        f.title:SetTextColor(A[1], A[2], A[3])
        return 0
    end
    f.hdr:ClearAllPoints()
    f.hdr:SetPoint("TOPLEFT"); f.hdr:SetPoint("TOPRIGHT")
    f.hdr:SetHeight(hdrH)
    if not (m.paintHdr and m.paintHdr(f.hdr, m.hdr)) then f.hdr:SetColorTexture(m.hdr[1], m.hdr[2], m.hdr[3], m.hdr[4]) end
    if not (m.paintBg and m.paintBg(f.bg, m.bg)) then f.bg:SetColorTexture(m.bg[1], m.bg[2], m.bg[3], m.bg[4]) end
    -- the accent line under the band (HUF's "titleLine")
    if m.line then
        f.line:SetPoint("TOPLEFT", 0, -(hdrH - 1)); f.line:SetPoint("TOPRIGHT", 0, -(hdrH - 1))
        f.line:SetColorTexture(m.line[1], m.line[2], m.line[3], m.line[4])
    end
    f.line:SetShown(m.line and true or false)
    f.title:SetTextColor(m.title[1], m.title[2], m.title[3])
    return hdrH
end

-- places everything for the font size (and, docked, the meter's width); returns nothing

-- places everything for the font size, the view and (docked) the meter's width
local laying = false
local DoLayout
Layout = function()
    if laying or not f then return end
    laying = true
    local ok, err = pcall(DoLayout)
    laying = false
    if not ok then
        mod.liveLayoutError = tostring(err)
        if M.Debug then M:Debug("live statistics layout: %s", tostring(err)) end
    end
end
DoLayout = function()
    local size = Size()
    local h = size + 3
    Font(f.title, 1, true)
    for _, r in ipairs(rows) do Font(r.l) Font(r.v) end
    Font(f.close.text)
    Font(f.view.text, 0.9)
    Font(f.details.text, 0.9)
    local hdrH = Paint()

    local width = math.floor(size * (Extended() and 19 or 15))
    if Docked() and Wide() then
        local meter = MeterFrame()
        local mw = (meter:GetWidth() or 0) * (meter:GetEffectiveScale() or 1) / (f:GetEffectiveScale() or 1)
        if mw > 40 then width = mw end
    end
    f.icon:SetSize(size + 2, size + 2)
    f.icon:ClearAllPoints()
    f.icon:SetPoint("TOPLEFT", PAD, -PAD)
    f.title:ClearAllPoints()
    f.close:SetSize(h, h)
    f.close:ClearAllPoints()
    local y
    if hdrH > 0 then
        -- the meter's header: title at the left of the band, x at its right
        f.title:SetPoint("LEFT", f, "TOPLEFT", 6, -hdrH / 2)
        f.close:SetPoint("RIGHT", f, "TOPRIGHT", -2, -hdrH / 2)
        y = -hdrH - 4
        f.sep:Hide()   -- (the meter's header band sets the title apart)
    else
        f.title:SetPoint("LEFT", f.icon, "RIGHT", 4, 0)
        f.close:SetPoint("TOPRIGHT", -2, -PAD + 2)
        y = -PAD - (size + 2) - 3
        f.sep:ClearAllPoints()
        f.sep:SetPoint("TOPLEFT", PAD, y)
        f.sep:SetPoint("TOPRIGHT", -PAD, y)
        f.sep:Show()
        y = y - 4
    end
    f.new:SetSize(h - 3, h - 3)
    f.new:ClearAllPoints()
    f.new:SetPoint("RIGHT", f.close, "LEFT", -1, 0)
    f.title:SetPoint("RIGHT", f.new, "LEFT", -2, 0)
    f.title:SetJustifyH("LEFT")

    -- the two buttons under the title
    f.view.text:SetText(Extended() and "Simple view" or "Extended view")
    f.view:ClearAllPoints()
    f.view:SetPoint("TOPLEFT", PAD, y)
    f.view:SetPoint("TOPRIGHT", f, "TOP", -1, y)
    f.view:SetHeight(h + 2)
    f.details:ClearAllPoints()
    f.details:SetPoint("TOPLEFT", f, "TOP", 1, y)
    f.details:SetPoint("TOPRIGHT", -PAD, y)
    f.details:SetHeight(h + 2)
    y = y - (h + 2) - 4

    local ids = RowIds()
    for i, r in ipairs(rows) do
        r:ClearAllPoints()
        r.id = ids[i]
        if r.id then
            r:SetPoint("TOPLEFT", PAD, y)
            r:SetPoint("TOPRIGHT", -PAD, y)
            r:SetHeight(h)
            r.l:SetWidth(math.floor((width - PAD * 2) * 0.48))
            r.v:SetWidth(math.floor((width - PAD * 2) * 0.52))
            r:Show()
            y = y - h
        else
            r:Hide()
        end
    end
    y = y - PAD
    local fill = FillHeight()
    f.fillH = fill
    local height = math.max(-y, fill or 0)
    if Docked() and Wide() then f:SetHeight(height) else f:SetSize(width, height) end
end

local lastDraw, dirty = 0, false

function mod.RedrawLiveTracker(now)
    if not (f and f:IsShown()) then return end
    if not now and GetTime() - lastDraw < 1 then dirty = true return end
    lastDraw, dirty = GetTime(), false
    local t = Summary()
    -- the clocks run on
    local cur = mod.LiveSession()
    if cur then
        t.dur = time() - cur.s
        t.combat = mod.LiveCombatNow()
    end
    local team = not mod.LiveOutsider() and t.chars > 1
    f.title:SetText("MMT Live Statistics" .. (team and " |cff999999(team)|r" or ""))
    for _, r in ipairs(rows) do
        if r.id then
            local label, value = RowText(r.id, t)
            r.l:SetText(label)
            r.v:SetText(value)
        end
    end
end

-- LiveData.lua: an event came in, or a new session began
function mod.OnLiveChanged(newSession)
    sumDirty = true
    if newSession then mod.RedrawLiveTracker(true) else mod.RedrawLiveTracker() end
    if mod.SessionDetailsChanged then mod.SessionDetailsChanged(newSession) end
end

-- shown or hidden by the setting (and with the module); placed on the meter when docked
local dockTries
function mod.UpdateLiveTracker()
    local want = M.enabled and M.db.liveTracker and true or false
    if not want then
        if f then f:Hide() end
        return
    end
    if not f then Build() end
    f:ClearAllPoints()
    local meter = Docked() and MeterFrame()
    if meter then
        -- on the meter's window: above / below at its width (both edges anchored), beside it
        -- at its top; moved and resized with it
        local side = M.db.liveDock
        if side == "ABOVE" then
            f:SetPoint("BOTTOMLEFT", meter, "TOPLEFT", 0, 1)
            f:SetPoint("BOTTOMRIGHT", meter, "TOPRIGHT", 0, 1)
        elseif side == "BELOW" then
            f:SetPoint("TOPLEFT", meter, "BOTTOMLEFT", 0, -1)
            f:SetPoint("TOPRIGHT", meter, "BOTTOMRIGHT", 0, -1)
        elseif side == "LEFT" then
            f:SetPoint("TOPRIGHT", meter, "TOPLEFT", -1, 0)
        else
            f:SetPoint("TOPLEFT", meter, "TOPRIGHT", 1, 0)
        end
        if f.followsMeter ~= meter then
            f.followsMeter = meter
            meter:HookScript("OnSizeChanged", function(self) if f:IsShown() and Docked() and MeterFrame() == self then Layout() end end)
            -- HUF dims its windows out of combat: the same for the tracker on it
            hooksecurefunc(meter, "SetAlpha", function(self, a) if Docked() and MeterFrame() == self then f:SetAlpha(a or 1) end end)
        end
        f:SetAlpha(meter:GetAlpha() or 1)
    else
        f:SetAlpha(1)
        local p = M.db.livePoint or { "TOPLEFT", "TOPLEFT", 300, -200 }
        f:SetPoint(p[1], UIParent, p[2], p[3], p[4])
        -- docking wanted, the meter's window not made yet (EllesmereUI builds it a moment after login)
        if DockWanted() and (dockTries or 0) < 10 then
            dockTries = (dockTries or 0) + 1
            C_Timer.After(3, mod.UpdateLiveTracker)
        end
    end
    f:Show()
    Layout()
    mod.RedrawLiveTracker(true)
end


M:On("PLAYER_ENTERING_WORLD", function()
    C_Timer.After(2, function()
        mod.LiveStart()
        mod.UpdateLiveTracker()
    end)
end)

C_Timer.NewTicker(1, function()
    if not (f and f:IsShown()) then return end
    mod.RedrawLiveTracker(true)   -- (the clocks)
    -- docked: the window beside it may have moved, been resized or hidden
    if Docked() and FillHeight() ~= f.fillH then Layout() end
end)

local oldEnable, oldDisable, oldProfile = M.OnEnable, M.OnDisable, M.OnProfileChanged
M.OnEnable = function(...)
    if oldEnable then oldEnable(...) end
    C_Timer.After(2, function()
        mod.LiveStart()
        mod.UpdateLiveTracker()
    end)
end
M.OnDisable = function(...)
    if oldDisable then oldDisable(...) end
    mod.UpdateLiveTracker()
end
M.OnProfileChanged = function(...)
    if oldProfile then oldProfile(...) end
    mod.UpdateLiveTracker()
end

-- /mmt debug dump: what the window shows
local oldReport = M.Report
M.Report = function(m, add)
    if oldReport then oldReport(m, add) end
    if mod.LiveReport then mod.LiveReport(add) end
    if not (f and f:IsShown()) then add("  live statistics window: off") return end
    local out = {}
    for _, r in ipairs(rows) do
        if r.id then out[#out + 1] = tostring(r.l:GetText()) .. "=" .. tostring(r.v:GetText()) end
    end
    add(("  live statistics window (%s): %s  (look %s%s, dock %s%s)"):format(Extended() and "extended" or "simple", table.concat(out, "  "), tostring(M.db.liveLook),
        (MeterLook() and (" - " .. Meter().kind)) or (M.db.liveLook == "METER" and " - no HUF / EllesmereUI meter" or ""), tostring(M.db.liveDock) .. " " .. tostring(M.db.liveDockWin or 1) .. (f.fillH and (" fill " .. math.floor(f.fillH)) or ""),
        DockWanted() and not Docked() and " - meter window not found" or "")
        .. (mod.liveLayoutError and ("  layout error: " .. mod.liveLayoutError) or ""))
end

-- HUF's unlock mode moves the live tracker too, docked or not: let go next
-- to a meter window and it docks there, anywhere else it is free (as when
-- dragging it here)
MMT.OnLogin(function()
    if MMT.HUFMover then
        MMT.HUFMover("livetracker", "MMT Live Statistics", function() return f end, function()
            local side, win = mod.LiveSnap()
            if side then
                M.db.liveDock, M.db.liveDockWin = side, win
            else
                if DockWanted() then M.db.liveDock = "OFF" end
                SavePoint()
            end
            mod.UpdateLiveTracker()
            if MMT.RefreshConfig then MMT.RefreshConfig() end
        end, nil, "mod:Statistics",
        -- its place in HUF's profile export: the free place and the dock
        function()
            local p = M.db.livePoint
            return { point = type(p) == "table" and { p[1], p[2], p[3], p[4] } or nil,
                     dock = M.db.liveDock, win = M.db.liveDockWin }
        end,
        function(v)
            if type(v) ~= "table" then return end
            if type(v.point) == "table" and type(v.point[1]) == "string" then M.db.livePoint = v.point end
            if type(v.dock) == "string" then M.db.liveDock = v.dock end
            if v.win ~= nil then M.db.liveDockWin = v.win end
            mod.UpdateLiveTracker()
        end)
    end
end)
