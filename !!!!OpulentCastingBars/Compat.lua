-- ============================================================
--  Opulent Casting Bars -- Compat.lua
--
--  Engine helpers shared by the bar and the FX modules:
--    * the client check (mask textures, C_Timer and unit-filtered
--      events come from WrathClassicAPI, a hard requirement);
--    * draw sublevels (SCB.NewTexture);
--    * whole-image rotation (SCB.MakeRotatable);
--    * feathered reveal masks (SCB.NewRevealMask and friends).
-- ============================================================

-- ------------------------------------------------------------
--  !!!ClassicAPI compatibility
--  !!!ClassicAPI overwrites WrathClassicAPI's mask methods
--  (CreateMaskTexture, AddMaskTexture, SetMask, ...) with empty
--  placeholders, which leaves every reveal fully shown. Natives.lua
--  (loaded first, before !!!ClassicAPI) keeps the real methods and
--  puts them back; this asks it to do so now.
-- ------------------------------------------------------------
function SCB.RestoreNativeMasks()
    local N = OpulentCastingBarsNatives
    if type(N) == "table" and type(N.Restore) == "function" then
        local ok = pcall(N.Restore)
        return ok
    end
    return false
end
SCB.RestoreNativeMasks()

-- ------------------------------------------------------------
--  Client check
--  True when every engine feature the addon draws with is present.
--  Core.lua refuses to start (with a chat message) otherwise.
-- ------------------------------------------------------------
function SCB.HasRequiredAPI()
    SCB.RestoreNativeMasks()
    if type(C_Timer) ~= "table" or type(C_Timer.After) ~= "function" then return false end
    local probe = SCB._apiProbe or CreateFrame("Frame")
    SCB._apiProbe = probe
    if type(probe.CreateMaskTexture) ~= "function" then return false end
    if type(probe.RegisterUnitEvent) ~= "function" then return false end
    local t = probe:CreateTexture()
    return type(t.AddMaskTexture) == "function" and type(t.SetMask) == "function"
end

-- ------------------------------------------------------------
--  Mask creation
--  Creates a mask texture on frame. CreateMaskTexture can return nothing
--  when called without arguments, so a draw layer is always passed; if
--  that still yields nothing, a hidden plain texture stands in for it.
--  A real mask is left as created: hiding it can switch its clip off.
-- ------------------------------------------------------------
local maskSerial = 0
function SCB.CreateMask(frame)
    local m, err
    local create = frame.CreateMaskTexture
    if create and not SCB._masksChecked then
        -- First mask: make sure the real methods are in place.
        SCB._masksChecked = true
        SCB.RestoreNativeMasks()
        create = frame.CreateMaskTexture
    end
    if create then
        maskSerial = maskSerial + 1
        local tries = {
            { "OpulentCastingBarsMask" .. maskSerial, "ARTWORK" },
            { nil, "ARTWORK" },
            { },
        }
        for i = 1, #tries do
            local ok, r = pcall(create, frame, tries[i][1], tries[i][2])
            if ok and r then m = r ; break end
            if not ok then err = r end
        end
    end
    if not m then
        -- Plain texture standing in for a mask: kept invisible.
        m = frame:CreateTexture(nil, "ARTWORK")
        m:Hide()
        if not SCB._maskFallbackWarned and DEFAULT_CHAT_FRAME then
            SCB._maskFallbackWarned = true
            local L = SCB.L
            DEFAULT_CHAT_FRAME:AddMessage("|cffFF4444Opulent Casting Bars|r -- "
                .. string.format(L["CreateMaskTexture returned nothing (%s, frame type %s); bar reveals may not work."],
                    tostring(err or L["no error"]),
                    tostring(frame.GetObjectType and frame:GetObjectType())))
        end
    end
    return m
end

