-- MMT: NPC Replay - record a talk with an NPC on one character and replay it on
-- the team.
--
-- Recording (Automations > Group-wide > "NPC Replay..."):
--   * key binding "Record an NPC talk", "/mmt record", or the "Rec" button on
--     the NPC window (gossip / quest window).
--   * Pressed with no NPC window open, MMT waits "Pause automation" seconds
--     (default 15) for you to talk to an NPC; MMT's own gossip and quest
--     automation (vendor, flights, bank, dialogs, quest accept / turn in) stays
--     off from the press until the talk is over, so every page is yours.
--   * Pressed on an open NPC window it records from that page on.
--   * Recorded: dialog lines (C_GossipInfo.SelectOption / SelectOptionByIndex),
--     quests picked in the gossip or quest greeting window, Accept, Decline,
--     Complete and the quest reward you took (GetQuestReward).
--   * The talk is over when no NPC window was open for 1.5 s (or "Stop" on the
--     button, or after 2 minutes). The steps then go to the team ("NPCR:").
--
-- Replay: a team member that talks to the same NPC (NPC ID from its GUID, else
-- its name) within 10 minutes walks through the same steps; a member that has
-- that NPC's window open already when the recording arrives starts at once.
-- Steps that don't fit that character (a quest it already has, a dialog line
-- it doesn't see) are skipped. The whole talk follows the recording: a page
-- without a recorded step stays yours (MMT's automation stays out until the
-- talk is over); each recording replays once per character. A decline is
-- recorded from the window: a quest offered and left without Accept. Quest reward: the same choice as recorded
-- (option "Quest reward": same / leave to me); a quest with one reward or none
-- is always turned in. Lines that ask for a confirmation (cost gold) stay
-- yours. Hold Shift (with "Hold Shift to skip automation") to keep a window
-- manual.
--
-- Messages: NPCR:<serialized { npc = id, name = text, steps = { ... } }>
--
-- Replay style (option "style"):
--   FULL     the above: a whole talk recorded by key / button, replayed by the team.
--   REWARDS  "Quest rewards only": MMT's automation keeps working; when the leader
--            (FTL leader > group leader > team order) turns in a quest with a choice
--            of rewards, the choice goes to the team (NPCQ:<questID>:<index>:<itemID>).
--            A member at that quest's reward page takes the same reward and turns it
--            in; a member waiting at another quest's reward page keeps waiting and
--            keeps the choice for later; at the NPC, quests with a kept choice are
--            turned in first. Choices are kept "Save replay for" seconds.

local _, ns = ...

local END_GRACE   = 1.5    -- seconds without an NPC window: the talk is over
local MAX_RECORD  = 120    -- seconds: a recording ends anyway

local function Cfg() return ns.db and ns.db.npcReplay end
-- seconds a received recording / reward choice waits ("Save replay for", 30 - 300)
local function Keep() return math.max(30, math.min(300, tonumber(Cfg() and Cfg().keepSeconds) or 60)) end
local function Style()
    local st = Cfg() and Cfg().style
    return (st == "REWARDS" or st == "PRESEL") and st or "FULL"
end
local function FullOn() local c = Cfg() return c and c.enabled and Style() == "FULL" end
local function RewardsOn() local c = Cfg() return c and c.enabled and Style() == "REWARDS" end
local function PreselOn() local c = Cfg() return c and c.enabled and Style() == "PRESEL" end

local armedUntil = 0       -- GetTime() until which a press waits for an NPC
local rec                  -- the recording: { npc, name, steps, started }
local recs = {}            -- [npcKey] = { steps, from, t, name }: received
local play                 -- { key, steps, pos }: the replay of this talk
local stats = { recorded = 0, sent = 0, received = 0, replayed = 0, skipped = 0 }

---------------------------------------------------------------------------
-- The NPC you talk to
---------------------------------------------------------------------------
local function Plain(v) if v ~= nil and not ns.IsSecret(v) then return v end end

-- npc ID from the GUID ("Creature-0-xxx-xxx-xxx-<npcID>-xxx"), else nil
local function NPCID()
    local guid = Plain(ns.Safe(UnitGUID, "npc"))
    if type(guid) ~= "string" then return nil end
    local kind, _, _, _, _, id = strsplit("-", guid)
    if kind == "Creature" or kind == "Vehicle" or kind == "GameObject" then return tonumber(id) end
end
local function NPCName() return Plain(ns.Safe(UnitName, "npc")) end

-- the key a recording is stored under
local function Key(id, name)
    if id then return "id:" .. id end
    if name then return "name:" .. name end
end
local function CurrentKey() return Key(NPCID(), NPCName()) end

local function Shown(name)
    local f = _G[name]
    return f and f.IsShown and f:IsShown() and true or false
end
local function NPCWindowOpen()
    return Shown("GossipFrame") or Shown("QuestFrame")
end

---------------------------------------------------------------------------
-- Holding MMT's own automation (Core's ns.IsBypassed asks this)
---------------------------------------------------------------------------
function ns.NPCReplayHolds()
    return rec ~= nil or GetTime() < armedUntil
end

---------------------------------------------------------------------------
-- Recording
---------------------------------------------------------------------------
local button = {}   -- the "Rec" buttons on the NPC windows
local function UpdateButtons()
    for _, b in pairs(button) do
        b:SetText(rec and "|cffff4040Stop|r" or (GetTime() < armedUntil and "|cffffd000Rec...|r" or "Rec"))
        b:SetShown(FullOn() and true or false)
    end
end

local function Report(fmt, ...)
    if Cfg() and Cfg().report then ns.Print("NPC Replay: " .. fmt, ...) end
end

