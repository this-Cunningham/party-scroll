local MODS = { plain = "", shift = "SHIFT-", ctrl = "CTRL-", alt = "ALT-" }
local MOD_ORDER = { "plain", "shift", "ctrl", "alt" }
local GROUP_ORDER = { "off", "plain", "shift", "ctrl", "alt" }
local MOD_LABELS = {
    off = "Off",
    plain = "Mouse wheel",
    shift = "Shift + mouse wheel",
    ctrl = "Ctrl + mouse wheel",
    alt = "Alt + mouse wheel",
}
local MAX_GROUPS, GROUP_SIZE = 8, 5
local SLOTS = 10 -- slots written per group: a raid group fills 5, the main tank list up to 10
local STYLE_ORDER = { "solid", "glow", "pulse" }
local STYLE_LABELS = { solid = "Solid line", glow = "Soft glow", pulse = "Pulsing glow" }

local button = CreateFrame("Button", "PartyScrollButton", UIParent, "SecureActionButtonTemplate,SecureHandlerBaseTemplate")
button:RegisterForClicks("AnyDown", "AnyUp")
button:SetAttribute("type", "target")

-- Runs before the target action, in combat too. One wheel notch may arrive as a press, a release,
-- or both: step once per notch, and make the action fire on whichever arrived.
-- The snippet cannot tell which member is targeted, only whether the target is in the group.
-- Clicks "up"/"down" step through the members of the current group; "gup"/"gdown" step to
-- another raid group, keeping the slot (or the nearest filled one).
SecureHandlerWrapScript(button, "OnClick", button, [[
    local step = true
    if down then
        self:SetAttribute("ps-sawdown", true)
    elseif self:GetAttribute("ps-sawdown") then
        self:SetAttribute("ps-sawdown", nil)
        step = false
    end
    self:SetAttribute("useOnKeyDown", down and true or false)
    if not step then return end

    local dir = (button == "up" or button == "gup") and -1 or 1
    local gcount = self:GetAttribute("ps-gcount") or 0
    local gpos = self:GetAttribute("ps-gpos") or 1
    local pos = self:GetAttribute("ps-pos") or 0
    local unit

    -- A target outside the group (or none) forgets the slot, as out of combat. The group check
    -- is false for yourself, so on your own slot a target you can assist is taken to be you.
    if not (UnitPlayerOrPetInParty("target") or UnitPlayerOrPetInRaid("target")) then
        if not (self:GetAttribute("ps-self") == gpos .. "-" .. pos and PlayerCanAssist("target")) then
            pos = 0
        end
    end

    if button == "gup" or button == "gdown" then
        local wrap = self:GetAttribute("ps-gwrap")
        local g = gpos
        for i = 1, gcount do
            g = g + dir
            if g < 1 or g > gcount then
                if not wrap then break end
                g = dir > 0 and 1 or gcount
            end
            local n = self:GetAttribute("ps-n" .. g) or 0
            local want = pos
            if want < 1 then want = 1 end
            if want > n then want = n end
            for d = 0, 4 do
                for s = -1, 1, 2 do
                    local p = want + s * d
                    if not unit and p >= 1 and p <= n then
                        local u = self:GetAttribute("ps-u" .. g .. "-" .. p)
                        if u and UnitExists(u) then
                            unit = u
                            pos = p
                        end
                    end
                end
                if unit then break end
            end
            if unit then
                gpos = g
                break
            end
        end
    else
        local wrap = self:GetAttribute("ps-wrap")
        local n = self:GetAttribute("ps-n" .. gpos) or 0
        if pos == 0 and dir < 0 then pos = n + 1 end
        for i = 1, n do
            pos = pos + dir
            if pos < 1 or pos > n then
                if not wrap then break end
                pos = dir > 0 and 1 or n
            end
            local u = self:GetAttribute("ps-u" .. gpos .. "-" .. pos)
            if u and UnitExists(u) then
                unit = u
                break
            end
        end
    end

    if unit then
        self:SetAttribute("ps-gpos", gpos)
        self:SetAttribute("ps-pos", pos)
    end
    self:SetAttribute("unit", unit)
]])

local groups = {}
local pending = false
local wasRaid = false