-- ------------------------------------------------------------
--  Draw sublevels
--
--  Within one draw layer of a frame the client draws textures in the
--  order they joined that layer, and a texture that changes layer joins
--  its new layer last. SCB.NewTexture(frame, name, layer, template, sub)
--  creates a texture and keeps every layer it fills sorted by `sub`
--  (-8 .. 7, default 0; equal values keep their creation order): when a
--  texture is added below others, those are moved back on top of it.
--  The sublevel is also given to SetDrawLayer, for clients that take it.
--  Every addon texture is created through this helper, so each layer's
--  list is complete. The work is done once, when the texture is created.
-- ------------------------------------------------------------
local LAYER_SWAP = {
    BACKGROUND = "BORDER", BORDER = "BACKGROUND", ARTWORK = "BACKGROUND",
    OVERLAY = "BACKGROUND", HIGHLIGHT = "BACKGROUND",
}
local layerLists = setmetatable({}, { __mode = "k" })   -- frame -> layer -> textures

function SCB.NewTexture(frame, name, layer, template, sub)
    layer = layer or "ARTWORK"
    sub = math.floor(math.max(-8, math.min(7, tonumber(sub) or 0)))
    local t = frame:CreateTexture(name, layer, template)
    t._ocbSub = sub
    if sub ~= 0 then t:SetDrawLayer(layer, sub) end

    local lists = layerLists[frame]
    if not lists then lists = {} ; layerLists[frame] = lists end
    local list = lists[layer]
    if not list then list = {} ; lists[layer] = list end
    local at = #list + 1
    for i = 1, #list do
        if list[i]._ocbSub > sub then at = i ; break end
    end
    table.insert(list, at, t)
    -- Everything above the new texture joins the layer again, in order.
    local swap = LAYER_SWAP[layer] or "BACKGROUND"
    for i = at + 1, #list do
        local o = list[i]
        o:SetDrawLayer(swap)
        o:SetDrawLayer(layer, o._ocbSub)
    end
    return t
end

-- ------------------------------------------------------------
--  Whole-image rotation
--
--  SCB.MakeRotatable(t) gives texture t a method
--      t:SetRotation(angle [, pivotX, pivotY])
--  that turns the whole image counter-clockwise by `angle` radians around
--  the pivot (a position inside the texture's rectangle, 0..1 from its
--  left and bottom edges; the centre by default). The rectangle itself
--  does not move or turn: the image is turned inside it with texture
--  coordinates.
--  Art that reaches beyond the circle inscribed in its square would have
--  its corners cut off by the rectangle, so such files have a copy with a
--  transparent margin ("<file>_Rot", twice the size, the art in the middle
--  half, listed in SCB.ROTATION_PADDED). For those the texture is drawn
--  twice as large around the same centre, and its size and anchor methods
--  keep working in the art's own size: callers never see the difference.
--  A rotatable texture is placed with SetSize and one anchor (SetPoint);
--  SetTexCoord sets the part of the image that turns (e.g. a mirror).
-- ------------------------------------------------------------
-- Rotated art that reaches past the inscribed circle (its padded copy
-- "<file>_Rot" exists), relative to the addon's folder.
local PADDED_FILES = {
    "textures\\arctic\\Misc_Arctic_01",
    "textures\\arctic\\Misc_Arctic_02",
    "textures\\arctic\\Misc_Arctic_04",
    "textures\\arctic\\Misc_Arctic_05",
    "textures\\arctic\\Misc_Arctic_06",
    "textures\\arctic\\Misc_Arctic_Big_01",
    "textures\\arctic\\Misc_Arctic_Big_02",
    "textures\\arctic\\Misc_Arctic_Medium_02",
    "textures\\earth\\Misc_Earth_05",
    "textures\\fists\\Leafpink_01",
    "textures\\fists\\Leafpink_02",
    "textures\\fists\\Leafpink_03",
    "textures\\fists\\Leafpink_04",
    "textures\\lumber\\Lumber_Misc_01",
    "textures\\lumber\\Lumber_Misc_02",
    "textures\\lumber\\Lumber_Misc_03",
    "textures\\lumber\\Lumber_Misc_04",
    "textures\\lumber\\Lumber_Misc_05",
    "textures\\mining\\Stone_01",
    "textures\\mining\\Stone_04",
    "textures\\nature\\Leaf_01",
    "textures\\nature\\Leaf_02",
    "textures\\nature\\Leaf_03",
    "textures\\nature\\Leaf_04",
    "textures\\shadow\\Circle_Shadow",
    "textures\\skinning\\Misc_Skinning_01",
    "textures\\skinning\\Misc_Skinning_02",
}
SCB.ROTATION_PADDED = {}
for _, rel in ipairs(PADDED_FILES) do
    SCB.ROTATION_PADDED[string.lower("Interface\\AddOns\\!!!!OpulentCastingBars\\" .. rel)] = true
