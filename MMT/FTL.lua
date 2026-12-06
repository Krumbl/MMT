-- MMT: FTL (Focusless, Targetless, Leaderless), after the ISBoxer feature.
--
-- Macros written in MMT with {FTL} (e.g. "/follow {FTL}") become real WoW
-- macros in which {FTL} is the character you are playing right now, "the
-- leader". When the leader changes, every client rewrites its macros.
--
-- WoW lets addons change macros only outside combat: a leader change in
-- combat is applied as soon as combat ends (ISBoxer can switch in combat
-- because it sends modifier keys from outside the game).
--
-- The leader is set by
--   * a left-click on a character in the Info window,
--   * the key binding "MMT: Make this character the leader",
--   * /mmt leader (this character) or /mmt leader <name>,
--   * automatically when you move a character that isn't following (setting).
-- and sent to the team: FTL:<server time>:<team key> (the newest wins; two
-- claims in the same second: the team key that sorts first wins, on every
-- client alike, so the clients can't end up with different leaders).
--
-- Automatic detection ignores
--   * movement in combat (the macros can't change then anyway),
--   * movement while following, on a flight path, or without control of the
--     character (feared, charmed, confused, mind controlled),
--   * movement of several team characters at once (a movement key or
--     "Interact with Target" broadcast to every window): every client reports
--     when its character starts moving on its own (FTLM), and a character only
--     becomes the leader if no other team character started moving within
--     MOVE_WINDOW seconds of it. The current leader stays then.
-- The leader is kept account-wide (MMTDB.ftl), so a /reload keeps it.

local _, ns = ...

local MAX_GLOBAL_MACROS = MAX_ACCOUNT_MACROS or 120
local DEFAULT_ICON = "INV_Misc_QuestionMark"

local pending = false   -- macros to update once combat ends

local function State()
    MMTDB.ftl = MMTDB.ftl or {}
    MMTDB.ftl.managed = MMTDB.ftl.managed or {}   -- [macro name] = true for macros MMT created
    return MMTDB.ftl
end

function ns.FTLLeader()
    return MMTDB and MMTDB.ftl and MMTDB.ftl.leader
end

function ns.IsFTLLeader(key)
    local l = ns.FTLLeader()
    return l ~= nil and key ~= nil and ns.NormKey(l) == ns.NormKey(key)
end

---------------------------------------------------------------------------
-- {FTL} -> name of the leader
---------------------------------------------------------------------------
-- a team member's name as macros write it ("{FTL} becomes")
local function MacroName(key)
    local fmt = ns.db.ftl.nameFormat
    -- real names: the game must find the character (privacy settings don't apply)
    if fmt == "FIRST" then return ns.RealFirst(key) end
    if fmt == "UNIT" then
        if ns.IsSelf(key) then return "player" end
        return (ns.UnitForMember and ns.UnitForMember(key)) or ns.RealName(key)
    end
    return ns.RealName(key)
end

-- the text {FTL} stands for on this client, or nil (no leader known)
function ns.FTLName()
    local key = ns.FTLLeader()
    if not key then return nil end
    return MacroName(key)
end

-- the text {FOLLOW} stands for on this client: whom this character follows
-- with the "Follow key" setting (Follow-Train, everyone follows the leader,
-- Party), or nil (the leader itself, no leader in the group, not in a group)
function ns.FTLFollowName()
    local key = ns.FTLFollowKey and ns.FTLFollowKey()
    if not key then return nil end
    return MacroName(key)
end

-- template -> macro text for this client; second value: true if cut at 255 characters
function ns.FTLResolve(body)
    local key = ns.FTLLeader()
    local name = ns.FTLName()
    local skip = key and ns.IsSelf(key) and ns.db.ftl.skipSelf
    local follow   -- looked up only when a line has {FOLLOW}
    local lines = {}
    for line in ((body or "") .. "\n"):gmatch("(.-)\n") do
        local keep = true
        if line:find("{FTL}", 1, true) then
            -- no leader yet, or the leader's own client: leave the line out
            if name and not skip then line = line:gsub("{FTL}", (name:gsub("%%", "%%%%"))) else keep = false end
        end
        if keep and line:find("{FOLLOW}", 1, true) then
            if follow == nil then follow = ns.FTLFollowName() or false end
            -- nobody to follow here (the leader, or the leader isn't in the group): leave the line out
            if follow then line = line:gsub("{FOLLOW}", (follow:gsub("%%", "%%%%"))) else keep = false end
        end
        if keep then lines[#lines + 1] = line end
    end
    local text = table.concat(lines, "\n")
    if #text > 255 then return text:sub(1, 255), true end
    return text, false
end

---------------------------------------------------------------------------
-- Writing the WoW macros (account macros of this client)
---------------------------------------------------------------------------
local function GlobalMacroCount()
    local n = GetNumMacros and GetNumMacros() or 0
    return n
end

-- returns a short status for the settings page
function ns.FTLUpdateMacros(reason)
    if not ns.db or not ns.db.ftl then return end
    if InCombatLockdown() then
        pending = true
        return "combat"
    end
    pending = false
    if not (CreateMacro and EditMacro and GetMacroIndexByName) then return "no macro API" end
    local st = State()
    local cfg = ns.db.ftl
    local wanted = {}
    if cfg.enabled then
        for _, m in ipairs(cfg.macros or {}) do
            local name = ns.Trim(m.name or "")
            if name ~= "" then
                wanted[name] = true
                local text = ns.FTLResolve(m.body)
                local icon = (m.icon and m.icon ~= "") and m.icon or DEFAULT_ICON
                local index = GetMacroIndexByName(name)
                if not index or index == 0 then
                    if GlobalMacroCount() < MAX_GLOBAL_MACROS then
                        local ok, err = pcall(CreateMacro, name, icon, text, nil)
                        ns.Debug("FTL: create macro %s -> %s %s", ns.Repr(name), tostring(ok), tostring(err or ""))
                        if ok then st.managed[name] = true end
                    else
                        ns.Print("FTL: no room for the macro \"%s\" (the account macros are full).", name)
                    end
                else
                    st.managed[name] = true
                    local current = GetMacroBody and GetMacroBody(index)
                    if current ~= text then
                        local ok, err = pcall(EditMacro, index, name, icon, text)
                        ns.Debug("FTL: edit macro %s -> %s %s", ns.Repr(name), tostring(ok), tostring(err or ""))
                    end
                end
            end
        end
    end
    -- macros MMT created that are no longer wanted (deleted, renamed, FTL off)
    for name in pairs(st.managed) do
        if not wanted[name] then
            local index = GetMacroIndexByName(name)
            if index and index > 0 and DeleteMacro then pcall(DeleteMacro, index) end
            st.managed[name] = nil
            ns.Debug("FTL: removed macro %s", ns.Repr(name))
        end
    end
    ns.Fire("FTL_MACROS_CHANGED", reason)
    return "ok"
end

-- put a macro on the cursor (to drag it to an action bar)
function ns.FTLPickup(name)
    if InCombatLockdown() then ns.Print("Not in combat.") return end
    local index = GetMacroIndexByName and GetMacroIndexByName(name)
    if index and index > 0 and PickupMacro then PickupMacro(index) end
end

---------------------------------------------------------------------------
-- Leader
---------------------------------------------------------------------------
local function Now() return (GetServerTime and GetServerTime()) or time() end

-- same second: the team key that sorts first wins (the same answer on every client)
local function Wins(key, other)
    return ns.NormKey(key) < ns.NormKey(other)
end

local function Send(msg, target)
    if target then ns.SendAddon(msg, "WHISPER", target, "ALERT")
    elseif ns.SendToTeam then ns.SendToTeam(msg, true, "ALERT") end
end

-- key: team key of the new leader. fromTeam: the change came from another client.
function ns.SetFTLLeader(key, fromTeam, when)
    if not key or not ns.db then return end
    local st = State()
    when = when or Now()
    if st.leader and ns.NormKey(st.leader) == ns.NormKey(key) then
        st.time = math.max(st.time or 0, when)
        return
    end
    if fromTeam and st.time then
        if when < st.time then return end                                  -- an older change
        if when == st.time and st.leader and not Wins(key, st.leader) then return end
    end
    st.leader, st.time = key, when
    ns.Debug("FTL: leader %s (%s)", ns.Repr(key), fromTeam and "from team" or "here")
    local status = ns.FTLUpdateMacros("leader")
    if ns.db.ftl.announce then
        if status == "combat" then
            ns.Print("FTL: %s is the leader now. The macros change when combat ends.", ns.FullDisplay(key))
        else
            ns.Print("FTL: %s is the leader now.", ns.FullDisplay(key))
        end
    elseif status == "combat" then
        ns.Print("FTL: the macros change to %s when combat ends.", ns.FullDisplay(key))
    end
    if not fromTeam then Send(("FTL:%d:%s"):format(when, key)) end
    if ns.FTLPromote then ns.FTLPromote(key) end
    ns.Fire("FTL_LEADER", key)
    ns.Fire("STATUS_CHANGED")
end

-- a claim here is always newer than the leader we know (the same second
-- would be a tie that this claim might lose on the other clients)
function ns.ClaimFTLLeader()
    local me = ns.PlayerFull()
    if not me then return end
    local st = State()
    ns.SetFTLLeader(me, false, math.max(Now(), (st.time or 0) + 1))
end

-- key binding (Bindings.xml)
function MMT_FTL_SetLeader()
    if ns.ready and ns.db and ns.db.ftl.enabled then ns.ClaimFTLLeader() end
end
BINDING_NAME_MMT_FTL_LEADER = "Make this character the leader (FTL)"

ns.Listen("TEAM_MESSAGE", function(key, sender, text)
    local when, who = text:match("^FTL:(%d+):(.+)$")
    if not when then return end
    local leader = ns.IsSelf(who) and ns.PlayerFull() or ns.Resolve(who)
    if leader then ns.SetFTLLeader(leader, true, tonumber(when)) end
end)

-- a member comes online: tell them who leads
ns.Listen("MEMBER_ONLINE", function(key, sender)
    local st = MMTDB.ftl
    if ns.db.ftl.enabled and st and st.leader then Send(("FTL:%d:%s"):format(st.time or Now(), st.leader), sender) end
end)

---------------------------------------------------------------------------
-- Automatic: moving a character on its own makes it the leader
---------------------------------------------------------------------------
local MOVE_WINDOW = 1.2   -- seconds: team characters starting to move this close together = broadcast
local othersMoved = {}    -- [teamKey] = GetTime() of their last FTLM
local lastReport = 0

-- moving or not, from the game's start/stop events (the speed itself is a
-- secret value in combat and can't be compared)
local moving = false
local function Moving() return moving end
ns.On("PLAYER_STOPPED_MOVING", function() moving = false end)
ns.On("PLAYER_ENTERING_WORLD", function() moving = false end)

local function Plain(v) if v ~= nil and not ns.IsSecret(v) then return v end end

-- moving, and because of the player: not following, no flight path, in control
local function MovingOnItsOwn()
    if not Moving() then return false end
    if ns.IsFollowing and ns.IsFollowing() then return false end
    if UnitOnTaxi and ns.Safe(UnitOnTaxi, "player") then return false end
    if HasFullControl and Plain(HasFullControl()) == false then return false end   -- fear, charm, confuse
    local me = ns.PlayerFull()
    local cc = me and ns.CCState and ns.CCState(me)
    if cc and cc.kind ~= "R" then return false end
    return true
end

-- another team character started moving close to `at`
local function OthersMovedNear(at)
    for key, t in pairs(othersMoved) do
        if math.abs(t - at) <= MOVE_WINDOW then return key end
    end
end

local function InCombat()
    return InCombatLockdown() or (UnitAffectingCombat and ns.Safe(UnitAffectingCombat, "player")) or false
end

ns.On("PLAYER_STARTED_MOVING", function()
    moving = true
    local cfg = ns.db.ftl
    if not (cfg.enabled and cfg.detect == "MOVE") then return end
    -- not in combat: the macros can't change then anyway
    if InCombat() then return end
    -- wait a moment: a short bump or the start of a follow doesn't count
    C_Timer.After(0.5, function()
        if InCombat() or not MovingOnItsOwn() then return end
        local at = GetTime()
        -- every client reports, the leader too, so the others can see a broadcast
        if at - lastReport > 1 then
            lastReport = at
            ns.SendToTeam("FTLM", true, "ALERT")
        end
        if ns.IsFTLLeader(ns.PlayerFull()) then return end
        C_Timer.After(MOVE_WINDOW, function()
            local other = OthersMovedNear(at)
            if other then
                ns.Debug("FTL: %s moved at the same time: broadcast, the leader stays", ns.Repr(other))
                return
            end
            if not InCombat() and not ns.IsFTLLeader(ns.PlayerFull()) then ns.ClaimFTLLeader() end
        end)
    end)
end)

ns.Listen("TEAM_MESSAGE", function(key, sender, text)
    if text == "FTLM" then othersMoved[key] = GetTime() end
end)

---------------------------------------------------------------------------
-- When the macros are (re)written
---------------------------------------------------------------------------
ns.On("PLAYER_REGEN_ENABLED", function()
    if pending then
        ns.FTLUpdateMacros("after combat")
        if ns.db.ftl.announce then ns.Print("FTL: macros updated after combat.") end
    end
end)
-- a macro with {FOLLOW}: its target depends on who is in the group
local function UsesFollow()
    for _, m in ipairs(ns.db.ftl.macros or {}) do
        if (m.body or ""):find("{FOLLOW}", 1, true) then return true end
    end
    return false
end
ns.UsesFTLFollow = UsesFollow

-- the "Follow key" setting: TRAIN | LEADER | PARTY. From the FTL page and
-- modules (MMT.SetFollowMode); fires FOLLOW_MODE_CHANGED (mode)
ns.FOLLOW_MODES = { "TRAIN", "LEADER", "PARTY" }
function ns.SetFollowMode(mode)
    if not (ns.db and ns.db.ftl) then return end
    local known = false
    for _, m in ipairs(ns.FOLLOW_MODES) do if m == mode then known = true end end
    if not known or ns.db.ftl.followMode == mode then return end
    ns.db.ftl.followMode = mode
    -- {FOLLOW} macros follow this setting too
    if UsesFollow() then ns.FTLUpdateMacros("follow mode") end
    ns.Fire("FOLLOW_MODE_CHANGED", mode)
end

ns.On("GROUP_ROSTER_UPDATE", function()
    if not (ns.ready and ns.db and ns.db.ftl.enabled) then return end
    if ns.db.ftl.nameFormat == "UNIT" or UsesFollow() then ns.FTLUpdateMacros("group") end
end)
ns.OnLogin(function() C_Timer.After(2, function() ns.FTLUpdateMacros("login") end) end)
ns.Listen("PROFILE_CHANGED", function() if ns.ready then ns.FTLUpdateMacros("profile") end end)

---------------------------------------------------------------------------
-- Follow-Train (key binding "Create a Follow-Train"): the characters follow
-- each other in a line in team order, starting with the train leader: the
-- second follows the leader, the third the second, and so on.
--
-- WoW lets a client start following only on a key press or click on that very
-- client (FollowUnit needs a hardware event), so the key must reach every
-- window (key broadcasting). Each client then works out its place on its own:
-- the train leader is the FTL leader (the character you play) when one is
-- known and in the group, else the character the key was pressed on. Members
-- not in the group are skipped.
---------------------------------------------------------------------------
local function TrainOrder(head)
    local present = {}
    for _, key in ipairs(ns.SortedMembers()) do
        if ns.IsSelf(key) or (ns.UnitForMember and ns.UnitForMember(key)) then present[#present + 1] = key end
    end
    local start
    for i, key in ipairs(present) do if ns.NormKey(key) == ns.NormKey(head) then start = i break end end
    if not start then return present end
    local order = {}
    for n = 0, #present - 1 do order[#order + 1] = present[(start - 1 + n) % #present + 1] end
    return order
end

-- whom this character follows: head is where the line starts, order the
-- team members in the group from head on; returns the team key or nil
local function FollowTarget(head, order)
    local mode = ns.db.ftl.followMode
    for i, key in ipairs(order) do
        if ns.IsSelf(key) then
            if i == 1 then return nil end
            if mode == "LEADER" then return head end                    -- everyone follows the leader (#45)
            if mode == "PARTY" then return i == 2 and head or order[2] end -- the second follows the leader, the rest the second
            return order[i - 1]                                         -- Follow-Train
        end
    end
end

-- {FOLLOW} in macros: the line starts at the FTL leader; without a leader in
-- the group there is nobody to follow (the key binding starts it here instead)
function ns.FTLFollowKey()
    if not (ns.ready and ns.db) then return nil end
    local leader = ns.FTLLeader()
    if not leader or ns.IsSelf(leader) then return nil end
    if not (ns.UnitForMember and ns.UnitForMember(leader)) then return nil end
    return FollowTarget(leader, TrainOrder(leader))
end

function MMT_FollowTrain()
    if not (ns.ready and ns.db) then return end
    local me = ns.PlayerFull()
    local leader = ns.FTLLeader()
    local head = me
    if leader and (ns.IsSelf(leader) or (ns.UnitForMember and ns.UnitForMember(leader))) then head = leader end
    local order = TrainOrder(head)
    local names = {}
    for _, key in ipairs(order) do names[#names + 1] = ns.ShownName(key) end
    local line = table.concat(names, " > ")
    if ns.NormKey(head) == ns.NormKey(me) then
        if ns.db.ftl.followMode == "LEADER" then
            ns.Print("Follow: everyone follows you.")
            return
        end
        if ns.db.ftl.followMode == "PARTY" then
            if order[2] then
                ns.Print("Follow: %s follows you, everyone else follows %s.", ns.ShownName(order[2]), ns.ShownName(order[2]))
            else
                ns.Print("Follow: nobody else in the group to follow you.")
            end
            return
        end
        ns.Print("Follow-Train: you lead (%s).", line)
        ns.Debug("follow train: leading %s", line)
        return
    end
    local prev = FollowTarget(head, order)
    if not prev then
        ns.Print("Follow-Train: this character isn't in the group with the train.")
        return
    end
    local unit = ns.UnitForMember and ns.UnitForMember(prev)
    local ok, err = pcall(FollowUnit, unit or ns.RealName(prev))
    ns.Debug("follow train: %s follows %s (%s) -> %s %s", ns.Repr(me), ns.Repr(prev), tostring(unit), tostring(ok), tostring(err or ""))
    if not ok then ns.Print("Follow-Train: couldn't follow %s.", ns.ShownName(prev)) end
end
BINDING_NAME_MMT_FOLLOW_TRAIN = "Team follow (Follow-Train, everyone follows the leader, or party)"

---------------------------------------------------------------------------
-- The FTL leader is also the group leader (option ftl.promote, #45): only the
-- group leader can hand on the lead, so the client that is group leader now
-- promotes the new FTL leader when it is in the group.
---------------------------------------------------------------------------
local function GroupLeaderHere()
    return UnitIsGroupLeader and ns.Safe(UnitIsGroupLeader, "player") and true or false
end
function ns.FTLPromote(key)
    if not (ns.db.ftl.promote and IsInGroup() and GroupLeaderHere()) or ns.IsSelf(key) then return end
    local unit = ns.UnitForMember and ns.UnitForMember(key)
    if not unit then return end
    local promote = PromoteToLeader or (C_PartyInfo and C_PartyInfo.SetLeader)
    if not promote then return end
    local ok, err = pcall(promote, unit)
    ns.Debug("FTL: group lead to %s (%s) -> %s %s", ns.Repr(key), unit, tostring(ok), tostring(err or ""))
end
-- a leader set before joining / while someone else led the group: hand it on now
ns.On("PARTY_LEADER_CHANGED", function()
    local key = ns.FTLLeader()
    if key and ns.db and ns.db.ftl.enabled then C_Timer.After(1, function() ns.FTLPromote(key) end) end
end)
ns.On("GROUP_JOINED", function()
    local key = ns.FTLLeader()
    if key and ns.db and ns.db.ftl.enabled then C_Timer.After(2, function() ns.FTLPromote(key) end) end
end)

---------------------------------------------------------------------------
-- Leave group / disband the team (key binding, /mmt disband, #45): on the
-- leader (FTL leader, else group leader) the whole team leaves the group;
-- on any other character only that character leaves.
---------------------------------------------------------------------------
local function LeaveGroup()
    if not IsInGroup() then return end
    local leave = (C_PartyInfo and C_PartyInfo.LeaveParty) or LeaveParty
    if leave then pcall(leave) end
end
function ns.LeaveOrDisband()
    if not (ns.ready and ns.db) then return end
    if not IsInGroup() then ns.Print("Not in a group.") return end
    local me = ns.PlayerFull()
    local leader = ns.FTLLeader()
    local lead
    if leader and (ns.IsSelf(leader) or (ns.UnitForMember and ns.UnitForMember(leader))) then
        lead = ns.IsSelf(leader)
    else
        lead = GroupLeaderHere()
    end
    if lead then
        ns.Print("Disbanding the team: every team character leaves the group.")
        if ns.SendToTeam then ns.SendToTeam("DISB", true, "ALERT") end
        C_Timer.After(0.5, LeaveGroup)   -- the message goes out first
    else
        ns.Debug("leave group: %s leaves", ns.Repr(me))
        LeaveGroup()
    end
end
ns.Listen("TEAM_MESSAGE", function(key, sender, text)
    if text == "DISB" then
        ns.Debug("leave group: %s disbands the team", ns.Repr(key))
        LeaveGroup()
    end
end)
function MMT_LeaveOrDisband() ns.LeaveOrDisband() end
BINDING_NAME_MMT_DISBAND = "Leave group (on the leader: the whole team)"
