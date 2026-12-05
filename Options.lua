-- ============================================================
--  Opulent Casting Bars -- Options.lua
--
--  Minimap button handlers and the addon's pages in the game's
--  Interface Options window (AddOns tab):
--
--    Opulent Casting Bars      overview and slash commands
--      General                 size, position, behaviour
--      Style                   school detection, default style
--      Text                    font, spell name and timer text
--      Schools                 school / profession -> style
--      Spells                  per-spell style overrides
--      Profiles                switch, create, copy, delete, reset
--
--  Pages are built with SettingsUI.lua as options panels of that
--  window. Saved settings proxy SCB.Config keys; preview and editor
--  selections last for the session only.
-- ============================================================

SCB.Options = SCB.Options or {}

local L  = SCB.L
local UI = SCB.UI
local ADDON_TITLE  = "Opulent Casting Bars"
local ADDON_PREFIX = "|cff00CCFFOpulent Casting Bars|r -- "

-- ============================================================
--  MINIMAP BUTTON  (frame defined in OpulentCastingBars.xml)
-- ============================================================

local OCB_MINIMAP_RADIUS        = 80
local OCB_MINIMAP_DEFAULT_ANGLE = 225

local function OCBMinimapGetAngle()
    return SCB.Config:Get("minimapButtonAngle") or OCB_MINIMAP_DEFAULT_ANGLE
end

local function OCBMinimapSaveAngle(angle)
    SCB.Config:Set("minimapButtonAngle", angle)
end

local function OCBMinimapUpdatePosition()
    local frame = OCBMinimapButtonFrame
    if not frame then return end
    local angle = OCBMinimapGetAngle()
    local rad   = math.rad(angle)
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", Minimap, "CENTER",
        math.cos(rad) * OCB_MINIMAP_RADIUS, math.sin(rad) * OCB_MINIMAP_RADIUS)
end

-- Show/hide the button according to the "minimapButton" setting.
function SCB.MinimapButton_Update()
    local frame = OCBMinimapButtonFrame
    if not frame then return end
    if SCB.Config:Get("minimapButton") then
        frame:Show()
        OCBMinimapUpdatePosition()
    else
        frame:Hide()
    end
end

function SCB.MinimapButton_Init()
    SCB.MinimapButton_Update()
end

-- While right-dragging: follow the cursor around the minimap edge.
function OCBMinimapButton_OnUpdate()
    local mx, my = Minimap:GetCenter()
    local scale  = Minimap:GetEffectiveScale()
    local cx, cy = GetCursorPosition()
    cx = cx / scale
    cy = cy / scale
    local angle = math.deg(math.atan2(cy - my, cx - mx))
    local frame = OCBMinimapButtonFrame
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", Minimap, "CENTER",
        math.cos(math.rad(angle)) * OCB_MINIMAP_RADIUS, math.sin(math.rad(angle)) * OCB_MINIMAP_RADIUS)
    OCBMinimapSaveAngle(angle)
end

function OCBMinimapButton_OnMouseDown(button)
    if button == "RightButton" then
        OCBMinimapButton:SetScript("OnUpdate", OCBMinimapButton_OnUpdate)
    end
end

function OCBMinimapButton_OnMouseUp(button)
    if button == "RightButton" then
        OCBMinimapButton:SetScript("OnUpdate", nil)
        OCBMinimapUpdatePosition()
    elseif button == "LeftButton" then
        if IsShiftKeyDown() then
            SCB.PreviewSchool(SCB.Config:Get("defaultSchool"))
        else
            SCB.Options:Toggle()
        end
    end
end

function OCBMinimapButton_OnEnter()
    GameTooltip:SetOwner(OCBMinimapButton, "ANCHOR_LEFT")
    GameTooltip:SetText("|cff00CCFFOpulent Casting Bars|r")
    GameTooltip:AddLine(L["Left click to open the options menu."], 1, 1, 1)
    GameTooltip:AddLine(L["Shift left click to preview the cast bar."], 1, 1, 1)
    GameTooltip:AddLine(L["Hold right click to move the minimap button."], 1, 1, 1)
    GameTooltip:Show()
end

function OCBMinimapButton_OnLeave()
    GameTooltip:Hide()
end

-- ============================================================
--  CONSTANTS
-- ============================================================

-- Every selectable style. Lists are shown sorted by (localized) label.
local STYLE_ORDER = {
    "neutral","neutral2","neutral3","metal","metal_icon","gears",
    "honey_icon","mossystone_icon","mossystone","viking","alliance","horde",
    "aim","arcane","arcaneum","arctic","earth","felfire","fire","fishing",
    "frost","frostfire","herbalism","holy","inferno","lava","lumber","mining","moon",
    "nature","paladin","sacred","shadow","skinning","thunder","water",
    "chaos","fists","mistweaver","chiji","bronze","void",
}
-- English labels; they double as localization keys.
local STYLE_LABELS = {
    neutral="Neutral", neutral2="Neutral 2", neutral3="Neutral 3",
    metal="Metal", metal_icon="Metal Icon", gears="Gears",
    honey_icon="Honey Icon", mossystone_icon="Mossy Stone Icon",
    mossystone="Mossy Stone", viking="Viking Icon", alliance="Alliance",
    horde="Horde", aim="Aim", arcane="Arcane", arcaneum="Arcaneum",
    arctic="Arctic", earth="Earth", felfire="Felfire", fire="Fire",
    fishing="Fishing", frost="Frost", frostfire="Frostfire",
    herbalism="Herbalism", holy="Holy", inferno="Inferno", lava="Lava",
    lumber="Lumber", mining="Mining", moon="Moon", nature="Nature", paladin="Paladin",
    sacred="Sacred", shadow="Shadow", skinning="Skinning", thunder="Thunder",
    water="Water", chaos="Chaos", fists="Fists of Fury", mistweaver="Mistweaver",
    chiji="Chi'ji", bronze="Bronze", void="Void",
}