end

local POINT_FX = { TOPLEFT = 0, LEFT = 0, BOTTOMLEFT = 0, TOP = 0.5, CENTER = 0.5,
                   BOTTOM = 0.5, TOPRIGHT = 1, RIGHT = 1, BOTTOMRIGHT = 1 }
local POINT_FY = { TOPLEFT = 1, TOP = 1, TOPRIGHT = 1, LEFT = 0.5, CENTER = 0.5,
                   RIGHT = 0.5, BOTTOMLEFT = 0, BOTTOM = 0, BOTTOMRIGHT = 0 }

-- Corners UL, LL, UR, LR of a texture's rectangle (x right, y up).
-- Shared by every rotatable texture: read only, never changed.
local CORNER_X = { 0, 0, 1, 1 }
local CORNER_Y = { 1, 0, 1, 0 }

local function PaddedPath(path)
    if type(path) ~= "string" then return nil end
    return SCB.ROTATION_PADDED[string.lower(path)] and (path .. "_Rot") or nil
end

function SCB.MakeRotatable(t)
    if not t or t._ocbRotatable then return t end
    t._ocbRotatable = true
    local N = {
        SetTexture = t.SetTexture, GetTexture = t.GetTexture,
        SetSize = t.SetSize, SetWidth = t.SetWidth, SetHeight = t.SetHeight,
        GetWidth = t.GetWidth, GetHeight = t.GetHeight,
        SetPoint = t.SetPoint, ClearAllPoints = t.ClearAllPoints, GetPoint = t.GetPoint,
        SetTexCoord = t.SetTexCoord,
    }
    local k = 1                      -- 2 while a padded copy is shown
    local w, h                       -- size of the art (caller's units)
    local angle, pivX, pivY = 0, 0.5, 0.5
    local base = { 0, 0, 0, 1, 1, 0, 1, 1 }   -- ULx,ULy, LLx,LLy, URx,URy, LRx,LRy
    local path                       -- file as the caller gave it
    local anchor                     -- { point, relativeTo, relativePoint, x, y }
    local lastTC = {}

    local function ApplyTexCoord(force)
        local W, H = (w or 1) * k, (h or 1) * k
        if W <= 0 then W = 1 end
        if H <= 0 then H = 1 end
        -- Pivot in the drawn rectangle's 0..1 space.
        local pX = 0.5 + (pivX - 0.5) / k
        local pY = 0.5 + (pivY - 0.5) / k
        local c, s = math.cos(angle), math.sin(angle)
        local tc = lastTC
        local changed = force
        for i = 1, 4 do
            -- Turn the corner back by -angle around the pivot (in pixels),
            -- giving the point of the image that shows there.
            local dx, dy = (CORNER_X[i] - pX) * W, (CORNER_Y[i] - pY) * H
            local rx = ( dx * c + dy * s) / W + pX
            local ry = (-dx * s + dy * c) / H + pY
            -- Drawn-rectangle space -> art space (0..1 over the art).
            local qx = 0.5 + (rx - 0.5) * k
            local qy = 0.5 + (ry - 0.5) * k
            -- Art space -> the caller's texture coordinates (bilinear
            -- over the four corners it set; v runs downwards).
            local u = base[3] + (base[7] - base[3]) * qx + (base[1] - base[3]) * qy
                    + (base[5] - base[1] - base[7] + base[3]) * qx * qy
            local v = base[4] + (base[8] - base[4]) * qx + (base[2] - base[4]) * qy
                    + (base[6] - base[2] - base[8] + base[4]) * qx * qy
            if k ~= 1 then
                -- The padded copy holds the art in its middle half.
                u = 0.25 + u * 0.5
                v = 0.25 + v * 0.5
            end
            local j = i * 2 - 1
            if tc[j] ~= u or tc[j + 1] ~= v then
                tc[j], tc[j + 1] = u, v
                changed = true
            end
        end
        if changed then
            N.SetTexCoord(t, tc[1], tc[2], tc[3], tc[4], tc[5], tc[6], tc[7], tc[8])
        end
    end

    local function ApplyAnchor()
        if not anchor then return end
        local p, rel, relP, x, y = anchor[1], anchor[2], anchor[3], anchor[4], anchor[5]
        if k ~= 1 then
            x = x + ((POINT_FX[p] or 0.5) - 0.5) * (k - 1) * (w or 0)
            y = y + ((POINT_FY[p] or 0.5) - 0.5) * (k - 1) * (h or 0)
        end
        N.SetPoint(t, p, rel, relP, x, y)
    end

    local function ApplySize()
        if w then N.SetWidth(t, w * k) end
        if h then N.SetHeight(t, h * k) end
    end

    function t:SetTexture(file, ...)
        path = file
        local padded = PaddedPath(file)
        local newK = padded and 2 or 1
        local ok = N.SetTexture(self, padded or file, ...)
        if newK ~= k then
            k = newK
            ApplySize()
            ApplyAnchor()
        end
        ApplyTexCoord(true)
        return ok
    end
    function t:GetTexture()
        if path ~= nil then return path end
        return N.GetTexture(self)
    end
    function t:SetSize(nw, nh)
        if nw == w and nh == h then return end
        w, h = nw, nh
        ApplySize()
        ApplyAnchor()
        ApplyTexCoord()
    end
    function t:SetWidth(nw)
        if nw == w then return end
        w = nw
        if w then N.SetWidth(self, w * k) end
        ApplyAnchor()
        ApplyTexCoord()
    end
    function t:SetHeight(nh)
        if nh == h then return end
        h = nh
        if h then N.SetHeight(self, h * k) end
        ApplyAnchor()
        ApplyTexCoord()
    end
    function t:GetWidth()  return w or (N.GetWidth(self) / k) end
    function t:GetHeight() return h or (N.GetHeight(self) / k) end
    function t:ClearAllPoints()
        anchor = nil
        N.ClearAllPoints(self)
    end
    function t:SetPoint(p, rel, relP, x, y)
        if type(rel) == "number" then           -- SetPoint(point, x, y)
            rel, relP, x, y = nil, nil, rel, relP
        end
        rel = rel or self:GetParent()
        relP = relP or p
        x, y = x or 0, y or 0
        if anchor and anchor[1] == p and anchor[2] == rel and anchor[3] == relP
           and anchor[4] == x and anchor[5] == y then
            return
        end
        if anchor and anchor[1] ~= p then N.ClearAllPoints(self) end
        anchor = anchor or {}
        anchor[1], anchor[2], anchor[3], anchor[4], anchor[5] = p, rel, relP, x, y
        ApplyAnchor()
    end
    function t:GetPoint(i)
        if anchor and (i == nil or i == 1) then
            return anchor[1], anchor[2], anchor[3], anchor[4], anchor[5]
        end
        return N.GetPoint(self, i)
    end
    function t:SetTexCoord(...)
        local n = select("#", ...)
        if n == 4 then
            local l, r, top, b = ...
            base[1], base[2], base[3], base[4] = l, top, l, b
            base[5], base[6], base[7], base[8] = r, top, r, b
        elseif n == 8 then
            for i = 1, 8 do base[i] = (select(i, ...)) end
        else
            return N.SetTexCoord(self, ...)
        end
        ApplyTexCoord()
    end
    function t:SetRotation(a, px, py)
        a = tonumber(a) or 0
        px, py = tonumber(px) or 0.5, tonumber(py) or 0.5
        if a == angle and px == pivX and py == pivY then return end
        angle, pivX, pivY = a, px, py
        ApplyTexCoord()
    end
    function t:GetRotation() return angle, pivX, pivY end

    -- Adopt what the texture already shows.
    local current = N.GetTexture(t)
    if current then t:SetTexture(current) end
    return t
