-- MMT module: Quick Settings.
--
-- A small movable box with one button per team setting. Left-click steps to
-- the next mode, right-click back; not in combat. A click sets the mode here
-- and sends that one setting to the team, so the box can live on the leader
-- only. Starts with the follow mode (the FTL page's "Follow key").
--
-- Other modules add their own buttons:
--   MMT.AddQuickToggle{
--       id    = "follow",                  -- unique, used in the message
--       label = "Follow",                  -- text before the mode
--       title = "Team follow key",         -- tooltip title and settings switch (optional)
--       tip   = "...",                     -- tooltip of the settings switch (optional)
--       modes = { { value = "TRAIN", text = "Train", tip = "..." }, ... },
--       get   = function() return value end,
--       set   = function(value) ... end,   -- here and on every client that receives it
--       event = "FOLLOW_MODE_CHANGED",     -- optional core callback that redraws the box
--   }
--
-- Message:
--   QSET:<id>:<value>   a setting changed on the sender; every receiver sets it too

local _, mod = ...
local MMT = MMT

local M = MMT.NewModule({
    name = "QuickSettings",
    title = "Quick Settings",
    description = "A small box on screen that switches team settings (follow mode) with one click.",
    sync = true,
    positions = { "point" },
    defaults = {
        shown      = true,     -- where: the team windows setting (MMT.ShowHere("quicksettings"))
        locked     = false,
        scale      = 1,
        point      = { "TOP", "TOP", 0, -150 },
        hidden     = {},      -- [toggle id] = true: switched off in the settings
    },
})
mod.M = M

mod.toggles = {}     -- in the order they were added
local byId = {}

function MMT.AddQuickToggle(t)
    assert(type(t) == "table" and t.id and t.modes and t.get and t.set, "AddQuickToggle: id, modes, get and set needed")
    if byId[t.id] then return end
    byId[t.id] = t
    table.insert(mod.toggles, t)
    if t.event then M:Listen(t.event, function() if mod.Refresh then mod.Refresh() end end) end
    if mod.Rebuild then mod.Rebuild() end
end

local function Modes(t) return type(t.modes) == "function" and t.modes() or t.modes end

function mod.ModeIndex(t, value)
    for i, m in ipairs(Modes(t)) do
        if m.value == value then return i end
    end
end

function mod.ModeOf(t)
    local list = Modes(t)
    return list[mod.ModeIndex(t, t.get()) or 1]
end

-- one step forward (+1) or back (-1), here and on the team
function mod.Step(t, delta)
    if InCombatLockdown() then MMT.Print("Quick Settings: not in combat.") return end
    local list = Modes(t)
    if #list == 0 then return end
    local i = mod.ModeIndex(t, t.get()) or 1
    local value = list[(i - 1 + delta) % #list + 1].value
    t.set(value)
    MMT.SendToTeam(("QSET:%s:%s"):format(t.id, value), true, "ALERT")
    mod.Refresh()
end

M:Listen("TEAM_MESSAGE", function(key, sender, text)
    local id, value = text:match("^QSET:([^:]+):(.+)$")
    if not id then return end
    local t = byId[id]
    if not t or not mod.ModeIndex(t, value) then
        M:Debug("QSET from %s: unknown %s=%s", tostring(key), tostring(id), tostring(value))
        return
    end
    t.set(value)
    M:Debug("QSET from %s: %s=%s", tostring(key), id, value)
    mod.Refresh()
end)

---------------------------------------------------------------------------
-- The first toggle: the follow mode (core FTL.lua)
---------------------------------------------------------------------------
MMT.AddQuickToggle{
    id = "follow",
    label = "Follow",
    title = "Team follow key",
    tip = "Whom each character follows when you press the Team follow key (FTL page) or use a {FOLLOW} macro. Train: each follows the one before it. Leader: everyone follows the leader. Party: the second follows the leader, the rest follow the second.",
    modes = {
        { value = "TRAIN", text = "Train", tip = "In a line: each follows the one before" },
        { value = "LEADER", text = "Leader", tip = "Everyone follows the leader" },
        { value = "PARTY", text = "Party", tip = "The second follows the leader, the rest the second" },
    },
    get = function() return MMT.db and MMT.db.ftl and MMT.db.ftl.followMode end,
    set = function(v) if MMT.SetFollowMode then MMT.SetFollowMode(v) end end,
    event = "FOLLOW_MODE_CHANGED",
}
