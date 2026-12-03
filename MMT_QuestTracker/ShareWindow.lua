-- MMT Quest Tracker: the quest sharing overview (/mmt share).
--
-- One row per quest that anybody in the team has, one column per team member
-- (you first; online members, offline ones with stored data if wanted):
--
--   check      has the quest
--   cross      doesn't have it and is in your group, so it can be shared to them
--   dash       doesn't have it but is not in your group (can't be pushed to them)
--   done       already completed the quest
--   low        too low a level for the quest, not counted as a gap
--   n/a        the quest is for another class, not counted as a gap
--
-- The button at the end of a row shares the quest if it is in your log and
-- the game lets you share it, or asks a teammate who has it to share it.
-- "Share all" shares every quest of yours that a group member is missing.

local _, mod = ...
local MMT = MMT
local M = mod.M
local UI = MMT.UI

local ROWS, ROW_H = 16, 20
local QUEST_W, CELL_W, ACT_W, MAXCOL = 250, 46, 126, 12   -- ACT_W: Share/Ask button + ignore button
local MIN_W = 600       -- the option checkboxes need this much room
local CLASS_BIT = { WARRIOR = 1, PALADIN = 2, HUNTER = 4, ROGUE = 8, PRIEST = 16, DEATHKNIGHT = 32,
                    SHAMAN = 64, MAGE = 128, WARLOCK = 256, DRUID = 1024 }
local LOW_GAP = 7   -- a member this many levels below the quest isn't counted as missing it
local CHECK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:14:14|t"
local CROSS = "|TInterface\\RaidFrame\\ReadyCheck-NotReady:14:14|t"
local GREY, GREEN, RED = "|cff808080", "|cff60e060", "|cffff6060"

local win
local view = { flat = {}, members = {}, offset = 0, shareable = {}, ignoredMode = false }

---------------------------------------------------------------------------
-- Data
---------------------------------------------------------------------------
local function LevelOf(key)
    if MMT.IsSelf(key) then return UnitLevel("player") end
    local s = MMT.status and MMT.status[key]
    return s and s.level
end

local function ClassOf(key)
    local m = MMT.db and MMT.db.team[key]
    local s = MMT.status and MMT.status[key]
    local class = (m and m.class) or (s and s.class)
    if MMT.IsSelf(key) and not class then class = select(2, UnitClass("player")) end
    return class
end

-- What the quest requires, from Questie's quest database when it is loaded:
-- minimum level and a class bit mask (either may be nil = unknown / none).
local reqCache = {}
local function Requirements(id)
    local r = reqCache[id]
    if r then return r[1], r[2] end
    local q = QuestieDB and QuestieDB.QueryQuestSingle
    if not q then return nil, nil end
    local okL, lvl = pcall(q, id, "requiredLevel")
    local okC, cls = pcall(q, id, "requiredClasses")
    lvl = okL and tonumber(lvl) or nil
    cls = okC and tonumber(cls) or nil
    if lvl == 0 then lvl = nil end
    if cls == 0 then cls = nil end
    if lvl or cls then reqCache[id] = { lvl or false, cls or false } end
    return lvl, cls
end
wipe(reqCache)

local function InGroup(key)
    return MMT.IsSelf(key) or MMT.UnitForMember(key) ~= nil
end

-- in the group and online (an offline group member has no quest log to compare)
local function OnlineInGroup(key)
    if MMT.IsSelf(key) then return true end
    local unit = MMT.UnitForMember(key)
    return unit ~= nil and UnitIsConnected(unit) and true or false
end