end

-- ------------------------------------------------------------
--  Reveal masks
--
--  A mask hides its textures everywhere outside its own rectangle.
--
--  A reveal mask is two masks used together (masks intersect):
--   * the mask itself, RevealMaskFull: white with a transparent 1-texel
--     border, laid out by its owner over the revealed rectangle. It clips
--     the left, top and bottom (and, at its right edge, the far side).
--   * its edge companion (m._scbEdge), RevealMaskEdgeLong: a 1024x32 strip,
--     opaque up to a 16-texel ramp near its right end, then transparent
--     for its last 8 texels. Its rectangle reaches from the ramp back
--     past the anchor side of the mask, so it shows everything behind the
--     front and hides everything past it, with a smooth feather of any
--     width between. It follows the mask's leading edge. For fills that
--     grow right to left it uses the mirrored file (RevealMaskEdgeLongMirror)
--     and is anchored by its left side.
--  The feather width is set in px, independent of the mask's size: during
--  a cast it is FEATHER of the revealed width (the look of the original
--  feathered RevealMask, whose profile the edge ramp reproduces), and over
--  the last 15% of the cast it narrows smoothly to FEATHER_END of the width,
--  so the front stays soft (never a hard moving edge) up to the end. When
--  the bar completes, the narrow tip fills in over REVEAL_SETTLE_SECONDS and
--  the completed bar is shown in full.
--  Masks are sampled sub-pixel, so the edge moves smoothly.
--  Textures must take both masks: use SCB.AttachMask(t, m).
-- ------------------------------------------------------------
local REVEAL_MASK_PATH = "Interface\\AddOns\\!!!!OpulentCastingBars\\textures\\masks\\RevealMask"
SCB.REVEAL_MASK_FULL        = REVEAL_MASK_PATH .. "Full"
SCB.REVEAL_MASK_EDGE        = REVEAL_MASK_PATH .. "EdgeLong"
SCB.REVEAL_MASK_EDGE_MIRROR = REVEAL_MASK_PATH .. "EdgeLongMirror"

