-- MMT: the pieces of an Info window row (durability, bags, gold, the name, level, XP %, ...).
-- One order for the whole row, left to right, the name being a piece like the others:
-- ns.db.xp.pieces = { { id, on }, ... }. The bar lies behind the whole row.
-- Older profiles (pieces left of the bar / on it, "side") are converted once: the
-- left ones, the name, then the ones on the bar. Their old switches (showGold, ...)
-- are still kept up to date for clients without pieces.
-- Modules add their own pieces with MMT.RegisterXPPiece (CreateModules.md).

local _, ns = ...

ns.xpPieces = {}      -- [id] = def
ns.xpPieceIds = {}    -- registration order

-- def = { id, title, text = function(key, status) -> string | nil, on = shown by default
--         (modules: off unless set), sample = text while arranging when text() has nothing,
--         tip = settings tooltip, side = "LEFT": placed before the name when first added
--         (else after it), fixed = always shown (the name), icon = "START" | "END": where its
--         icon sits in the text (the "Line up the icons" choice aligns the column by it),
--         before = id: placed before that piece when first added (else by side),
--         hidden = function() -> true: the whole column is left out for now (e.g. no
--         pet out on the team) although it is switched on,
--         bar = function(key, status) -> XP: also shaded on the XP bar while the piece is on,
--         right after the fill (before rested XP), capped at the end of the bar,
--         barColour = function() -> r, g, b, a: the colour of that shade,
--         barTitle = its line in the row tooltip (no line without),
--         options = { { kind, ... }, ... } (or a function returning it, called when the
--         popup is first opened): settings of the piece, shown in a small popup
--         behind a cogwheel in its row of "Column Visibility & Order". kind is a method
--         of UI.Column ("Color", "Slider", "Check", "Cycle", "Note", "Space"), the rest
--         its arguments as usual, e.g. { "Color", "Colour", get, set } }
-- text() may return a second value, true: the piece pulses (e.g. "LvlUp available")
function ns.RegisterXPPiece(def)
    assert(type(def) == "table" and type(def.id) == "string" and type(def.text) == "function",
        "MMT.RegisterXPPiece{ id = \"...\", title = \"...\", text = function(key, status) ... end }")
    if not ns.xpPieces[def.id] then ns.xpPieceIds[#ns.xpPieceIds + 1] = def.id end
    def.title = def.title or def.id
    def.side = (def.side == "LEFT") and "LEFT" or "RIGHT"
    ns.xpPieces[def.id] = def
    if ns.ready and ns.UpdateXPWindow then ns.UpdateXPWindow() end
end

-- colours while arranging and in the settings list: pieces blue, the name gold
ns.XP_PIECE_COLOUR = { 0.31, 0.70, 1.00 }
ns.XP_NAME_COLOUR = { 1.00, 0.82, 0.00 }
ns.XP_CYCLE_COLOUR = { 0.71, 0.49, 1.00 }   -- pieces shown in Info Cycling (settings list)
ns.XP_SIDE_COLOUR = { LEFT = ns.XP_PIECE_COLOUR, RIGHT = ns.XP_PIECE_COLOUR }   -- (old name)

---------------------------------------------------------------------------
-- Text helpers (also used by XPWindow.lua)
---------------------------------------------------------------------------
local function Hex(r, g, b)
    return ("|cff%02x%02x%02x"):format(math.floor(r * 255), math.floor(g * 255), math.floor(b * 255))
end
ns.XPHex = Hex

local function Thousands(n)
    local s = tostring(n)
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end

local function DurabilityColour(pct)
    local x = ns.db.xp
    if pct >= (x.durWarn or 60) then return Hex(0.4, 1, 0.4) elseif pct >= (x.durBad or 25) then return Hex(1, 0.85, 0.2) end
    return Hex(1, 0.3, 0.3)
end

-- settings behind the cogwheels (def.options): a setting of ns.db.xp, the window redrawn
local function XOpt(key, default)
    return function() local v = ns.db.xp[key] if v == nil then return default end return v end,
           function(v) ns.db.xp[key] = v if ns.UpdateXPWindow then ns.UpdateXPWindow() end end
end
local function XColour(key, dr, dg, db)
    return function() local c = ns.db.xp[key] or {} return { r = c.r or dr, g = c.g or dg, b = c.b or db } end,
           function(c) ns.db.xp[key] = { r = c.r, g = c.g, b = c.b } if ns.UpdateXPWindow then ns.UpdateXPWindow() end end
end
-- options entry: { kind, text, <getter, setter>, ... }
local function O(kind, text, get, set, ...) return { kind, text, get, set, ... } end
local function OCycle(text, choices, get, set) return { "Cycle", text, choices, get, set } end
local function OCheck(text, key, default, tip)
    local get, set = XOpt(key, default)
    return { "Check", text, get, set, tip }
end
local function OSlider(text, min, max, step, get, set, fmt) return { "Slider", text, min, max, step, get, set, fmt } end

-- the XP fill without class colours
function ns.XPBarColour()
    local c = ns.db.xp.barColour or {}
    return c.r or 0.31, c.g or 0.70, c.b or 1.00
end

local function StandingLabel(standing)
    return _G["FACTION_STANDING_LABEL" .. tostring(standing)] or ("Standing " .. tostring(standing))
end

function ns.XPRepColour(standing)
    local c = FACTION_BAR_COLORS and FACTION_BAR_COLORS[standing]
    if c then return c.r, c.g, c.b end
    return 0.3, 0.7, 0.3
end

local function RepText(s)
    local r = s.rep
    if not r then return Hex(0.5, 0.5, 0.5) .. "no faction|r" end
    local cr, cg, cb = ns.XPRepColour(r.standing)
    local text = StandingLabel(r.standing)
    if (r.max or 0) > 0 then text = text .. (" %d%%"):format(math.floor(r.cur / r.max * 100)) end
    return Hex(cr, cg, cb) .. text .. "|r"
end

local GOLD_ICON = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:1:0|t"
local SILVER_ICON = "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:1:0|t"
local COPPER_ICON = "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:1:0|t"

-- gold, silver, copper with icons; built here when the client has no coin string
local function FullCoins(copper)
    local text = ns.CoinText(copper)
    if text then return text end
    local g, sv, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = Thousands(g) .. GOLD_ICON end
    if sv > 0 or g > 0 then parts[#parts + 1] = sv .. SILVER_ICON end
    parts[#parts + 1] = c .. COPPER_ICON
    return table.concat(parts, " ")
end
-- (ns.RowNotice: Flight.lua - "LvlUp available", "Fly to X, mm:ss", "arrived X")
local BAG_ICON = "|TInterface\\Icons\\INV_Misc_Bag_08:0:0:0:0:64:64:6:58:6:58|t"
local DUR_ICON = "|TInterface\\Icons\\Trade_BlackSmithing:0:0:0:0:64:64:6:58:6:58|t"

---------------------------------------------------------------------------
-- Built-in pieces
---------------------------------------------------------------------------
ns.RegisterXPPiece{ id = "gold", title = "Currency: Money", side = "LEFT", on = true, sample = "123" .. GOLD_ICON, icon = "END",
    tip = "Gold of the character (format: cogwheel).",
    options = {
        OCycle("Show as", { { value = "GOLD", text = "Gold only" }, { value = "FULL", text = "Gold, silver, copper" } },
            XOpt("goldFormat", "GOLD")),
    },
    text = function(_, s)
        if not s.money then return nil end
        if ns.db.xp.goldFormat == "FULL" then return FullCoins(math.floor(s.money)) end
        return Thousands(math.floor(s.money / 10000)) .. GOLD_ICON
    end }
ns.RegisterXPPiece{ id = "bags", title = "Free bag slots", side = "LEFT", on = true, sample = BAG_ICON .. " 12", icon = "START",
    options = {
        OSlider("Yellow at or below (slots)", 0, 30, 1, XOpt("bagWarn", 4)),
        OSlider("Red at or below (slots)", 0, 30, 1, XOpt("bagBad", 0)),
    },
    text = function(_, s)
        if not s.free then return nil end
        local x = ns.db.xp
        local colour = (s.free <= (x.bagBad or 0) and Hex(1, 0.3, 0.3)) or (s.free <= (x.bagWarn or 4) and Hex(1, 0.85, 0.2)) or ""
        return BAG_ICON .. " " .. colour .. s.free .. (colour ~= "" and "|r" or "")
    end }
ns.RegisterXPPiece{ id = "durability", title = "Durability", side = "LEFT", on = true, sample = DUR_ICON .. " 100%", icon = "START",
    tip = "Lowest item or the average (cogwheel).",
    options = {
        OCycle("Show as", { { value = "LOWEST", text = "Lowest item" }, { value = "AVERAGE", text = "Average of all items" } },
            XOpt("durability", "LOWEST")),
        OSlider("Yellow below (%)", 5, 100, 5, XOpt("durWarn", 60)),
        OSlider("Red below (%)", 0, 95, 5, XOpt("durBad", 25)),
    },
    text = function(_, s)
        local pct = (ns.db.xp.durability == "AVERAGE") and s.durAvg or s.durMin
        if pct then return DUR_ICON .. " " .. DurabilityColour(pct) .. pct .. "%|r" end
    end }
ns.RegisterXPPiece{ id = "level", title = "Level", side = "RIGHT", on = true, sample = "L60",
    options = { O("Check", "Show \"L\" in front (L60)", XOpt("levelPrefix", true)) },
    text = function(_, s)
        return Hex(0.75, 0.75, 0.75) .. (ns.db.xp.levelPrefix == false and "" or "L") .. s.level .. "|r"
    end }
ns.RegisterXPPiece{ id = "value", title = "XP / Reputation", side = "RIGHT", on = true, sample = "XP 45.0%",
    tip = "What the bar shows (Bar shows): the XP in percent, or the standing with the watched faction.",
    options = {
        OCycle("Decimals of the %", { { value = 0, text = "XP 45%" }, { value = 1, text = "XP 45.0%" }, { value = 2, text = "XP 45.03%" } },
            XOpt("valueDecimals", 1)),
        O("Color", "Bar colour without class colors", XColour("barColour", 0.31, 0.70, 1.00)),
        OCheck("Highlight when I can level up", "levelUpHint", true,
            "\"LvlUp available\" when turning in the quests that are ready would reach the next level: in the name column (Name cogwheel, \"Show LvlUp available\"), else pulsing in place of the XP."),
        OCheck("Show flights", "flightHint", true,
            "\"Fly to X, mm:ss\" in place of the XP while a character is on a flight path, and \"arrived X\" for 5 seconds after landing. Flight times are learned: the first flight on a route shows no time. Takes turns with \"LvlUp available\" every 5 seconds. Only while \"Show flights\" of the Name column is off (otherwise flights show in the name)."),
        { "Button", "Export flight times", function() ns.ExportFlightTimes() end },
        OCheck("Highlight big XP gains", "xpFlash", true,
            "The XP bar and the XP value light up when a character gets at least 3% of the level's XP at once (e.g. from quest turn-ins)."),
        { "Note", "Class colors and what the bars show (XP or reputation): Basics." },
    },
    text = function(key, s)
        local notice, pulse
        if ns.RowNotice then notice, pulse = ns.RowNotice(key, s) end
        if notice then return notice, pulse end
        local fmt = "%." .. (tonumber(ns.db.xp.valueDecimals) or 1) .. "f%%"
        if ns.db.xp.barMode == "REP" then
            local r = s.rep
            if not r then return Hex(0.5, 0.5, 0.5) .. "no faction|r" end
            local pct = (r.max or 0) > 0 and r.cur / r.max * 100 or 100
            return Hex(ns.XPRepColour(r.standing)) .. "Rep " .. fmt:format(pct) .. "|r"
        end
        if s.isMax or s.max <= 0 then return "XP max" end
        local text = "XP " .. fmt:format(s.cur / s.max * 100)
        if ns.XPGainFlashing and ns.XPGainFlashing(key) then return Hex(1, 0.85, 0.2) .. text .. "|r", true end
        return text
    end }
-- the rested colour (cogwheel of the piece): the bar's shade, and lighter for the text
function ns.XPRestedColour()
    local c = ns.db.xp.restedColour or {}
    return c.r or 0.65, c.g or 0.45, c.b or 1.0, ns.db.xp.restedAlpha or 0.30
end
function ns.XPRestedTextColour()
    local r, g, b = ns.XPRestedColour()
    return 0.35 + r * 0.65, 0.35 + g * 0.65, 0.35 + b * 0.65
end
local function RestedOptions()
    return {
        { "Color", "Colour on the bar",
            function() local r, g, b = ns.XPRestedColour() return { r = r, g = g, b = b } end,
            function(c) ns.db.xp.restedColour = { r = c.r, g = c.g, b = c.b } ns.UpdateXPWindow() end },
        { "Slider", "Opacity on the bar", 0.05, 1, 0.05,
            function() return ns.db.xp.restedAlpha or 0.30 end,
            function(v) ns.db.xp.restedAlpha = v ns.UpdateXPWindow() end, "%.2f" },
        { "Note", "The RXP % text uses a lighter shade of the same colour." },
    }
end

ns.RegisterXPPiece{ id = "rested", title = "Rested XP", side = "RIGHT", on = true, sample = Hex(0.75, 0.6, 1) .. "RXP 35%|r",
    tip = "Rested XP in percent of the current level, e.g. RXP 35%. Also shaded on the bar.",
    options = RestedOptions(),
    text = function(key, s)
        local notice, pulse
        if ns.RowNotice then notice, pulse = ns.RowNotice(key, s) end
        if notice then
            -- in the value's place when that piece is off
            if not ns.XPPieceOn("value") then return notice, pulse end
            return nil
        end
        if ns.db.xp.barMode == "REP" or s.isMax or s.max <= 0 then return nil end
        if s.rested <= 0 then return nil end
        return Hex(ns.XPRestedTextColour()) .. ("RXP %d%%"):format(math.floor(s.rested / s.max * 100 + 0.5)) .. "|r"
    end }
-- Watch a faction (by name) on the reputation bar: the cogwheel's "Watch it on every
-- character". Headers are expanded so a faction under a collapsed one is found too.
function ns.WatchFactionNamed(name)
    if type(name) ~= "string" or name == "" then return false end
    local CR = C_Reputation
    if CR and CR.GetNumFactions and CR.GetFactionDataByIndex and CR.SetWatchedFactionByIndex then
        if CR.ExpandAllFactionHeaders then pcall(CR.ExpandAllFactionHeaders) end
        for i = 1, (tonumber(CR.GetNumFactions()) or 0) do
            local ok, d = pcall(CR.GetFactionDataByIndex, i)
            if ok and type(d) == "table" and d.name == name and (not d.isHeader or d.isHeaderWithRep) then
                return (pcall(CR.SetWatchedFactionByIndex, i))
            end
        end
        return false
    end
    if GetNumFactions and GetFactionInfo and SetWatchedFactionIndex then
        if ExpandAllFactionHeaders then pcall(ExpandAllFactionHeaders) end
        for i = 1, (GetNumFactions() or 0) do
            local n, _, _, _, _, _, _, _, isHeader, _, hasRep = GetFactionInfo(i)
            if n == name and (not isHeader or hasRep) then
                return (pcall(SetWatchedFactionIndex, i))
            end
        end
    end
    return false
end

-- this character's watched faction on every team character
function ns.WatchFactionOnTeam()
    local r = ns.WatchedFaction and ns.WatchedFaction()
    if not r or not r.name then
        ns.Print("Watch a faction on the reputation bar first (Reputation tab: \"Show as Experience Bar\").")
        return
    end
    ns.SendToTeam("REPW:" .. r.name, true, "ALERT")
    ns.Print("Asked the team to watch %s.", r.name)
end
ns.Listen("TEAM_MESSAGE", function(key, sender, text)
    local name = text:match("^REPW:(.+)$")
    if not name then return end
    if ns.WatchFactionNamed(name) then
        C_Timer.After(0.5, function() if ns.BroadcastXP then ns.BroadcastXP(true) end end)
    else
        ns.Print("%s asked to watch %s, but this character doesn't know that faction.", ns.FullDisplay(key), name)
    end
end)

ns.RegisterXPPiece{ id = "rep", title = "Reputation", side = "RIGHT", on = false, sample = "Friendly 40%",
    tip = "Standing with the watched faction, whatever the bar shows.",
    options = {
        { "Button", "Watch my faction on every character", function() ns.WatchFactionOnTeam() end },
        { "Note", "Every team character then shows the faction this character watches on its reputation bar, so this column (and \"Bars show: Reputation\") compares the same faction." },
    },
    text = function(_, s) return RepText(s) end }
ns.RegisterXPPiece{ id = "layer", title = "Layer", side = "RIGHT", on = false, sample = "#3",
    options = { O("Check", "Orange when not on your layer", XOpt("layerMark", false)) },
    text = function(_, s)
        if not s.layer then return nil end
        local me = ns.status[ns.PlayerFull() or ""]
        if ns.db.xp.layerMark and me and me.layer and me.layer ~= s.layer then
            return Hex(1, 0.6, 0.2) .. "#" .. s.layer .. "|r"
        end
        return Hex(0.7, 0.7, 0.7) .. "#" .. s.layer .. "|r"
    end }

---------------------------------------------------------------------------
-- Forever currencies (character sheet > Currency), found by name in the
-- currency list: "mf" Merchant's Favor, "ur" Undermine Real. This character's
-- amounts are read on CURRENCY_DISPLAY_UPDATE and sent with the heartbeat
-- ("mf=<n>,ur=<n>"); team members' come from theirs.
---------------------------------------------------------------------------
local CURRENCIES = {
    mf = { words = { "merchant", "favo" } },
    ur = { words = { "undermine", "real" } },
}
local ownCurrency = {}   -- [key] = { qty, icon, name }

local function Plain(v) if v == nil or ns.IsSecret(v) then return nil end return v end
local function Norm(name)
    name = Plain(name)
    if type(name) ~= "string" then return "" end
    return (name:lower():gsub("[^%a]", ""))
end
local function Which(name)
    local n = Norm(name)
    if n == "" then return nil end
    for key, c in pairs(CURRENCIES) do
        local all = true
        for _, w in ipairs(c.words) do if not n:find(w, 1, true) then all = false break end end
        if all then return key end
    end
end
local function ListSize()
    local CI = C_CurrencyInfo
    local fn = (CI and CI.GetCurrencyListSize) or GetCurrencyListSize
    if not fn then return 0 end
    local ok, n = pcall(fn)
    return ok and tonumber(Plain(n)) or 0
end
-- name, isHeader, quantity, icon, expanded
local function ListEntry(i)
    local CI = C_CurrencyInfo
    if CI and CI.GetCurrencyListInfo then
        local ok, d = pcall(CI.GetCurrencyListInfo, i)
        if ok and type(d) == "table" then
            return Plain(d.name), Plain(d.isHeader), Plain(d.quantity), Plain(d.iconFileID), Plain(d.isHeaderExpanded)
        end
    elseif GetCurrencyListInfo then
        local ok, name, isHeader, isExpanded, _, _, count, icon = pcall(GetCurrencyListInfo, i)
        if ok then return Plain(name), Plain(isHeader), Plain(count), Plain(icon), Plain(isExpanded) end
    end
end
local function Expand(i)
    local CI = C_CurrencyInfo
    if CI and CI.ExpandCurrencyList then pcall(CI.ExpandCurrencyList, i, true)
    elseif ExpandCurrencyList then pcall(ExpandCurrencyList, i, 1) end
end

local function ScanCurrencies()
    local found, expanded = {}, false
    local n = ListSize()
    local i = 1
    while i <= n and i < 500 do
        local name, isHeader, qty, icon, open = ListEntry(i)
        if isHeader then
            -- a collapsed header hides its currencies from the list: opened once
            if open == false and not expanded then Expand(i) expanded = true n = ListSize() end
        else
            local key = Which(name)
            if key then found[key] = { qty = tonumber(qty) or 0, icon = icon, name = name } end
        end
        i = i + 1
    end
    local changed = false
    for key in pairs(CURRENCIES) do
        local old, new = ownCurrency[key], found[key]
        if (old and old.qty) ~= (new and new.qty) then changed = true end
        ownCurrency[key] = new
    end
    if changed and ns.ready and ns.UpdateXPWindow then ns.UpdateXPWindow() end
end
ns.On("CURRENCY_DISPLAY_UPDATE", function() ScanCurrencies() end)
ns.OnLogin(function() C_Timer.After(2, ScanCurrencies) end)
for key in pairs(CURRENCIES) do
    ns.CoreHeartbeat(key, function() local c = ownCurrency[key] return c and tostring(c.qty) or nil end)
end

-- amount of a currency ("mf" / "ur") of a member, or nil when not known
function ns.CurrencyOf(key, s, which)
    if ns.IsSelf(key) then local c = ownCurrency[which] return c and c.qty end
    local v = s and s.ext and s.ext[which]
    return tonumber(v)
end
-- the game's name of a currency (when this character has it), else the given one
function ns.CurrencyName(which, default)
    local c = ownCurrency[which]
    return c and c.name or default
end
local function CurrencyIcon(which)
    local c = ownCurrency[which]
    if not c or not c.icon then return "" end
    return "|T" .. c.icon .. ":0:0:0:0:64:64:6:58:6:58|t"
end

local function CurrencyPiece(id, which, title)
    ns.RegisterXPPiece{ id = id, title = title, side = "LEFT", on = false, sample = "123", icon = "END",
        tip = "Amount of this currency (character sheet: Currency). Needs MMT 1.2.34 or newer on teammates.",
        text = function(key, s)
            local n = ns.CurrencyOf(key, s, which)
            if not n then return nil end
            local icon = CurrencyIcon(which)
            return Thousands(n) .. (icon ~= "" and (" " .. icon) or "")
        end }
end
CurrencyPiece("mfavor", "mf", "Currency: Merchants Favor")
CurrencyPiece("ureal", "ur", "Currency: Undermine Real")

---------------------------------------------------------------------------
-- Info Cycling: the columns picked in its cogwheel, one after another for
-- ns.XPCycleTime() seconds each (cogwheel, 3 by default), fading over (XPWindow.lua). A picked column is
-- left out of the row while Info Cycling is on.
---------------------------------------------------------------------------
function ns.XPCycleTime()
    local t = tonumber(ns.db and ns.db.xp.cycleTime) or 3
    return math.max(1, math.min(15, t))
end
local CYCLE_DEFAULT = { value = true, questxp = true, rested = true, ureal = true }

function ns.XPCycleSet()
    local x = ns.db.xp
    if type(x.cycle) ~= "table" then
        x.cycle = {}
        for k, v in pairs(CYCLE_DEFAULT) do x.cycle[k] = v end
    end
    return x.cycle
end

-- shown in Info Cycling instead of its own column
function ns.XPPieceCycled(id)
    if id == "name" or id == "cycle" or not ns.xpPieces[id] then return false end
    return ns.XPCycleSet()[id] and ns.XPPieceOn("cycle") or false
end

ns.RegisterXPPiece{ id = "cycle", title = "Info Cycling", side = "RIGHT", on = true, sample = "Info Cycling",
    tip = "Shows the columns picked in its cogwheel one after another, each for a few seconds (3 by default, cogwheel), fading over to the next. A picked column isn't shown on its own while Info Cycling is on.",
    options = function()
        local list = {
            OSlider("Seconds per value", 1, 15, 1, XOpt("cycleTime", 3)),
            { "Note", "Columns shown one after another:" },
        }
        for _, id in ipairs(ns.xpPieceIds) do
            local d = ns.xpPieces[id]
            if d and id ~= "name" and id ~= "cycle" then
                list[#list + 1] = { "Check", d.title,
                    function() return ns.XPCycleSet()[id] and true or false end,
                    function(v)
                        ns.XPCycleSet()[id] = v and true or false
                        if ns.UpdateXPWindow then ns.UpdateXPWindow() end
                        if ns.RefreshXPPieceList then ns.RefreshXPPieceList() end
                    end }
            end
        end
        return list
    end,
    text = function() return nil end }   -- filled by XPRowPieces

-- the cycled pieces with a value on at least one of the given rows, in order;
-- XPWindow.lua picks the one of the moment: ns.xpCycleNow
function ns.XPCycleActive(keys, statusOf)
    local out = {}
    if not ns.XPPieceOn("cycle") then return out end
    for _, e in ipairs(ns.XPPieceOrder()) do
        local d = ns.xpPieces[e.id]
        if d and ns.XPPieceCycled(e.id) then
            local hide = false
            if d.hidden then local ok, h = pcall(d.hidden) hide = ok and h end
            if not hide then
                for _, key in ipairs(keys) do
                    local s = statusOf(key)
                    if s and not s.noData then
                        local ok, text = pcall(d.text, key, s)
                        if ok and text and text ~= "" then out[#out + 1] = e.id break end
                    end
                end
            end
        end
    end
    return out
end

-- the name: placed and filled by XPWindow.lua (crown, "(no follow)", Layer Hop)
ns.RegisterXPPiece{ id = "name", title = "Name", side = "RIGHT", on = true, fixed = true, sample = "Name",
    tip = "The character's name (with the leader crown and notes like \"no follow\"). Always shown; it takes the free space with the layout \"Name takes the free space\".",
    options = {
        OCheck("Show flights", "flightName", true,
            "While a character is on a flight path, \"Fly to X, mm:ss\" (and \"arrived X\" for 5 seconds after landing) and the name take turns (as long as each Info Cycling value, 3 seconds by default). Flights then show only in the name column."),
        OCheck("Show \"LvlUp available\"", "levelUpName", true,
            "When turning in the quests that are ready would reach the next level, \"LvlUp available\" and the name take turns (as long as each Info Cycling value). It then shows only in the name column. Needs \"Highlight when I can level up\" (XP / Reputation) on."),
    },
    text = function() return nil end }

---------------------------------------------------------------------------
-- The saved order
---------------------------------------------------------------------------
-- the default order, left to right
local DEFAULT_ORDER = { "durability", "bags", "gold", "name", "level", "cycle", "value", "rested", "rep", "pet", "mail", "layer" }
-- old switch of a built-in piece (kept in step for clients without pieces)
local SWITCH = { gold = "showGold", bags = "showBags", durability = "showDurability", level = "showLevel", rested = "showRested" }

local function Entry(id)
    local d = ns.xpPieces[id]
    local on = d.on and true or false
    local x = ns.db.xp
    if SWITCH[id] and x[SWITCH[id]] ~= nil then on = x[SWITCH[id]] and true or false end
    return { id = id, on = on }
end

function ns.XPPieceOrder()
    local x = ns.db.xp
    if type(x.pieces) ~= "table" then
        x.pieces = {}
        for _, id in ipairs(DEFAULT_ORDER) do
            if ns.xpPieces[id] then x.pieces[#x.pieces + 1] = Entry(id) end
        end
    end
    -- MMT 0.9.47: one order with the name; older lists had sides (left of the bar / on it)
    local hasName = false
    for _, p in ipairs(x.pieces) do if p.id == "name" then hasName = true end end
    if not hasName then
        local left, right = {}, {}
        for _, p in ipairs(x.pieces) do
            if p.side == "LEFT" then left[#left + 1] = p else right[#right + 1] = p end
        end
        -- the old default left order (gold, bags, durability) becomes the new one
        if #left == 3 and left[1].id == "gold" and left[2].id == "bags" and left[3].id == "durability" then
            left = { left[3], left[2], left[1] }
        end
        local list = {}
        for _, p in ipairs(left) do list[#list + 1] = p end
        list[#list + 1] = { id = "name", on = true }
        for _, p in ipairs(right) do list[#list + 1] = p end
        for _, p in ipairs(list) do p.side = nil end
        x.pieces = list
    end
    -- pieces registered since (new built-ins, modules): "LEFT" ones before the name, others at the end
    local have = {}
    for _, p in ipairs(x.pieces) do have[p.id] = true end
    for _, id in ipairs(ns.xpPieceIds) do
        if not have[id] then
            local e = Entry(id)
            local at = #x.pieces + 1
            local before = ns.xpPieces[id].before or (ns.xpPieces[id].side == "LEFT" and "name") or nil
            if before then
                for k, p in ipairs(x.pieces) do if p.id == before then at = k end end
            end
            table.insert(x.pieces, at, e)
        end
    end
    -- MMT 1.2.35: Info Cycling right after Level (once)
    if not x.cycleMoved then
        x.cycleMoved = true
        local ci, li
        for k, p in ipairs(x.pieces) do
            if p.id == "cycle" then ci = k elseif p.id == "level" then li = k end
        end
        if ci and li and ci ~= li + 1 then
            local p = table.remove(x.pieces, ci)
            if ci < li then li = li - 1 end
            table.insert(x.pieces, li + 1, p)
        end
    end
    return x.pieces
end

-- back to the default order (pieces keep their on / off)
function ns.ResetXPPieceOrder()
    local on = {}
    for _, p in ipairs(ns.XPPieceOrder()) do on[p.id] = p.on end
    ns.db.xp.pieces = nil
    for _, p in ipairs(ns.XPPieceOrder()) do if on[p.id] ~= nil then p.on = on[p.id] end end
    ns.UpdateXPWindow()
end

local function Find(id)
    for i, p in ipairs(ns.XPPieceOrder()) do if p.id == id then return p, i end end
end

function ns.XPPieceOn(id)
    local p = Find(id)
    return p and p.on and ns.xpPieces[id] ~= nil or false
end

function ns.SetXPPiece(id, on)
    local p = Find(id)
    if not p then return end
    if ns.xpPieces[id] and ns.xpPieces[id].fixed then on = true end
    if on ~= nil then p.on = on and true or false end
    if SWITCH[id] then ns.db.xp[SWITCH[id]] = p.on end
    ns.UpdateXPWindow()
end

-- moves a piece before another one (nil: to the end); the side argument of
-- older callers is ignored: MoveXPPiece(id, side, beforeId)
function ns.MoveXPPiece(id, _, beforeId)
    local list = ns.XPPieceOrder()
    local p, i = Find(id)
    if not p or beforeId == id then return end
    table.remove(list, i)
    local at
    if beforeId then
        for j, q in ipairs(list) do if q.id == beforeId then at = j end end
    end
    table.insert(list, at or (#list + 1), p)
    ns.UpdateXPWindow()
end

-- the bar shades of a row (pieces with bar = fn, switched on), in piece order:
-- { { def, xp, r, g, b, a }, ... }, only those with XP > 0
function ns.XPBarPieces(key, s)
    local out = {}
    for _, p in ipairs(ns.XPPieceOrder()) do
        local d = p.on and ns.xpPieces[p.id]
        if d and d.bar then
            local ok, xp = pcall(d.bar, key, s)
            xp = ok and tonumber(xp) or 0
            if xp > 0 then
                local r, g, b, a = 1, 0.75, 0.2, 0.5
                if d.barColour then
                    local ok2, r2, g2, b2, a2 = pcall(d.barColour)
                    if ok2 and r2 then r, g, b, a = r2, g2, b2, a2 or a end
                end
                out[#out + 1] = { def = d, xp = xp, r = r, g = g, b = b, a = a }
            end
        end
    end
    return out
end

-- the shown pieces of a row, in order: { { id, def, text }, ... }; the name comes
-- with text = nil (XPWindow.lua fills it); arranging also lists pieces with nothing
-- to show (their sample)
function ns.XPRowPieces(key, s, arranging)
    local out = {}
    for _, p in ipairs(ns.XPPieceOrder()) do
        local d = (p.on or (ns.xpPieces[p.id] and ns.xpPieces[p.id].fixed)) and ns.xpPieces[p.id]
        if d and d.hidden and not arranging then
            local ok, hide = pcall(d.hidden)
            if ok and hide then d = nil end
        end
        if d then
            if p.id == "name" then
                out[#out + 1] = { id = "name", def = d, name = true }
            elseif ns.XPPieceCycled(p.id) then
                -- shown by Info Cycling
            elseif p.id == "cycle" and not arranging then
                -- the cycled piece of the moment; alts: all its values (the column keeps its width)
                local alts, text, pulse = {}, nil, nil
                for _, id in ipairs(ns.xpCycleIds or {}) do
                    local cd = ns.xpPieces[id]
                    local ok, t, pl = pcall(cd.text, key, s)
                    if ok and t and t ~= "" then
                        alts[#alts + 1] = t
                        if id == ns.xpCycleNow then text, pulse = t, pl end
                    end
                end
                if #alts > 0 then
                    out[#out + 1] = { id = "cycle", def = d, text = text or "", alts = alts,
                        pulse = pulse or nil, fade = #(ns.xpCycleIds or {}) > 1 }
                end
            else
                local ok, text, pulse = pcall(d.text, key, s)
                if not ok or text == "" then text, pulse = nil, nil end
                if not text and arranging then text = Hex(0.5, 0.5, 0.5) .. (d.sample or d.title) .. "|r" end
                if text then out[#out + 1] = { id = p.id, def = d, text = text, pulse = pulse and not arranging or nil } end
            end
        end
    end
    return out
end