-- you first, then the members that have quest data and are online (or all with data)
local function Members()
    local me, others = nil, {}
    for _, key in ipairs(MMT.SortedMembers()) do
        if MMT.IsSelf(key) then me = key
        elseif mod.QuestsOf(key) and (MMT.IsOnline(key) or M.db.shareOffline) then others[#others + 1] = key end
    end
    local list = { me or MMT.PlayerFull() }
    for _, key in ipairs(others) do
        if #list >= MAXCOL then break end
        list[#list + 1] = key
    end
    return list
end

-- has | done | low | miss (in your group) | away (not in your group)
local function StateOf(key, id, questLevel)
    local rec = mod.QuestsOf(key)
    if rec and rec.quests[id] then return "has" end
    local done
    if MMT.IsSelf(key) then done = mod.FlaggedCompleted and mod.FlaggedCompleted(id) else done = mod.CompletedBy(key, id) end
    if done then return "done" end
    local lvl = LevelOf(key)
    local reqLevel, reqClasses = Requirements(id)
    if reqClasses then
        local bit = CLASS_BIT[ClassOf(key) or ""]
        if bit and math.floor(reqClasses / bit) % 2 == 0 then return "nope" end
    end
    if lvl and lvl > 0 then
        if reqLevel then
            if lvl < reqLevel then return "low" end
        elseif (questLevel or 0) - lvl > LOW_GAP then
            return "low"
        end
    end
    return InGroup(key) and "miss" or "away"
end

local function CountIgnored()
    local n = 0
    for _ in pairs(mod.IgnoredQuests()) do n = n + 1 end
    return n
end

-- the list of ignored quests (with their titles as stored when ignored)
local function BuildIgnored()
    local items = {}
    for id, title in pairs(mod.IgnoredQuests()) do
        items[#items + 1] = { ignored = true, info = { id = id, title = type(title) == "string" and title or ("quest " .. id), level = 0, zone = "" } }
    end
    table.sort(items, function(a, b) return tostring(a.info.title) < tostring(b.info.title) end)
    view.flat, view.shareable, view.total, view.withGaps = items, {}, #items, 0
end

local function Build()
    local members = Members()
    view.members = members
    if view.ignoredMode then return BuildIgnored() end
    local quests = {}
    for _, key in ipairs(members) do
        local rec = mod.QuestsOf(key)
        for id, q in pairs(rec and rec.quests or {}) do
            if not quests[id] then quests[id] = { id = id, title = q.title, level = q.level or 0, zone = q.zone or "", state = q.state } end
        end
    end
    local items = {}
    local total, withGaps = 0, 0
    for id, info in pairs(quests) do
      if not mod.IsIgnored(id) then
        local states, gaps, missing, holders = {}, 0, 0, {}
        for i, key in ipairs(members) do
            local st = StateOf(key, id, info.level)
            states[i] = st
            if st == "has" then holders[#holders + 1] = key
            elseif st == "miss" then gaps, missing = gaps + 1, missing + 1
            elseif st == "away" then gaps = gaps + 1 end
        end
        total = total + 1
        if gaps > 0 then withGaps = withGaps + 1 end
        local mine = states[1] == "has"
        if (not M.db.shareOnlyGaps or gaps > 0) and (not M.db.shareOnlyMine or mine) then
            local it = { info = info, states = states, gaps = gaps, missing = missing, holders = holders, mine = mine }
            if missing > 0 then
                if mine then
                    it.pushable = mod.IsPushable(id)
                else
                    for _, key in ipairs(holders) do
                        if MMT.IsOnline(key) and InGroup(key) then it.asker = key break end
                    end
                end
            end
            items[#items + 1] = it
        end
      end
    end
    table.sort(items, function(a, b)
        if a.info.zone ~= b.info.zone then return a.info.zone < b.info.zone end
        if a.info.level ~= b.info.level then return a.info.level < b.info.level end
        return tostring(a.info.title) < tostring(b.info.title)
    end)
    local flat, zone = {}, nil
    view.shareable = {}
    for _, it in ipairs(items) do
        if it.info.zone ~= zone then
            zone = it.info.zone
            flat[#flat + 1] = { zone = zone ~= "" and zone or "Other" }
        end
        flat[#flat + 1] = it
        if it.mine and it.pushable and it.info.state ~= 1 then view.shareable[#view.shareable + 1] = it.info.id end
    end
    view.flat, view.total, view.withGaps = flat, total, withGaps
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local function ClassColour(key)
    local m = MMT.db and MMT.db.team[key]
    local s = MMT.status and MMT.status[key]
    local class = (m and m.class) or (s and s.class)
    if MMT.IsSelf(key) and not class then class = select(2, UnitClass("player")) end
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then return c.r, c.g, c.b end
    return 1, 1, 1
end

local CELL_TEXT = {
    has = CHECK, miss = CROSS, away = GREY .. "-|r", done = GREEN .. "done|r", low = GREY .. "low|r", nope = GREY .. "n/a|r",
}

local function RowTooltip(row)
    local it = row.item
    if not it then return end
    local info = it.info
    if it.ignored then
        GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
        GameTooltip:SetText(tostring(info.title), 1, 0.82, 0)
        GameTooltip:AddLine("Ignored: never shared automatically, not listed in the overview.", 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
        return
    end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetText(("[%s] %s"):format(tostring(info.level), tostring(info.title)), 1, 0.82, 0)
    GameTooltip:AddLine(info.zone, 0.7, 0.7, 0.7)
    local by = { has = {}, miss = {}, away = {}, done = {}, low = {}, nope = {} }
    for i, key in ipairs(view.members) do table.insert(by[it.states[i]], MMT.ShownName(key)) end
    if #by.has > 0 then GameTooltip:AddLine("Has it: " .. MMT.AndList(by.has), 0.5, 1, 0.5, true) end
    if #by.miss > 0 then GameTooltip:AddLine("In your group, missing it: " .. MMT.AndList(by.miss), 1, 0.5, 0.5, true) end
    if #by.away > 0 then GameTooltip:AddLine("Missing it, not in your group: " .. MMT.AndList(by.away), 1, 0.7, 0.3, true) end
    if #by.done > 0 then GameTooltip:AddLine("Completed it: " .. MMT.AndList(by.done), 0.6, 0.6, 0.6, true) end
    if #by.low > 0 then GameTooltip:AddLine("Too low a level for it: " .. MMT.AndList(by.low), 0.6, 0.6, 0.6, true) end
    if #by.nope > 0 then GameTooltip:AddLine("Not available to their class: " .. MMT.AndList(by.nope), 0.6, 0.6, 0.6, true) end
    if it.mine and it.missing > 0 and not it.pushable then
        GameTooltip:AddLine("The game doesn't let you share this quest.", 1, 0.5, 0.5, true)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Shift-click: link in chat", 0.5, 0.5, 0.5)
    GameTooltip:Show()
end

local Rebuild, CheckSyncSoon   -- defined below

local function IgnoreClick(btn)
    local it = btn.item
    if not it or it.ignored then return end
    mod.IgnoredQuests()[it.info.id] = tostring(it.info.title or ("quest " .. it.info.id))
    MMT.Print("Ignoring %s. Unignore it from the \"Ignored quests\" list in this window.", mod.QuestLink(it.info.id, it.info.title))
    Rebuild()
    if CheckSyncSoon then CheckSyncSoon() end
end

local function ActionClick(btn)
    local it = btn.item
    if not it then return end
    local id, link = it.info.id, mod.QuestLink(it.info.id, it.info.title)
    if btn.kind == "unignore" then
        mod.IgnoredQuests()[id] = nil
        MMT.Print("No longer ignoring %s.", link)
        Rebuild()
        if CheckSyncSoon then CheckSyncSoon() end
    elseif btn.kind == "share" then
        mod.PushQuests({ id })
        MMT.Print("Sharing %s with your group.", link)
    elseif btn.kind == "ask" then
        MMT.SendToTeam("QTSH:" .. id .. ":" .. btn.asker, true)
        MMT.Print("Asked %s to share %s.", MMT.ShownName(btn.asker), link)
    end
end

local function Update()
    if not win or not win:IsShown() then return end
    local n, flat = #view.members, view.flat
    win:SetWidth(math.max(MIN_W, QUEST_W + n * CELL_W + ACT_W + 30))
    local maxOffset = math.max(0, #flat - ROWS)
    if view.offset > maxOffset then view.offset = maxOffset end
    if view.offset < 0 then view.offset = 0 end

    for c = 1, MAXCOL do
        local h = win.head[c]
        local key = view.members[c]
        if key then
            h.key = key
            h.text:SetText(MMT.ShownName(key))
            h.text:SetTextColor(ClassColour(key))
            h:SetAlpha((MMT.IsOnline(key) and 1) or 0.5)
            h:Show()
        else
            h:Hide()
        end
    end

    for i = 1, ROWS do
        local row, e = win.rows[i], flat[view.offset + i]
        row.item = nil
        if not e then
            row:Hide()
        else
            row:Show()
            for c = 1, MAXCOL do row.cells[c]:SetText("") end
            row.action:Hide()
            row.ignore:Hide()
            if e.ignored then
                row.item = e
                row.title:SetWidth(QUEST_W + n * CELL_W)
                row.title:SetText("|cffffffff" .. tostring(e.info.title) .. "|r")
                local a = row.action
                a.item, a.kind, a.asker = e, "unignore", nil
                a.label:SetText("Unignore"); a:Show()
            elseif e.zone then
                row.title:SetText("|cffffd100" .. e.zone .. "|r")
                row.title:SetWidth(QUEST_W + n * CELL_W)
            else
                row.item = e
                row.title:SetWidth(QUEST_W - 6)
                local colour = e.mine and "|cffffffff" or "|cffb0b0b0"
                row.title:SetText(("%s[%s] %s|r"):format(colour, tostring(e.info.level), tostring(e.info.title)))
                for c = 1, n do row.cells[c]:SetText(CELL_TEXT[e.states[c]] or "") end
                row.ignore.item = e
                row.ignore:Show()
                local a = row.action
                a.item, a.asker = e, nil
                if e.mine and e.missing > 0 and e.pushable then
                    a.kind = "share"; a.label:SetText("Share"); a:Show()
                elseif e.asker then
                    a.kind, a.asker = "ask", e.asker
                    a.label:SetText("Ask " .. MMT.ShownName(e.asker)); a:Show()
                end
            end
        end
    end

    local last = math.min(#flat, view.offset + ROWS)
    local scroll = #flat > ROWS and ("Showing lines %d-%d of %d (mouse wheel)."):format(view.offset + 1, last, #flat) or ""
    if view.ignoredMode then
        win.summary:SetText(("%d ignored quest%s.   %s"):format(#flat, #flat == 1 and "" or "s", scroll))
        win.empty:SetText("No ignored quests. Use the x button on a quest row to ignore it.")
    else
        win.summary:SetText(("%d quests, %d not on every eligible member.   %s"):format(view.total or 0, view.withGaps or 0, scroll))
        win.empty:SetText("Nothing to share: every eligible member has these quests.")
    end
    win.ignoreToggle.label:SetText(view.ignoredMode and "Back to quests" or ("Ignored quests (%d)"):format(CountIgnored()))
    for _, c in ipairs(win.checks) do c:SetShown(not view.ignoredMode) end
    win.shareAll:SetShown(not view.ignoredMode)
    win.empty:SetShown(#flat == 0)
    win.shareAll.label:SetText(("Share all (%d)"):format(#view.shareable))
    win.shareAll:SetAlpha(#view.shareable > 0 and 1 or 0.4)
end

function Rebuild()
    if not win or not win:IsShown() then return end
    Build()
    Update()
end
local RebuildSoon = MMT.Coalesce(Rebuild, 0.3)

local function Create()
    local f = CreateFrame("Frame", "MMTQuestShareFrame", UIParent)
    win = f
    f:SetSize(700, 470)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:EnableMouseWheel(true)
    f:RegisterForDrag("LeftButton")
    UI.Fill(f, 0.06, 0.06, 0.06, 0.96)
    UI.Border(f, 0.25, 0.25, 0.25, 1)
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        M.db.sharePoint = { point, relPoint, math.floor(x + 0.5), math.floor(y + 0.5) }
    end)
    f:SetScript("OnMouseWheel", function(_, delta)
        view.offset = view.offset - delta * 3
        Update()
    end)
    f.checks = {}
    f:SetScript("OnShow", function()
        for _, c in ipairs(f.checks) do c.Refresh() end   -- (UI.Check draws its state on Refresh only)
        Rebuild()
    end)

    local title = UI.Label(f, "Quest sharing", "GameFontNormal")
    title:SetPoint("TOPLEFT", 12, -10)
    local close = UI.TextButton(f, "x", function() f:Hide() end, 24)
    close:SetPoint("TOPRIGHT", -6, -6)

    f.ignoreToggle = UI.Button(f, 120, "Ignored quests", function()
        view.ignoredMode = not view.ignoredMode
        view.offset = 0
        Rebuild()
    end)
    f.ignoreToggle:SetHeight(20)
    f.ignoreToggle:SetPoint("TOPRIGHT", -34, -6)
    f.ignoreToggle.label:SetWidth(112)
    UI.Tooltip(f.ignoreToggle, "Ignored quests", "Quests you ignored are never shared automatically and aren't listed here. Click to see them and unignore them.")

    local c1 = UI.Check(f, 215, "Only quests someone is missing",
        function() return M.db.shareOnlyGaps end, function(v) M.db.shareOnlyGaps = v Rebuild() end,
        "Hide quests that every eligible member already has or has completed.")
    c1:SetPoint("TOPLEFT", 12, -32)
    f.checks[#f.checks + 1] = c1
    local c2 = UI.Check(f, 130, "Only quests I have",
        function() return M.db.shareOnlyMine end, function(v) M.db.shareOnlyMine = v Rebuild() end,
        "Only the quests in your own log, the ones you can share yourself.")
    c2:SetPoint("LEFT", c1, "RIGHT", 6, 0)
    f.checks[#f.checks + 1] = c2
    local c3 = UI.Check(f, 125, "Offline members",
        function() return M.db.shareOffline end, function(v) M.db.shareOffline = v Rebuild() end,
        "Also show members who are offline, with their last known quest log.")
    c3:SetPoint("LEFT", c2, "RIGHT", 6, 0)
    f.checks[#f.checks + 1] = c3

    -- member column headers
    f.head = {}
    for c = 1, MAXCOL do
        local h = CreateFrame("Button", nil, f)
        h:SetSize(CELL_W, 16)
        h:SetPoint("TOPLEFT", QUEST_W + 12 + (c - 1) * CELL_W, -58)
        h.text = UI.Label(h, "")
        h.text:SetAllPoints()
        h.text:SetWordWrap(false)
        h.text:SetJustifyH("CENTER")
        h:SetScript("OnEnter", function(self)
            local tip = MMT.MemberTooltip(self, self.key, "ANCHOR_BOTTOM")
            local rec = mod.QuestsOf(self.key)
            if rec and not MMT.IsSelf(self.key) then tip:AddLine("Quest data from " .. MMT.Ago(rec.time), 0.6, 0.6, 0.6) end
            if not InGroup(self.key) then tip:AddLine("Not in your group: quests can't be shared to them.", 1, 0.7, 0.3, true) end
            tip:Show()
        end)
        h:SetScript("OnLeave", function() GameTooltip:Hide() end)
        f.head[c] = h
    end
    local sep = f:CreateTexture(nil, "ARTWORK")
    sep:SetColorTexture(0.25, 0.25, 0.25, 1)
    sep:SetPoint("TOPLEFT", 10, -76)
    sep:SetPoint("TOPRIGHT", -10, -76)
    sep:SetHeight(1)

    -- rows
    f.rows = {}
    for i = 1, ROWS do
        local row = CreateFrame("Button", nil, f)
        row:SetHeight(ROW_H)
        row:SetPoint("TOPLEFT", 12, -80 - (i - 1) * ROW_H)
        row:SetPoint("TOPRIGHT", -12, -80 - (i - 1) * ROW_H)
        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.06)
        row.title = UI.Label(row, "")
        row.title:SetPoint("LEFT", 2, 0)
        row.title:SetJustifyH("LEFT")
        row.title:SetWordWrap(false)
        row.cells = {}
        for c = 1, MAXCOL do
            local fs = UI.Label(row, "")
            fs:SetWidth(CELL_W)
            fs:SetJustifyH("CENTER")
            fs:SetPoint("LEFT", QUEST_W + (c - 1) * CELL_W, 0)
            row.cells[c] = fs
        end
        local ig = UI.Button(row, 22, "x", IgnoreClick)
        ig:SetHeight(ROW_H - 2)
        ig:SetPoint("RIGHT", 0, 0)
        ig:Hide()
        UI.Tooltip(ig, "Ignore this quest", "Never share it automatically and stop listing it. Undo it from \"Ignored quests\" at the top.")
        row.ignore = ig
        local a = UI.Button(row, ACT_W - 30, "", ActionClick)
        a:SetHeight(ROW_H - 2)
        a:SetPoint("RIGHT", -26, 0)
        a.label:SetWidth(ACT_W - 36)
        a.label:SetWordWrap(false)
        a:Hide()
        row.action = a
        row:SetScript("OnEnter", RowTooltip)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        row:SetScript("OnClick", function(self)
            if self.item and IsShiftKeyDown() and ChatEdit_InsertLink then
                ChatEdit_InsertLink(mod.QuestLink(self.item.info.id, self.item.info.title))
            end
        end)
        f.rows[i] = row
    end

    f.empty = UI.Label(f, "Nothing to share: every eligible member has these quests.", "GameFontDisableSmall")
    f.empty:SetPoint("TOP", 0, -160)
    f.empty:Hide()

    f.summary = UI.Label(f, "")
    f.summary:SetPoint("BOTTOMLEFT", 12, 14)
    f.shareAll = UI.Button(f, 130, "Share all", function()
        if #view.shareable == 0 then
            MMT.Print("No quest of yours that a group member is missing can be shared.")
            return
        end
        mod.PushQuests(view.shareable)
        MMT.Print("Sharing %d quest%s with your group.", #view.shareable, #view.shareable == 1 and "" or "s")
    end)
    f.shareAll:SetPoint("BOTTOMRIGHT", -12, 10)
    UI.Tooltip(f.shareAll, "Share all",
        "Shares every quest in your log that a group member is missing, one after another. Members who have a quest already just get the game's notice.")

    local p = M.db.sharePoint or { "CENTER", "CENTER", 0, 0 }
    f:ClearAllPoints()
    f:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    UI.CloseOnEscape(f)
    f:Hide()
end

-- showIgnored: open on the list of ignored quests instead of the overview
function mod.OpenShareWindow(showIgnored)
    if not M.enabled then return end
    if not win then Create() end
    view.ignoredMode = showIgnored and true or false
    view.offset = 0
    win:Show()
    if win.Raise then win:Raise() end
    Rebuild()
end

-- /mmt share (MMT's core slash command calls this)
function MMT.OpenQuestShare(showIgnored)
    if showIgnored then mod.OpenShareWindow(true) else mod.ToggleShareWindow() end
end

function mod.ToggleShareWindow()
    if not M.enabled then MMT.Print("The Quest Tracker module is off.") return end
    if not win then Create() end
    if win:IsShown() then win:Hide() else view.ignoredMode = false; view.offset = 0; win:Show() end
end

---------------------------------------------------------------------------
-- Warning banner: quests that aren't on every team member in your group, or
-- team members in your group whose quest data hasn't arrived
---------------------------------------------------------------------------
local warn, warnSig, dismissedSig

-- number of your quests a grouped team member is missing, the grouped team
-- members without quest data, and a signature that changes with either
local function SyncStatus()
    local mine = mod.QuestsOf(MMT.PlayerFull())
    local gapIDs, unsynced, names = {}, {}, {}
    local pushable = {}
    for _, key in ipairs(MMT.SortedMembers()) do
        if not MMT.IsSelf(key) and OnlineInGroup(key) then
            local rec = mod.QuestsOf(key)
            if not rec then
                unsynced[#unsynced + 1] = key
                names[#names + 1] = key
            else
                for id, q in pairs(mine and mine.quests or {}) do
                    -- only what you could still share: not done, and the game allows it
                    if q.state ~= 1 and not mod.IsIgnored(id) and StateOf(key, id, q.level) == "miss" then
                        if pushable[id] == nil then pushable[id] = mod.IsPushable(id) and true or false end
                        if pushable[id] then gapIDs[id] = true end
                    end
                end
            end
        end
    end
    local ids = {}
    for id in pairs(gapIDs) do ids[#ids + 1] = id end
    table.sort(ids)
    table.sort(names)
    return #ids, unsynced, table.concat(ids, ",") .. "|" .. table.concat(names, ",")
end

local function CreateWarning()
    local w = CreateFrame("Frame", "MMTQuestSyncWarning", UIParent)
    w:SetSize(380, 52)
    w:SetFrameStrata("HIGH")
    w:SetClampedToScreen(true)
    w:SetMovable(true)
    w:EnableMouse(true)
    w:RegisterForDrag("LeftButton")
    UI.Fill(w, 0.10, 0.07, 0.02, 0.95)
    UI.Border(w, 1, 0.65, 0.15, 1)
    w:SetScript("OnDragStart", w.StartMoving)
    w:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        M.db.warnPoint = { point, relPoint, math.floor(x + 0.5), math.floor(y + 0.5) }
    end)
    w.text = UI.Label(w, "", "GameFontNormalSmall")
    w.text:SetPoint("TOPLEFT", 8, -6)
    w.text:SetPoint("BOTTOMRIGHT", -112, 6)
    w.text:SetJustifyH("LEFT")
    w.view = UI.Button(w, 60, "View", function()
        dismissedSig = warnSig
        mod.OpenShareWindow()
        w:Hide()
    end)
    w.view:SetPoint("RIGHT", -28, 0)
    w.close = UI.TextButton(w, "x", function()
        dismissedSig = warnSig
        w:Hide()
    end, 22)
    w.close:SetPoint("TOPRIGHT", -3, -3)
    UI.Tooltip(w.close, "Dismiss", "Shown again when the missing quests or members change.")
    local p = M.db.warnPoint or { "TOP", "TOP", 0, -120 }
    w:ClearAllPoints()
    w:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    w:Hide()
    warn = w
end

local function CheckSync()
    -- only on the leader's client (FTL leader, else group leader): one banner for the team
    if not (M.enabled and M.db.warnUnsynced and IsInGroup() and MMT.IsNoticeLeaderHere()) then
        if warn then warn:Hide() end
        warnSig = nil
        return
    end
    local gaps, unsynced, sig = SyncStatus()
    if gaps == 0 and #unsynced == 0 then
        if warn then warn:Hide() end
        warnSig, dismissedSig = nil, nil
        return
    end
    if sig == warnSig and (dismissedSig == sig or (warn and warn:IsShown())) then return end
    warnSig = sig
    if dismissedSig == sig or (win and win:IsShown()) then return end
    local parts = {}
    if gaps > 0 then
        parts[#parts + 1] = ("%d quest%s not on every team member in your group."):format(gaps, gaps == 1 and " is" or "s are")
    end
    if #unsynced > 0 then
        local shown = {}
        for _, key in ipairs(unsynced) do shown[#shown + 1] = MMT.ShownName(key) end
        parts[#parts + 1] = ("No quest data from %s."):format(MMT.AndList(shown))
    end
    if not warn then CreateWarning() end
    local fresh = not warn:IsShown()
    warn.text:SetText(table.concat(parts, " "))
    warn:Show()
    if fresh then MMT.Print("Quest sync: %s Type /mmt share to see which.", table.concat(parts, " ")) end
end
-- Quest logs change on every client at slightly different moments (accepting,
-- sharing, turning in, the team data on its way), so the check waits until no
-- quest log in the team has changed for syncDelay seconds (10 by default):
-- every change starts the wait again.
local syncToken = 0
CheckSyncSoon = function()
    syncToken = syncToken + 1
    local token = syncToken
    C_Timer.After(tonumber(M.db.syncDelay) or 10, function()
        if token == syncToken then CheckSync() end
    end)
end

M:Listen("QUESTS_CHANGED", RebuildSoon)
M:Listen("QUESTS_CHANGED", CheckSyncSoon)
M:On("GROUP_ROSTER_UPDATE", CheckSyncSoon)
M:On("GROUP_ROSTER_UPDATE", RebuildSoon)
function mod.OnDisableShare()
    if win then win:Hide() end
    if warn then warn:Hide() end
end
