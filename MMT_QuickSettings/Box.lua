-- MMT Quick Settings: the box on screen.
-- One button per toggle: "Follow Train". Shift + drag moves the box (as the
-- Quest Tracker), Shift-right-click opens the settings. Plain frames, no secure buttons, so it
-- may show and hide in combat; the buttons are only greyed out there.

local _, mod = ...
local MMT = MMT
local M = mod.M

local BUTTON_W, BUTTON_H, PAD, GAP = 120, 22, 4, 3
local GOLD, GREY = { 1, 0.82, 0 }, "|cff9aa3ae"

local box = CreateFrame("Frame", "MMTQuickSettingsFrame", UIParent)
box:SetFrameStrata("MEDIUM")
box:SetClampedToScreen(true)
box:SetMovable(true)
box:Hide()
local bg = box:CreateTexture(nil, "BACKGROUND")
bg:SetAllPoints()
bg:SetColorTexture(0, 0, 0, 0.62)

local function Place()
    local p = M.db.point or M.defaults.point
    box:ClearAllPoints()
    box:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    box:SetScale(M.db.scale or 1)
end
mod.ApplyPosition = Place

-- Moving as the Quest Tracker: Shift + drag (unless locked), on the box or a button.
-- Shift-right-click: the settings page.
box:EnableMouse(true)
box:RegisterForDrag("LeftButton")
local moving = false
local function StartMove()
    if M.db.locked or not IsShiftKeyDown() then return end
    moving = true
    box:StartMoving()
end
local function StopMove()
    if not moving then return end
    moving = false
    box:StopMovingOrSizing()
    local point, _, relPoint, x, y = box:GetPoint()
    M.db.point = { point, relPoint, math.floor(x + 0.5), math.floor(y + 0.5) }
end
box:SetScript("OnDragStart", StartMove)
box:SetScript("OnDragStop", StopMove)
box:SetScript("OnMouseUp", function(_, button)
    if button == "RightButton" and IsShiftKeyDown() then MMT.ToggleConfig("mod:QuickSettings") end
end)

local buttons = {}

local function Label(t)
    local m = mod.ModeOf(t)
    return GREY .. t.label .. "|r " .. (m and m.text or "?")
end

local function ShowTip(button, t)
    GameTooltip:SetOwner(button, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(t.title or t.label)
    local current = t.get()
    for _, m in ipairs(type(t.modes) == "function" and t.modes() or t.modes) do
        local on = m.value == current
        local r, g, b = 1, 1, 1
        if on then r, g, b = GOLD[1], GOLD[2], GOLD[3] end
        GameTooltip:AddDoubleLine((on and "> " or "   ") .. m.text, m.tip or "", r, g, b, 0.62, 0.62, 0.62)
    end
    GameTooltip:AddLine("Left-click: next. Right-click: back. Sent to the team.", 0.62, 0.62, 0.62, true)
    GameTooltip:AddLine(M.db.locked and "Shift-right-click for settings" or "Shift-drag to move, Shift-right-click for settings", 0.5, 0.5, 0.5, true)
    if InCombatLockdown() then GameTooltip:AddLine("Not in combat.", 1, 0.38, 0.38) end
    GameTooltip:Show()
end

local function MakeButton(i)
    local b = CreateFrame("Button", nil, box)
    b:SetSize(BUTTON_W, BUTTON_H)
    b:SetPoint("LEFT", box, "LEFT", PAD + (i - 1) * (BUTTON_W + GAP), 0)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnDragStart", StartMove)
    b:SetScript("OnDragStop", StopMove)
    local fill = b:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    fill:SetColorTexture(1, 1, 1, 0.06)
    b:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight2", "ADD")
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.text:SetPoint("LEFT", 6, 0)
    b.text:SetPoint("RIGHT", -4, 0)
    b.text:SetJustifyH("LEFT")
    b:SetScript("OnClick", function(self, mouse)
        if IsShiftKeyDown() then   -- Shift: moving or settings, never a step
            if mouse == "RightButton" then MMT.ToggleConfig("mod:QuickSettings") end
            return
        end
        mod.Step(self.toggle, mouse == "RightButton" and -1 or 1)
        if GameTooltip:GetOwner() == self then ShowTip(self, self.toggle) end
    end)
    b:SetScript("OnEnter", function(self) ShowTip(self, self.toggle) end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

-- the toggles switched on in the settings (M.db.hidden[id] = true: off)
function mod.IsToggleOn(t)
    return not (M.db and M.db.hidden and M.db.hidden[t.id])
end

function mod.SetToggleOn(t, on)
    M.db.hidden = M.db.hidden or {}
    M.db.hidden[t.id] = (not on) or nil
    mod.Rebuild()
end

local shownCount = 0

-- buttons for every toggle that is on (again when a module adds one or one is switched)
function mod.Rebuild()
    shownCount = 0
    for _, t in ipairs(mod.toggles) do
        if mod.IsToggleOn(t) then
            shownCount = shownCount + 1
            local b = buttons[shownCount] or MakeButton(shownCount)
            buttons[shownCount] = b
            b.toggle = t
            b:Show()
        end
    end
    for i = shownCount + 1, #buttons do buttons[i]:Hide() end
    box:SetSize(PAD + math.max(shownCount, 1) * (BUTTON_W + GAP) - GAP + PAD, BUTTON_H + 2 * PAD)
    mod.Refresh()
end

-- on this client? leaderOnly: only on the FTL leader (or while nobody leads)
local function ShownHere()
    if not (M.enabled and M.db.shown) or shownCount == 0 then return false end
    if not M.db.leaderOnly then return true end
    local leader = MMT.FTLLeader and MMT.FTLLeader()
    return not leader or MMT.IsSelf(leader)
end

function mod.Refresh()
    if not M.db then return end
    local inCombat = InCombatLockdown()
    for i = 1, shownCount do
        local b = buttons[i]
        if b then
            b.text:SetText(Label(b.toggle))
            b:SetEnabled(not inCombat)
            b.text:SetAlpha(inCombat and 0.45 or 1)
        end
    end
    box:SetShown(ShownHere())
end

function mod.ResetPosition()
    M.db.point = { unpack(M.defaults.point) }
    Place()
end

M.OnEnable = function()
    Place()
    mod.Rebuild()
end
M.OnDisable = function() box:Hide() end
M.OnProfileChanged = function() Place() mod.Rebuild() end
M.OnSyncReceived = function() Place() mod.Rebuild() end

M:Listen("FTL_LEADER", function() mod.Refresh() end)
M:Listen("PROFILE_CHANGED", function() mod.Refresh() end)
M:Listen("LOGIN", function() mod.Refresh() end)
M:On("PLAYER_REGEN_DISABLED", function() mod.Refresh() end)
M:On("PLAYER_REGEN_ENABLED", function() mod.Refresh() end)
