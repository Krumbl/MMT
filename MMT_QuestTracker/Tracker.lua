-- MMT Quest Tracker: the tracker window.
--
--   ZONE
--     [Level] Quest
--       Objective
--         Member   3/8        (one row per team member)
--
-- Mouse:
--   +/- at the start of a line     collapse / expand that line (state in M.store.collapsed)
--   [-] / [+] on the header        all zones collapsed / all zones open (quests keep their own state)
--   +/- before the header          the whole list folded away: only "Quests 10/40" (key "h")
--   Shift + drag                   move the window (unless locked)
--   quest: click                   open it in the quest log
--   quest: Shift-click             as the game's tracker: chat input open = link it, else stop tracking
--   quest: Ctrl-click              collapse / expand all its objectives (team view)
--   quest: Alt-click               focus it (the game's super tracked quest, marked ">"), again = no focus
--   quest: right-click             quest menu, as the game's tracker (open, stop tracking, share, abandon)
--   quest: Shift-right-click       abandon it (asks first)
--   zone:  Ctrl-click              collapse / expand all quests of that zone
--   zone:  Ctrl-right-click        focus the zone (only its quests), again = all zones
--   right-click elsewhere          settings
-- The mouse wheel scrolls when the list is taller than the maximum height: the window
-- then keeps the maximum height, and a thin scroll bar shows while scrolling or under the mouse (fades out);
-- drag its thumb or click the track to scroll there.
-- The Blizzard quest tracker is moved into a hidden frame (re-parenting out of
-- combat; nothing of Blizzard's code is replaced). So are other addons' trackers
-- (option hideOthers): Questie's window, EllesmereUI's through its own API.

local _, mod = ...
local MMT = MMT
local M = mod.M

local PAD = 6
local MARKER_W = 12

local f = CreateFrame("Frame", "MMTQuestTrackerFrame", UIParent)
f:SetFrameStrata("LOW")
f:SetClampedToScreen(true)
f:SetMovable(true)
f:EnableMouseWheel(true)
f:RegisterForDrag("LeftButton")
f:Hide()
f.bg = f:CreateTexture(nil, "BACKGROUND")
f.bg:SetAllPoints()
f.rows = {}
f.offset = 0

-- The window is held by its top corner on its side of the screen (TOPLEFT in the left
-- half, TOPRIGHT in the right half, offsets from the screen's bottom-left), so a window
-- snapped to an edge stays there. A new scale (the Scale slider, HUF's corner grips /
-- Shift + drag) keeps that corner in place: SetPoint's offsets are in the window's own
-- units and grow and shrink with its scale (the window flew towards the bottom-left).
-- f.atScale is the scale the saved point was placed at (set by mod.Layout); before that
-- (a fresh window at scale 1 after a reload) a scale is only set, the point left alone:
-- converting it then shrank the saved position on every /reload.
local function Held(p) return p and (p[1] == "TOPLEFT" or p[1] == "TOPRIGHT") and p[2] == "BOTTOMLEFT" end
local RawSetScale = f.SetScale
do
    function f:SetScale(s)
        local old = self.atScale
        RawSetScale(self, s)
        if type(s) ~= "number" or s <= 0 then return end
        local p = M.db and M.db.point
        if old and old ~= s and Held(p) then
            p[3], p[4] = p[3] * old / s, p[4] * old / s
            self:ClearAllPoints()
            self:SetPoint(p[1], UIParent, "BOTTOMLEFT", p[3], p[4])
        end
        if old then self.atScale = s end
    end
end

local function SavePosition(self)
    self:StopMovingOrSizing()
    local point, _, relPoint, x, y = self:GetPoint()
    M.db.point = { point, relPoint, math.floor(x + 0.5), math.floor(y + 0.5) }
end
local dragging, dragEnd = false, 0
f:SetScript("OnDragStart", function(self)
    if M.db.locked or not IsShiftKeyDown() then return end -- moving needs Shift
    dragging = true
    self:StartMoving()
end)
f:SetScript("OnDragStop", function(self)
    if not dragging then return end
    dragging, dragEnd = false, GetTime()
    SavePosition(self)
    if mod.PlaceQuestItems then mod.PlaceQuestItems() end
end)
-- a click that ends a drag is not a click
local function JustDragged() return dragging or GetTime() - dragEnd < 0.2 end
f:SetScript("OnMouseUp", function(_, button) if button == "RightButton" then MMT.ToggleConfig("QuestTracker") end end)
-- scroll bar: our own thin bar at the edge, shown while scrolling or under the mouse,
-- then faded out. Drag the thumb, or click the track to jump there.
local SB_HOLD, SB_FADE, SB_W, SB_HIT = 1.0, 0.4, 3, 10
f.sb = CreateFrame("Frame", nil, f)
f.sb:SetWidth(SB_HIT)   -- wider than it looks, so it is easy to grab
f.sb:SetAlpha(0)
f.sb:EnableMouse(true)
f.sb:EnableMouseWheel(true)
f.sb:Hide()
f.sb.track = f.sb:CreateTexture(nil, "ARTWORK")
f.sb.track:SetWidth(SB_W)
f.sb.track:SetColorTexture(1, 1, 1, 0.12)
f.sb.thumb = f.sb:CreateTexture(nil, "OVERLAY")
f.sb.thumb:SetWidth(SB_W)
f.sb.thumb:SetColorTexture(1, 1, 1, 0.55)

-- cursor height below the top of the bar
local function CursorFromTop(sb)
    local _, cy = GetCursorPosition()
    return (sb:GetTop() or 0) - cy / sb:GetEffectiveScale()
end
-- offset for a thumb top at pos (pixels below the top of the bar)
local function OffsetAt(pos)
    local room = (f.sbTrackH or 0) - (f.sbThumbH or 0)
    if room <= 0 or not f.maxOffset or f.maxOffset <= 0 then return f.offset end
    local frac = math.max(0, math.min(1, pos / room))
    return math.floor(frac * f.maxOffset + 0.5)
end

local function ScrollBarUpdate(self)
    if self.dragging then
        local new = OffsetAt(CursorFromTop(self) - self.grab)
        if new ~= f.offset then f.offset = new mod.Redraw() end
        return
    end
    if self:IsMouseOver() then f.sbUntil = GetTime() + SB_HOLD self:SetAlpha(1) return end
    local t = GetTime() - (f.sbUntil or 0)
    if t <= 0 then return end
    local a = 1 - t / SB_FADE
    if a <= 0 then
        self:SetAlpha(0)
        self:SetScript("OnUpdate", nil)
    else
        self:SetAlpha(a)
    end
end
local function FlashScrollBar()
    f.sbUntil = GetTime() + SB_HOLD
    f.sb:SetAlpha(1)
    f.sb:SetScript("OnUpdate", ScrollBarUpdate)
end
f.sb:SetScript("OnEnter", FlashScrollBar)
f.sb:SetScript("OnMouseDown", function(self, button)
    if button ~= "LeftButton" then return end
    local pos = CursorFromTop(self)
    local top, h = f.sbThumbTop or 0, f.sbThumbH or 0
    if pos >= top and pos <= top + h then
        self.grab = pos - top            -- on the thumb: drag it from where it was grabbed
    else
        self.grab = h / 2                -- on the track: the thumb jumps there, then drags
        local new = OffsetAt(pos - self.grab)
        if new ~= f.offset then f.offset = new mod.Redraw() end
    end
    self.dragging = true
    FlashScrollBar()
end)
f.sb:SetScript("OnMouseUp", function(self)
    self.dragging = false
    FlashScrollBar()
end)
f.sb:SetScript("OnHide", function(self) self.dragging = false end)
f.sb:SetScript("OnMouseWheel", function(_, delta) f:GetScript("OnMouseWheel")(f, delta) end)

f:SetScript("OnMouseWheel", function(self, delta)
    local new = math.max(0, math.min(self.offset - delta, self.maxOffset or math.huge))
    if new == self.offset and not self.more and self.offset == 0 then return end   -- nothing to scroll
    self.offset = new
    FlashScrollBar()
    mod.Redraw()
end)

---------------------------------------------------------------------------
-- Collapse state
---------------------------------------------------------------------------
local function Collapsed()
    M.store.collapsed = M.store.collapsed or {}
    return M.store.collapsed
end

-- a zone is collapsed by its own +/-, or automatically ("Other zones: collapse",
-- see Arrange.lua) unless you opened it since the last zone change
function mod.ZoneCollapsed(zone)
    if Collapsed()["z:" .. zone] then return true end
    local auto = mod.autoCollapse
    return (auto and not auto[zone] and not mod.autoOpened[zone] and not mod.autoOpened["*"]) and true or false
end

---------------------------------------------------------------------------
-- The same view on the whole team (option syncView): collapsing, expanding
-- and the zone focus are sent as the resulting states, and every tracker
-- applies them to its own lines (quests a member doesn't show are ignored).
--   QTV:<op>;<op>;...   Z1<zone> / Z0<zone>  zone collapsed / open
--                       K1<key> / K0<key>    quest "q:<id>" / objective line
--                       A1 / A0 / A0Q        all zones collapsed / open (Q: quests too)
--                       F<zone> / F          zone focus / none
-- (";" and "%" in names are sent as %3B / %25)
---------------------------------------------------------------------------
local applyingView = false
local function Esc(s) return (tostring(s):gsub("[;%%]", function(ch) return ("%%%02X"):format(ch:byte()) end)) end
local function Unesc(s) return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)) end
local function SendView(ops)
    if applyingView or M.db.syncView == false or #ops == 0 or not IsInGroup() then return end
    local msg = "QTV:" .. table.concat(ops, ";")
    if #msg > 240 and MMT.SendLong then MMT.SendLong(msg, nil, "NORMAL") else MMT.SendToTeam(msg, true) end
end
local function ZoneOp(zone) return (mod.ZoneCollapsed(zone) and "Z1" or "Z0") .. Esc(zone) end
local function KeyOp(key) return (Collapsed()[key] and "K1" or "K0") .. Esc(key) end

function mod.Toggle(key)
    local c = Collapsed()
    local zone = key:match("^z:(.*)$")
    if zone then
        if mod.ZoneCollapsed(zone) then
            c[key] = nil
            mod.autoOpened[zone] = true
        else
            c[key] = true
            mod.autoOpened[zone] = nil
        end
        SendView({ ZoneOp(zone) })
    else
        c[key] = not c[key] or nil
        SendView({ KeyOp(key) })
    end
    mod.Redraw()
end

-- Only the zones: quests collapsed one by one stay collapsed (the header's
-- [-] / [+]); quests too = everything opened (the settings' "Expand all")
function mod.SetAllCollapsed(on, zones, quests)
    local c = Collapsed()
    for key in pairs(c) do
        if quests or key:find("^z:") then c[key] = nil end
    end
    mod.ResetAutoOpened()
    if on then for _, z in ipairs(zones or {}) do c["z:" .. z] = true end
    else mod.autoOpened["*"] = true end   -- opens the automatically collapsed zones too
    SendView({ "A" .. (on and "1" or "0") .. (quests and not on and "Q" or "") })
    f.offset = 0
    mod.Redraw()
end

-- Ctrl-click on a quest: all its objectives collapsed (only the objective names), or all
-- open again; the quest itself is opened
function mod.ToggleQuestObjectives(questID, count)
    local c = Collapsed()
    local allClosed = count > 0
    for oi = 1, count do if not c["o:" .. questID .. ":" .. oi] then allClosed = false end end
    c["q:" .. questID] = nil
    for oi = 1, count do c["o:" .. questID .. ":" .. oi] = (not allClosed) or nil end
    local ops = { KeyOp("q:" .. questID) }
    for oi = 1, count do ops[#ops + 1] = KeyOp("o:" .. questID .. ":" .. oi) end
    SendView(ops)
    mod.Redraw()
end

-- Ctrl-click on a zone: all its quests collapsed (only the quest names), or all open again
function mod.ToggleZoneQuests(zone, questIDs)
    local c = Collapsed()
    local allClosed = #questIDs > 0
    for _, id in ipairs(questIDs) do if not c["q:" .. id] then allClosed = false end end
    c["z:" .. zone] = nil
    mod.autoOpened[zone] = true
    for _, id in ipairs(questIDs) do c["q:" .. id] = (not allClosed) or nil end
    local ops = { ZoneOp(zone) }
    for _, id in ipairs(questIDs) do ops[#ops + 1] = KeyOp("q:" .. id) end
    SendView(ops)
    mod.Redraw()
end

-- Ctrl-right-click on a zone: only that zone's quests; again = all zones.
-- Kept in the tracker only (the quest log's tracked quests stay as they are).
function mod.FocusZone(zone)
    if M.store.focusZone == zone then M.store.focusZone = nil else M.store.focusZone = zone end
    SendView({ "F" .. Esc(M.store.focusZone or "") })
    f.offset = 0
    mod.Redraw()
end

-- a teammate changed its tracker's view: the same here
local function ApplyView(body)
    local c = Collapsed()
    applyingView = true
    for op in body:gmatch("[^;]+") do
        local kind, rest = op:sub(1, 2), Unesc(op:sub(3))
        if kind == "Z1" then c["z:" .. rest] = true; mod.autoOpened[rest] = nil
        elseif kind == "Z0" then c["z:" .. rest] = nil; mod.autoOpened[rest] = true
        elseif kind == "K1" then c[rest] = true
        elseif kind == "K0" then c[rest] = nil
        elseif kind == "A1" or kind == "A0" then
            mod.SetAllCollapsed(kind == "A1", mod.lastZones, rest == "Q")
        elseif op:sub(1, 1) == "F" then
            local zone = Unesc(op:sub(2))
            M.store.focusZone = zone ~= "" and zone or nil
            f.offset = 0
        end
    end
    applyingView = false
    mod.Redraw()
end
M:Listen("TEAM_MESSAGE", function(key, sender, text)
    local body = text:match("^QTV:(.*)$")
    if not body or M.db.syncView == false then return end
    M:Debug("tracker view from %s: %s", MMT.Repr(key), body)
    ApplyView(body)
end)

---------------------------------------------------------------------------
-- Colours / text helpers
---------------------------------------------------------------------------
local function Hex(r, g, b)
    return ("|cff%02x%02x%02x"):format(math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end
local GREEN, RED, GREY = Hex(0.35, 1, 0.35), Hex(1, 0.35, 0.35), Hex(0.5, 0.5, 0.5)
local YELLOW = Hex(1, 0.82, 0)

---------------------------------------------------------------------------
-- Timed quests (showTimers): the time left from your own quest log's timers
-- (escorts, "within 15 minutes" quests), behind the quest line
---------------------------------------------------------------------------
-- The game tells the time left in more than one way, depending on the client: its quest timers
-- (GetQuestTimers), the quest's time allowed (C_QuestLog.GetTimeAllowed) and the quest log's
-- "Time Remaining" (GetQuestLogTimeLeft of the selected entry). Read now and then (quest log
-- changes, every 15 s), counted down here in between: timerEnd[questID] = GetTime() when it runs out.
local timerEnd, timerHow = {}, {}
local lastRead = 0

-- this character's quests: { index, id } in log order (C_QuestLog like Data.lua, else the old API)
local function LogQuests()
    local list = {}
    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
        for i = 1, (C_QuestLog.GetNumQuestLogEntries() or 0) do
            local info = C_QuestLog.GetInfo(i)
            if info and not info.isHeader and info.questID and info.questID > 0 then list[#list + 1] = { index = i, id = info.questID } end
        end
    elseif GetNumQuestLogEntries and GetQuestLogTitle then
        for i = 1, (GetNumQuestLogEntries() or 0) do
            local title, _, _, isHeader, _, _, _, id = GetQuestLogTitle(i)
            if title and not isHeader and id and id > 0 then list[#list + 1] = { index = i, id = id } end
        end
    end
    return list
end

local function IdAt(index)
    if not index then return nil end
    if C_QuestLog and C_QuestLog.GetInfo then
        local info = C_QuestLog.GetInfo(index)
        return info and info.questID
    end
    return GetQuestLogTitle and select(8, GetQuestLogTitle(index)) or nil
end

-- the quest log's selection: by quest (C_QuestLog) or by log index (old API)
local function Selected()
    if C_QuestLog and C_QuestLog.GetSelectedQuest then return C_QuestLog.GetSelectedQuest() end
    return GetQuestLogSelection and GetQuestLogSelection()
end
local function Select(q)
    if C_QuestLog and C_QuestLog.SetSelectedQuest then C_QuestLog.SetSelectedQuest(q.id)
    elseif SelectQuestLogEntry then SelectQuestLogEntry(q.index) end
end
local function Reselect(before)
    if C_QuestLog and C_QuestLog.SetSelectedQuest then C_QuestLog.SetSelectedQuest(before or 0)
    elseif SelectQuestLogEntry then SelectQuestLogEntry(before or 0) end
end

local raw = {}   -- per quest what each way said (debug dump)

function mod.ReadQuestTimers()
    local now = GetTime()
    lastRead = now
    local found, how = {}, {}
    local log = LogQuests()
    wipe(raw)
    -- 1. the game's quest timers
    if GetQuestTimers and GetQuestIndexForTimer then
        local times = { GetQuestTimers() }
        for i, left in ipairs(times) do
            local id = IdAt(GetQuestIndexForTimer(i))
            left = tonumber(left)
            if id and left then found[id], how[id] = left, "timers" end
        end
    end
    -- 2. the time allowed of each quest
    if C_QuestLog and C_QuestLog.GetTimeAllowed then
        for _, q in ipairs(log) do
            local ok, total, elapsed = pcall(C_QuestLog.GetTimeAllowed, q.id)
            raw[q.id] = ("allowed=%s/%s"):format(tostring(ok and total), tostring(ok and elapsed))
            total, elapsed = tonumber(total), tonumber(elapsed)
            if ok and not found[q.id] and total and total > 0 then found[q.id], how[q.id] = total - (elapsed or 0), "allowed" end
        end
    end
    -- 3. the quest log's "Time Remaining": per quest, the selection put back after
    if GetQuestLogTimeLeft then
        local before = Selected()
        for _, q in ipairs(log) do
            Select(q)
            local left = GetQuestLogTimeLeft()   -- (may return nothing at all)
            left = tonumber(left)
            raw[q.id] = (raw[q.id] or "") .. (" logLeft=%s"):format(tostring(left))
            if not found[q.id] and left and left > 0 then found[q.id], how[q.id] = left, "log" end
        end
        Reselect(before)
    end
    wipe(timerEnd); wipe(timerHow)
    for id, left in pairs(found) do
        if left > 0 then timerEnd[id], timerHow[id] = now + left, how[id] end
    end
end

-- { [questID] = seconds left } of this character's timed quests
function mod.QuestTimers()
    local out, now = {}, GetTime()
    for id, t in pairs(timerEnd) do
        if t > now then out[id] = t - now end
    end
    return out
end

function mod.QuestTimersReport()
    local t = {}
    for id, left in pairs(mod.QuestTimers()) do t[#t + 1] = ("%d=%ds (%s)"):format(id, left, timerHow[id] or "?") end
    local r = {}
    for id, text in pairs(raw) do r[#r + 1] = id .. ": " .. text end
    return (#t > 0 and table.concat(t, " ") or "none") .. " | " .. table.concat(r, "; ")
end

-- 4:05 / 1:02:09
function mod.TimerText(sec)
    sec = math.max(0, math.floor(sec))
    local h, m, s = math.floor(sec / 3600), math.floor(sec / 60) % 60, sec % 60
    if h > 0 then return ("%d:%02d:%02d"):format(h, m, s) end
    return ("%d:%02d"):format(m, s)
end

-- [level] colour like the game's quest log. On Forever the generic
-- GetQuestDifficultyColor(level) uses other thresholds than the quest log (a
-- green quest came out grey), so the game's difficulty of this quest for you
-- comes first (C_PlayerInfo.GetContentDifficultyQuestForPlayer, as the quest log
-- and EllesmereUI's tracker); for a quest it can't tell (e.g. only a team
-- member has it) the level against yours: 5+ above red, 3+ orange, -2..+2
-- yellow, within the green range green, else grey.
local DIFF = {   -- the game's quest difficulty colours
    impossible = { 1, 0.1, 0.1 }, verydifficult = { 1, 0.5, 0.25 }, difficult = { 1, 0.82, 0 },
    standard = { 0.25, 0.75, 0.25 }, trivial = { 0.5, 0.5, 0.5 },
}
local function Named(name)
    local c = QuestDifficultyColors and QuestDifficultyColors[name]
    if type(c) == "table" and c.r then return c.r, c.g, c.b end
    return unpack(DIFF[name])
end

function mod.LevelRGB(level, questID)
    if questID and C_PlayerInfo and C_PlayerInfo.GetContentDifficultyQuestForPlayer and GetDifficultyColor then
        local ok, d = pcall(C_PlayerInfo.GetContentDifficultyQuestForPlayer, questID)
        if ok and d ~= nil and not MMT.IsSecret(d) then
            local ok2, c = pcall(GetDifficultyColor, d)
            if ok2 and type(c) == "table" and c.r then return c.r, c.g, c.b end
        end
    end
    if not (level and level > 0) then return nil end
    local diff = level - (UnitLevel("player") or level)
    local green = GetQuestGreenRange and select(2, pcall(GetQuestGreenRange)) or 8
    if type(green) ~= "number" then green = 8 end
    if diff >= 5 then return Named("impossible")
    elseif diff >= 3 then return Named("verydifficult")
    elseif diff >= -2 then return Named("difficult")
    elseif -diff <= green then return Named("standard") end
    return Named("trivial")
end

local function LevelColour(level, questID)
    if not M.db.levelColors then return nil end
    local r, g, b = mod.LevelRGB(level, questID)
    return r and Hex(r, g, b) or nil
end

local function ClassHex(key)
    local m = MMT.db.team[key]
    local s = MMT.status[key]
    local class = (m and m.class) or (s and s.class)
    if MMT.IsSelf(key) and not class then class = select(2, UnitClass("player")) end
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    return c and Hex(c.r, c.g, c.b) or nil
end

local COUNTED = " |cffffb040(MMT count)|r"

-- progress of one member on one objective (oi), or on the quest (oi = nil)
local function Progress(q, oi)
    if q.state == -1 then return RED .. "failed|r", false end
    local o = oi and q.obj[oi]
    if not o then
        if q.state == 1 then return GREEN .. "done|r", true end
        return "open", false
    end
    -- counted from the bags by MMT, not the game's own number
    local mark = o.counted and COUNTED or ""
    if o.done or q.state == 1 then
        return GREEN .. ((o.need or 0) > 1 and (o.need .. "/" .. o.need) or "done") .. "|r" .. mark, true
    end
    if (o.need or 0) > 1 then return ("%d/%d"):format(o.have or 0, o.need) .. mark, false end
    return "open", false
end

---------------------------------------------------------------------------
-- Building the list
---------------------------------------------------------------------------
-- team members shown in the member rows: you, plus online members (and offline
-- ones with stored data if enabled), in team order
local function Members()
    local list, inTeam = {}, false
    for _, key in ipairs(MMT.SortedMembers()) do
        if MMT.IsSelf(key) then
            inTeam = true
            list[#list + 1] = key
        elseif mod.QuestsOf(key) and (MMT.IsOnline(key) or M.db.showOffline or (MMT.DebugMode and MMT.DebugMode())) then
            list[#list + 1] = key
        end
    end
    if not inTeam then table.insert(list, 1, MMT.PlayerFull()) end
    return list
end

-- every shown character that has the quest is done with it (completed ones count):
-- returns true, number of them
local function AllDone(data, members, id)
    local holders, doneCount = 0, 0
    for _, key in ipairs(members) do
        local mq = data[key] and data[key].quests[id]
        if mq then
            holders = holders + 1
            local all = mq.state == 1
            if not all and mq.state ~= -1 and #mq.obj > 0 then
                all = true
                for oi = 1, #mq.obj do if not select(2, Progress(mq, oi)) then all = false end end
            end
            if all then doneCount = doneCount + 1 end
        elseif mod.CompletedBy(key, id) then
            holders, doneCount = holders + 1, doneCount + 1
        end
    end
    return holders > 0 and doneCount == holders, holders
end

-- shown members with quest data: how many have the quest (or completed it), of how
-- many. A grey "(3/4)" after the title while someone is missing it (the tooltip names them)
local function HaveCount(data, members, id)
    local have, total = 0, 0
    for _, key in ipairs(members) do
        local rec = data[key]
        if rec then
            total = total + 1
            if rec.quests[id] or mod.CompletedBy(key, id) then have = have + 1 end
        end
    end
    return have, total
end

local READY = GREEN .. "(Ready)|r"

-- one objective done by every member on the quest (or who completed it)
local function ObjectiveDone(data, members, id, oi)
    local holders, doneCount = 0, 0
    for _, key in ipairs(members) do
        local mq = data[key] and data[key].quests[id]
        if mq then
            holders = holders + 1
            if select(2, Progress(mq, oi)) then doneCount = doneCount + 1 end
        elseif mod.CompletedBy(key, id) then
            holders, doneCount = holders + 1, doneCount + 1
        end
    end
    return holders > 0 and doneCount == holders
end

-- entries: { kind, key (collapse key), text, indent, collapsible, collapsed, questID, member, ... }
function mod.BuildEntries()
    local me = MMT.PlayerFull()
    local data = mod.AllData()
    local own = (me and data[me] and data[me].quests) or {}
    local members = Members()
    local solo = #members == 1   -- only you shown: no member rows
    local cfg = M.db
    local collapsed = Collapsed()
    local timers = cfg.showTimers and mod.QuestTimers() or {}
    local focused = mod.FocusedQuest()

    -- quests: own (log order) first, then quests only teammates have
    local quests, zones, byZone = {}, {}, {}
    local function AddQuest(q, mine)
        if quests[q.id] then return end
        local zone = mod.HUFCategory(q.id) or ((q.zone and q.zone ~= "") and q.zone or "Other")
        quests[q.id] = { q = q, mine = mine, zone = zone }
        if not byZone[zone] then byZone[zone] = {}; zones[#zones + 1] = zone end
        table.insert(byZone[zone], q.id)
    end
    for _, id in ipairs(mod.ownOrder or {}) do
        local q = own[id]
        if q and (not cfg.onlyWatched or mod.ownWatched[id]) then AddQuest(q, true) end
    end
    -- quests you have but don't track stay out with onlyWatched; quests only
    -- teammates have aren't in your log, so they still show
    if cfg.teamQuests then
        local extra = {}
        for _, key in ipairs(members) do
            local rec = not MMT.IsSelf(key) and data[key]
            for id, q in pairs(rec and rec.quests or {}) do
                if not own[id] and not extra[id] then extra[id] = q end
            end
        end
        local list = {}
        for _, q in pairs(extra) do list[#list + 1] = q end
        table.sort(list, function(a, b)
            if (a.zone or "") ~= (b.zone or "") then return (a.zone or "") < (b.zone or "") end
            if a.level ~= b.level then return a.level < b.level end
            return a.title < b.title
        end)
        for _, q in ipairs(list) do AddQuest(q, false) end
    end

    local entries = {}
    local function Add(e) entries[#entries + 1] = e return e end

    -- order of zones and quests (Arrange.lua), the zone you are in
    local readyMemo = {}
    local function Ready(id)
        if readyMemo[id] == nil then readyMemo[id] = AllDone(data, members, id) and true or false end
        return readyMemo[id]
    end
    local current
    local categories = mod.HUFCategoryOrder()
    if categories then
        -- only categories that hold quests are sections
        for name in pairs(categories) do if not byZone[name] then categories[name] = nil end end
        if not next(categories) then categories = nil end
    end
    zones, current = mod.Arrange(zones, byZone, { data = data, members = members, own = own, ready = Ready,
        level = function(id) return quests[id] and quests[id].q.level end, categories = categories })
    -- HUF categories are always shown and never collapsed automatically (like the zone you are in)
    if categories and current then
        for name in pairs(categories) do current[name] = true end
    end

    -- a quest tracked just now (Data.lua): open its zone and the quest, also a
    -- zone collapsed or hidden automatically; leave a zone focus on another zone
    for id in pairs(mod.revealQuests) do
        local entry = quests[id]
        if entry then
            collapsed["z:" .. entry.zone], collapsed["q:" .. id] = nil, nil
            mod.autoOpened[entry.zone] = true
            if M.store.focusZone and M.store.focusZone ~= entry.zone then M.store.focusZone = nil end
        end
    end
    wipe(mod.revealQuests)

    -- focus on one zone (ignored when that zone has no quests any more)
    local focus = M.store.focusZone
    if focus and not byZone[focus] then focus = nil end
    mod.activeFocus = focus
    -- the other zones hidden / collapsed while the zone you are in has quests (not with a focus)
    local others = (not focus and current) and cfg.otherZones or "show"
    mod.activeHere = (others == "hide") and current or nil
    mod.autoCollapse = (others == "collapse") and current or nil

    mod.lastZones = zones
    local sig, shown = {}, {}
    for _, zone in ipairs(zones) do
      sig[#sig + 1] = zone .. ":" .. table.concat(byZone[zone], ",")
      if (not focus or zone == focus) and (others ~= "hide" or current[zone] or mod.autoOpened[zone]) then
        shown[#shown + 1] = zone
        local zkey = "z:" .. zone
        local zc = mod.ZoneCollapsed(zone)
        Add({ kind = "zone", key = zkey, text = zone, indent = 0, collapsible = true, collapsed = zc, zone = zone })
        if not zc then
            for _, id in ipairs(byZone[zone]) do
                local entry = quests[id]
                local q = entry.q
                local qkey = "q:" .. id
                -- quest state from your own log, or "ready" when every owner is done
                -- done everywhere (or, alone, done for you): only the quest line, "(Ready)"
                local suffix = ""
                local ownQ = own[id]
                local ready = Ready(id)
                local count = ""
                if not solo then
                    local have, total = HaveCount(data, members, id)
                    if have < total then count = " " .. GREY .. "(" .. have .. "/" .. total .. ")|r" end
                end
                if ready then suffix = "  " .. READY
                elseif ownQ and ownQ.state == 1 then suffix = "  " .. GREEN .. "(Ready for you)|r"
                elseif ownQ and ownQ.state == -1 then suffix = "  " .. RED .. "(Failed)|r" end
                local lc = LevelColour(q.level, id)
                -- "+": elite / group quest (from the log, a teammate's data or the game's tag info)
                local plus = (q.elite or mod.IsEliteQuest(id)) and "+" or ""
                local tag = "[" .. (q.level or "?") .. plus .. "]"
                -- a timed quest: the time left right after the level, so a long title can't push it
                -- out of sight (red in the last minute)
                local text = (lc and (lc .. tag .. "|r") or tag) .. " " .. q.title .. count .. suffix
                -- the focused quest (Alt-click, or "Focus" in the game's menu): a yellow mark first
                if id == focused then text = YELLOW .. ">|r " .. text end
                Add({ kind = "quest", key = qkey, text = text, indent = 1, collapsible = not ready,
                    collapsed = collapsed[qkey], questID = id, ready = ready, title = q.title, level = q.level, elite = plus ~= "",
                    zone = zone, mine = entry.mine, objectives = math.max(#(q.obj or {}), 1) })
                -- a timed quest: the time left on a line of its own, like an objective (also when ready;
                -- red in the last minute)
                if timers[id] and not collapsed[qkey] and not (ownQ and ownQ.state == -1) then
                    Add({ kind = "objective", text = (timers[id] < 60 and RED or YELLOW) .. "Time left: "
                        .. mod.TimerText(timers[id]) .. "|r", indent = 2, questID = id })
                end
                if not collapsed[qkey] and not ready then
                    -- objective texts from your log, otherwise from the first member who has the quest
                    local objectives = q.obj
                    local n = math.max(#objectives, 1)
                    if solo then
                        -- only you: the traditional view, progress behind each objective
                        local mq = data[members[1]] and data[members[1]].quests[id]
                        for oi = 1, n do
                            local o = objectives[oi]
                            local status, done = "open", false
                            if mq then status, done = Progress(mq, o and oi or nil) end
                            local otext = o and o.text or "Complete the quest"
                            -- done: the whole line green; open without a count: just the objective
                            if done then otext = GREEN .. otext .. "  " .. status
                            elseif status ~= "open" then otext = otext .. "  " .. status end
                            Add({ kind = "objective", text = otext, indent = 2, questID = id, done = done })
                        end
                    else
                    for oi = 1, n do
                        local o = objectives[oi]
                        local okey = "o:" .. id .. ":" .. oi
                        local otext = o and o.text or "Complete the quest"
                        -- done by the whole team: only the objective line, "(Ready)"
                        local oready = o and cfg.objectiveReady and ObjectiveDone(data, members, id, oi)
                        if oready then otext = GREEN .. otext .. "|r  " .. READY end
                        Add({ kind = "objective", key = okey, text = otext, indent = 2, collapsible = not oready,
                            collapsed = collapsed[okey], questID = id, ready = oready or nil })
                        if not collapsed[okey] and not oready then
                            for _, key in ipairs(members) do
                                local rec = data[key]
                                local mq = rec and rec.quests[id]
                                local status, done
                                if mq then
                                    status, done = Progress(mq, o and oi or nil)
                                elseif mod.CompletedBy(key, id) then
                                    -- not in the log: this character already completed it
                                    status, done = GREEN .. "completed|r", true
                                elseif cfg.showMissing then
                                    status = GREY .. "not on quest|r"
                                end
                                if status then
                                    local name = MMT.FirstName(key)
                                    local ch = cfg.classColors and ClassHex(key)
                                    if ch then name = ch .. name .. "|r" end
                                    if not MMT.IsSelf(key) and not MMT.IsOnline(key) then
                                        status = status .. GREY .. " (offline)|r"
                                    end
                                    Add({ kind = "member", text = name .. "  " .. status, indent = 3, member = key,
                                        questID = id, done = done })
                                end
                            end
                        end
                    end
                    end
                end
            end
        end
      end
    end
    mod.orderSig = table.concat(sig, ";")
    return entries, shown, byZone
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------
local function RowTooltip(row)
    local e = row.entry
    if not e then return end
    if e.kind == "member" then
        local tip = MMT.MemberTooltip(row, e.member, "ANCHOR_LEFT")
        local rec = mod.QuestsOf(e.member)
        if rec and not MMT.IsSelf(e.member) then tip:AddLine("Quest data from " .. MMT.Ago(rec.time), 0.6, 0.6, 0.6) end
        tip:Show()
        return
    end
    GameTooltip:SetOwner(row, "ANCHOR_LEFT")
    if e.kind == "quest" then
        GameTooltip:SetText(("[%s%s] %s"):format(tostring(e.level or "?"), e.elite and "+" or "", e.title), 1, 0.82, 0)
        GameTooltip:AddLine(e.zone, 0.7, 0.7, 0.7)
        -- done: this character from its own quest flags, the others from what they sent (QTC)
        local function Done(key)
            if MMT.IsSelf(key) then return mod.FlaggedCompleted and mod.FlaggedCompleted(e.questID) end
            return mod.CompletedBy(key, e.questID)
        end
        if not e.mine then
            if Done(MMT.PlayerFull()) then GameTooltip:AddLine("You already completed this quest.", 0.5, 1, 0.5)
            else GameTooltip:AddLine("You don't have this quest.", 1, 0.5, 0.5) end
        end
        local data = mod.AllData()
        local have, total, done, missing = 0, 0, {}, {}
        for _, key in ipairs(Members()) do
            total = total + 1
            local q = data[key] and data[key].quests[e.questID]
            if q then have = have + 1
            elseif MMT.IsSelf(key) then   -- said above
            elseif Done(key) then done[#done + 1] = MMT.ShownName(key)
            else missing[#missing + 1] = MMT.ShownName(key) end
        end
        GameTooltip:AddLine(("%d of %d shown team members are on it."):format(have, total), 1, 1, 1)
        if #done > 0 then GameTooltip:AddLine("Already completed: " .. MMT.AndList(done), 0.5, 1, 0.5, true) end
        if #missing > 0 then GameTooltip:AddLine("Missing: " .. MMT.AndList(missing), 1, 0.5, 0.5, true) end
        GameTooltip:AddLine(" ")
        if e.mine then
            GameTooltip:AddLine("Click: open in the quest log", 0.5, 0.5, 0.5)
            GameTooltip:AddLine(mod.IsQuestWatched(e.questID) and "Shift-click: link in chat (chat open), else stop tracking"
                or "Shift-click: link in chat (chat open), else track", 0.5, 0.5, 0.5)
            if mod.CanFocus() then
                GameTooltip:AddLine(mod.FocusedQuest() == e.questID and "Alt-click: remove the focus"
                    or "Alt-click: focus (map pin and arrow)", 0.5, 0.5, 0.5)
            end
            GameTooltip:AddLine("Ctrl-click: collapse / expand all its objectives", 0.5, 0.5, 0.5)
            GameTooltip:AddLine("Right-click: quest menu", 0.5, 0.5, 0.5)
            GameTooltip:AddLine("Shift-right-click: abandon", 0.5, 0.5, 0.5)
        else
            GameTooltip:AddLine("Shift-click: link in chat", 0.5, 0.5, 0.5)
            GameTooltip:AddLine("Right-click: quest menu", 0.5, 0.5, 0.5)
        end
    elseif e.kind == "zone" then
        GameTooltip:SetText(e.text, 1, 0.82, 0)
        GameTooltip:AddLine("Ctrl-click: collapse / expand all quests of this zone", 0.5, 0.5, 0.5)
        GameTooltip:AddLine(mod.activeFocus == e.text and "Ctrl-right-click: show all zones again"
            or "Ctrl-right-click: show only this zone", 0.5, 0.5, 0.5)
    elseif e.kind == "header" then
        GameTooltip:SetText("Quests", 1, 0.82, 0)
        if mod.activeFocus then GameTooltip:AddLine("Showing only: " .. mod.activeFocus, 1, 1, 1) end
    else
        GameTooltip:SetText(row.text:GetText() or "", 1, 1, 1)
    end
    GameTooltip:AddLine("+ / - at the start of a line: collapse / expand", 0.5, 0.5, 0.5)
    if not M.db.locked then GameTooltip:AddLine("Shift-drag to move, right-click for settings", 0.5, 0.5, 0.5)
    else GameTooltip:AddLine("Right-click for settings", 0.5, 0.5, 0.5) end
    GameTooltip:Show()
end

-- Right-click on a quest: the game tracker's own quest menu for tracked quests.
-- Otherwise (not tracked, teammates' quests, or the game's menu failed) a menu
-- with the same entries (title, open in the quest log, track / stop tracking,
-- share, abandon) plus link in chat: the Menu API where the client has it,
-- else UIDropDownMenu.
local menuFrame

-- The game's own menu: the quest tracker builds it in OnBlockHeaderClick from
-- the block's quest ID. Its tracker sits in a hidden frame here, so the menu is
-- opened through a stand-in whose context menu parent is our row (everything
-- else reads through to the real tracker). Only for tracked quests: the game's
-- menu always offers "Stop tracking".
local function BlizzardClick(owner, id, button)
    local tracker = rawget(_G, "QuestObjectiveTracker")
    if not (tracker and type(tracker.OnBlockHeaderClick) == "function") then return false end
    if not mod.IsQuestWatched(id) then return false end
    if button == "RightButton" and not MenuUtil then return false end
    local proxy = setmetatable({ GetContextMenuParent = function() return owner end }, { __index = tracker })
    local ok, err = pcall(tracker.OnBlockHeaderClick, proxy, { id = id, questID = id }, button)
    M:Debug("blizzard quest click %s %s -> %s %s", tostring(id), tostring(button), tostring(ok), tostring(err or ""))
    return ok
end
local function ShowBlizzardMenu(owner, id) return BlizzardClick(owner, id, "RightButton") end

-- Shift-click, as the game's tracker: with the chat input open the quest is
-- linked there, otherwise it stops being tracked. The link is our own (the
-- game's click inserts only the title on Forever). Untracking goes through the
-- game's own click; a quest that isn't tracked is tracked instead, and a
-- teammate's quest can only be linked.
local function ShiftClick(owner, e)
    local id = e.questID
    local chat = ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow()
    if chat or not e.mine then
        if ChatEdit_InsertLink then ChatEdit_InsertLink(mod.QuestLink(id, e.title)) end
        return
    end
    -- (the game's click may have untracked it: read the log on the next frame)
    if BlizzardClick(owner, id, "LeftButton") then mod.ScanNow() return end
    mod.ToggleWatch(id)
end

local function ShowQuestMenu(owner, e)
    local id, title = e.questID, e.title
    if e.mine and ShowBlizzardMenu(owner, id) then return end
    local items = { { title = true, text = title or ("Quest " .. tostring(id)) } }
    local function Add(text, func, disabled) items[#items + 1] = { text = text, func = func, disabled = disabled } end
    if e.mine then
        Add(_G.OBJECTIVES_VIEW_IN_QUESTLOG or "Open Quest Log", function() mod.OpenInQuestLog(id) end)
        if mod.IsQuestWatched(id) then
            Add(_G.OBJECTIVES_STOP_TRACKING or "Stop Tracking", function() mod.ToggleWatch(id) end)
        else
            Add(_G.TRACK_QUEST or "Track Quest", function() mod.ToggleWatch(id) end)
        end
        Add(_G.SHARE_QUEST or "Share Quest", function() mod.ShareQuest(id) end, not mod.CanShare(id))
        Add(_G.ABANDON_QUEST or "Abandon Quest", function() mod.AskAbandon(id, title) end)
    elseif IsInGroup() then
        for _, key in ipairs(mod.ShareAskers(id)) do
            Add("Ask " .. MMT.ShownName(key) .. " to share", function() mod.AskShare(id, key, title) end)
        end
    end
    Add("Link in chat", function()
        if ChatEdit_InsertLink then ChatEdit_InsertLink(mod.QuestLink(id, title)) end
    end)

    if MenuUtil and MenuUtil.CreateContextMenu then
        MenuUtil.CreateContextMenu(owner, function(_, root)
            for _, it in ipairs(items) do
                if it.title then root:CreateTitle(it.text)
                elseif it.divider then root:CreateDivider()
                else
                    local b = root:CreateButton(it.text, it.func)
                    if it.disabled then b:SetEnabled(false) end
                end
            end
        end)
        return
    end
    if not (UIDropDownMenu_Initialize and ToggleDropDownMenu) then return end
    menuFrame = menuFrame or CreateFrame("Frame", "MMTQuestTrackerMenu", UIParent, "UIDropDownMenuTemplate")
    UIDropDownMenu_Initialize(menuFrame, function(_, level)
        for _, it in ipairs(items) do
            if it.divider then
                if UIDropDownMenu_AddSeparator then UIDropDownMenu_AddSeparator(level) end
            else
                local info = UIDropDownMenu_CreateInfo()
                info.text, info.notCheckable = it.text, true
                info.isTitle, info.disabled = it.title, it.disabled
                info.func = it.func
                UIDropDownMenu_AddButton(info, level)
            end
        end
    end, "MENU")
    ToggleDropDownMenu(1, nil, menuFrame, "cursor", 3, -3)
end

local function OnRowClick(self, button)
    if JustDragged() then return end
    local e = self.entry
    if not e then return end
    local shift, ctrl, alt = IsShiftKeyDown(), IsControlKeyDown(), IsAltKeyDown()
    if e.kind == "zone" and ctrl then
        if button == "RightButton" then mod.FocusZone(e.text)
        else
            local _, _, byZone = mod.BuildEntries()
            mod.ToggleZoneQuests(e.text, byZone[e.text] or {})
        end
        return
    end
    if e.kind == "quest" then
        if button == "RightButton" and shift then
            if e.mine then mod.AskAbandon(e.questID, e.title) end
            return
        end
        if button == "RightButton" and not ctrl then
            ShowQuestMenu(self, e)
            return
        end
        if button == "LeftButton" and shift then
            ShiftClick(self, e)
            return
        end
        if button == "LeftButton" and ctrl then
            mod.ToggleQuestObjectives(e.questID, e.objectives or 1)
            return
        end
        if button == "LeftButton" and alt then
            if e.mine then mod.ToggleFocus(e.questID)
            else MMT.Print("Only quests in your own log can be focused.") end
            return
        end
        if button == "LeftButton" then
            if e.mine then mod.OpenInQuestLog(e.questID)
            else MMT.Print("%s is not in your quest log (only teammates have it).", mod.QuestLink(e.questID, e.title)) end
            return
        end
    end
    if button == "RightButton" and not shift and not ctrl then MMT.ToggleConfig("QuestTracker") end
end

local function Row(i)
    local row = f.rows[i]
    if row then return row end
    row = CreateFrame("Button", nil, f)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.text = row:CreateFontString(nil, "OVERLAY")
    row.text:SetWordWrap(false)
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.05)
    row:SetScript("OnClick", OnRowClick)

    -- +/- : the only place that collapses / expands a line
    row.toggle = CreateFrame("Button", nil, row)
    row.toggle:SetFrameLevel(row:GetFrameLevel() + 2)
    row.toggle:RegisterForClicks("LeftButtonUp")
    row.marker = row.toggle:CreateFontString(nil, "OVERLAY")
    row.marker:SetPoint("CENTER")
    local thl = row.toggle:CreateTexture(nil, "HIGHLIGHT")
    thl:SetAllPoints()
    thl:SetColorTexture(1, 1, 1, 0.12)
    row.toggle:SetScript("OnClick", function()
        local e = row.entry
        if e and e.collapsible then mod.Toggle(e.key) end
    end)

    -- header: [-] collapse all zones / [+] open all zones
    row.all = CreateFrame("Button", nil, row)
    row.all:SetFrameLevel(row:GetFrameLevel() + 2)
    row.all.text = row.all:CreateFontString(nil, "OVERLAY")
    row.all.text:SetPoint("RIGHT")
    local ahl = row.all:CreateTexture(nil, "HIGHLIGHT")
    ahl:SetAllPoints()
    ahl:SetColorTexture(1, 1, 1, 0.12)
    row.all:SetScript("OnClick", function()
        local _, zones = mod.BuildEntries()
        mod.SetAllCollapsed(not mod.AllCollapsed(zones), zones)
    end)
    row.all:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        local _, zones = mod.BuildEntries()
        GameTooltip:SetText(mod.AllCollapsed(zones) and "Expand all" or "Collapse all to zones")
        GameTooltip:Show()
    end)
    row.all:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.all:Hide()

    row:RegisterForDrag("LeftButton")
    row:SetScript("OnDragStart", function() f:GetScript("OnDragStart")(f) end)
    row:SetScript("OnDragStop", function() f:GetScript("OnDragStop")(f) end)
    row:SetScript("OnEnter", RowTooltip)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row:EnableMouseWheel(true)
    row:SetScript("OnMouseWheel", function(_, delta) f:GetScript("OnMouseWheel")(f, delta) end)
    f.rows[i] = row
    return row
end

-- true when every zone is collapsed (the [-] / [+] button shows [+] then)
function mod.AllCollapsed(zones)
    if not zones or #zones == 0 then return false end
    for _, z in ipairs(zones) do if not mod.ZoneCollapsed(z) then return false end end
    return true
end

local function Style(level)
    local s = M.db.fonts[level] or M.db.fonts.quest
    return s
end

local function FillRow(row, e, y, width)
    local cfg = M.db
    local level = (e.kind == "header") and "zone" or e.kind
    local st = Style(level)
    local h = st.size + 4
    row.entry = e
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", PAD, -y)
    row:SetSize(width, h)
    row:EnableMouse(not cfg.clickThrough)
    row:EnableMouseWheel(not cfg.clickThrough)

    MMT.ApplyFont(row.text, st.font, st.size, cfg.outline)
    MMT.ApplyFont(row.marker, st.font, st.size, cfg.outline)
    local c = st.color or { r = 1, g = 1, b = 1 }
    row.text:SetTextColor(c.r, c.g, c.b)
    row.marker:SetTextColor(0.55, 0.55, 0.55)

    -- Text alignment: LEFT, or RIGHT = the whole tracker mirrored (indents, +/- and text
    -- from the right edge, the header's [-] / [+] on the left)
    local mirror = cfg.align == "RIGHT"
    local side, other = mirror and "RIGHT" or "LEFT", mirror and "LEFT" or "RIGHT"
    local dir = mirror and -1 or 1
    local left = (e.indent or 0) * cfg.indent
    row.toggle:ClearAllPoints()
    row.toggle:SetPoint(side, dir * (left - 2), 0)
    row.toggle:SetSize(MARKER_W + 2, h)
    row.marker:SetText(e.collapsible and (e.collapsed and "+" or "-") or "")
    row.toggle:SetShown(e.collapsible and true or false)
    row.toggle:EnableMouse(not cfg.clickThrough)
    if not e.collapsible then row.marker:SetText("") end
    -- the +/- column is kept free on lines without one (a ready quest or objective), so
    -- their text lines up with the lines around them
    local column = e.collapsible or e.kind == "member" or e.kind == "quest"
        or (e.kind == "objective" and e.key)
    local textLeft = left + (column and MARKER_W or 0)
    if e.kind == "header" then textLeft = e.collapsible and MARKER_W or 0 end
    local far = 0   -- room kept free at the other edge (the header's [-] / [+])
    if e.kind == "header" then
        MMT.ApplyFont(row.all.text, st.font, st.size, cfg.outline)
        row.all.text:SetText(e.allCollapsed and "[+]" or "[-]")
        row.all.text:SetTextColor(0.7, 0.7, 0.7)
        row.all.text:ClearAllPoints()
        row.all.text:SetPoint(other)
        row.all:ClearAllPoints()
        row.all:SetPoint(other, 0, 0)
        row.all:SetSize(row.all.text:GetStringWidth() + 6, h)
        row.all:SetShown(not cfg.clickThrough and not e.collapsed)
        far = row.all:GetWidth() + 4
    else
        row.all:Hide()
    end
    row.text:ClearAllPoints()
    row.text:SetJustifyH(side)
    if mirror then
        -- one anchor on the right: the text grows to the left from there, as wide as it is
        -- (a text held between two anchors kept starting on the left in the game)
        local room = math.max(10, width - textLeft - far)
        row.text:SetPoint("RIGHT", -textLeft, 0)
        row.text:SetWidth(0)
        row.text:SetText(e.text)
        local w = row.text:GetStringWidth() or 0
        row.text:SetWidth(math.min(math.ceil(w) + 1, room))
    else
        row.text:SetWidth(0)   -- no width left over from Right: the two anchors decide
        row.text:SetPoint("LEFT", textLeft, 0)
        row.text:SetPoint("RIGHT", -far, 0)
    end
    row.text:SetText(e.text)
    row:Show()
    return h
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------
local function MaxQuests()
    if C_QuestLog and C_QuestLog.GetMaxNumQuestsCanAccept then return C_QuestLog.GetMaxNumQuestsCanAccept() end
    return MAX_QUESTS or 25
end

-- on, and on this client (team windows setting, MMT TeamWindows.lua)
MMT.TeamWindow("questtracker", "Quest tracker")
function mod.TrackerWanted()
    return M.enabled and M.db.show and MMT.ShowHere("questtracker")
end

local function Draw()
    if not (MMT.ready and mod.TrackerWanted()) then f:Hide() return end
    local cfg = M.db
    local entries, zones = mod.BuildEntries()
    mod.drawnSig = mod.orderSig
    local ownCount = #(mod.ownOrder or {})
    if #entries == 0 and ownCount == 0 then
        -- HUF's unlock mode with no quests: made-up ones, to see the tracker while moving it
        if not mod.preview then f:Hide() return end
        entries, zones = mod.SampleEntries()
    end

    local width = cfg.width - PAD * 2
    local y = PAD
    local i = 0
    local header
    if cfg.showHeader then
        i = i + 1
        -- filters that hide quests are named in the header
        local hidden = 0
        if cfg.onlyWatched then
            for _, id in ipairs(mod.ownOrder or {}) do if not mod.ownWatched[id] then hidden = hidden + 1 end end
        end
        header = { kind = "header", text = ("Quests  %s%d/%d|r"):format(GREY, ownCount, MaxQuests())
            .. (mod.activeFocus and ("  " .. GREY .. "(only " .. mod.activeFocus .. ")|r") or "")
            .. ((not mod.activeFocus and mod.activeHere) and ("  " .. GREY .. "(only this zone)|r") or "")
            .. (hidden > 0 and ("  " .. GREY .. "(" .. hidden .. " untracked hidden)|r") or ""),
            allCollapsed = mod.AllCollapsed(zones),
            -- its own +/-: the whole list folded away, only this line left
            key = "h", collapsible = true, collapsed = Collapsed()["h"] and true or false }
        y = y + FillRow(Row(i), header, y, width) + 2
        if header.collapsed then entries = {} end
    end

    -- the furthest offset that still fills the window (no scrolling past the end, so the
    -- window doesn't shrink while scrolling)
    local room = cfg.maxHeight - PAD - y
    local maxOffset, used = 0, 0
    for idx = #entries, 1, -1 do
        local e = entries[idx]
        used = used + Style(e.kind).size + 4 + ((e.kind == "zone" and idx > 1) and 4 or 0)
        if used > room then maxOffset = idx break end
    end
    f.maxOffset = maxOffset
    f.offset = math.max(0, math.min(f.offset, maxOffset))
    local listTop = y
    local more = false
    for idx = f.offset + 1, #entries do
        local e = entries[idx]
        local st = Style(e.kind)
        local gap = (e.kind == "zone" and idx > f.offset + 1) and 4 or 0
        if y + gap + st.size + 4 > cfg.maxHeight - PAD and i > (cfg.showHeader and 1 or 0) then
            more = true
            break
        end
        y = y + gap
        i = i + 1
        y = y + FillRow(Row(i), e, y, width)
    end
    for j = i + 1, #f.rows do f.rows[j]:Hide() end
    f.more = more
    if header and (more or f.offset > 0) then
        -- scroll hint: more rows above / below
        local fs = Row(1).text
        fs:SetText(header.text .. GREY .. "  " .. (f.offset > 0 and "^" or "") .. (more and "v" or "") .. "|r")
        if cfg.align == "RIGHT" then   -- right aligned: the text is as wide as it is (see FillRow)
            fs:SetWidth(0)
            fs:SetWidth(math.min(math.ceil(fs:GetStringWidth() or 0) + 1, math.max(10, width - Row(1).all:GetWidth() - 4)))
        end
    end

    -- a list that scrolls keeps the maximum height, so the window doesn't jump
    local scrolls = more or f.offset > 0
    local height = scrolls and math.max(y + PAD, cfg.maxHeight) or (y + PAD)
    f:SetScale(cfg.scale)
    f:SetSize(cfg.width, height)
    -- the top edge stays put: the header doesn't move as the list grows, shrinks or is
    -- folded away. A position saved from another anchor (a drag, unlock mode, the
    -- default) becomes the top corner on the window's side of the screen, once (Held).
    -- (also when it now stands in the other half: the corner of that side)
    local p = cfg.point
    local l, r, t = f:GetLeft(), f:GetRight(), f:GetTop()
    local W = UIParent:GetWidth() * UIParent:GetEffectiveScale() / f:GetEffectiveScale()
    if not dragging and l and r and t and W and W > 0 then
        local right = (l + r) / 2 > W / 2
        if not Held(p) or p[1] ~= (right and "TOPRIGHT" or "TOPLEFT") then
            cfg.point = { right and "TOPRIGHT" or "TOPLEFT", "BOTTOMLEFT", right and r or l, t }
            f:ClearAllPoints()
            f:SetPoint(cfg.point[1], UIParent, "BOTTOMLEFT", cfg.point[3], cfg.point[4])
        end
    end
    if scrolls and maxOffset > 0 then
        local sb = f.sb
        local edge = cfg.align == "RIGHT" and "LEFT" or "RIGHT"
        local x = edge == "RIGHT" and -1.5 or 1.5
        sb:ClearAllPoints()
        sb:SetPoint("TOP" .. edge, f, "TOP" .. edge, x, -listTop)
        sb:SetPoint("BOTTOM" .. edge, f, "BOTTOM" .. edge, x, PAD)
        sb:SetFrameLevel(f:GetFrameLevel() + 20)   -- above the rows it overlaps
        sb:EnableMouse(not cfg.clickThrough)
        sb:EnableMouseWheel(not cfg.clickThrough)
        sb.track:ClearAllPoints()
        sb.track:SetPoint("TOP" .. edge); sb.track:SetPoint("BOTTOM" .. edge)
        local trackH = math.max(1, height - listTop - PAD)
        local shown = i - (cfg.showHeader and 1 or 0)
        local thumbH = math.max(8, math.min(trackH, trackH * shown / math.max(1, #entries)))
        local thumbTop = (trackH - thumbH) * f.offset / maxOffset
        f.sbTrackH, f.sbThumbH, f.sbThumbTop = trackH, thumbH, thumbTop
        sb.thumb:SetHeight(thumbH)
        sb.thumb:ClearAllPoints()
        sb.thumb:SetPoint("TOP" .. edge, sb, "TOP" .. edge, 0, -thumbTop)
        sb:Show()
    else
        f.sb:Hide()
    end
    local bg = cfg.bg or { r = 0, g = 0, b = 0 }
    f.bg:SetColorTexture(bg.r, bg.g, bg.b, cfg.bgAlpha)
    f:EnableMouse(not cfg.clickThrough)
    f:EnableMouseWheel(not cfg.clickThrough)
    f:Show()
end

-- HUF's unlock mode: example quests while there are none of your own (Draw)
function mod.SampleEntries()
    local function Q(level, title)
        local lc = LevelColour(level, nil)
        local tag = "[" .. level .. "]"
        return { kind = "quest", text = (lc and (lc .. tag .. "|r") or tag) .. " " .. title, indent = 1 }
    end
    local function O(text) return { kind = "objective", text = text, indent = 2 } end
    local entries = {
        { kind = "zone", text = "Elwynn Forest", indent = 0 },
        Q(7, "The Fargodeep Mine"),
        O("Explore the Fargodeep Mine"),
        Q(10, "Princess Must Die!"),
        O("Princess slain  0/1"),
        Q(9, "Gold Dust Exchange"),
        O(GREEN .. "Gold Dust  10/10"),
        { kind = "zone", text = "Westfall", indent = 0 },
        Q(12, "The Defias Brotherhood"),
        O("Defias Pillager slain  4/10"),
        O("Defias Looter slain  7/10"),
    }
    return entries, { "Elwynn Forest", "Westfall" }
end
function mod.SetPreview(on)
    mod.preview = on and true or nil
    local ok, err = pcall(Draw)
    if not ok then M:Debug("tracker preview draw error: %s", tostring(err)) end
end

-- redraws are bundled (many quest events arrive at once)
local queued = false
function mod.Redraw()
    if queued then return end
    queued = true
    C_Timer.After(0.05, function()
        queued = false
        local ok, err = pcall(Draw)
        if not ok then M:Debug("tracker draw error: %s", tostring(err)) end
        -- the quest item buttons follow their rows (QuestItems.lua; after combat when in it)
        if mod.PlaceQuestItems then
            local ok2, err2 = pcall(mod.PlaceQuestItems)
            if not ok2 then M:Debug("quest item buttons error: %s", tostring(err2)) end
        end
    end)
end

function mod.Layout()
    local cfg = M.db
    -- the saved point is in units of the saved scale: set that scale first, as is
    RawSetScale(f, cfg.scale or 1)
    f.atScale = cfg.scale or 1
    f:ClearAllPoints()
    local p = cfg.point
    f:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    mod.Redraw()
end

function mod.ResetPosition()
    M.db.point = { unpack(M.defaults.point) }
    mod.Layout()
end

---------------------------------------------------------------------------
-- Blizzard quest tracker
---------------------------------------------------------------------------
local hiddenParent = CreateFrame("Frame")
hiddenParent:Hide()
local originalParent = {}
local waitingForCombat = false

local function BlizzardTrackers()
    return { _G.ObjectiveTrackerFrame, _G.QuestWatchFrame, _G.WatchFrame }
end

-- Other addons' trackers (hideOthers). Each one only counts while its addon
-- has made it; nothing of theirs is replaced and none of their settings change.
--   frames:   their own windows, re-parented like the Blizzard tracker.
--   suppress: the addon's own hide switch (on = hidden).
mod.OTHER_TRACKERS = {
    {   -- Questie: its "Enable Tracker" option reloads the UI and clears tracked quests, so only its window is hidden
        title = "Questie",
        frames = function() return { rawget(_G, "Questie_BaseFrame") } end,
    },
    {   -- EllesmereUI Quest Tracker skins Blizzard's tracker and adds a background of its own;
        -- _EQT_SetSuppressed is its cross-module hide (stacks with its other hide reasons)
        title = "EllesmereUI Quest Tracker",
        suppress = function(on)
            local fn = rawget(_G, "_EQT_SetSuppressed")
            if type(fn) ~= "function" then return false end
            fn("MMT_QuestTracker", on)
            return true
        end,
    },
}

function mod.OtherTrackerNames()
    local l = {}
    for _, t in ipairs(mod.OTHER_TRACKERS) do l[#l + 1] = t.title end
    return table.concat(l, ", ")
end

local function HideBlizzard() return M.enabled and M.db.hideBlizzard and true or false end
local function HideOthers() return M.enabled and M.db.hideOthers and true or false end

-- The game puts its tracker back into its own container when it shows up
-- (e.g. with the first quest of a new character): hide it again then.
local hooked = {}
local function Rehide()
    C_Timer.After(0, function()
        if HideBlizzard() or HideOthers() then mod.UpdateBlizzardTracker() end
    end)
end
local function HookTracker(frame)
    if hooked[frame] then return end
    hooked[frame] = true
    if frame.HookScript then frame:HookScript("OnShow", Rehide) end
    if hooksecurefunc then
        hooksecurefunc(frame, "SetParent", function(self, parent)
            if parent ~= hiddenParent and (HideBlizzard() or HideOthers()) then Rehide() end
        end)
    end
end

local function ParkFrame(frame, hide, what)
    if not (frame and frame.SetParent) then return end
    HookTracker(frame)
    local parent = frame:GetParent()
    if hide and parent ~= hiddenParent then
        originalParent[frame] = parent
        frame:SetParent(hiddenParent)
        M:Debug("%s tracker hidden: %s", what, frame:GetName() or "?")
    elseif not hide and parent == hiddenParent then
        frame:SetParent(originalParent[frame] or UIParent)
    end
end

-- An addon can build its tracker a few seconds after login (Questie does it in
-- its own init): look again for a while when one is missing.
local suppressed = {}
local retries, retryPending = 0, false
local function RetryLater()
    if retryPending or retries >= 15 then return end
    retryPending, retries = true, retries + 1
    C_Timer.After(2, function()
        retryPending = false
        if HideOthers() then mod.UpdateBlizzardTracker() end
    end)
end

function mod.UpdateBlizzardTracker()
    local hide, others = HideBlizzard(), HideOthers()
    -- EllesmereUI's skin is Blizzard's tracker: its background must go with either option
    for i, t in ipairs(mod.OTHER_TRACKERS) do
        local on = others or (hide and t.suppress ~= nil)
        if t.suppress and suppressed[i] ~= on then
            local ok, done = pcall(t.suppress, on)
            if ok and done then suppressed[i] = on end
            if not ok then M:Debug("%s: %s", t.title, tostring(done)) end
        end
    end
    if InCombatLockdown() then waitingForCombat = true return end -- its quest item buttons are protected
    waitingForCombat = false
    for _, frame in ipairs(BlizzardTrackers()) do ParkFrame(frame, hide, "Blizzard") end
    local missing = false
    for _, t in ipairs(mod.OTHER_TRACKERS) do
        if t.frames then
            local list = t.frames()
            if #list == 0 then missing = true end
            for _, frame in ipairs(list) do ParkFrame(frame, others, t.title) end
        end
    end
    if others and missing then RetryLater() end
end

function mod.OtherTrackersReport()
    local l = {}
    for i, t in ipairs(mod.OTHER_TRACKERS) do
        local state
        if t.frames then
            local list = t.frames()
            state = #list == 0 and "not found" or
                (list[1]:GetParent() == hiddenParent and "hidden" or "shown")
        else
            state = suppressed[i] == nil and "not found" or (suppressed[i] and "suppressed" or "shown")
        end
        l[#l + 1] = t.title .. "=" .. state
    end
    return table.concat(l, "  ")
end

-- these run whether or not the module is on: switching it off must restore the tracker
MMT.On("PLAYER_REGEN_ENABLED", function() if waitingForCombat then mod.UpdateBlizzardTracker() end end)
-- a new quest can make the game show its tracker again
MMT.On("QUEST_ACCEPTED", Rehide)
MMT.On("QUEST_WATCH_LIST_CHANGED", Rehide)
MMT.On("ADDON_LOADED", function(name)
    if name == "Blizzard_ObjectiveTracker" or name == "Blizzard_QuestWatch" then mod.UpdateBlizzardTracker() end
end)

---------------------------------------------------------------------------
-- Wiring
---------------------------------------------------------------------------
function mod.OnEnableTracker()
    mod.Layout()
    mod.UpdateBlizzardTracker()
    C_Timer.After(1, mod.UpdateBlizzardTracker)
end

function mod.OnDisableTracker()
    f:Hide()
    mod.UpdateBlizzardTracker()
end

MMT.OnRefresh(function()
    if not MMT.ready then return end
    if M.enabled then mod.Layout() else f:Hide() end
    mod.UpdateBlizzardTracker()
end)
M:Listen("QUESTS_CHANGED", mod.Redraw)
M:Listen("STATUS_CHANGED", MMT.Coalesce(function() mod.Redraw() end, 0.25))   -- one redraw per burst
M:Listen("TEAM_CHANGED", mod.Redraw)
M:Listen("LEAD_CHANGED", function() if MMT.ready then mod.Redraw() end end)   -- team windows: the lead moved
-- the focused quest changed (here, the game's menu, the map): move the mark
if C_SuperTrack then
    M:On("SUPER_TRACKING_CHANGED", function() if MMT.ready then mod.Redraw() end end)
end
MMT.OnLogin(function()
    C_Timer.NewTicker(10, function() if M.enabled then mod.Redraw() end end) -- members going offline
    -- a timed quest: the time left counts down every second
    mod.ReadQuestTimers()
    C_Timer.NewTicker(1, function()
        if M.enabled and M.db.showTimers and next(timerEnd) then mod.Redraw() end
    end)
    C_Timer.NewTicker(15, function() if M.enabled and M.db.showTimers then mod.ReadQuestTimers() end end)
end)

-- quest log changes (a timed quest taken, done, failed): the timers read again
M:On("QUEST_LOG_UPDATE", MMT.Coalesce(function()
    -- (not again right after a read of ours: selecting the entries may report a change itself)
    if M.enabled and M.db.showTimers and GetTime() - lastRead > 2 then mod.ReadQuestTimers() end
end, 1))

-- HUF's unlock mode moves the quest tracker too
MMT.OnLogin(function()
    if MMT.HUFMover then
        local get, set = MMT.HUFPlace(function() return M.db end, "point", f)
        MMT.HUFMover("questtracker", "Quest tracker", f, function(fr) M.db.point = MMT.PointOf(fr) end,
            function() return mod.TrackerWanted() end, "QuestTracker", get, set, mod.SetPreview)
        if MMT.HUFScaleGrips then MMT.HUFScaleGrips("questtracker", function() return M.db end, "scale", f, 0.5, 2) end
    end
end)
