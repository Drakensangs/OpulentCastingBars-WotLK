-- ============================================================
--  Opulent Casting Bars -- Natives.lua (!!!ClassicAPI guard)
--
--  !!!ClassicAPI writes empty placeholder functions over the widget
--  methods CreateMaskTexture, AddMaskTexture, RemoveMaskTexture,
--  GetMaskTexture, GetNumMaskTextures and SetMask -- methods that
--  WrathClassicAPI implements for real. With the placeholders in place
--  no mask is ever created or applied, so every progressive reveal in
--  Opulent Casting Bars shows its texture in full.
--
--  The placeholders replace the originals in the shared widget method
--  tables, so the originals can only be read before !!!ClassicAPI runs.
--  The addon folder is named "!!!!OpulentCastingBars" so it sorts
--  before "!!!ClassicAPI" and loads first; this file is the first in
--  the TOC, so it remembers the real methods before anything else runs
--  and puts them back after each addon loads (and again whenever asked).
-- ============================================================

local FRAME_METHODS   = { "CreateMaskTexture" }
local TEXTURE_METHODS = { "AddMaskTexture", "RemoveMaskTexture", "GetMaskTexture",
                          "GetNumMaskTextures", "SetMask" }

-- Every frame type whose method table !!!ClassicAPI touches (each one
-- carries the Frame methods, so each gets its own placeholder).
local FRAME_TYPES = {
    "Frame", "Button", "CheckButton", "StatusBar", "Slider", "ScrollFrame",
    "EditBox", "Cooldown", "Model", "PlayerModel", "DressUpModel", "TabardModel",
    "GameTooltip", "MessageFrame", "ScrollingMessageFrame", "SimpleHTML",
    "ColorSelect", "QuestPOIFrame",
}
-- Unique frames !!!ClassicAPI writes the placeholders straight onto.
local UNIQUE_FRAMES = { "Minimap", "MovieFrame", "WorldFrame" }

local N = { methods = {}, saved = false }
OpulentCastingBarsNatives = N

local function MethodTable(obj)
    local mt = obj and getmetatable(obj)
    local idx = mt and mt.__index
    return type(idx) == "table" and idx or nil
end

-- Remember the real methods of one method table.
local function Capture(idx, names)
    if not idx or N.methods[idx] then return end
    local saved = {}
    for _, name in ipairs(names) do
        local f = rawget(idx, name)
        if type(f) == "function" then saved[name] = f end
    end
    if next(saved) then N.methods[idx] = saved end
end

local probe = CreateFrame("Frame")
probe:Hide()
for _, ftype in ipairs(FRAME_TYPES) do
    local ok, f = pcall(CreateFrame, ftype)
    if ok and f then
        f:Hide()
        Capture(MethodTable(f), FRAME_METHODS)
    end
end
Capture(MethodTable(probe:CreateTexture()), TEXTURE_METHODS)
N.saved = next(N.methods) ~= nil

-- Put the real methods back wherever something has replaced them.
-- Returns the number of methods restored.
function N.Restore()
    local fixed = 0
    for idx, saved in pairs(N.methods) do
        for name, f in pairs(saved) do
            if rawget(idx, name) ~= f then
                rawset(idx, name, f)
                fixed = fixed + 1
            end
        end
    end
    -- Placeholders set on the unique frames themselves hide the real
    -- method of their type; removing them uncovers it again.
    for _, gname in ipairs(UNIQUE_FRAMES) do
        local obj = _G[gname]
        if type(obj) == "table" then
            for _, name in ipairs(FRAME_METHODS) do
                local own = rawget(obj, name)
                if own ~= nil then
                    local idx = MethodTable(obj)
                    local real = idx and rawget(idx, name)
                    if type(real) == "function" and own ~= real then
                        rawset(obj, name, nil)
                        fixed = fixed + 1
                    end
                end
            end
        end
    end
    return fixed
end

-- Undo the placeholders as soon as each addon finishes loading, so
-- every addon after !!!ClassicAPI sees the real methods.
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(self, event)
    N.Restore()
    if event == "PLAYER_LOGIN" then
        self:UnregisterAllEvents()
    end
end)