local function Add(step)
    if not rec then return end
    rec.steps[#rec.steps + 1] = step
    ns.Debug("NPC REPLAY recorded %s", ns.Serialize(step))
end

local function StartRecording()
    armedUntil = 0
    rec = { npc = NPCID(), name = NPCName(), steps = {}, started = GetTime() }
    ns.Debug("NPC REPLAY recording at %s (%s)", tostring(rec.name), tostring(rec.npc))
    UpdateButtons()
    C_Timer.After(MAX_RECORD, function()
        if rec and GetTime() - rec.started >= MAX_RECORD - 0.5 then ns.NPCReplayFinish() end
    end)
end

function ns.NPCReplayFinish()
    local r = rec
    rec = nil
    armedUntil = 0
    UpdateButtons()
    if not r then return end
    if #r.steps == 0 then
        Report("nothing recorded at %s.", r.name or "the NPC")
        return
    end
    stats.recorded = stats.recorded + 1
    local others = false
    for key in pairs(ns.db.team) do if not ns.IsSelf(key) then others = true break end end
    if others then
        stats.sent = stats.sent + 1
        ns.SendLong("NPCR:" .. ns.Serialize({ npc = r.npc, name = r.name, steps = r.steps }), nil, "NORMAL")
    end
    Report("recorded %d step%s at %s%s.", #r.steps, #r.steps == 1 and "" or "s", r.name or "the NPC",
        others and ", sent to the team: talk to it with them to replay" or "")
end

-- the key, "/mmt record" and the button
function ns.NPCReplayToggle()
    local cfg = Cfg()
    if not (cfg and cfg.enabled) then ns.Print("NPC Replay is off (Automations > NPC Replay...).") return end
    if Style() ~= "FULL" then
        ns.Print("NPC Replay records only with the replay style \"Full Interaction\" (Automations > NPC Replay...).")
        return
    end
    if rec then ns.NPCReplayFinish() return end
    if NPCWindowOpen() then
        StartRecording()
        Report("recording from this page on. Click \"Stop\" or close the window when done.")
        return
    end
    local secs = math.max(5, math.min(30, tonumber(cfg.armSeconds) or 15))
    armedUntil = GetTime() + secs
    UpdateButtons()
    Report("talk to the NPC within %d seconds; MMT's gossip and quest automation is paused until the talk is over.", secs)
    C_Timer.After(secs + 0.1, function()
        if not rec and armedUntil > 0 and GetTime() >= armedUntil then
            armedUntil = 0
            UpdateButtons()
            Report("no NPC talk, recording cancelled.")
        end
    end)
end
function MMT_NPCRecord() ns.NPCReplayToggle() end
BINDING_NAME_MMT_NPC_RECORD = "Record an NPC talk (NPC Replay)"

-- an NPC window opened: an armed press starts recording
local function WindowOpened()
    if not rec and GetTime() < armedUntil then StartRecording() end
end

-- a quest offered (detail page) and the window left without Accept: a
-- decline (the Decline button, Escape or the close button)
local offered    -- { q, title } of the detail page while recording
local function OfferLeft()
    if not (rec and offered) then return end
    local last = rec.steps[#rec.steps]
    if not (last and last.k == "decline" and last.q == offered.q) then
        Add({ k = "decline", q = offered.q, title = offered.title })
    end
    offered = nil
end
local function DetailShown()
    OfferLeft()   -- another offer replaced the last one
    if rec then offered = { q = Plain(GetQuestID()), title = Plain(GetTitleText and GetTitleText()) } end
end

-- an NPC window closed: the talk is over when none opens again soon
local function WindowClosed()
    OfferLeft()
    C_Timer.After(END_GRACE, function()
        if NPCWindowOpen() then return end
        if rec then ns.NPCReplayFinish() end
        if play then
            ns.Debug("NPC REPLAY talk over at step %d of %d", play.pos, #play.steps)
            recs[play.key] = nil   -- replayed once; the next talk is MMT's automation again
            play = nil
        end
    end)
end

-- what the player clicks (hooks: also MMT's own calls, but the automation is
-- held while recording)
local function OptionInfo(field, value)
    for _, opt in ipairs(C_GossipInfo.GetOptions() or {}) do
        if opt[field] == value then return opt end
    end
end
local function GossipQuestTitle(list, questID)
    for _, q in ipairs(list or {}) do
        if q.questID == questID then return Plain(q.title) end
    end
end

local function Hooks()
    if C_GossipInfo then
        if C_GossipInfo.SelectOption then
            hooksecurefunc(C_GossipInfo, "SelectOption", function(id)
                if not rec then return end
                local opt = OptionInfo("gossipOptionID", id)
                Add({ k = "opt", id = id, text = opt and Plain(opt.name) })
            end)
        end
        if C_GossipInfo.SelectOptionByIndex then
            hooksecurefunc(C_GossipInfo, "SelectOptionByIndex", function(index)
                if not rec then return end
                local opt = OptionInfo("orderIndex", index)
                Add({ k = "opt", id = opt and opt.gossipOptionID, i = index, text = opt and Plain(opt.name) })
            end)
        end
        if C_GossipInfo.SelectAvailableQuest then
            hooksecurefunc(C_GossipInfo, "SelectAvailableQuest", function(questID)
                if not rec then return end
                Add({ k = "avail", q = questID, title = GossipQuestTitle(C_GossipInfo.GetAvailableQuests(), questID) })
            end)
        end
        if C_GossipInfo.SelectActiveQuest then
            hooksecurefunc(C_GossipInfo, "SelectActiveQuest", function(questID)
                if not rec then return end
                Add({ k = "active", q = questID, title = GossipQuestTitle(C_GossipInfo.GetActiveQuests(), questID) })
            end)
        end
    end
    -- the old quest greeting (several quests, no gossip): by title
    if SelectAvailableQuest then
        hooksecurefunc("SelectAvailableQuest", function(i)
            if rec then Add({ k = "avail", title = Plain(GetAvailableTitle and GetAvailableTitle(i)) }) end
        end)
    end
    if SelectActiveQuest then
        hooksecurefunc("SelectActiveQuest", function(i)
            if rec then Add({ k = "active", title = Plain(GetActiveTitle and GetActiveTitle(i)) }) end
        end)
    end
    if AcceptQuest then
        hooksecurefunc("AcceptQuest", function()
            offered = nil
            if rec then Add({ k = "accept", q = Plain(GetQuestID()) }) end
        end)
    end
    if AcknowledgeAutoAcceptQuest then
        hooksecurefunc("AcknowledgeAutoAcceptQuest", function() offered = nil end)
    end
    if DeclineQuest then
        hooksecurefunc("DeclineQuest", function() OfferLeft() end)
    end
    if CompleteQuest then
        hooksecurefunc("CompleteQuest", function()
            if rec then Add({ k = "complete", q = Plain(GetQuestID()) }) end
        end)
    end
    if GetQuestReward then
        hooksecurefunc("GetQuestReward", function(choice)
            if rec then Add({ k = "reward", q = Plain(GetQuestID()), i = tonumber(choice) or 0 }) end
        end)
    end
end

---------------------------------------------------------------------------
-- Replay
---------------------------------------------------------------------------
-- the window each step belongs to
local PAGE = { opt = "GOSSIP", avail = "PICK", active = "PICK", accept = "DETAIL", decline = "DETAIL", complete = "PROGRESS", reward = "COMPLETE" }

-- does the step fit the page; if so, do it (returns true when done)
local function Try(step, page)
    local kind = PAGE[step.k]
    if page == "GOSSIP" then
        if step.k == "opt" then
            local opt = step.id and OptionInfo("gossipOptionID", step.id)
            if not opt and step.text then opt = OptionInfo("name", step.text) end
            if not opt then return false end
            C_GossipInfo.SelectOption(opt.gossipOptionID)
            return true
        elseif kind == "PICK" then
            local list = step.k == "avail" and C_GossipInfo.GetAvailableQuests() or C_GossipInfo.GetActiveQuests()
            for _, q in ipairs(list or {}) do
                if (step.q and q.questID == step.q) or (not step.q and step.title and Plain(q.title) == step.title) then
                    if step.k == "avail" then C_GossipInfo.SelectAvailableQuest(q.questID)
                    else C_GossipInfo.SelectActiveQuest(q.questID) end
                    return true
                end
            end
        end
        return false
    elseif page == "GREETING" then
        if kind ~= "PICK" or not step.title then return false end
        local n = step.k == "avail" and (GetNumAvailableQuests() or 0) or (GetNumActiveQuests() or 0)
        for i = 1, n do
            local title = Plain(step.k == "avail" and GetAvailableTitle(i) or GetActiveTitle(i))
            if title == step.title then
                if step.k == "avail" then SelectAvailableQuest(i) else SelectActiveQuest(i) end
                return true
            end
        end
        return false
    end
    if kind ~= page then return false end
    local here = Plain(GetQuestID())
    if step.q and here and step.q ~= here then return false end
    if page == "DETAIL" then
        if step.k == "decline" then DeclineQuest() else AcceptQuest() end
        return true
    elseif page == "PROGRESS" then
        if not IsQuestCompletable() then return false end
        if GetQuestMoneyToGet and (GetQuestMoneyToGet() or 0) > 0 then   -- never hand over gold
            Report("this quest costs money, left to you.")
            return true
        end
        CompleteQuest()
        return true
    elseif page == "COMPLETE" then
        local n = GetNumQuestChoices() or 0
        if n <= 1 then GetQuestReward(n) return true end
        if step.i and step.i >= 1 and step.i <= n then
            GetQuestReward(step.i)
            return true
        end
        Report("choose your quest reward (recorded: choice %s).", tostring(step.i))
        return true   -- this step is handled (by you)
    end
    return false
end

-- which steps can stand on a page (a step for another page stops the search)
local function OnPage(step, page)
    local kind = PAGE[step.k]
    if page == "GOSSIP" then return step.k == "opt" or kind == "PICK" end
    if page == "GREETING" then return kind == "PICK" end
    return kind == page
end

-- an NPC page opened: the next step that fits it (true when one was done)
local function Replay(page)
    local cfg = Cfg()
    if not FullOn() or rec or ns.IsBypassed() then return false end
    local key = CurrentKey()
    local r = key and recs[key]
    if r and GetTime() - r.t > Keep() then recs[key], r = nil, nil end
    if not r then return false end
    if not play or play.key ~= key then
        play = { key = key, steps = r.steps, pos = 1 }
        stats.replayed = stats.replayed + 1
        Report("replaying %s's talk with %s (%d step%s).", ns.ShownName(r.from), r.name or "the NPC", #r.steps, #r.steps == 1 and "" or "s")
    end
    for j = play.pos, #play.steps do
        local step = play.steps[j]
        if not OnPage(step, page) then break end
        local ok, done = pcall(Try, step, page)
        if ok and done then
            ns.Debug("NPC REPLAY step %d/%d on %s: %s", j, #play.steps, page, step.k)
            play.pos = j + 1
            return true
        end
        if not ok then ns.Debug("NPC REPLAY step %d error: %s", j, tostring(done)) end
        stats.skipped = stats.skipped + 1
        ns.Debug("NPC REPLAY step %d/%d skipped on %s: %s", j, #play.steps, page, step.k)
        play.pos = j + 1
    end
    -- nothing recorded for this page: it stays yours (the whole talk follows
    -- the recording, MMT's automation stays out of it)
    ns.Debug("NPC REPLAY %s page: no recorded step, left to you", page)
    return true
end

-- a received talk with this NPC still has steps: the Quest Tracker's quest
-- automation leaves the quest pages to the replay
function ns.NPCReplayHas()
    local cfg = Cfg()
    if not FullOn() then return false end
    local key = CurrentKey()
    local r = key and recs[key]
    if not r or GetTime() - r.t > Keep() then return false end
    return true   -- the whole talk follows the recording
end

-- gossip: before MMT's own handlers (quests, vendor, dialogs); a page without
-- a fitting step goes on to them
ns.AddGossipHandler(function() return Replay("GOSSIP") end, true)

---------------------------------------------------------------------------
-- Messages
---------------------------------------------------------------------------
ns.Listen("TEAM_MESSAGE", function(key, sender, text)
    if text:sub(1, 5) ~= "NPCR:" or ns.IsSelf(key) then return end
    local cfg = Cfg()
    if not FullOn() then return end
    local ok, data = pcall(ns.Deserialize, text:sub(6))
    if not ok or type(data) ~= "table" or type(data.steps) ~= "table" then return end
    local npcKey = Key(tonumber(data.npc), data.name)
    if not npcKey then return end
    recs[npcKey] = { steps = data.steps, from = key, t = GetTime(), name = data.name }
    stats.received = stats.received + 1
    if play and play.key == npcKey then play = nil end   -- a new recording starts over
    -- that NPC's window is open here: start now
    if NPCWindowOpen() and CurrentKey() == npcKey then
        if Shown("GossipFrame") then Replay("GOSSIP")
        elseif Shown("QuestFrame") then
            local page = (QuestFrameRewardPanel and QuestFrameRewardPanel:IsShown() and "COMPLETE")
                or (QuestFrameProgressPanel and QuestFrameProgressPanel:IsShown() and "PROGRESS")
                or (QuestFrameDetailPanel and QuestFrameDetailPanel:IsShown() and "DETAIL")
                or (QuestFrameGreetingPanel and QuestFrameGreetingPanel:IsShown() and "GREETING")
            if page then Replay(page) end
        end
    else
        Report("%s recorded a talk with %s: talk to it to replay.", ns.ShownName(key), data.name or "an NPC")
    end
end)

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
ns.On("GOSSIP_SHOW", function() OfferLeft() WindowOpened() end)   -- (replay: the gossip handler above)
ns.On("QUEST_GREETING", function() OfferLeft() WindowOpened() Replay("GREETING") end)
ns.On("QUEST_DETAIL", function() WindowOpened() DetailShown() Replay("DETAIL") end)
ns.On("QUEST_PROGRESS", function() OfferLeft() WindowOpened() Replay("PROGRESS") end)
ns.On("QUEST_COMPLETE", function() OfferLeft() WindowOpened() Replay("COMPLETE") end)
ns.On("QUEST_ACCEPTED", function() offered = nil end)
ns.On("GOSSIP_CLOSED", WindowClosed)
ns.On("QUEST_FINISHED", WindowClosed)

-- the "Rec" button on the gossip and quest windows
local function MakeButton(parentName)
    local parent = _G[parentName]
    if not parent or button[parentName] then return end
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(52, 20)
    b:SetFrameLevel(parent:GetFrameLevel() + 20)
    local close = parent.CloseButton or _G[parentName .. "CloseButton"]
    if close then b:SetPoint("RIGHT", close, "LEFT", -4, 0) else b:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -30, -4) end
    b:SetScript("OnClick", function() ns.NPCReplayToggle() end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("NPC Replay")
        GameTooltip:AddLine(rec and "Stop recording and send the steps to the team."
            or "Record your clicks with this NPC from this page on (dialog lines, quests, rewards). The team replays them when they talk to it. MMT's automation pauses meanwhile.\nTip: the key binding before talking records from the first page.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    button[parentName] = b
end

ns.OnLogin(function()
    if not ns.db.npcReplay then return end
    Hooks()
    MakeButton("GossipFrame")
    MakeButton("QuestFrame")
    UpdateButtons()
end)
ns.OnRefresh(UpdateButtons)

---------------------------------------------------------------------------
-- Replay style "Quest rewards only" (REWARDS)
---------------------------------------------------------------------------
local choices = {}     -- [questID] = { i = index, item = itemID, t = GetTime(), from = key }
local waiting          -- questID whose reward page is open here, waiting for the leader
local rstats = { sent = 0, received = 0, taken = 0 }

local function LeaderHere() return ns.IsNoticeLeaderHere() end

local function ChoiceItem(i)
    local link = GetQuestItemLink and GetQuestItemLink("choice", i)
    return link and tonumber(link:match("item:(%d+)"))
end

-- a kept choice for this quest (nil when none or too old)
local function Choice(q)
    local c = q and choices[q]
    if c and GetTime() - c.t > Keep() then choices[q], c = nil, nil end
    return c
end

-- the reward page of quest q is open: take the leader's choice and turn it in
local function TakeReward(q)
    local c = Choice(q)
    if not c then return false end
    local n = GetNumQuestChoices() or 0
    if n <= 1 then return false end
    local pick
    if c.item then for i = 1, n do if ChoiceItem(i) == c.item then pick = i break end end end
    if not pick and c.i and c.i >= 1 and c.i <= n then pick = c.i end
    if not pick then return false end
    choices[q], waiting = nil, nil
    rstats.taken = rstats.taken + 1
    local link = GetQuestItemLink and GetQuestItemLink("choice", pick)
    Report("took %s (as %s).", link or ("reward " .. pick), ns.ShownName(c.from))
    GetQuestReward(pick)
    return true
end

-- not the leader, at a reward page with a choice: MMT handles it (the Quest
-- Tracker's turn-in leaves it alone instead of asking you to choose)
local PreselFor   -- (below) the pre-selected reward of this character for a quest
function ns.NPCRewardsHandles()
    if ns.IsBypassed() or (GetNumQuestChoices() or 0) <= 1 then return false end
    if PreselOn() then
        local q = Plain(GetQuestID())
        -- a pick, or the team is being asked for one (the answer takes the reward)
        return PreselFor(q) ~= nil or (q ~= nil and not ns.IsBypassed())
    end
    return RewardsOn() and not LeaderHere()
end

ns.On("QUEST_COMPLETE", function()
    if not RewardsOn() or not ns.NPCRewardsHandles() then return end
    local q = Plain(GetQuestID())
    if not q then return end
    if TakeReward(q) then return end
    waiting = q
    Report("waiting for %s's reward choice for %s.", ns.NoticeLeader() and ns.ShownName(ns.NoticeLeader()) or "the leader", Plain(GetTitleText and GetTitleText()) or "this quest")
end)
ns.On("QUEST_FINISHED", function() waiting = nil end)

-- at the NPC: quests with a kept choice are turned in first (before MMT's
-- other gossip / greeting automation picks another quest)
ns.AddGossipHandler(function()
    if not RewardsOn() or LeaderHere() or ns.IsBypassed() or not C_GossipInfo then return false end
    for _, info in ipairs(C_GossipInfo.GetActiveQuests() or {}) do
        if info.isComplete and Choice(info.questID) then
            C_GossipInfo.SelectActiveQuest(info.questID)
            return true
        end
    end
    return false
end, true)

-- the leader's reward page: quest and choices noted when it opens (after
-- GetQuestReward the window's data may be gone already)
local leaderPage   -- { q, n, items = { [i] = itemID } }
ns.On("QUEST_COMPLETE", function()
    leaderPage = nil
    if not RewardsOn() or not LeaderHere() then return end
    local q, n = Plain(GetQuestID()), GetNumQuestChoices() or 0
    if not q or n <= 1 then return end
    leaderPage = { q = q, n = n, items = {} }
    for i = 1, n do leaderPage.items[i] = ChoiceItem(i) end
end)
-- the leader turns in a quest with a choice: tell the team
local function LeaderChose(choice)
    local p = leaderPage
    leaderPage = nil
    if not p or not RewardsOn() or not LeaderHere() then return end
    local i = tonumber(choice) or 0
    if i < 1 or i > p.n then return end
    rstats.sent = rstats.sent + 1
    ns.SendToTeam(("NPCQ:%d:%d:%d"):format(p.q, i, p.items[i] or 0), true, "ALERT")
    ns.Debug("NPC REPLAY reward choice for quest %d: %d (item %s) sent", p.q, i, tostring(p.items[i]))
end
ns.OnLogin(function()
    if GetQuestReward then hooksecurefunc("GetQuestReward", LeaderChose) end
end)

ns.Listen("TEAM_MESSAGE", function(key, sender, text)
    local q, i, item = text:match("^NPCQ:(%d+):(%d+):(%d+)$")
    if not q or ns.IsSelf(key) or not RewardsOn() then return end
    q, i, item = tonumber(q), tonumber(i), tonumber(item)
    choices[q] = { i = i, item = item ~= 0 and item or nil, t = GetTime(), from = key }
    rstats.received = rstats.received + 1
    -- this quest's reward page is open here: take it now; another quest's page
    -- keeps waiting and this choice is kept for later
    local here = QuestFrameRewardPanel and QuestFrameRewardPanel:IsShown() and Plain(GetQuestID())
    if here == q and ns.NPCRewardsHandles() then TakeReward(q)
    elseif waiting and waiting ~= q then ns.Debug("NPC REPLAY choice for quest %d kept (waiting for %d)", q, waiting) end
end)

---------------------------------------------------------------------------
-- Replay style "Reward Pre-Selection" (PRESEL): right-click a quest reward in
-- the quest log and pick the team members that take it. Every client keeps the
-- picks (NPCA:<questID>:<index>:<itemID>:<time>:<member key>, index 0 = none)
-- in MMTDB.npcPresel; a member turning in that quest takes its reward. One
-- member has one reward per quest. Every pick carries the server time it was
-- made: the newer one wins when picks from several clients meet.
-- Members that miss a change (offline):
--   * the client that made the change notes them (MMTDB.npcPreselPending) and
--     whispers them all picks when they come online,
--   * when someone joins the group, the leader sends all picks to the team,
--   * a member turning in a quest with a reward choice and no pick asks the
--     team (NPCAQ:<questID>); clients with picks for it answer (NPCAS:<picks>).
---------------------------------------------------------------------------
local PRESEL_DAYS = 7
local hooked, menu = {}, nil

local function Now() return (GetServerTime and GetServerTime()) or time() end
local function Store()
    MMTDB.npcPresel = MMTDB.npcPresel or {}
    return MMTDB.npcPresel
end
local function Pending()
    MMTDB.npcPreselPending = MMTDB.npcPreselPending or {}
    return MMTDB.npcPreselPending
end
local pstats = { synced = 0, asked = 0, answered = 0 }

-- the pick of a member for a quest: { i, item, t } or nil (a removed pick is
-- kept as i = 0, so a newer "none" beats an older pick)
local function Pick(q, key)
    local e = q and Store()[q]
    local p = e and e.m and e.m[ns.NormKey(key)]
    return p and (p.i or 0) > 0 and p or nil
end
PreselFor = function(q) return q and Pick(q, ns.PlayerFull()) end

local RefreshOverlays   -- (below)
local function Changed()
    if RefreshOverlays then RefreshOverlays() end
    if menu and menu:IsShown() and menu.Fill then menu.Fill() end
end

-- sets a pick (when it is newer than the one kept); returns true when it changed
local function Put(q, nk, i, item, t)
    local st = Store()
    st[q] = st[q] or { m = {} }
    local old = st[q].m[nk]
    if old and (old.t or 0) > t then return false end
    st[q].m[nk] = { i = i or 0, item = item, t = t }
    st[q].t = math.max(st[q].t or 0, t)
    return true
end

local function Assign(q, key, i, item, fromTeam, t)
    t = t or Now()
    if not Put(q, ns.NormKey(key), i, item, t) then return end
    if not fromTeam then
        ns.SendToTeam(("NPCA:%d:%d:%d:%d:%s"):format(q, i or 0, item or 0, t, key), false, "NORMAL")
        -- team members that are offline now get every pick when they come online
        for _, k in ipairs(ns.SortedMembers()) do
            if not ns.IsSelf(k) and not ns.IsOnline(k) then Pending()[ns.NormKey(k)] = true end
        end
    end
    Changed()
end

-- picks as a table to send: { [q] = { [nk] = { i, item, t } } } (only quest q when given)
local function Picks(q)
    local out, any = {}, false
    for qid, e in pairs(Store()) do
        if not q or qid == q then
            out[qid] = e.m
            any = true
        end
    end
    return any and out or nil
end
local function SendPicks(target, q)
    local data = Picks(q)
    if not data then return false end
    pstats.synced = pstats.synced + 1
    ns.SendLong("NPCAS:" .. ns.Serialize(data), target, "NORMAL")
    return true
end

local asking   -- { q, t }: this character asked the team for the picks of quest q
local TakePresel   -- (below)

ns.Listen("TEAM_MESSAGE", function(key, sender, text)
    if ns.IsSelf(key) or not (Cfg() and Cfg().enabled) then return end
    local q, i, item, t, who = text:match("^NPCA:(%d+):(%d+):(%d+):(%d+):(.+)$")
    if not q then q, i, item, who = text:match("^NPCA:(%d+):(%d+):(%d+):(.+)$") end   -- (1.3.12)
    if q then
        Assign(tonumber(q), who, tonumber(i), tonumber(item) ~= 0 and tonumber(item) or nil, true, tonumber(t) or Now())
        return
    end
    local aq = tonumber(text:match("^NPCAQ:(%d+)$"))
    if aq then
        -- someone turns in quest aq and has no pick: answer with ours for it
        if Store()[aq] and SendPicks(ns.WhisperTarget(key), aq) then pstats.answered = pstats.answered + 1 end
        return
    end
    local body = text:match("^NPCAS:(.*)$")
    if body then
        local ok, data = pcall(ns.Deserialize, body)
        if not ok or type(data) ~= "table" then return end
        local n = 0
        for qid, m in pairs(data) do
            qid = tonumber(qid)
            if qid and type(m) == "table" then
                for nk, p in pairs(m) do
                    if type(p) == "table" and Put(qid, nk, tonumber(p.i) or 0, tonumber(p.item), tonumber(p.t) or 0) then n = n + 1 end
                end
            end
        end
        ns.Debug("NPC REPLAY pre-selection: %d pick(s) from %s", n, ns.Repr(key))
        if n > 0 then Changed() end
        -- the quest this character waits for: take it now
        if asking and TakePresel then TakePresel(asking.q) end
    end
end)

-- a member that missed picks comes online: send them
ns.Listen("MEMBER_ONLINE", function(key)
    local nk = ns.NormKey(key)
    if not Pending()[nk] then return end
    Pending()[nk] = nil
    C_Timer.After(3, function() SendPicks(ns.WhisperTarget(key)) end)
end)

-- someone joined the group: the leader sends all picks to the team (5 s after
-- the last change, like the quest sharing)
local groupGuids, joinToken = nil, 0
ns.On("GROUP_ROSTER_UPDATE", function()
    if not IsInGroup() then groupGuids = {} return end
    local now, added = {}, false
    for _, unit in ipairs(ns.GroupUnits()) do
        local guid = Plain(ns.Safe(UnitGUID, unit))
        if guid then
            now[guid] = true
            if groupGuids and not groupGuids[guid] then added = true end
        end
    end
    local first = groupGuids == nil
    groupGuids = now
    if first or not added then return end
    joinToken = joinToken + 1
    local token = joinToken
    C_Timer.After(5, function()
        if token == joinToken and IsInGroup() and Cfg() and Cfg().enabled and ns.IsNoticeLeaderHere() then SendPicks(nil) end
    end)
end)

ns.OnLogin(function()
    local cut = Now() - PRESEL_DAYS * 86400
    for q, e in pairs(Store()) do
        if (e.t or 0) < cut or type(e.m) ~= "table" then Store()[q] = nil
        else for nk, p in pairs(e.m) do if p.t == nil then p.t = e.t or 0 end end end
    end
end)

-- at the NPC: a quest with this character's pick is turned in with that reward;
-- without one the team is asked first (a pick made while this character was
-- offline), and only then is the choice left to you
local ASK_WAIT = 3
TakePresel = function(q)
    local here = QuestFrameRewardPanel and QuestFrameRewardPanel:IsShown() and Plain(GetQuestID())
    if not q or here ~= q then return false end
    local p = PreselFor(q)
    local n = GetNumQuestChoices() or 0
    if not p or n <= 1 then return false end
    asking = nil
    local pick
    if p.item then for i = 1, n do if ChoiceItem(i) == p.item then pick = i break end end end
    if not pick and p.i and p.i >= 1 and p.i <= n then pick = p.i end
    if not pick then return end
    local link = GetQuestItemLink and GetQuestItemLink("choice", pick)
    Report("took the pre-selected %s.", link or ("reward " .. pick))
    GetQuestReward(pick)
    return true
end
ns.On("QUEST_COMPLETE", function()
    if not PreselOn() or ns.IsBypassed() then return end
    local q = Plain(GetQuestID())
    if not q or (GetNumQuestChoices() or 0) <= 1 then return end
    if TakePresel(q) then return end
    asking = { q = q, t = GetTime() }
    pstats.asked = pstats.asked + 1
    ns.SendToTeam("NPCAQ:" .. q, true, "ALERT")
    C_Timer.After(ASK_WAIT, function()
        if asking and asking.q == q then
            asking = nil
            local still = QuestFrameRewardPanel and QuestFrameRewardPanel:IsShown() and Plain(GetQuestID()) == q
            if still and not PreselFor(q) then ns.Print("Choose your quest reward (no pre-selection for this character).") end
        end
    end)
end)
ns.On("QUEST_FINISHED", function() asking = nil end)

-- the quest selected in the quest log
local function LogQuest()
    if C_QuestLog and C_QuestLog.GetSelectedQuest then
        local q = Plain(C_QuestLog.GetSelectedQuest())
        if q and q > 0 then return q end
    end
    if GetQuestLogSelection and GetQuestLogTitle then
        local idx = GetQuestLogSelection()
        if idx and idx > 0 then
            local q = select(8, GetQuestLogTitle(idx))
            if q and q > 0 then return q end
        end
    end
end
local function LogChoiceItem(i)
    local link = GetQuestLogItemLink and GetQuestLogItemLink("choice", i)
    return link and tonumber(link:match("item:(%d+)")), link
end

local function IsDescendant(f, parent)
    while f do
        if f == parent then return true end
        f = f.GetParent and f:GetParent()
    end
    return false
end
-- a reward button showing the quest log's quest (not the NPC's quest window)
local function InLog(b)
    if QuestFrame and QuestFrame:IsShown() and IsDescendant(b, QuestFrame) then return false end
    return true
end
local function ChoiceIndex(b)
    if b.type ~= "choice" or (b.objectType and b.objectType ~= "item") then return nil end
    local id = b.GetID and b:GetID()
    return id and id > 0 and id or nil
end

-- names of the members that took this reward, under the button
RefreshOverlays = function()
    local q = PreselOn() and LogQuest()
    for b in pairs(hooked) do
        local idx = q and b:IsShown() and InLog(b) and ChoiceIndex(b)
        local names = {}
        if idx then
            local e = Store()[q]
            for _, key in ipairs(ns.SortedMembers()) do
                local p = e and e.m[ns.NormKey(key)]
                if p and p.i == idx then names[#names + 1] = ns.ShownName(key) end
            end
        end
        if b.mmtPresel then b.mmtPresel:SetText(#names > 0 and ("|cff9fd0ff> " .. table.concat(names, ", ") .. "|r") or "") end
    end
end

local function ShowMenu(b, q, idx)
    local UI = ns.UI
    if not menu then
        local f = CreateFrame("Frame", "MMTRewardPreselMenu", UIParent)
        f:SetFrameStrata("DIALOG")
        f:SetClampedToScreen(true)
        f:EnableMouse(true)
        UI.Fill(f, 0.05, 0.05, 0.06, 0.96)
        UI.Border(f, 0.22, 0.22, 0.24, 1)
        f.title = UI.Label(f, "", "GameFontNormal")
        f.title:SetPoint("TOPLEFT", 10, -10)
        f.title:SetPoint("RIGHT", -28, 0)
        f.title:SetJustifyH("LEFT")
        local close = UI.TextButton(f, "x", function() f:Hide() end, 20)
        close:SetPoint("TOPRIGHT", -4, -4)
        f.rows = {}
        UI.CloseOnEscape(f)
        menu = f
    end
    local f = menu
    f.q, f.idx = q, idx
    f.Fill = function()
        local item, link = LogChoiceItem(f.idx)
        f.item = item
        f.title:SetText("Take " .. (link or ("reward " .. f.idx)) .. ":")
        local keys = ns.SortedMembers()
        for n, key in ipairs(keys) do
            local row = f.rows[n]
            if not row then
                row = CreateFrame("Button", nil, f)
                row:SetSize(220, 20)
                row.check = row:CreateTexture(nil, "ARTWORK")
                row.check:SetSize(16, 16)
                row.check:SetPoint("LEFT", 2, 0)
                row.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
                row.box = row:CreateTexture(nil, "BACKGROUND")
                row.box:SetSize(16, 16)
                row.box:SetPoint("LEFT", 2, 0)
                row.box:SetColorTexture(1, 1, 1, 0.08)
                row.text = UI.Label(row, "")
                row.text:SetPoint("LEFT", 24, 0)
                row.text:SetPoint("RIGHT", -2, 0)
                row.text:SetJustifyH("LEFT")
                local hl = row:CreateTexture(nil, "HIGHLIGHT")
                hl:SetAllPoints()
                hl:SetColorTexture(1, 1, 1, 0.08)
                row:SetScript("OnClick", function(self)
                    local mine = Pick(f.q, self.key)
                    if mine and mine.i == f.idx then Assign(f.q, self.key, 0, nil)
                    else Assign(f.q, self.key, f.idx, f.item) end
                end)
                f.rows[n] = row
            end
            row.key = key
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 8, -30 - (n - 1) * 20)
            local p = Pick(f.q, key)
            row.check:SetShown(p and p.i == f.idx and true or false)
            local other = p and p.i ~= f.idx and ("  |cff808080(reward " .. p.i .. ")|r") or ""
            local online = ns.IsSelf(key) or ns.IsOnline(key)
            row.text:SetText((online and "" or "|cff808080") .. ns.ShownName(key) .. (online and "" or " (offline)|r") .. other)
            row:Show()
        end
        for n = #keys + 1, #f.rows do f.rows[n]:Hide() end
        f:SetSize(236, 38 + #keys * 20)
    end
    f.Fill()
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", b, "TOPRIGHT", 4, 0)
    f:Show()
end

local function OnRewardMouseUp(b, mouse)
    if mouse ~= "RightButton" then return end
    if not PreselOn() then return end   -- other styles / NPC Replay off: the right-click is ignored
    local idx = InLog(b) and ChoiceIndex(b)
    local q = idx and LogQuest()
    if not q then return end
    ShowMenu(b, q, idx)
end

local function HookButton(b)
    if not b or hooked[b] or not b.HookScript then return end
    hooked[b] = true
    b:HookScript("OnMouseUp", OnRewardMouseUp)
    b:HookScript("OnShow", function() C_Timer.After(0, RefreshOverlays) end)
    b:HookScript("OnEnter", function(self)
        if PreselOn() and InLog(self) and ChoiceIndex(self) and GameTooltip:IsOwned(self) then
            GameTooltip:AddLine("Right-click: pick the team members that take this reward (NPC Replay).", 0.6, 0.8, 1, true)
            GameTooltip:Show()
        end
    end)
    b.mmtPresel = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.mmtPresel:SetPoint("TOPLEFT", b, "BOTTOMLEFT", 2, 1)
    b.mmtPresel:SetWidth(150)
    b.mmtPresel:SetJustifyH("LEFT")
    b.mmtPresel:SetWordWrap(false)
end

local function HookAll()
    for _, name in ipairs({ "QuestInfoRewardsFrame", "MapQuestInfoRewardsFrame" }) do
        local rf = _G[name]
        for _, b in ipairs(rf and rf.RewardButtons or {}) do HookButton(b) end
    end
    for i = 1, 10 do HookButton(_G["QuestLogItem" .. i]) end
end
ns.OnLogin(function()
    HookAll()
    if QuestInfo_GetRewardButton then
        hooksecurefunc("QuestInfo_GetRewardButton", function(rf, index)
            HookButton(rf and rf.RewardButtons and rf.RewardButtons[index])
        end)
    end
    if QuestInfo_Display then hooksecurefunc("QuestInfo_Display", function() C_Timer.After(0, RefreshOverlays) end) end
end)
ns.On("QUEST_LOG_UPDATE", function() if PreselOn() then RefreshOverlays() end end)

-- Public, for other addons' quest logs (HUF's classic quest log); _G.MMT is ns:
--   MMT.REWARD_PRESEL_API          -> 1
--   MMT.HookRewardButton(button)   the button gets the right-click menu, the
--       tooltip hint and the names of the members that take it under it. It
--       needs .type = "choice" and :GetID() = the choice index of the quest
--       selected in the game's quest log (C_QuestLog.SetSelectedQuest), and must
--       not sit inside QuestFrame (the NPC's window). Hooking twice is harmless.
--   MMT.RefreshRewardPresel()      redraw the names (the log shows another quest)
--   MMT.RewardPreselOn()           true while NPC Replay is on with the style
--                                  "Reward Pre-Selection"
ns.REWARD_PRESEL_API = 1
function ns.HookRewardButton(b) HookButton(b) end
function ns.RefreshRewardPresel() if RefreshOverlays then RefreshOverlays() end end
function ns.RewardPreselOn() return PreselOn() and true or false end
ns.OnRefresh(function() RefreshOverlays() end)

function ns.NPCReplayReport(add)
    local cfg = Cfg() or {}
    local n = 0
    for _ in pairs(recs) do n = n + 1 end
    add(("-- NPC Replay  enabled=%s style=%s button=%s pause=%s keep=%s  recording=%s armed=%s  recorded=%d sent=%d received=%d replays=%d skipped=%d  stored=%d  replaying=%s"):format(
        tostring(cfg.enabled), Style(), tostring(cfg.button), tostring(cfg.armSeconds), tostring(Keep()),
        rec and (#rec.steps .. " steps") or "no", tostring(GetTime() < armedUntil),
        stats.recorded, stats.sent, stats.received, stats.replayed, stats.skipped, n,
        play and (play.key .. " step " .. play.pos .. "/" .. #play.steps) or "no"))
    local kept = {}
    for q in pairs(choices) do kept[#kept + 1] = tostring(q) end
    add(("   rewards only: leader here=%s sent=%d received=%d taken=%d waiting=%s kept=[%s]"):format(
        tostring(LeaderHere()), rstats.sent, rstats.received, rstats.taken, tostring(waiting), table.concat(kept, ",")))
    local pre, nb = {}, 0
    for q, e in pairs(Store()) do
        local who = {}
        for k, p in pairs(e.m or {}) do who[#who + 1] = ns.Repr(k) .. "=" .. tostring(p.i) end
        pre[#pre + 1] = q .. "{" .. table.concat(who, ",") .. "}"
    end
    for _ in pairs(hooked) do nb = nb + 1 end
    local pend = {}
    for nk in pairs(Pending()) do pend[#pend + 1] = ns.Repr(nk) end
    add(("   pre-selection: reward buttons hooked=%d  syncs sent=%d asked=%d answered=%d  waiting to send to=[%s]  asking=%s  picks=%s"):format(
        nb, pstats.synced, pstats.asked, pstats.answered, table.concat(pend, ","), asking and tostring(asking.q) or "no",
        #pre > 0 and table.concat(pre, " ") or "-"))
end
