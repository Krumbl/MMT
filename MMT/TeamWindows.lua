-- Team windows: where a window shows when every client of the team runs MMT.
--
-- One shared setting (FTL page, "Team windows show on"): every client, or
-- only the lead client. Each window can be an exception (the gear next to the
-- setting). The lead client is the one that gets the notes
-- (ns.NoticeLeader): the FTL leader when online, else the group leader, else
-- the first online member.
--
--   MMT.TeamWindow(id, label)   registers a window; label is shown in the list
--   MMT.ShowHere(id)            true if the window shows on this client
--   LEAD_CHANGED (key)          core callback: the lead client changed
--
-- ns.HUFMover checks ShowHere for a registered id itself, so HUF's unlock
-- boxes only show where the window shows.
--
-- Profile: teamWindows = { show = "ALL" | "LEAD", except = { [id] = "ALL" | "LEAD" } }

local _, ns = ...

ns.teamWindows = {}       -- in the order they were registered: { id, label }
local byId = {}

function ns.TeamWindow(id, label)
    if type(id) ~= "string" or id == "" then return end
    if byId[id] then byId[id].label = label or byId[id].label return end
    local w = { id = id, label = label or id }
    byId[id] = w
    table.insert(ns.teamWindows, w)
    ns.Fire("TEAM_WINDOWS_CHANGED")
end

function ns.IsTeamWindow(id) return byId[id] ~= nil end

local function Cfg()
    local t = ns.db and ns.db.teamWindows
    if type(t) ~= "table" then return nil end
    t.except = t.except or {}
    return t
end

-- the setting that applies to a window: its exception, else the shared one
function ns.TeamWindowMode(id)
    local t = Cfg()
    if not t then return "ALL" end
    return t.except[id] or t.show or "ALL"
end

-- an exception: "ALL", "LEAD", or nil (the shared setting)
function ns.SetTeamWindowException(id, mode)
    local t = Cfg()
    if not t then return end
    if mode ~= "ALL" and mode ~= "LEAD" then mode = nil end
    t.except[id] = mode
    ns.Fire("LEAD_CHANGED", ns.NoticeLeader and ns.NoticeLeader())
end

function ns.SetTeamWindowsShow(mode)
    local t = Cfg()
    if not t or (mode ~= "ALL" and mode ~= "LEAD") then return end
    t.show = mode
    ns.Fire("LEAD_CHANGED", ns.NoticeLeader and ns.NoticeLeader())
end

-- a dropdown for one window (FTL page gear, a window's own page):
--   col:Cycle("Shown on", ns.TeamWindowChoices(), ns.TeamWindowOpt(id))
function ns.TeamWindowChoices()
    local shared = (Cfg() and Cfg().show == "LEAD") and "lead client only" or "every client"
    return {
        { value = "DEFAULT", text = "Team setting (" .. shared .. ")" },
        { value = "ALL", text = "Every client" },
        { value = "LEAD", text = "Lead client only" },
    }
end

function ns.TeamWindowOpt(id)
    return function()
        local t = Cfg()
        return t and t.except[id] or "DEFAULT"
    end, function(v)
        ns.SetTeamWindowException(id, v)
    end
end

function ns.ShowHere(id)
    if ns.TeamWindowMode(id) ~= "LEAD" then return true end
    return ns.IsNoticeLeaderHere()
end

---------------------------------------------------------------------------
-- LEAD_CHANGED: the lead client moved (FTL leader, group leader, a member
-- came online or went offline). Windows redraw on it.
---------------------------------------------------------------------------
local lastLead = false   -- false: not checked yet (nil is "no team")

local function CheckLead()
    if not (ns.ready and ns.db) then return end
    local key = ns.NoticeLeader()
    if key ~= lastLead then
        lastLead = key
        ns.Fire("LEAD_CHANGED", key)
    end
end
ns.CheckLead = CheckLead

ns.Listen("LOGIN", CheckLead)
ns.Listen("FTL_LEADER", CheckLead)
ns.Listen("MEMBER_ONLINE", CheckLead)
ns.Listen("STATUS_CHANGED", CheckLead)   -- also members going offline
ns.Listen("TEAM_CHANGED", CheckLead)
ns.Listen("PROFILE_CHANGED", function() lastLead = false CheckLead() end)
ns.On("PARTY_LEADER_CHANGED", CheckLead)
ns.On("GROUP_ROSTER_UPDATE", CheckLead)
