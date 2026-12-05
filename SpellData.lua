-- ============================================================
--  Opulent Casting Bars -- SpellData.lua
--
--  What the client tells about a spell only in passing, collected
--  as it goes by and kept across sessions (account wide):
--
--    * the magic school of the player's spells, read from the
--      combat log (every SPELL_* entry the player is the source of
--      carries the spell's school mask);
--    * the spell ID behind a cast name, for casts the spellbook does
--      not know (items, quest spells): the combat log entry of the
--      cast's start or success names it (this session only);
--    * the profession of crafting recipes, read from the trade
--      skill window when it opens or changes (each recipe link
--      carries the recipe's spell ID).
--
--  Stored in OpulentCastingBarsDB.__spellSchools[spellID] = mask and
--  OpulentCastingBarsDB.__recipeSkills[spellID] = skill line ID.
-- ============================================================

SCB.SpellData = SCB.SpellData or {}
local SD = SCB.SpellData

local SCHOOLS_KEY = "__spellSchools"
local RECIPES_KEY = "__recipeSkills"

local schools = {}         -- spellID -> school mask (bound to the saved table)
local schoolsByName = {}   -- localized spell name -> school mask (rebuilt from schools)
local recipes = {}         -- spellID -> skill line ID (bound to the saved table)
local recipeByName = {}    -- localized recipe name -> spellID (this session)
local castByName = {}      -- localized cast name -> spellID (this session)
local playerGUID

-- Profession base spells: their names are the trade skill window titles.
local PROFESSION_SPELLS = {
    [129] = 3273,  -- First Aid
    [185] = 2550,  -- Cooking
    [165] = 2108,  -- Leatherworking
    [164] = 2018,  -- Blacksmithing
    [171] = 2259,  -- Alchemy
    [333] = 7411,  -- Enchanting
    [202] = 4036,  -- Engineering
    [197] = 3908,  -- Tailoring
    [755] = 25229, -- Jewelcrafting
    [773] = 45357, -- Inscription
}

-- Bind the caches to the saved variables (called once they are loaded).
function SD:Init()
    OpulentCastingBarsDB = OpulentCastingBarsDB or {}
    local db = OpulentCastingBarsDB
    if type(db[SCHOOLS_KEY]) ~= "table" then db[SCHOOLS_KEY] = {} end
    if type(db[RECIPES_KEY]) ~= "table" then db[RECIPES_KEY] = {} end
    -- Anything learned before the saved variables arrived is kept.
    for id, mask in pairs(schools) do db[SCHOOLS_KEY][id] = mask end
    for id, skill in pairs(recipes) do db[RECIPES_KEY][id] = skill end
    schools = db[SCHOOLS_KEY]
    recipes = db[RECIPES_KEY]
    for id, mask in pairs(schools) do
        local name = GetSpellInfo(id)
        if name and name ~= "" and not schoolsByName[name] then
            schoolsByName[name] = mask
        end
    end
end

-- ---- Schools -------------------------------------------------

-- School mask of a spell (1 Physical, 2 Holy, 4 Fire, 8 Nature,
-- 16 Frost, 32 Shadow, 64 Arcane, or a sum of them), or nil while unknown.
function SD:GetSchoolMask(spellID, spellName)
    local id = tonumber(spellID)
    if id and schools[id] then return schools[id] end
    local name = spellName or (id and GetSpellInfo(id))
    if name and name ~= "" then return schoolsByName[name] end
    return nil
end

function SD:LearnSchool(spellID, mask, spellName)
    spellID, mask = tonumber(spellID), tonumber(mask)
    if not spellID or spellID <= 0 or not mask or mask <= 0 then return end
    schools[spellID] = mask
    local name = spellName or GetSpellInfo(spellID)
    if name and name ~= "" then
        schoolsByName[name] = mask
    end
end

-- Spell ID the combat log last reported for a cast of this name.
function SD:GetCastIDByName(name)
    return name and castByName[name] or nil
end

-- ---- Professions -----------------------------------------------

-- Skill line ID of the profession whose base spell has this name.
local function SkillForName(name)
    if not name or name == "" then return nil end
    for skillID, baseSpell in pairs(PROFESSION_SPELLS) do
        if GetSpellInfo(baseSpell) == name then return skillID end
    end
    local p = SCB.Schools and SCB.Schools.professionByID
    if p then
        for skillID, prof in pairs(p) do
            if prof.label == name or (SCB.L and SCB.L[prof.label] == name) then return skillID end
        end
    end
    return nil
end

-- Skill line ID of the profession shown in the trade skill window, or nil.
function SD:GetOpenTradeSkill()
    if type(GetTradeSkillLine) ~= "function" then return nil end
    local name = GetTradeSkillLine()
    if not name or name == "UNKNOWN" then return nil end
    return SkillForName(name)
end

-- Skill line ID of the profession a recipe belongs to, or nil.
function SD:GetRecipeSkill(spellID)
    spellID = tonumber(spellID)
    if not spellID then return nil end
    return recipes[spellID]
end

-- Spell ID of a recipe seen in the trade skill window this session.
function SD:GetRecipeIDByName(name)
    return name and recipeByName[name] or nil
end

-- Read every recipe of the open trade skill window.
function SD:ScanTradeSkill()
    local skillID = self:GetOpenTradeSkill()
    if not skillID then return end
    local n = GetNumTradeSkills and GetNumTradeSkills() or 0
    local learned = false
    for i = 1, n do
        local name, kind = GetTradeSkillInfo(i)
        if name and kind ~= "header" then
            local link = GetTradeSkillRecipeLink and GetTradeSkillRecipeLink(i)
            local id = link and tonumber(link:match("enchant:(%d+)"))
            if id then
                if recipes[id] ~= skillID or recipeByName[name] ~= id then learned = true end
                recipes[id] = skillID
                recipeByName[name] = id
            end
        end
    end
    -- Casts whose spell ID could not be resolved before may be one of the
    -- recipes just learned. (The window updates after every craft; when
    -- nothing new was seen, the resolved IDs are kept.)
    if learned and SCB.Events then SCB.Events.spellIdentityCache = {} end
end

-- ---- Events ------------------------------------------------------

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
frame:RegisterEvent("TRADE_SKILL_SHOW")
frame:RegisterEvent("TRADE_SKILL_UPDATE")

frame:SetScript("OnEvent", function(self, event, _, subEvent, sourceGUID, _, _, _, _, _, spellID, spellName, spellSchool)
    if event == "COMBAT_LOG_EVENT_UNFILTERED" then
        -- Only the player's own spells; already known ones cost one lookup.
        if not playerGUID then playerGUID = UnitGUID("player") end
        if sourceGUID ~= playerGUID or not spellID then return end
        local isCast = (subEvent == "SPELL_CAST_START" or subEvent == "SPELL_CAST_SUCCESS")
        if isCast and spellName then castByName[spellName] = spellID end
        local isSpellEvent = type(subEvent) == "string"
            and (subEvent:sub(1, 6) == "SPELL_" or subEvent:sub(1, 6) == "RANGE_")
        if isSpellEvent then
            if schools[spellID] ~= spellSchool or (spellName and not schoolsByName[spellName]) then
                SD:LearnSchool(spellID, spellSchool, spellName)
            end
            -- A cast waiting for its spell ID or school (Core.lua).
            if SCB.Events and SCB.Events.OnCastLogged then
                SCB.Events:OnCastLogged(spellID, spellName, isCast)
            end
        end
    elseif event == "PLAYER_LOGIN" then
        playerGUID = UnitGUID("player")
    else
        SD:ScanTradeSkill()
    end
end)

-- The player's GUID, for callers that run before PLAYER_LOGIN is seen here.
function SD:SetPlayerGUID(guid) playerGUID = guid end