-- Rows of "School -> Style". key = the style detection returns for that
-- school (see ASSIGNMENT_PARENT in Schools.lua for styles sharing a row).
local ASSIGN_ROWS = {
    { key="inferno",   label="Fire"          },
    { key="arctic",    label="Frost"         },
    { key="arcaneum",  label="Arcane"        },
    { key="nature",    label="Nature"        },
    { key="shadow",    label="Shadow"        },
    { key="paladin",   label="Paladin"       },
    { key="sacred",    label="Sacred"        },
    { key="earth",     label="Earth"         },
    { key="thunder",   label="Thunder"       },
    { key="moon",      label="Arcane Druid"  },
    { key="felfire",   label="Felfire"       },
    { key="frostfire", label="Frostfire"     },
    { key="misc",      label="Misc / default"},
    { key="water",     label="Water"         },
}
table.sort(ASSIGN_ROWS, function(a, b) return L[a.label]:lower() < L[b.label]:lower() end)

-- Gathering styles: listed under "School -> Profession Style" but stored
-- in themeAssignments, because these casts are detected by style (spellTable).
local GATHER_ROWS = {
    { key="fishing",   label="Fishing"   },
    { key="mining",    label="Mining"    },
    { key="herbalism", label="Herbalism" },
    { key="skinning",  label="Skinning"  },
}

-- Native Wrath icons for Schools-tab labels only. Keep the undecorated
-- localized names for sorting and the existing keys for saved assignments.
local SCHOOL_ICONS = {
    inferno  = "Spell_Fire_FlameBolt",
    arctic   = "Spell_Frost_FrostBolt02",
    arcaneum = "Spell_Arcane_Arcane02",
    nature   = "Spell_Nature_ProtectionformNature",
    shadow   = "Spell_Shadow_ShadowBolt",
    paladin  = "Spell_Holy_SealOfMight",
    sacred   = "Spell_Holy_HolyBolt",
    earth    = "Spell_Nature_StrengthOfEarthTotem02",
    thunder  = "Spell_Nature_Lightning",
    moon     = "Spell_Nature_StarFall",
    felfire  = "Spell_Fire_FelFlameRing",
    frostfire = "ability_mage_frostfirebolt",
    misc     = "INV_Misc_QuestionMark",
    water    = "Spell_Frost_SummonWaterElemental_2",
    fishing  = "Trade_Fishing",
    mining   = "Trade_Mining",
    herbalism = "Trade_Herbalism",
    skinning = "INV_Misc_Pelt_Wolf_01",
}
local PROFESSION_ICONS = {
    [129] = "Spell_Holy_Heal",
    [185] = "INV_Misc_Food_15",
    [165] = "Trade_LeatherWorking",
    [164] = "Trade_BlackSmithing",
    [171] = "Trade_Alchemy",
    [333] = "Trade_Engraving",
    [202] = "Trade_Engineering",
    [197] = "Trade_Tailoring",
    [755] = "INV_Misc_Gem_01",
    [773] = "INV_Inscription_Tradeskill01",
}

local function SchoolIconLabel(label, icon)
    if not icon then return label end
    return "|TInterface\\Icons\\" .. icon .. ":14:14:0:0|t " .. label
end