-- Edge strip geometry: the ramp is 16 texels, so one feather width spans
-- 16 texels and the whole 1024-texel strip spans EDGE_SPAN feather widths;
-- its last 8 texels (half a feather width) are transparent.
local EDGE_SPAN = 1024 / 16

-- Feather geometry, as shares of the mask's width: the original feather
-- ran from texel 209.5 to 253.5 of the 256-px RevealMask.
local FEATHER_START = 209.5 / 256   -- feather start, during the cast
local FEATHER_STOP  = 253.5 / 256   -- feather end (fully hidden), during the cast
local FEATHER_END   = 0.035         -- feather width near completion
local FEATHER_MIN   = 3             -- px; keeps the ramp off the strip's smallest mips
-- Middle of the cast feather (half-visible point), as a share of the mask
-- width: where the soft edge of an emptying bar visually sits.
SCB.REVEAL_FEATHER_MID = (FEATHER_START + FEATHER_STOP) * 0.5

local revealMasks = {}               -- every mask that has used the helpers below
local revealDriver = CreateFrame("Frame")
revealDriver:Hide()
local REVEAL_SETTLE_SECONDS = 0.18   -- time to ease across a jump of the blend target
local REVEAL_JUMP = 0.1              -- larger target changes (pushback, a new state) are eased

