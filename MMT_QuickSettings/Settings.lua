-- MMT Quick Settings: settings page (under MODULES in /mmt).

local _, mod = ...
local MMT = MMT
local M = mod.M
local H = MMT.ConfigHelpers

local function Opt(key)
    return function() return M.db[key] end,
           function(v) M.db[key] = v; mod.ApplyPosition(); mod.Refresh() end
end

M.Page = function(_, page)
    local TOP = H.Intro(page, "A small box on screen that switches team settings with one click. Left-click: next mode, right-click: back. The change is sent to the whole team.")
    local _, L = H.Tile(page, 0, TOP, H.TILE_W, 200, "Box", "Interface\\Icons\\INV_Misc_Gear_01")
    local gs, ss = Opt("shown")
    L:Check("Show the box", gs, ss)
    local showOn = L:Cycle("Shown on", MMT.TeamWindowChoices, MMT.TeamWindowOpt("quicksettings"))
    MMT.UI.Tooltip(showOn, "Shown on", "Every client of the team, or only the lead client: the FTL leader, else the group leader. The other windows still take over every change.\n\nTeam setting: FTL page, \"Team windows show on\".")
    local glk, slk = Opt("locked")
    L:Check("Lock position", glk, slk, "Unlocked, Shift + drag moves the box. Shift-right-click opens these settings.")
    local gsc, ssc = Opt("scale")
    L:Slider("Scale", 0.8, 2, 0.05, gsc, ssc, "%.2f")
    L:Button("Reset position", function() mod.ResetPosition() end)

    -- one switch per button (MMT.AddQuickToggle); off: the button leaves the box
    local _, R = H.Tile(page, H.TILE_W + H.TILE_GAP, TOP, H.TILE_W, 200, "Buttons in the Box", "Interface\\Icons\\INV_Misc_Note_01")
    for _, t in ipairs(mod.toggles) do
        R:Check(t.title or t.label,
            function() return mod.IsToggleOn(t) end,
            function(v) mod.SetToggleOn(t, v) end,
            t.tip)
    end
    R:Note("Install the module on every account: a window without it doesn't take over the change.")
end