-- Font dropdown. name is the saved fontFace value (Bar.lua maps it to a
-- file); path draws the dropdown entries and the sample line.
local BUNDLED_FONTS = {
    { name="Kenyan Coffee",     path="Interface\\AddOns\\!!!!OpulentCastingBars\\fonts\\KenyanCoffee.ttf" },
    { name="Friz Quadrata TT",  path=STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF" },
    { name="Gaegu",             path="Interface\\AddOns\\!!!!OpulentCastingBars\\fonts\\Gaegu-Bold.ttf" },
    { name="Teko",              path="Interface\\AddOns\\!!!!OpulentCastingBars\\fonts\\Teko-Bold.ttf" },
    { name="Titan One",         path="Interface\\AddOns\\!!!!OpulentCastingBars\\fonts\\TitanOne-Regular.ttf" },
    { name="Yanone Kaffeesatz", path="Interface\\AddOns\\!!!!OpulentCastingBars\\fonts\\YanoneKaffeesatz-Bold.ttf" },
    { name="Expressway",        path="Interface\\AddOns\\!!!!OpulentCastingBars\\fonts\\expressway.ttf" },
    { name="Nexa",              path="Interface\\AddOns\\!!!!OpulentCastingBars\\fonts\\Nexa-Heavy.ttf" },
    { name="Casual Memories",   path="Interface\\AddOns\\!!!!OpulentCastingBars\\fonts\\CasualMemoriesBold.ttf" },
    { name="Alte Haas Grotesk", path="Interface\\AddOns\\!!!!OpulentCastingBars\\fonts\\AlteHaasGroteskBold.ttf" },
    { name="Steelfish",         path="Interface\\AddOns\\!!!!OpulentCastingBars\\fonts\\Steelfish.ttf" },
}
-- Extra game fonts; only the Latin-alphabet clients ship these files.
do
    local loc = GetLocale()
    if loc ~= "koKR" and loc ~= "zhCN" and loc ~= "zhTW" then
        table.insert(BUNDLED_FONTS, 3, { name="Arial Narrow", path="Fonts\\ARIALN.TTF" })
        table.insert(BUNDLED_FONTS, 4, { name="Morpheus",     path="Fonts\\MORPHEUS.TTF" })
        table.insert(BUNDLED_FONTS, 5, { name="Skurri",       path="Fonts\\skurri.ttf" })
    end
end
-- Alphabetical, like the other dropdowns.
table.sort(BUNDLED_FONTS, function(a, b) return a.name:lower() < b.name:lower() end)

-- ============================================================
--  HELPERS
-- ============================================================

-- Localized display name of a style key (or of the "none"/"blizzard" choices).
local function StyleLabel(key)
    if key == "none"     then return L["-- None --"] end
    if key == "blizzard" then return L["-- Blizzard UI --"] end
    local label = STYLE_LABELS[key]
    if label then return L[label] end
    return key or "?"
end

-- Every style as dropdown items, sorted by label.
local function SortedStyleItems()
    local items = {}
    for _, k in ipairs(STYLE_ORDER) do items[#items+1] = { key = k, label = StyleLabel(k) } end
    table.sort(items, function(a, b) return a.label:lower() < b.label:lower() end)
    return items
end

-- name, rank, icon of a spell ID (nil if unknown).
local function SpellInfo(sid)
    sid = tonumber(sid)
    if not sid then return nil end
    return GetSpellInfo(sid)
end

-- " (Rank 3)", or "" without a rank.
local function RankSuffix(rank)
    return (rank and rank ~= "") and (" ("..rank..")") or ""
end

local function Cfg(key) return SCB.Config:Get(key) end
local function SetCfg(key, v) SCB.Config:Set(key, v) end

local function RepositionBar()
    local a = Cfg("anchor") or "CENTER"
    SCB.Bar.frame:ClearAllPoints()
    SCB.Bar.frame:SetPoint(a, UIParent, a, Cfg("x") or 0, Cfg("y") or -250)
end

local function ApplyStrata()
    local s = Cfg("barStrata") or "MEDIUM"
    SCB.Bar.frame:SetFrameStrata(s)
    if SCB.Bar.frameInner then SCB.Bar.frameInner:SetFrameStrata(s) end
end

local function ApplyText() if SCB.Bar then SCB.Bar:ApplyTextPrefs() end end

-- Blizzard-bar hiding depends on which styles are assigned to it, so
-- re-evaluate it whenever an assignment changes.
local function ReapplyBlizzardHide()
    if SCB.ApplyHideBlizzardBar then
        SCB.ApplyHideBlizzardBar(Cfg("hideBlizzardBar"))
    end
end

-- Push every setting to the bar (after defaults or a profile change).
local function ApplyAll()
    if SCB.Bar and SCB.Bar.frame then
        SCB.Bar:ApplyScale()
        SCB.Bar:Resize(Cfg("barWidth"), Cfg("barHeight"))
        RepositionBar()
        local castVisible = SCB.Bar.isActive or SCB.Bar.isFading
        SCB.Bar.frame:EnableMouse((not Cfg("locked")) and castVisible)
        ApplyStrata()
        SCB.ApplyHideBlizzardBar(Cfg("hideBlizzardBar"))
        SCB.Bar:ApplyTextPrefs()
    end
    SCB.MinimapButton_Update()
end

-- Show a fake cast of a style. The bar is raised above the Options
-- window for the preview and returns to its own strata once it hides.
local function PreviewSchool(key, dur)
    if not key or key == "none" or key == "blizzard" then
        key = Cfg("defaultSchool") or "neutral"
    end
    if SCB.Bar.isActive or SCB.Bar.isFading then SCB.Bar:StopCast(false) end
    SCB.Bar.frame:SetFrameStrata("TOOLTIP")
    SCB.Bar:StartCast(string.format(L["Preview: %s"], StyleLabel(key)), dur or Cfg("previewDuration") or 3, key)
    SCB.Bar.frame:SetScript("OnHide", function(self)
        self:SetFrameStrata(SCB.Config:Get("barStrata") or "MEDIUM")
        self:SetScript("OnHide", nil)
    end)
end
SCB.PreviewSchool = function(key, dur) PreviewSchool(key, dur) end

-- ============================================================
--  SETTINGS
-- ============================================================

-- A proxy setting for one SCB.Config key. apply(value) runs after the
-- value is stored. Defaults come from SCB.Config.defaults.
local function KeyAccess(key, apply, fallback)
    local function get()
        local v = Cfg(key)
        if v == nil then v = fallback end
        return v
    end
    local function set(v)
        SetCfg(key, v)
        if apply then apply(v) end
    end
    local default = SCB.Config.defaults[key]
    if default == nil then default = fallback end
    return default, get, set
end

local function CheckKey(page, variable, label, key, apply, tooltip)
    local default, get, set = KeyAccess(key, apply, false)
    return page:Checkbox(variable, label, tooltip, default, function() return get() and true or false end, set)
end

-- A saved on/off setting specification for checkbox row helpers.
-- Each argument: { variable, label, key, apply, tooltip }.
local function CheckSpec(o)
    local default, get, set = KeyAccess(o[3], o[4], false)
    return { variable = o[1], label = o[2], tooltip = o[5], default = default,
             get = function() return get() and true or false end, set = set }
end

-- Two saved on/off settings on one row.
local function CheckKeyPair(page, left, right)
    return page:CheckboxPair(CheckSpec(left), CheckSpec(right))
end

-- Slider values are snapped to the step (the slider's own values can be
-- off by a rounding error, e.g. 0.30000000000000004).
local function SliderSpec(variable, label, minV, maxV, step, key, apply, tooltip, button)
    local default, get, set = KeyAccess(key, apply, minV)
    local function snap(v)
        v = minV + math.floor((v - minV) / step + 0.5) * step
        return tonumber(string.format("%.4f", math.max(minV, math.min(maxV, v))))
    end
    return { variable = variable, label = label, tooltip = tooltip, minV = minV, maxV = maxV,
             step = step, default = default, get = get, set = function(v) set(snap(v)) end,
             button = button }
end

local function SliderKey(page, ...)
    local o = SliderSpec(...)
    return page:Slider(o.variable, o.label, o.tooltip, o.minV, o.maxV, o.step, o.default, o.get, o.set, o.button)
end

-- Sliders side by side; each argument is a table of SliderSpec's arguments.
local function SliderKeys(page, ...)
    local specs = {}
    for i = 1, select("#", ...) do specs[i] = SliderSpec(unpack((select(i, ...)))) end
    return page:SliderRow(specs)
end

-- A saved dropdown setting specification for the row helpers that take a
-- dropdown spec (Page:DropdownChecks).
local function DropdownSpec(variable, label, items, key, fallback, apply, tooltip, button)
    local default, get, set = KeyAccess(key, apply, fallback)
    return { variable = variable, label = label, tooltip = tooltip, items = items,
             default = default, get = get, set = set, button = button }
end

local function DropdownKey(page, variable, label, items, key, fallback, apply, tooltip, button)
    local o = DropdownSpec(variable, label, items, key, fallback, apply, tooltip, button)
    return page:Dropdown(o.variable, o.label, o.tooltip, o.items, o.default, o.get, o.set, o.button)
end

-- True while the window's Defaults button is resetting settings.
local function SettingDefaults()
    return UI.IsSettingDefaults()
end

-- A session-only choice (not saved). Its default is its current value, so
-- the Defaults button leaves it alone.
local function SessionValue(initial)
    local value = initial
    return function() return value end,
           function() return value end,
           function(v) value = v end
end

-- ============================================================
--  PAGES
-- ============================================================

SCB.Options.pages = {}
local pages = SCB.Options.pages

-- Redraw every OCB control from the saved settings (defaults, profile
-- switch, slash command, bar dragged while the window is open).
function SCB.Options.RefreshWidgets()
    UI.NotifyAll()
    for _, p in pairs(pages) do
        if p.Refresh then p.Refresh() end
    end
end

-- Called after every cast; the Spells page replaces it.
function SCB.Options.RefreshFromConfig() end

local function NewPage(id, name, parent)
    local page = UI.NewPage(name, parent)
    page.id = id
    pages[id] = page
    return page
end

-- ============================================================
--  OVERVIEW  (the "Opulent Casting Bars" entry)
-- ============================================================

local function BuildMain(page)
    page:Section(L["Commands"])
    for _, h in ipairs(SCB.Commands.HELP) do
        page:TextRow(h[1], h[2])
    end

    -- This page has no settings of its own: its Defaults restores all of
    -- OCB's settings (the current profile stays selected).
    page.onDefault = function() SCB.Config:Reset() end
end

-- ============================================================
--  GENERAL
-- ============================================================

local function BuildGeneral(page)
    page:Section(L["Bar Size"])
    local function ApplyScale(v)
        local f = SCB.Bar and SCB.Bar.frame
        if not f then return end
        -- The saved x/y are in the bar's own (scaled) coordinates: rescale
        -- them so the bar stays where it is on screen. Not while Defaults
        -- runs: x/y are reset to their own defaults then.
        if not SettingDefaults() then
            local oldScale = f:GetScale()
            SetCfg("x", (Cfg("x") or 0) * oldScale / v)
            SetCfg("y", (Cfg("y") or -250) * oldScale / v)
        end
        f:SetScale(v)
        RepositionBar()
        UI.NotifyUpdate("OCB_X")
        UI.NotifyUpdate("OCB_Y")
    end
    local function ApplyWidth(v)
        if SCB.Bar then SCB.Bar:Resize(v, Cfg("barHeight")) end
    end
    local function ApplyPosition()
        if SCB.Bar and SCB.Bar.frame then RepositionBar() end
    end
    SliderKeys(page,
        { "OCB_SCALE", L["Scale"], 0.3, 2.0, 0.05, "scale", ApplyScale },
        { "OCB_BAR_WIDTH", L["Bar Width"], 100, 800, 10, "barWidth", ApplyWidth })

    page:Section(L["Position"])
    SliderKeys(page,
        { "OCB_X", L["Position X"], -800, 800, 1, "x", ApplyPosition },
        { "OCB_Y", L["Position Y"], -800, 800, 1, "y", ApplyPosition })

    page:Section(L["Behaviour"])
    CheckKeyPair(page,
        { "OCB_LOCKED", L["Lock bar position"], "locked", function(v)
            if SCB.Bar and SCB.Bar.frame then
                local castVisible = SCB.Bar.isActive or SCB.Bar.isFading
                SCB.Bar.frame:EnableMouse((not v) and castVisible)
            end
        end },
        { "OCB_HIDE_BLIZZARD", L["Hide Blizzard cast bar"], "hideBlizzardBar", function(v)
            SCB.ApplyHideBlizzardBar(v)
        end })
    CheckKeyPair(page,
        { "OCB_PRECACHE", L["Pre-warm textures on login"], "precacheOnLogin" },
        { "OCB_MINIMAP", L["Show minimap button"], "minimapButton", function()
            SCB.MinimapButton_Update()
        end })
    local strataItems = {
        {key="BACKGROUND", label=L["Background"]}, {key="LOW",        label=L["Low"]},
        {key="MEDIUM",     label=L["Medium"]},     {key="HIGH",       label=L["High"]},
        {key="DIALOG",     label=L["Dialog"]},     {key="FULLSCREEN", label=L["Fullscreen"]},
        {key="TOOLTIP",    label=L["Tooltip"]},
    }
    DropdownKey(page, "OCB_STRATA", L["Frame Strata"], strataItems, "barStrata", "MEDIUM", ApplyStrata)
    SliderKey(page, "OCB_PREVIEW_DURATION", L["Preview duration"], 0.5, 10, 0.5, "previewDuration", nil,
        L["How long a preview cast lasts, in seconds."],
        { text = L["Preview"], onClick = function() PreviewSchool(Cfg("defaultSchool")) end })

    -- Saved with this page but not shown on it: Defaults resets them too.
    page.extraKeys = { "barHeight", "anchor" }
end

-- ============================================================
--  STYLE
-- ============================================================

local function BuildStyle(page)
    local styleItems = SortedStyleItems()

    CheckKey(page, "OCB_DETECT", L["Auto-detect spell school"], "useSchoolDetection")

    DropdownKey(page, "OCB_DEFAULT_STYLE", L["Default / Fixed Style"], styleItems,
        "defaultSchool", "neutral", nil,
        L["Used when detection is off, or for unknown schools."],
        { text = L["Preview"], onClick = function(v) PreviewSchool(v) end })

    page:Section(L["Preview Any Style"])
    local previewButtons = {}
    for _, item in ipairs(styleItems) do
        local key = item.key
        previewButtons[#previewButtons + 1] = {
            text = item.label,
            onClick = function() PreviewSchool(key) end,
        }
    end
    page:ButtonGrid(previewButtons, 4)
end

-- ============================================================
--  TEXT
-- ============================================================

local function FontPath(name)
    for _, fi in ipairs(BUNDLED_FONTS) do
        if fi.name == name then return fi.path end
    end
    return STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
end

-- "AARRGGBB" of the name/timer color: the custom color, or white.
local function TextColorHex()
    local col = Cfg("textCustomColor")
    if Cfg("textNameColor") == "custom" and col and col.r then
        return string.format("ff%02x%02x%02x",
            math.floor(col.r * 255 + 0.5), math.floor(col.g * 255 + 0.5), math.floor(col.b * 255 + 0.5))
    end
    return "ffffffff"
end

local function SetTextColorHex(hex)
    local r = tonumber(string.sub(hex, 3, 4), 16) or 255
    local g = tonumber(string.sub(hex, 5, 6), 16) or 255
    local b = tonumber(string.sub(hex, 7, 8), 16) or 255
    if r == 255 and g == 255 and b == 255 then
        SetCfg("textCustomColor", {r=1, g=1, b=1})
        SetCfg("textNameColor",  "white")
        SetCfg("textTimerColor", "white")
    else
        SetCfg("textCustomColor", {r=r/255, g=g/255, b=b/255})
        SetCfg("textNameColor",  "custom")
        SetCfg("textTimerColor", "custom")
    end
    ApplyText()
end

local function BuildText(page)
    local fontItems = {}
    for _, fi in ipairs(BUNDLED_FONTS) do
        fontItems[#fontItems+1] = { key = fi.name, label = fi.name }
    end

    local function NormalizeFontFace(val)
        if not val or val == "" or val == "DEFAULT" or val == "BLIZZARD" then
            return (SCB.Config.defaults and SCB.Config.defaults.fontFace) or "Friz Quadrata TT"
        end
        return val
    end

    -- A fixed-size font sample; only font, outline and paired spacing apply.
    local sample
    local function UpdateSample()
        if not sample then return end
        local fs = sample.Value
        fs:SetFontObject(GameFontHighlight)
        pcall(fs.SetFont, fs, FontPath(NormalizeFontFace(Cfg("fontFace"))), 15,
            Cfg("textOutline") and "OUTLINE" or "")
        local spacing = Cfg("textCentered") and "   " or "            "
        fs:SetText((GetSpellInfo(133) or "Fireball") .. spacing .. "1.5")
        -- Centered in the row, in the Name & timer color.
        fs:SetJustifyH("CENTER")
        local hex = TextColorHex()
        fs:SetTextColor((tonumber(string.sub(hex, 3, 4), 16) or 255) / 255,
            (tonumber(string.sub(hex, 5, 6), 16) or 255) / 255,
            (tonumber(string.sub(hex, 7, 8), 16) or 255) / 255)
    end
    local function ApplyTextAndSample()
        ApplyText()
        UpdateSample()
    end
    page.Refresh = UpdateSample

    page:Section(L["Font"])
    local default, rawGet, set = KeyAccess("fontFace", ApplyTextAndSample, "Friz Quadrata TT")
    local function get() return NormalizeFontFace(rawGet()) end
    page:DropdownChecks({
        variable = "OCB_FONT", label = L["Font"], items = fontItems,
        default = default, get = get, set = set,
        button = { noLabel = true }, entryFont = FontPath,
    },
        CheckSpec({ "OCB_OUTLINE", L["Text outline"], "textOutline", ApplyTextAndSample }),
        CheckSpec({ "OCB_CENTERED", L["Center both name and timer"], "textCentered", ApplyTextAndSample }))
    page:TextRow("", "", nil,
        function(frame)
            sample = frame
            frame.Value:ClearAllPoints()
            frame.Value:SetPoint("LEFT", frame, "LEFT", 8, 0)
            frame.Value:SetWidth(frame:GetWidth() - 14)
            UpdateSample()
        end,
        function(frame) if sample == frame then sample = nil end end)

    local alignItems = {
        {key="LEFT",   label=L["Left"]},
        {key="CENTER", label=L["Center"]},
        {key="RIGHT",  label=L["Right"]},
    }
    -- The show/truncate checkboxes share the alignment dropdown's row, so
    -- they drop onto the box itself: its label sits above it.
    local ALIGN_CHECK_Y = -7

    page:Section(L["Spell Name Text"])
    SliderKeys(page,
        { "OCB_NAME_SIZE", L["Size"],     6,    30,  1, "textNameSize", ApplyText },
        { "OCB_NAME_X",    L["X offset"], -200, 200, 1, "textNamePosX", ApplyText },
        { "OCB_NAME_Y",    L["Y offset"], -100, 100, 1, "textNamePosY", ApplyText })
    page:DropdownChecks(
        DropdownSpec("OCB_NAME_ALIGN", UI.NoColon(L["Alignment:"]), alignItems,
            "textNameAlign", "LEFT", ApplyText),
        CheckSpec({ "OCB_SHOW_NAME", L["Show spell name"], "showSpellName", ApplyText }),
        CheckSpec({ "OCB_TRUNCATE", L["Truncate long names (>30 chars)"], "textNameTruncate", ApplyText }),
        ALIGN_CHECK_Y)

    page:Section(L["Timer Text"])
    SliderKeys(page,
        { "OCB_TIMER_SIZE", L["Size"],     6,    30,  1, "textTimerSize", ApplyText },
        { "OCB_TIMER_X",    L["X offset"], -200, 200, 1, "textTimerPosX", ApplyText },
        { "OCB_TIMER_Y",    L["Y offset"], -100, 100, 1, "textTimerPosY", ApplyText })
    page:DropdownChecks(
        DropdownSpec("OCB_TIMER_ALIGN", UI.NoColon(L["Alignment:"]), alignItems,
            "textTimerAlign", "RIGHT", ApplyText),
        CheckSpec({ "OCB_SHOW_TIMER", L["Show cast timer"], "showCastTime", ApplyText }),
        nil, ALIGN_CHECK_Y)

    page:Section(L["Text Color"])
    page:ColorSwatch("OCB_TEXT_COLOR", L["Name & timer color"], nil, "ffffffff", TextColorHex,
        function(hex) SetTextColorHex(hex) ; UpdateSample() end,
        L["Reset"], { text = L["Preview"], tooltip = L["Preview Text"], onClick = function()
            ApplyText()
            PreviewSchool(Cfg("defaultSchool"))
        end })

    -- Saved with this page but not shown on it: Defaults resets them too.
    page.extraKeys = { "textCustomColor", "textNameColor", "textTimerColor" }
end

-- ============================================================
--  SCHOOLS
-- ============================================================

local function BuildSchools(page)
    page:Note(L["Enable \"Use school -> style assignments\" to activate these."])
    CheckKey(page, "OCB_ASSIGNMENTS", L["Use school -> style assignments"], "useThemeAssignments", ReapplyBlizzardHide)

    local assignItems = { {key="none", label=L["-- None (auto) --"]}, {key="blizzard", label=L["-- Blizzard UI --"]} }
    for _, item in ipairs(SortedStyleItems()) do assignItems[#assignItems+1] = item end

    -- One row: dropdown + Preview. tbl is the settings key of the table,
    -- key the entry; "none" is stored as no entry. fallback() is the
    -- style previewed for "none"/"blizzard".
    local function AssignRow(variable, label, tbl, key, fallback)
        local function get() return (Cfg(tbl) or {})[key] or "none" end
        local function set(v)
            local t = Cfg(tbl) or {}
            if v == "none" then v = nil end
            t[key] = v
            SetCfg(tbl, t)
            ReapplyBlizzardHide()
        end
        return { variable = variable, label = label, items = assignItems, default = "none",
            get = get, set = set,
            button = { text = L["Preview"], onClick = function(v)
                if not v or v == "none" or v == "blizzard" then v = fallback() end
                PreviewSchool(v)
            end } }
    end
    -- Lay the specs out two per row.
    local function Pairs(specs)
        for i = 1, #specs, 2 do page:DropdownPair(specs[i], specs[i + 1]) end
    end

    page:Section(L["School -> Style"])
    local styleSpecs = {}
    for _, row in ipairs(ASSIGN_ROWS) do
        local key = row.key
        styleSpecs[#styleSpecs+1] = AssignRow("OCB_ASSIGN_" .. key, SchoolIconLabel(L[row.label], SCHOOL_ICONS[key]), "themeAssignments", key,
            function() return key end)
    end
    Pairs(styleSpecs)

    -- Gathering rows (themeAssignments) and crafting professions
    -- (professionAssignments[skillID]) in one alphabetical list.
    page:Section(L["School -> Profession Style"])
    local profRows = {}
    for _, row in ipairs(GATHER_ROWS) do
        profRows[#profRows+1] = { label=L[row.label], theme=row }
    end
    for _, prof in ipairs(SCB.Schools:GetProfessions()) do
        profRows[#profRows+1] = { label=L[prof.label], skillID=prof.id }
    end
    table.sort(profRows, function(a, b) return a.label:lower() < b.label:lower() end)
    local profSpecs = {}
    for _, pr in ipairs(profRows) do
        if pr.theme then
            local key = pr.theme.key
            profSpecs[#profSpecs+1] = AssignRow("OCB_ASSIGN_" .. key, SchoolIconLabel(pr.label, SCHOOL_ICONS[key]), "themeAssignments", key, function() return key end)
        else
            profSpecs[#profSpecs+1] = AssignRow("OCB_PROF_" .. pr.skillID, SchoolIconLabel(pr.label, PROFESSION_ICONS[pr.skillID]),
                "professionAssignments", pr.skillID, function() return Cfg("defaultSchool") end)
        end
    end
    Pairs(profSpecs)

    page:Button(nil, L["Clear All Assignments"], function()
        UI.Confirm(L["Clear all assignments?"], function()
            SetCfg("themeAssignments", {})
            SetCfg("professionAssignments", {})
            ReapplyBlizzardHide()
            SCB.Options.RefreshWidgets()
        end)
    end)

    -- The rows only cover the listed keys; Defaults clears the whole tables.
    page.extraKeys = { "themeAssignments", "professionAssignments" }
end

-- ============================================================
--  SPELLS
-- ============================================================

local GOLD  = "|cffffd100"
local GREY  = "|cff999999"
local WHITE = "|cffffffff"

-- Spell IDs of every rank of a spell in the player's spellbook.
local function GetAllRankIDs(spellName)
    local ids = {}
    if not spellName then return ids end
    local bookType = BOOKTYPE_SPELL or "spell"
    for t = 1, GetNumSpellTabs() or 0 do
        local _, _, offset, numSpells = GetSpellTabInfo(t)
        offset, numSpells = offset or 0, numSpells or 0
        for slot = offset + 1, offset + numSpells do
            if GetSpellName(slot, bookType) == spellName then
                local id = SCB.Events.SpellBookSlotID(slot)
                if id then ids[#ids+1] = id end
            end
        end
    end
    return ids
end

local function BuildSpells(page)
    page:Note(L["Force a specific style for any spell by ID."])

    local selectedOverrideId
    local input, overrideList, historyList

    -- ---- Recent Casts ----
    page:Section(L["Recent Casts"])
    page:Note(L["Click a row to load that spell into the fields below."])

    local function HistoryEntries()
        local raw = SCB.Events.recentCasts or {}
        -- One row per spell (first occurrence = most recent).
        local seen, casts = {}, {}
        for _, rec in ipairs(raw) do
            local key = tostring(rec.id or "") .. "_" .. (rec.name or "")
            if not seen[key] then
                seen[key] = true
                local recId = rec.id
                -- School: the spell's school(s), shown translated.
                local schoolName
                if recId or rec.name then
                    schoolName = SCB.Schools:SchoolMaskLabel(SCB.SpellData:GetSchoolMask(recId, rec.name))
                end
                if not schoolName and rec.naturalSchool then schoolName = StyleLabel(rec.naturalSchool) end
                local icon = rec.icon
                if not icon and recId then
                    local _, _, ic = GetSpellInfo(recId)
                    icon = ic
                end
                casts[#casts+1] = {
                    id = recId, name = rec.name or "?", rankStr = RankSuffix(rec.rank or ""),
                    school = schoolName or "?", icon = icon,
                }
            end
        end
        return casts
    end

    historyList = page:ListBox(112, HistoryEntries, function(button, rec)
        UI.SetListEntry(button, rec.icon, string.format("%s%s%s|r   %s%s|r %s   %s%s|r %s",
            GOLD, rec.name, rec.rankStr, GREY, L["ID:"], rec.id and tostring(rec.id) or "?",
            GREY, L["School:"], rec.school))
    end, function(rec)
        if rec.id then input.state.text = tostring(rec.id) end
        if input.frame then input.frame:Refresh() end
    end, L["No spells cast yet."])

    -- RefreshFromConfig runs after every cast: only redraw a shown list.
    SCB.Options.RefreshFromConfig = function()
        local f = historyList.frame
        if f and f:IsVisible() then f:Refresh() end
    end

    -- ---- Override editor ----
    page:Section(L["Per-Spell Style Override"])

    local defRanks, getRanks, setRanks = SessionValue(false)
    input = page:SpellInput(UI.NoColon(L["Spell ID:"]), nil, function(sid)
        if not sid then return "" end
        local name, rank = SpellInfo(sid)
        if name then return GOLD .. name .. RankSuffix(rank) .. "|r" end
        return "|cffff5555" .. L["Unknown spell ID"] .. "|r"
    end)

    local defStyle, getStyle, setStyle = SessionValue("neutral")
    page:Dropdown("OCB_FORCE_STYLE", UI.NoColon(L["Force Style:"]), nil, SortedStyleItems(), defStyle, getStyle, setStyle,
        { text = L["Preview"], onClick = function(v) PreviewSchool(v) end })


    -- ---- Override list ----
    local function OverrideEntries()
        local entries = {}
        local found = false
        for idKey, style in pairs(Cfg("spellThemeOverrides") or {}) do
            local sid = tonumber(idKey)
            if sid and style and style ~= "" then
                local name, rank, icon = SpellInfo(sid)
                entries[#entries+1] = { id=sid, style=style, name=name, rank=rank, icon=icon }
                if sid == selectedOverrideId then found = true end
            end
        end
        if not found then selectedOverrideId = nil end
        table.sort(entries, function(a, b)
            local na, nb = a.name or "", b.name or ""
            if na ~= nb then return na < nb end
            return a.id < b.id
        end)
        return entries
    end

    local function RefreshOverrides()
        if overrideList.frame then overrideList.frame:Refresh() end
    end

    page:Button(nil, L["Add / Update Override"], function()
        local sid = tonumber(input.state.text)
        if not sid or sid <= 0 then print(ADDON_PREFIX..L["Enter a valid spell ID."]); return end
        local style = getStyle()
        if not SCB.Schools:Exists(style) then print(ADDON_PREFIX..string.format(L["Unknown style: %s"], tostring(style))); return end
        local name = SpellInfo(sid)
        local ids = (getRanks() and name) and GetAllRankIDs(name) or {}
        if #ids > 0 then
            for _, rankID in ipairs(ids) do OCBSpellOverrides.Set(rankID, style) end
        else
            -- One ID (also when the spellbook has no rank of this spell).
            OCBSpellOverrides.Set(sid, style)
        end
        selectedOverrideId = sid
        RefreshOverrides()
    end, nil, { variable = "OCB_ALL_RANKS", label = L["Apply to all ranks"],
                default = defRanks, get = getRanks, set = setRanks })

    overrideList = page:ListBox(132, OverrideEntries, function(button, entry)
        UI.SetListEntry(button, entry.icon, string.format("%s%s%s|r   %s%s|r %s   %s->|r  %s%s|r",
            GOLD, entry.name or (L["ID:"].." "..entry.id), RankSuffix(entry.rank),
            GREY, L["ID:"], tostring(entry.id), GREY, WHITE, StyleLabel(entry.style)),
            entry.id == selectedOverrideId)
    end, function(entry)
        selectedOverrideId = entry.id
        input.state.text = tostring(entry.id)
        if input.frame then input.frame:Refresh() end
        UI.SetValue("OCB_FORCE_STYLE", entry.style)
        if overrideList.frame then overrideList.frame:Redraw() end
    end, L["No spell overrides configured."])

    local function RemoveOverride()
        if not selectedOverrideId then
            print(ADDON_PREFIX..L["Select an override from the list first."])
            return
        end
        local overrideId = selectedOverrideId
        UI.Confirm(L["Remove the selected spell override?"], function()
            OCBSpellOverrides.Remove(overrideId)
            RefreshOverrides()
        end)
    end

    -- Remove the override of every rank of the selected spell.
    local function RemoveRankOverrides()
        if not selectedOverrideId then
            print(ADDON_PREFIX..L["Select an override from the list first."])
            return
        end
        local overrideId = selectedOverrideId
        local baseName = SpellInfo(overrideId)
        if not baseName then
            print(ADDON_PREFIX..L["Could not resolve the spell name."])
            return
        end
        UI.Confirm(string.format(L["Remove all rank overrides for\n%s?"], baseName), function()
            local removed = 0
            local overrides = Cfg("spellThemeOverrides") or {}
            for _, rankID in ipairs(GetAllRankIDs(baseName)) do
                if overrides[rankID] or overrides[tostring(rankID)] then
                    OCBSpellOverrides.Remove(rankID)
                    removed = removed + 1
                end
            end
            -- Nothing found through the spellbook: remove the selected ID.
            if removed == 0 then OCBSpellOverrides.Remove(overrideId) end
            RefreshOverrides()
        end)
    end

    local function ClearAllOverrides()
        UI.Confirm(L["Clear all spell overrides?"], function()
            OCBSpellOverrides.Clear()
            RefreshOverrides()
        end)
    end

    page:ButtonRow({
        { text = L["Remove Override"],       onClick = RemoveOverride },
        { text = L["Remove Rank Overrides"], onClick = RemoveRankOverrides },
        { text = L["Clear All Overrides"],   onClick = ClearAllOverrides },
    })

    page.Refresh = function()
        RefreshOverrides()
        SCB.Options.RefreshFromConfig()
    end
    -- Defaults on this page (or for all settings) clears the overrides.
    page.onDefault = function()
        OCBSpellOverrides.Clear()
        RefreshOverrides()
    end
end

-- ============================================================
--  PROFILES
-- ============================================================

local function BuildProfiles(page)
    local P = SCB.Profiles
    page:Note(L["Profiles are shared by all your characters. Each character remembers the profile it uses."])

    local function Report(ok, err)
        if not ok and err then print(ADDON_PREFIX .. L[err]) end
        SCB.Options.RefreshWidgets()
    end

    local function ProfileItems()
        local items = {}
        for _, name in ipairs(P:GetAll()) do items[#items+1] = { key = name, label = name } end
        return items
    end

    page:Dropdown("OCB_PROFILE", L["Profile"], L["The profile this character uses."],
        function() return ProfileItems() end,
        function() return P:GetCurrent() end,   -- Defaults keeps the profile
        function() return P:GetCurrent() end,
        function(name) if name ~= P:GetCurrent() then P:Switch(name) end end,
        { text = L["Delete"], wide = true, enabled = function(name)
            return name ~= nil and name ~= "" and name ~= P.DEFAULT
        end, onClick = function(name)
            if not name or name == "" or name == P.DEFAULT then return end
            UI.Confirm(string.format(L["Delete the profile \"%s\"?"], name), function()
                Report(P:Delete(name))
            end)
        end, extra = {
            { text = L["New"], tooltip = L["Creates a copy of the current profile and switches to it."],
              onClick = function()
                UI.Prompt(L["Name of the new profile (copy of the current one):"], function(name)
                    Report(P:New(name, true))
                end)
            end },
            { text = L["Reset"], tooltip = L["Sets every setting of the current profile back to its default."],
              onClick = function()
                UI.Confirm(string.format(L["Reset the profile \"%s\" to the default settings?"], P:GetCurrent()), function()
                    P:Reset()
                    SCB.Options.RefreshWidgets()
                end)
            end },
        } })
end

-- ============================================================
--  CREATE AND REGISTER
-- ============================================================

-- Defaults: reset the keys a page saves but does not show, and run the
-- page's own reset. "These Settings" does it for the shown page, "All
-- Settings" for every page.
local function ResetExtra(page)
    for _, k in ipairs(page.extraKeys or {}) do
        local v = SCB.Config.defaults[k]
        if type(v) == "table" then
            local c = {}
            for tk, tv in pairs(v) do c[tk] = tv end
            v = c
        end
        SetCfg(k, v)
    end
    if page.onDefault then page.onDefault() end
end

local function OnDefaulted(category)
    local any = false
    for _, page in pairs(pages) do
        if category == nil or page.category == category then
            ResetExtra(page)
            any = true
        end
    end
    if any then
        ApplyAll()
        SCB.Options.RefreshWidgets()
    end
end

function SCB.Options:Create()
    if self.created then return end
    self.created = true

    local main = NewPage("main", ADDON_TITLE)
    local list = {
        { page = main, build = BuildMain },
        { id = "general",  name = L["General"],  build = BuildGeneral  },
        { id = "style",    name = L["Style"],    build = BuildStyle    },
        { id = "text",     name = L["Text"],     build = BuildText     },
        { id = "schools",  name = L["Schools"],  build = BuildSchools  },
        { id = "spells",   name = L["Spells"],   build = BuildSpells   },
        { id = "profiles", name = L["Profiles"], build = BuildProfiles },
    }
    for i, info in ipairs(list) do
        local page = info.page or NewPage(info.id, info.name, main)
        -- A page that fails to build is reported; the others still work.
        local ok, err = pcall(info.build, page)
        if not ok then
            print("|cffFF0000[OCB]|r "..string.format(L["Options page %d failed to build:"], i).." "..tostring(err))
        end
    end
    -- Defaults: "These Settings" runs for the shown page, "All Settings"
    -- for every page in turn.
    UI.onPageDefault = function(page) OnDefaulted(page.category) end
    UI.onPageShown = function(page) self.lastPage = page end
    UI.Register(main)
end

-- ============================================================
--  OPEN / CLOSE
-- ============================================================

-- True while the Options window shows one of our pages.
function SCB.Options:IsOpen()
    return UI.GetShownPage() ~= nil
end

-- Open the Options window on a page (the last one viewed by default).
function SCB.Options:Open(page)
    page = page or self.lastPage or pages.general or pages.main
    if not page then return end
    UI.OpenPage(page)
end

-- Close the window without opening the game menu behind it.
function SCB.Options:Close()
    UI.CloseWindow()
end

function SCB.Options:Toggle()
    if self:IsOpen() then self:Close() else self:Open() end
end