-- Place m's edge companion for the mask's width and blend (0 = cast
-- feather, 1 = completion feather). Only re-anchored when it changes.
local function LayoutRevealEdge(m)
    local e = m._scbEdge
    if not e then return end
    local w = m._scbRevealW or 1
    local b = math.max(0, math.min(1, m._scbRevealBlend or 0))
    local c = math.max(0, math.min(1, m._scbRevealDone or 0))
    c = c * c * (3 - 2 * c)
    -- The feather ends at the front (the mask's end once b = 1) ...
    local width = w * ((FEATHER_STOP - FEATHER_START) * (1 - b) + FEATHER_END * b)
    local stop  = w * (FEATHER_STOP + (1 - FEATHER_STOP) * b)
    width = math.max(FEATHER_MIN, width)
    -- ... and once the bar is complete it slides past the end (c = 1), where
    -- the mask itself clips it: the front stays put and its soft tip fills
    -- in, so a completed bar is shown in full, as before.
    stop = stop + c * width
    -- The ramp ends half a feather width before the strip's leading end:
    -- the strip's rectangle runs from stop + 0.5 * width back by
    -- EDGE_SPAN feather widths, far past the anchor side of the mask
    -- (the feather is never narrower than FEATHER_END of the mask).
    local x = stop + 0.5 * width - w
    local mirror = m._scbRevealMirror and true or false
    if e._x and math.abs(e._x - x) < 0.01 and math.abs(e._w - width) < 0.01
       and e._mirror == mirror then return end
    -- SetPoint replaces an anchor of the same name: clear the anchors only
    -- when the side changes, and skip the calls whose value is unchanged.
    if e._mirror ~= mirror then
        e:ClearAllPoints()
        e._x = nil
        e._scbPath = mirror and SCB.REVEAL_MASK_EDGE_MIRROR or SCB.REVEAL_MASK_EDGE
        e:SetTexture(e._scbPath)
    end
    e._mirror = mirror
    if e._x ~= x then
        e._x = x
        if mirror then
            e:SetPoint("TOPLEFT",    m, "TOPLEFT",    -x, 0)
            e:SetPoint("BOTTOMLEFT", m, "BOTTOMLEFT", -x, 0)
        else
            e:SetPoint("TOPRIGHT",    m, "TOPRIGHT",    x, 0)
            e:SetPoint("BOTTOMRIGHT", m, "BOTTOMRIGHT", x, 0)
        end
    end
    if e._w ~= width then
        e._w = width
        e:SetWidth(EDGE_SPAN * width)
    end
end

local function ApplyRevealBlend(m, blend)
    m._scbRevealBlend = math.max(0, math.min(1, blend))
    LayoutRevealEdge(m)
end

-- Drive a mask's feather from cast progress: the cast feather until 85%,
-- then easing to the completion feather by 100%, so a filling bar ends
-- full with only a narrow soft front.
-- An emptying bar (channels, reverse fills: SCB.Bar.fillEmptying) starts
-- full and its leading edge moves away from 100%, so it keeps the cast
-- feather the whole time; masks marked with SCB.SetRevealMaskFixed (flash
-- copies, artwork revealed by its own fraction) keep the normal ramp.
-- The feather follows steady progress exactly; jumps of the target are
-- eased over REVEAL_SETTLE_SECONDS by revealDriver.
function SCB.SetRevealMaskProgress(m, progress)
    if not m or not m.SetTexture then return end
    if not m._scbRevealRegistered then
        m._scbRevealRegistered = true
        revealMasks[#revealMasks + 1] = m
    end
    progress = math.max(0, math.min(1, progress or 0))
    local target = 0
    if m._scbRevealFixed or not (SCB.Bar and SCB.Bar.fillEmptying) then
        local t = math.max(0, math.min(1, (progress - 0.85) / 0.15))
        target = t * t * (3 - 2 * t)
    end
    local previous = m._scbRevealProgress
    m._scbRevealProgress = progress
    -- At full progress, settle the tip unless this is a non-fixed emptying mask.
    local done = (progress >= 1 and (m._scbRevealFixed or not (SCB.Bar and SCB.Bar.fillEmptying))) and 1 or 0
    if done == 0 then
        if (m._scbRevealDone or 0) ~= 0 then
            m._scbRevealDone = 0
            LayoutRevealEdge(m)
        end
    elseif (m._scbRevealDone or 0) < 1 then
        revealDriver:Show()
    end
    m._scbRevealDoneTarget = done
    if m._scbRevealBlendSet == nil or (progress == 0 and previous ~= 0) then
        -- A new cast must start feathered, not inherit its predecessor.
        m._scbRevealBlendSet = true
        m._scbRevealTarget = target
        m._scbRevealElapsed = REVEAL_SETTLE_SECONDS
        ApplyRevealBlend(m, target)
        return
    end
    if m._scbRevealTarget == target then return end
    m._scbRevealTarget = target
    if (m._scbRevealElapsed or REVEAL_SETTLE_SECONDS) < REVEAL_SETTLE_SECONDS then
        return   -- easing: the driver eases toward the moving target
    end
    if math.abs(target - (m._scbRevealBlend or 0)) <= REVEAL_JUMP then
        ApplyRevealBlend(m, target)   -- continuous cast progress: follow it exactly
    else
        m._scbRevealFrom = m._scbRevealBlend
        m._scbRevealElapsed = 0
        revealDriver:Show()
    end
end

-- Eases masks toward their target blend, including after the cast has
-- stopped and the mask no longer receives progress updates. Hides itself
-- when nothing is settling, so it costs nothing between casts.
revealDriver:SetScript("OnUpdate", function(self, elapsed)
    elapsed = math.max(0, elapsed or 0)
    local busy = false
    for _, m in ipairs(revealMasks) do
        if m._scbRevealDoneTarget == 1 and (m._scbRevealDone or 0) < 1 then
            busy = true
            m._scbRevealDone = math.min(1, (m._scbRevealDone or 0) + elapsed / REVEAL_SETTLE_SECONDS)
            LayoutRevealEdge(m)
        end
        if (m._scbRevealElapsed or REVEAL_SETTLE_SECONDS) < REVEAL_SETTLE_SECONDS then
            busy = true
            m._scbRevealElapsed = math.min(REVEAL_SETTLE_SECONDS, m._scbRevealElapsed + elapsed)
            local t = m._scbRevealElapsed / REVEAL_SETTLE_SECONDS
            local ease = t * t * (3 - 2 * t)
            ApplyRevealBlend(m, m._scbRevealFrom + (m._scbRevealTarget - m._scbRevealFrom) * ease)
        end
    end
    if not busy then revealDriver:Hide() end
end)

-- Exempt a mask from the emptying-bar rule above: its feather always
-- follows its own progress (e.g. a flash copy shown at progress 1).
function SCB.SetRevealMaskFixed(m)
    if m then m._scbRevealFixed = true end
end

-- Put a mask on `blend` (0 = feathered, 1 = unfeathered) at once, with no
-- easing. Used for copies that must not inherit an in-between state, e.g.
-- the completion flash after a partial (cancelled-cast) flash.
function SCB.SetRevealMaskBlendNow(m, blend, progress)
    if not m or not m.SetTexture then return end
    if not m._scbRevealRegistered then
        m._scbRevealRegistered = true
        revealMasks[#revealMasks + 1] = m
    end
    blend = math.max(0, math.min(1, blend or 0))
    m._scbRevealProgress = progress or m._scbRevealProgress or 1
    -- unfeathered at full progress: the whole region, at once
    local done = (blend >= 1 and m._scbRevealProgress >= 1) and 1 or 0
    m._scbRevealDone, m._scbRevealDoneTarget = done, done
    m._scbRevealBlendSet = true
    m._scbRevealFrom     = blend
    m._scbRevealTarget   = blend
    m._scbRevealElapsed  = REVEAL_SETTLE_SECONDS
    ApplyRevealBlend(m, blend)
end

-- Give `dst` exactly the feather state of `src`, including an easing in
-- progress, so the driver keeps both identical from then on. Used to make
-- a flash copy match the visible fill's front.
function SCB.MatchRevealMask(dst, src)
    if not dst or not src or not dst.SetTexture then return end
    if not dst._scbRevealRegistered then
        dst._scbRevealRegistered = true
        revealMasks[#revealMasks + 1] = dst
    end
    local blend = src._scbRevealBlend or 0
    dst._scbRevealProgress = src._scbRevealProgress
    dst._scbRevealDone       = src._scbRevealDone
    dst._scbRevealDoneTarget = src._scbRevealDoneTarget
    dst._scbRevealBlendSet = true
    dst._scbRevealFrom     = src._scbRevealFrom or blend
    dst._scbRevealTarget   = src._scbRevealTarget or blend
    dst._scbRevealElapsed  = src._scbRevealElapsed or REVEAL_SETTLE_SECONDS
    ApplyRevealBlend(dst, blend)
    if (dst._scbRevealElapsed or REVEAL_SETTLE_SECONDS) < REVEAL_SETTLE_SECONDS
       or (dst._scbRevealDoneTarget == 1 and (dst._scbRevealDone or 0) < 1) then
        revealDriver:Show()
    end
end

-- Create a feathered reveal mask (and its edge companion) on parent.
-- The mask's width is the revealed width (its owner sets it with
-- SetWidth); the companion follows the mask's leading edge.
function SCB.NewRevealMask(parent)
    local m = SCB.CreateMask(parent)
    m:SetTexture(SCB.REVEAL_MASK_FULL)
    local e = SCB.CreateMask(parent)
    e._scbPath = SCB.REVEAL_MASK_EDGE
    e:SetTexture(e._scbPath)
    e._mirror = false
    m._scbEdge = e
    local SetWidth = m.SetWidth
    m.SetWidth = function(self, w)
        w = math.max(1, w or 1)
        -- Most callers set the width every tick: skip the call when it is
        -- unchanged (the edge still re-checks, it may have a newer feather).
        if w ~= self._scbRevealW then
            SetWidth(self, w)
            self._scbRevealW = w
        end
        LayoutRevealEdge(self)
    end
    -- _scbRevealW stays nil (read as 1) so the owner's first SetWidth applies.
    SCB.SetRevealMaskProgress(m, 0)
    return m
end

-- Clip texture t with mask m, and with m's edge companion if m is a
-- reveal mask. Use this instead of t:AddMaskTexture(m) for every mask.
function SCB.AttachMask(t, m)
    if not t or not m then return end
    t:AddMaskTexture(m)
    if m._scbEdge then t:AddMaskTexture(m._scbEdge) end
end

-- Put the feather on the left edge, for fills that grow right to left
-- (the mask must then be anchored by its right side). The full mask is
-- symmetric, so only the edge companion changes: it takes the mirrored
-- strip and is anchored by its left side (see LayoutRevealEdge).
function SCB.SetRevealMaskMirrored(m, mirrored)
    if not m then return end
    m._scbRevealMirror = mirrored and true or nil
    if m._scbEdge then LayoutRevealEdge(m) end
end

-- Reveal full-size artwork on frame from the left, revealW px wide.
-- A two-texel pad (of the 256-px mask) keeps the mask's transparent border
-- just outside the artwork on the left, top, bottom and, when complete, right.
function SCB.LayoutArtworkRevealMask(mask, frame, revealW, progress)
    if not mask or not frame then return end
    revealW = math.max(1, revealW or 1)
    local padX = revealW * 2 / 252
    local padY = frame:GetHeight() * 2 / 252
    mask:ClearAllPoints()
    mask:SetPoint("TOPLEFT", frame, "TOPLEFT", -padX, padY)
    mask:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", -padX, -padY)
    mask:SetWidth(revealW + 2 * padX)
    SCB.SetRevealMaskProgress(mask, progress)
end