-- Party members top to bottom as the raid-style party frames show them (so the Edit Mode sort,
-- by role or otherwise, is followed); group order when those frames are not in use.
local function readParty()
    local list, seen = {}, {}
    local function add(unit)
        if unit and not seen[unit] and UnitExists(unit) then
            seen[unit] = true
            list[#list + 1] = unit
        end
    end
    local party = CompactPartyFrame
    if party and party:IsShown() and party.memberUnitFrames then
        for _, frame in ipairs(party.memberUnitFrames) do
            if frame:IsShown() then add(frame.unit) end
        end
    end
    if #list == 0 then
        add("player")
        for i = 1, 4 do add("party" .. i) end
    end
    return list
end

-- Raid groups in number order, empty ones left out; members in raid order, as the raid group
-- frames fill them.
local function readRaid()
    local bySubgroup = {}
    for i = 1, GetNumGroupMembers() do
        local name, _, subgroup = GetRaidRosterInfo(i)
        if name and subgroup then
            local list = bySubgroup[subgroup] or {}
            bySubgroup[subgroup] = list
            if #list < GROUP_SIZE then list[#list + 1] = "raid" .. i end
        end
    end
    local list = {}
    for g = 1, MAX_GROUPS do
        if bySubgroup[g] then list[#list + 1] = bySubgroup[g] end
    end
    return list
end

local active = false
local tankActive = false -- tank focus is on and the raid has a main tank

-- A colour each for the arrow (`color`) and the outline (`outlineColor`): the saved one, else
-- the game's gamepad cursor colour.
local tinted = { color = {}, outlineColor = {} }
local function markColor(key)
    local color = PartyScrollDB and PartyScrollDB[key]
    if color then return color.r, color.g, color.b end
    local game = GAMEPAD_SMARTNAV_CURSOR_COLOR
    if game and game.GetRGB then return game:GetRGB() end
    return 1, 0.82, 0
end
local function applyColor()
    for key, list in pairs(tinted) do
        local r, g, b = markColor(key)
        for _, paint in ipairs(list) do paint(r, g, b) end
    end
end

-- The marks: an arrow against the left edge of a frame and an outline around it. Plain frames
-- (not protected, so they can move in combat). One set follows the group frame that shows the
-- current target; a second set sits on the sample frame in the options panel.
-- The arrow is the game's own gamepad navigation cursor (SmartNavigationPointerTemplate), swaying
-- as it does there; two drawn lines where that art is missing. The outline is a solid border and
-- a glow of fading rings, each ring's top and bottom strips running the full width so the
-- corners are filled (no art file).
local ARROW_ATLAS = "gamepad-largecursor-white"
local arrowInfo = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(ARROW_ATLAS)
local arrowAspect = arrowInfo and arrowInfo.height > 0 and arrowInfo.width / arrowInfo.height
local BORDER, GLOW_RINGS = 2, 10

local function createMarks(parent, strata, level)
    local marks = { lines = {} }

    local arrow = CreateFrame("Frame", nil, parent)
    if strata then arrow:SetFrameStrata(strata) end
    if level then arrow:SetFrameLevel(level) end
    arrow:Hide()
    marks.arrow = arrow
    if arrowAspect then
        local art = arrow:CreateTexture(nil, "OVERLAY")
        art:SetAtlas(ARROW_ATLAS)
        art:SetAllPoints()
        tinted.color[#tinted.color + 1] = function(r, g, b) art:SetVertexColor(r, g, b) end
        local sway = art:CreateAnimationGroup()
        sway:SetLooping("REPEAT")
        for order, offset in ipairs({ 4, -4 }) do
            local move = sway:CreateAnimation("Translation")
            move:SetOffset(offset, 0)
            move:SetDuration(1)
            move:SetOrder(order)
            move:SetSmoothing("IN_OUT")
        end
        marks.sway = sway
    else
        for _, spec in ipairs({ { 0, 0, 0, 0.30, 1 }, { 1, 0.82, 0, 0.16, 2 } }) do
            for _, corner in ipairs({ "TOPLEFT", "BOTTOMLEFT" }) do
                local line = arrow:CreateLine(nil, "OVERLAY", nil, spec[5])
                line:SetColorTexture(spec[1], spec[2], spec[3], 1)
                line.corner, line.weight = corner, spec[4]
                if spec[5] == 2 then
                    tinted.color[#tinted.color + 1] = function(r, g, b) line:SetColorTexture(r, g, b, 1) end
                end
                marks.lines[#marks.lines + 1] = line
            end
        end
    end

    local outline = CreateFrame("Frame", nil, parent)
    if strata then outline:SetFrameStrata(strata) end
    if level then outline:SetFrameLevel(level) end
    outline:Hide()
    marks.outline = outline

    local glow = CreateFrame("Frame", nil, outline)
    glow:SetAllPoints()
    marks.glow = glow
    local solid = CreateFrame("Frame", nil, outline)
    solid:SetAllPoints()
    solid:SetFrameLevel(glow:GetFrameLevel() + 1)

    local function strip(owner, alpha, blend, point, relPoint, x, y, point2, relPoint2, x2, y2)
        local tex = owner:CreateTexture(nil, "OVERLAY")
        if blend then tex:SetBlendMode(blend) end
        tex:SetPoint(point, owner, relPoint, x, y)
        tex:SetPoint(point2, owner, relPoint2, x2, y2)
        tinted.outlineColor[#tinted.outlineColor + 1] = function(r, g, b) tex:SetColorTexture(r, g, b, alpha) end
    end
    local function ring(owner, alpha, blend, inner, outer)
        strip(owner, alpha, blend, "BOTTOMLEFT", "TOPLEFT", -outer, inner, "TOPRIGHT", "TOPRIGHT", outer, outer)
        strip(owner, alpha, blend, "TOPLEFT", "BOTTOMLEFT", -outer, -inner, "BOTTOMRIGHT", "BOTTOMRIGHT", outer, -outer)
        strip(owner, alpha, blend, "TOPRIGHT", "TOPLEFT", -inner, inner, "BOTTOMLEFT", "BOTTOMLEFT", -outer, -inner)
        strip(owner, alpha, blend, "TOPLEFT", "TOPRIGHT", inner, inner, "BOTTOMRIGHT", "BOTTOMRIGHT", outer, -inner)
    end
    ring(solid, 1, nil, 0, BORDER)
    for i = 1, GLOW_RINGS do
        ring(glow, 0.85 * (1 - (i - 1) / GLOW_RINGS) ^ 2, "ADD", i - 1, i)
    end

    local pulse = glow:CreateAnimationGroup()
    pulse:SetLooping("BOUNCE")
    local fade = pulse:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(0.25)
    fade:SetDuration(0.6)
    marks.pulse = pulse
    return marks
end

-- Puts a set of marks on a frame as the settings say; no frame hides them.
local function placeMarks(marks, frame, scale)
    local db = PartyScrollDB
    local arrow, outline, pulse = marks.arrow, marks.outline, marks.pulse

    if frame and db.arrow then
        local height = math.min(frame:GetHeight(), 40)
        local width = height * (arrowAspect or 0.5)
        local pad = arrowAspect and 0 or height * 0.18
        arrow:SetScale(scale)
        arrow:SetSize(width, height)
        for _, line in ipairs(marks.lines) do
            line:SetThickness(height * line.weight)
            line:SetStartPoint(line.corner, arrow, pad, line.corner == "TOPLEFT" and -pad or pad)
            line:SetEndPoint("RIGHT", arrow, -pad, 0)
        end
        arrow:ClearAllPoints()
        -- Outside the frame's left edge; inside it when the frame sits against the screen edge.
        if (frame:GetLeft() or 0) < width then
            arrow:SetPoint("LEFT", frame, "LEFT", 0, 0)
        else
            arrow:SetPoint("RIGHT", frame, "LEFT", pad, 0)
        end
        arrow:Show()
        if marks.sway and not marks.sway:IsPlaying() then marks.sway:Play() end
    else
        arrow:Hide()
    end

    if frame and db.outline then
        outline:SetScale(scale)
        outline:ClearAllPoints()
        outline:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
        outline:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
        marks.glow:SetShown(db.outlineStyle ~= "solid")
        outline:Show()
        if db.outlineStyle == "pulse" then
            if not pulse:IsPlaying() then pulse:Play() end
        else
            pulse:Stop()
            marks.glow:SetAlpha(1)
        end
    else
        pulse:Stop()
        outline:Hide()
    end
end

local targetMarks = createMarks(UIParent, "HIGH")
local preview

local function showsTarget(frame)
    return frame and frame.unit and frame:IsVisible() and UnitIsUnit(frame.unit, "target")
end

-- The raid container's own frames (CompactRaidFrame<n>): raid members when groups are not kept
-- together ("raid"), the Main Tank and Main Assist frames ("flagged"), and the small frames for
-- their targets ("target"), which are never marked. The wanted kind wins over any other.
local function containerFrame(wanted)
    local i, other = 1, nil
    while true do
        local frame = _G["CompactRaidFrame" .. i]
        if not frame then return other end
        if frame.frameType ~= "target" and showsTarget(frame) then
            if frame.frameType == wanted then return frame end
            other = other or frame
        end
        i = i + 1
    end
end

local function targetFrame()
    if not UnitExists("target") then return end
    if tankActive then
        local frame = containerFrame("flagged")
        if frame and frame.frameType == "flagged" then return frame end
    end
    local party = CompactPartyFrame
    if party and party.memberUnitFrames then
        for _, frame in ipairs(party.memberUnitFrames) do
            if showsTarget(frame) then return frame end
        end
    end
    for g = 1, MAX_GROUPS do
        for i = 1, GROUP_SIZE do
            local frame = _G["CompactRaidGroup" .. g .. "Member" .. i]
            if showsTarget(frame) then return frame end
        end
    end
    local frame = containerFrame("raid")
    if frame then return frame end
    if PartyFrame then
        for i = 1, 4 do
            local frame = PartyFrame["MemberFrame" .. i]
            if showsTarget(frame) then return frame end
        end
    end
end

local function updateArrow()
    local db = PartyScrollDB
    if not db then return end
    local frame = active and (db.arrow or db.outline) and targetFrame() or nil
    placeMarks(targetMarks, frame, frame and frame:GetEffectiveScale() / UIParent:GetEffectiveScale())
    if preview then placeMarks(preview.marks, preview.frame, 1) end
end

-- Tank focus: the raid members assigned Main Tank, in raid order, as one group.
local function readTanks()
    local list = {}
    for i = 1, GetNumGroupMembers() do
        local name, _, _, _, _, _, _, _, _, role = GetRaidRosterInfo(i)
        if name and role == "MAINTANK" and #list < SLOTS then list[#list + 1] = "raid" .. i end
    end
    return list
end

-- A target in the group moves the position to it. Any other target keeps the raid group last
-- scrolled to (yours, until you scroll to another) and forgets the slot.
local function syncPosition()
    if InCombatLockdown() then return end
    local own = 1
    for g, list in ipairs(groups) do
        for i, unit in ipairs(list) do
            if UnitIsUnit(unit, "target") then
                button:SetAttribute("ps-gpos", g)
                button:SetAttribute("ps-pos", i)
                return
            end
            if UnitIsUnit(unit, "player") then own = g end
        end
    end
    local gpos = button:GetAttribute("ps-gpos")
    if not gpos or gpos < 1 or gpos > #groups then gpos = own end
    button:SetAttribute("ps-gpos", gpos)
    button:SetAttribute("ps-pos", 0)
end

local function refresh()
    if InCombatLockdown() then
        pending = true
        return
    end
    pending = false
    local tankFocus = false
    local _, instanceType = IsInInstance()
    if PartyScrollDB.nobg and instanceType == "pvp" then
        groups = {}
    elseif IsInRaid() then
        -- With no main tank assigned, tank focus scrolls the raid as usual.
        local tanks = PartyScrollDB.tanks and readTanks()
        tankFocus = tanks and #tanks > 0 or false
        groups = tankFocus and { tanks } or readRaid()
    elseif IsInGroup() then
        groups = { readParty() }
    else
        groups = {}
    end

    local raid = IsInRaid() and true or false
    if raid ~= wasRaid then
        wasRaid = raid
        button:SetAttribute("ps-gpos", nil)
    end

    local total = 0
    local own
    button:SetAttribute("ps-gcount", #groups)
    button:SetAttribute("ps-wrap", PartyScrollDB.wrap and true or false)
    button:SetAttribute("ps-gwrap", PartyScrollDB.gwrap and true or false)
    for g = 1, MAX_GROUPS do
        local list = groups[g] or {}
        total = total + #list
        button:SetAttribute("ps-n" .. g, #list)
        for i = 1, SLOTS do
            button:SetAttribute("ps-u" .. g .. "-" .. i, list[i])
            if list[i] and UnitIsUnit(list[i], "player") then own = g .. "-" .. i end
        end
    end
    button:SetAttribute("ps-self", own)
    syncPosition()

    ClearOverrideBindings(button)
    tankActive = tankFocus
    active = total > 1 or (tankFocus and total > 0)
    if active then
        local prefix = MODS[PartyScrollDB.mod]
        local up, down = "up", "down"
        if PartyScrollDB.reverse then up, down = down, up end
        SetOverrideBindingClick(button, true, prefix .. "MOUSEWHEELUP", "PartyScrollButton", up)
        SetOverrideBindingClick(button, true, prefix .. "MOUSEWHEELDOWN", "PartyScrollButton", down)
    end
    local groupPrefix = MODS[PartyScrollDB.gmod]
    if groupPrefix and #groups > 1 then
        local up, down = "gup", "gdown"
        if PartyScrollDB.greverse then up, down = down, up end
        SetOverrideBindingClick(button, true, groupPrefix .. "MOUSEWHEELUP", "PartyScrollButton", up)
        SetOverrideBindingClick(button, true, groupPrefix .. "MOUSEWHEELDOWN", "PartyScrollButton", down)
    end
    updateArrow()
end

local queued = false
local function queueRefresh()
    if queued then return end
    queued = true
    C_Timer.After(0, function()
        queued = false
        refresh()
        updateArrow()
    end)
end

-- Options > AddOns > Party Scroll
local panel = CreateFrame("Frame")
panel.name = "Party Scroll"
panel:Hide()
local category
local memberRadios, groupRadios = {}, {}
local wrapCheck, groupWrapCheck, reverseCheck, groupReverseCheck, bgCheck, arrowCheck, outlineCheck, tanksCheck
local styleRadios = {}

local function updateRadios(radios, chosen, taken)
    for mod, radio in pairs(radios) do
        local free = mod ~= taken
        radio:SetChecked(chosen == mod)
        radio:SetEnabled(free)
        radio.label:SetFontObject(free and "GameFontHighlight" or "GameFontDisable")
    end
end

local function updatePanel()
    updateRadios(memberRadios, PartyScrollDB.mod, PartyScrollDB.gmod)
    updateRadios(groupRadios, PartyScrollDB.gmod, PartyScrollDB.mod)
    if wrapCheck then wrapCheck:SetChecked(PartyScrollDB.wrap) end
    if groupWrapCheck then groupWrapCheck:SetChecked(PartyScrollDB.gwrap) end
    if reverseCheck then reverseCheck:SetChecked(PartyScrollDB.reverse) end
    if groupReverseCheck then groupReverseCheck:SetChecked(PartyScrollDB.greverse) end
    if tanksCheck then tanksCheck:SetChecked(PartyScrollDB.tanks) end
    if bgCheck then bgCheck:SetChecked(PartyScrollDB.nobg) end
    if arrowCheck then arrowCheck:SetChecked(PartyScrollDB.arrow) end
    if outlineCheck then outlineCheck:SetChecked(PartyScrollDB.outline) end
    updateRadios(styleRadios, PartyScrollDB.outlineStyle)
end

-- The two scrolls never share a wheel: a choice the other one holds is refused.
local function setMod(mod)
    if mod == PartyScrollDB.gmod then return false end
    PartyScrollDB.mod = mod
    refresh()
    updatePanel()
    return true
end

local function setGroupMod(mod)
    if mod == PartyScrollDB.mod then return false end
    PartyScrollDB.gmod = mod
    refresh()
    updatePanel()
    return true
end

local function setFlag(key, on)
    PartyScrollDB[key] = on and true or false
    refresh()
    updateArrow()
    updatePanel()
end

local function label(parent, font, text)
    local fs = parent:CreateFontString(nil, "ARTWORK", font)
    fs:SetJustifyH("LEFT")
    fs:SetText(text)
    return fs
end

local function radioColumn(header, order, radios, onPick)
    local anchor = header
    for _, mod in ipairs(order) do
        local radio = CreateFrame("CheckButton", nil, panel, "UIRadioButtonTemplate")
        radio:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", anchor == header and 2 or 0, -8)
        radio.label = label(panel, "GameFontHighlight", MOD_LABELS[mod])
        radio.label:SetPoint("LEFT", radio, "RIGHT", 6, 0)
        radio:SetHitRectInsets(0, -radio.label:GetStringWidth() - 6, 0, 0)
        radio:SetScript("OnClick", function()
            onPick(mod)
            updatePanel()
        end)
        radios[mod] = radio
        anchor = radio
    end
    return anchor
end

local function checkbox(anchor, text, key, below)
    local check = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    if below then
        check:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, 4)
    else
        check:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", -6, -8)
    end
    local text = label(panel, "GameFontHighlight", text)
    text:SetPoint("LEFT", check, "RIGHT", 2, 0)
    check:SetHitRectInsets(0, -text:GetStringWidth() - 2, 0, 0)
    check:SetScript("OnClick", function(self) setFlag(key, self:GetChecked()) end)
    return check
end

local function buildPanel()
    local title = label(panel, "GameFontNormalLarge", "Party Scroll")
    title:SetPoint("TOPLEFT", 16, -16)

    local intro = label(panel, "GameFontHighlightSmall",
        "Scroll to cycle your target through your group. Only active in a group. While it is, a wheel chosen here "
        .. "stops doing what it did before (camera zoom, an action bound to it); your key bindings are not changed. "
        .. "A change made in combat takes effect when combat ends.")
    intro:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    intro:SetWidth(560)

    local memberHeader = label(panel, "GameFontNormal", "Scroll through group members with")
    bgCheck = checkbox(intro, "Turn off in battlegrounds", "nobg", true)
    bgCheck:ClearAllPoints()
    bgCheck:SetPoint("TOPLEFT", intro, "BOTTOMLEFT", -4, -8)
    arrowCheck = checkbox(bgCheck, "Show an arrow beside the targeted member's frame", "arrow", true)
    outlineCheck = checkbox(arrowCheck, "Enhanced selection outline around that frame", "outline", true)
    local previous
    for _, style in ipairs(STYLE_ORDER) do
        local radio = CreateFrame("CheckButton", nil, panel, "UIRadioButtonTemplate")
        if previous then
            radio:SetPoint("LEFT", previous.label, "RIGHT", 18, 0)
        else
            radio:SetPoint("TOPLEFT", outlineCheck, "BOTTOMLEFT", 30, 2)
        end
        radio.label = label(panel, "GameFontHighlight", STYLE_LABELS[style])
        radio.label:SetPoint("LEFT", radio, "RIGHT", 6, 0)
        radio:SetHitRectInsets(0, -radio.label:GetStringWidth() - 6, 0, 0)
        radio:SetScript("OnClick", function()
            PartyScrollDB.outlineStyle = style
            updateArrow()
            updatePanel()
        end)
        styleRadios[style] = radio
        previous = radio
    end
    local function colorRow(text, key)
        local text = label(panel, "GameFontHighlight", text)
        local swatch = CreateFrame("Button", nil, panel)
        swatch:SetSize(18, 18)
        swatch:SetPoint("LEFT", text, "RIGHT", 8, 0)
        local edge = swatch:CreateTexture(nil, "BACKGROUND")
        edge:SetAllPoints()
        edge:SetColorTexture(1, 1, 1, 1)
        local fill = swatch:CreateTexture(nil, "ARTWORK")
        fill:SetPoint("TOPLEFT", 1, -1)
        fill:SetPoint("BOTTOMRIGHT", -1, 1)
        tinted[key][#tinted[key] + 1] = function(r, g, b) fill:SetColorTexture(r, g, b, 1) end
        swatch:SetScript("OnClick", function()
            local before = PartyScrollDB[key]
            local r, g, b = markColor(key)
            ColorPickerFrame:SetupColorPickerAndShow({
                r = r, g = g, b = b, hasOpacity = false,
                swatchFunc = function()
                    local nr, ng, nb = ColorPickerFrame:GetColorRGB()
                    PartyScrollDB[key] = { r = nr, g = ng, b = nb }
                    applyColor()
                end,
                cancelFunc = function()
                    PartyScrollDB[key] = before
                    applyColor()
                end,
            })
        end)
        local reset = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        reset:SetSize(100, 22)
        reset:SetText("Game default")
        reset:SetPoint("LEFT", swatch, "RIGHT", 8, 0)
        reset:SetScript("OnClick", function()
            PartyScrollDB[key] = nil
            applyColor()
        end)
        return text, reset
    end
    local colorLabel, arrowReset = colorRow("Arrow colour", "color")
    colorLabel:SetPoint("TOP", styleRadios.solid, "BOTTOM", 0, -12)
    colorLabel:SetPoint("LEFT", intro, "LEFT", 4, 0)
    local outlineColorLabel = colorRow("Outline colour", "outlineColor")
    outlineColorLabel:SetPoint("LEFT", arrowReset, "RIGHT", 24, 0)
    applyColor()
    memberHeader:SetPoint("TOP", colorLabel, "BOTTOM", 0, -18)
    memberHeader:SetPoint("LEFT", intro, "LEFT", 0, 0)
    local last = radioColumn(memberHeader, MOD_ORDER, memberRadios, setMod)
    wrapCheck = checkbox(last, "Wrap around at the ends", "wrap")

    local groupHeader = label(panel, "GameFontNormal", "In a raid, scroll between raid groups with")
    reverseCheck = checkbox(wrapCheck, "Reverse: wheel up goes to the next member", "reverse", true)
    groupHeader:SetPoint("TOPLEFT", memberHeader, "TOPLEFT", 300, 0)
    last = radioColumn(groupHeader, GROUP_ORDER, groupRadios, setGroupMod)
    groupWrapCheck = checkbox(last, "Wrap around at the ends", "gwrap")

    local note = label(panel, "GameFontDisableSmall",
        "In a raid, members are scrolled within one raid group: yours, until you scroll to another. "
        .. "The two scrolls cannot use the same wheel. Tank focus scrolls only the raid members assigned Main Tank, "
        .. "and scrolls as usual while none is assigned.")
    groupReverseCheck = checkbox(groupWrapCheck, "Reverse: wheel up goes to the next group", "greverse", true)
    tanksCheck = checkbox(groupReverseCheck, "Tank focus: scroll only the main tanks", "tanks", true)
    note:SetPoint("TOP", tanksCheck, "BOTTOM", 0, -8)
    note:SetPoint("LEFT", memberHeader, "LEFT", 0, 0)
    note:SetWidth(560)

    -- A sample group frame wearing the marks as currently set.
    local sample = CreateFrame("Frame", nil, panel)
    sample:SetSize(120, 44)
    sample:SetPoint("TOPLEFT", intro, "BOTTOMLEFT", 420, -30)
    local back = sample:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(0.05, 0.32, 0.36, 1)
    local name = label(sample, "GameFontHighlightSmall", "Party member")
    name:SetPoint("CENTER")
    local caption = label(panel, "GameFontDisableSmall", "Preview")
    caption:SetPoint("BOTTOM", sample, "TOP", 0, 14)
    preview = { frame = sample, marks = createMarks(panel, nil, sample:GetFrameLevel() + 5) }
    applyColor()

    panel:SetScript("OnShow", function()
        updatePanel()
        updateArrow()
    end)

    if Settings and Settings.RegisterCanvasLayoutCategory then
        category = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
        Settings.RegisterAddOnCategory(category)
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(panel)
    end
end

local function loadSettings()
    PartyScrollDB = PartyScrollDB or {}
    local db = PartyScrollDB
    if not MODS[db.mod] then db.mod = "plain" end
    if db.wrap == nil then db.wrap = true end
    if db.gmod ~= "off" and not MODS[db.gmod] then db.gmod = db.mod == "shift" and "ctrl" or "shift" end
    if db.gmod == db.mod then db.gmod = "off" end
    if db.gwrap == nil then db.gwrap = true end
    db.reverse = db.reverse and true or false
    db.greverse = db.greverse and true or false
    db.tanks = db.tanks and true or false
    db.nobg = db.nobg and true or false
    if db.arrow == nil then db.arrow = true end
    db.outline = db.outline and true or false
    if not STYLE_LABELS[db.outlineStyle] then db.outlineStyle = "glow" end
    for _, key in ipairs({ "color", "outlineColor" }) do
        local color = db[key]
        if type(color) ~= "table" or type(color.r) ~= "number" or type(color.g) ~= "number" or type(color.b) ~= "number" then
            db[key] = nil
        end
    end
    applyColor()
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("GROUP_ROSTER_UPDATE")
events:RegisterEvent("PLAYER_ROLES_ASSIGNED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("PLAYER_TARGET_CHANGED")
events:SetScript("OnEvent", function(_, event, name)
    if event == "ADDON_LOADED" then
        if name ~= "PartyScroll" then return end
        loadSettings()
        if CompactPartyFrame and CompactPartyFrame.RefreshMembers then
            hooksecurefunc(CompactPartyFrame, "RefreshMembers", queueRefresh)
        end
        buildPanel()
    elseif event == "PLAYER_TARGET_CHANGED" then
        syncPosition()
        updateArrow()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if pending then refresh() else syncPosition() end
    else
        queueRefresh()
    end
end)

local function say(text)
    print("|cff66ccffParty Scroll|r: " .. text)
end

local function onOff(flag)
    return flag and "on" or "off"
end

local function status()
    local db = PartyScrollDB
    return "members: " .. strlower(MOD_LABELS[db.mod]) .. ", wrap " .. onOff(db.wrap) .. ", reverse " .. onOff(db.reverse)
        .. "; raid groups: " .. strlower(MOD_LABELS[db.gmod]) .. ", wrap " .. onOff(db.gwrap) .. ", reverse " .. onOff(db.greverse)
        .. ", tank focus " .. onOff(db.tanks)
        .. "; battlegrounds " .. onOff(not db.nobg) .. "; arrow " .. onOff(db.arrow)
        .. "; outline " .. onOff(db.outline) .. " (" .. strlower(STYLE_LABELS[db.outlineStyle]) .. ")"
end

local function flagFrom(arg, current)
    if arg == "on" then return true end
    if arg == "off" then return false end
    return not current
end

SLASH_PARTYSCROLL1 = "/partyscroll"
SLASH_PARTYSCROLL2 = "/pscroll"
SlashCmdList.PARTYSCROLL = function(text)
    local cmd, arg = strsplit(" ", strlower(strtrim(text or "")), 2)
    local ok = true
    if MODS[cmd] then
        ok = setMod(cmd)
    elseif cmd == "group" and (arg == "off" or MODS[arg]) then
        ok = setGroupMod(arg)
    elseif cmd == "wrap" then
        setFlag("wrap", flagFrom(arg, PartyScrollDB.wrap))
    elseif cmd == "groupwrap" then
        setFlag("gwrap", flagFrom(arg, PartyScrollDB.gwrap))
    elseif cmd == "reverse" then
        setFlag("reverse", flagFrom(arg, PartyScrollDB.reverse))
    elseif cmd == "groupreverse" then
        setFlag("greverse", flagFrom(arg, PartyScrollDB.greverse))
    elseif cmd == "outline" and STYLE_LABELS[arg] then
        PartyScrollDB.outlineStyle = arg
        setFlag("outline", true)
    elseif cmd == "outline" then
        setFlag("outline", flagFrom(arg, PartyScrollDB.outline))
    elseif cmd == "color" or cmd == "colour" or cmd == "outlinecolor" or cmd == "outlinecolour" then
        local key = cmd:sub(1, 7) == "outline" and "outlineColor" or "color"
        local r, g, b = (arg or ""):match("^#?(%x%x)(%x%x)(%x%x)$")
        if r then
            PartyScrollDB[key] = { r = tonumber(r, 16) / 255, g = tonumber(g, 16) / 255, b = tonumber(b, 16) / 255 }
        elseif arg == "reset" then
            PartyScrollDB[key] = nil
        else
            say("/partyscroll color RRGGBB (for example ffd100) or color reset; outlinecolor the same for the outline")
            return
        end
        applyColor()
    elseif cmd == "arrow" then
        setFlag("arrow", flagFrom(arg, PartyScrollDB.arrow))
    elseif cmd == "tanks" or cmd == "tank" then
        setFlag("tanks", flagFrom(arg, PartyScrollDB.tanks))
    elseif cmd == "bg" then
        setFlag("nobg", not flagFrom(arg, not PartyScrollDB.nobg))
    elseif cmd == "" and category and not InCombatLockdown() then
        Settings.OpenToCategory(category:GetID())
        return
    else
        say(status())
        say("/partyscroll plain | shift | ctrl | alt | wrap on | wrap off | group off | group shift (ctrl, alt, plain) | groupwrap on | groupwrap off | reverse on | reverse off | groupreverse on | groupreverse off | tanks on | tanks off | bg on | bg off | arrow on | arrow off | outline on | outline off | outline solid | outline glow | outline pulse | color RRGGBB | color reset | outlinecolor RRGGBB | outlinecolor reset")
        return
    end
    if not ok then
        say("members and raid groups cannot use the same wheel. Change the other one first.")
        return
    end
    say(status() .. (pending and " (once combat ends)." or "."))
end
