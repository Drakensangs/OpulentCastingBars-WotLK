-- ============================================================
--  Opulent Casting Bars -- Core.lua
--  Global namespace, saved settings, cast event handling and
--  login initialization.
-- ============================================================

local ADDON_NAME = "!!!!OpulentCastingBars"

-- Global namespace shared by every module. localization.lua loads
-- first and has already created it (with SCB.L), so extend it.
SCB = SCB or {}
SCB.TEX_PATH   = "Interface\\AddOns\\!!!!OpulentCastingBars\\textures\\"
-- Seconds FX layers stay at their current alpha once a cast ends. Longer
-- than every end-of-cast animation, so the single bar fade (Animations.lua)
-- is what fades them: every texture fades at the same rate.
SCB.FX_LINGER  = 1.2

-- ============================================================
--  SETTINGS (SavedVariables)
-- ============================================================

SCB.Config = {}

SCB.Config.defaults = {
    x            = 0,
    y            = -250,
    anchor       = "CENTER",
    barWidth     = 400,
    barHeight    = 200,
    locked            = true,
    showCastTime      = true,
    showSpellName     = true,
    hideBlizzardBar   = true,
    scale        = 0.8,
    defaultSchool = "metal",
    previewDuration = 3,
    useSchoolDetection = true,
    useThemeAssignments = false,
    themeAssignments = {},
    professionAssignments = {},
    spellThemeOverrides = {},
    -- Spell name text
    textNameSize   = 13,
    textNameAlign  = "LEFT",
    textNameColor  = "white",
    textNameTruncate = true,
    barStrata    = "MEDIUM",
    precacheOnLogin = true,
    -- Timer text
    textTimerSize  = 13,
    textTimerAlign = "RIGHT",
    textTimerColor = "white",
    -- Font and shared text style
    fontFace       = "Friz Quadrata TT",
    textOutline    = false,
    textCentered   = false,
    textCustomColor = {r=1.0, g=1.0, b=1.0},
    -- User XY offsets, added on top of each style's own text offsets
    textNamePosX  = 0,
    textNamePosY  = 0,
    textTimerPosX = 0,
    textTimerPosY = 0,
    -- Minimap button
    minimapButton      = true,
    minimapButtonAngle = 225,
}

-- Load the per-character SavedVariables table, fill in any missing defaults
-- (tables are copied so the defaults are never mutated). The account-wide
-- OpulentCastingBarsDB only holds the profiles (see Profiles.lua).
function SCB.Config:Init()
    OpulentCastingBarsDB = OpulentCastingBarsDB or {}
    OpulentCastingBarsCharDB = OpulentCastingBarsCharDB or {}
    for k, v in pairs(self.defaults) do
        if OpulentCastingBarsCharDB[k] == nil then
            if type(v) == "table" then
                local c = {}
                for tk, tv in pairs(v) do c[tk] = tv end
                OpulentCastingBarsCharDB[k] = c
            else
                OpulentCastingBarsCharDB[k] = v
            end
        end
    end
    if OpulentCastingBarsCharDB.fontFace == "DEFAULT" or OpulentCastingBarsCharDB.fontFace == "BLIZZARD" then
        OpulentCastingBarsCharDB.fontFace = self.defaults.fontFace
    end
    self.db = OpulentCastingBarsCharDB
end

function SCB.Config:Get(key)
    return self.db[key]
end

-- Every write queues a save into the active profile (one at a time).
function SCB.Config:Set(key, value)
    self.db[key] = value
    if SCB and SCB.Profiles and SCB.Profiles.OnSettingChanged then
        SCB.Profiles:OnSettingChanged()
    end
end

-- Restore every setting to its default (table defaults are copied).
function SCB.Config:Reset()
    for k, v in pairs(self.defaults) do
        if type(v) == "table" then
            local c = {}
            for tk, tv in pairs(v) do c[tk] = tv end
            self.db[k] = c
        else
            self.db[k] = v
        end
    end
    -- The overrides table was replaced: re-point OCBSpellOverridesDB at it.
    if OCBSpellOverrides and OCBSpellOverrides.Sync then OCBSpellOverrides.Sync() end
    if SCB.Profiles and SCB.Profiles.OnSettingChanged then SCB.Profiles:OnSettingChanged() end
end

-- ============================================================
--  CAST EVENTS
-- ============================================================

SCB.Events = {}

local function ItemIcon(itemID)
    if C_Item and C_Item.GetItemIconByID then return C_Item.GetItemIconByID(itemID) end
    return GetItemIcon and GetItemIcon(itemID)
end

-- ID of the item the player is using right now (IsCurrentItem), or nil.
-- Looks through the equipment, then the carried bags. Only called when a
-- cast starts, never per tick.
local function CurrentItemID()
    if type(IsCurrentItem) ~= "function" then return nil end
    for slot = 0, 19 do
        local itemID = GetInventoryItemID("player", slot)
        if itemID and IsCurrentItem(itemID) then return itemID end
    end
    for bag = 0, 4 do
        for slot = 1, GetContainerNumSlots(bag) or 0 do
            local itemID = GetContainerItemID(bag, slot)
            if itemID and IsCurrentItem(itemID) then return itemID end
        end
    end
    return nil
end

-- Icon for a cast: the icon of the item being used, if any, else the
-- spell texture (also when the item's icon is not cached yet).
function SCB.Events:ResolveCastIcon(spellTexture)
    local itemID = CurrentItemID()
    return itemID and ItemIcon(itemID) or spellTexture
end

-- Name, rank and icon of a spell ID (GetSpellInfo works for any ID).
local function GetSpellIdentityByID(spellID)
    spellID = tonumber(spellID)
    if not spellID then return nil end
    return GetSpellInfo(spellID)
end

-- True when name matches and, if an expected rank is given, the rank matches too.
local function SpellIdentityMatches(name, rank, expectedName, expectedRank)
    if not name or not expectedName or name ~= expectedName then return false end
    if expectedRank and expectedRank ~= "" then
        return rank ~= nil and rank ~= "" and rank == expectedRank
    end
    return true
end

-- Spell ID of a spellbook slot, read from its spell link.
local function SpellBookSlotID(slot)
    local link = GetSpellLink(slot, BOOKTYPE_SPELL or "spell")
    return link and tonumber(link:match("spell:(%d+)"))
end
SCB.Events.SpellBookSlotID = SpellBookSlotID

-- Find a spell's ID in the player's spellbook. With a rank, the first exact
-- match is returned; without one, the highest matching ID (top rank).
-- C_Spell.GetSpellInfo("Name") / ("Name(Rank N)") resolves a known spell
-- in one call (its spellID field); the result is kept only if its name and
-- rank really match. Otherwise (other subtexts, such as profession ranks)
-- the spellbook is walked, slot by slot.
local function FindSpellBookID(spellName, spellRank)
    if not spellName then return nil end

    local query = spellName
    if spellRank and spellRank ~= "" then query = spellName .. "(" .. spellRank .. ")" end
    local info = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(query)
    local quickID = info and tonumber(info.spellID)
    if quickID then
        local idName, idRank = GetSpellInfo(quickID)
        if SpellIdentityMatches(idName, idRank, spellName, spellRank) then return quickID end
    end

    local bookType = BOOKTYPE_SPELL or "spell"
    local bestID
    for tab = 1, GetNumSpellTabs() or 0 do
        local _, _, offset, numSpells = GetSpellTabInfo(tab)
        offset, numSpells = offset or 0, numSpells or 0
        for slot = offset + 1, offset + numSpells do
            local name, rank = GetSpellName(slot, bookType)
            if SpellIdentityMatches(name, rank, spellName, spellRank) then
                local spellID = SpellBookSlotID(slot)
                if spellID then
                    if spellRank and spellRank ~= "" then return spellID end
                    if not bestID or spellID > bestID then bestID = spellID end
                end
            end
        end
    end
    return bestID
end

SCB.Events.spellIdentityCache = {}   -- "name\031rank" -> spellID, or false when unresolved
SCB.Events.recentCasts = {}          -- newest first, capped at 10 (Spells page history)
SCB.Events.castSerial = 0

-- Best spell ID for a cast. The event's own spellID is trusted only when
-- it really names this spell. Otherwise, in order: the spellbook, a recipe
-- seen in the trade skill window, the combat log, the item being used,
-- and the addon's spell table (accepted only if it gives a single answer).
function SCB.Events:ResolveSpellID(eventSpellID, spellName, spellRank)
    local numericID = tonumber(eventSpellID)
    if numericID then
        local idName, idRank = GetSpellIdentityByID(numericID)
        if SpellIdentityMatches(idName, idRank, spellName, spellRank) then
            return numericID
        end
    end

    if not spellName then return nil end
    local cacheKey = spellName .. "\031" .. tostring(spellRank or "")
    -- false caches a miss, so an unresolvable spell does not rescan the
    -- spellbook and spell table on every cast (cleared on SPELLS_CHANGED).
    local cached = self.spellIdentityCache[cacheKey]
    if cached then return cached end
    if cached == false then return self:CastIDFromLog(spellName, spellRank) end

    local resolved = FindSpellBookID(spellName, spellRank)

    -- A crafting recipe seen in the trade skill window.
    if not resolved and SCB.SpellData then
        local recipeID = SCB.SpellData:GetRecipeIDByName(spellName)
        local idName = recipeID and GetSpellInfo(recipeID)
        if idName == spellName then resolved = recipeID end
    end

    -- A cast the combat log has named this session (items, quest spells).
    if not resolved then resolved = self:CastIDFromLog(spellName, spellRank) end

    -- The use effect of the item being used.
    if not resolved then resolved = self:CastIDFromItem(spellName, spellRank) end

    if not resolved and SCB.Schools and SCB.Schools.spellTable then
        local onlyMatch
        for id in pairs(SCB.Schools.spellTable) do
            local idName, idRank = GetSpellIdentityByID(id)
            if SpellIdentityMatches(idName, idRank, spellName, spellRank) then
                if spellRank and spellRank ~= "" then
                    onlyMatch = tonumber(id)
                    break
                elseif onlyMatch and onlyMatch ~= tonumber(id) then
                    onlyMatch = nil
                    break
                else
                    onlyMatch = tonumber(id)
                end
            end
        end
        resolved = onlyMatch
    end

    self.spellIdentityCache[cacheKey] = resolved or false
    return resolved
end

-- Spell ID the combat log gave a cast of this name, kept when its
-- name and rank match.
function SCB.Events:CastIDFromLog(spellName, spellRank)
    local id = SCB.SpellData and SCB.SpellData:GetCastIDByName(spellName)
    if not id then return nil end
    local idName, idRank = GetSpellIdentityByID(id)
    if SpellIdentityMatches(idName, idRank, spellName, spellRank) then return id end
    return nil
end

-- Spell ID of the use effect of the item being used, kept when its name
-- and rank match the cast. C_Item.GetItemSpell (WrathClassicAPI) returns
-- name, spellID; !!!ClassicAPI replaces it with the game's own version,
-- which returns name, rank, so anything but a number is ignored.
function SCB.Events:CastIDFromItem(spellName, spellRank)
    if not (C_Item and C_Item.GetItemSpell) then return nil end
    local itemID = CurrentItemID()
    if not itemID then return nil end
    local _, id = C_Item.GetItemSpell(itemID)
    if type(id) ~= "number" then return nil end
    local idName, idRank = GetSpellIdentityByID(id)
    if SpellIdentityMatches(idName, idRank, spellName, spellRank) then return id end
    return nil
end

-- Record a cast start in the history. A repeat of the same spell within
-- 0.75 s updates the newest entry instead of adding a duplicate.
function SCB.Events:RememberLastCast(eventSpellID, spellName, spellRank, icon)
    local resolvedID = self:ResolveSpellID(eventSpellID, spellName, spellRank)
    self.lastCastSpellID = resolvedID
    self.lastCastName = spellName
    self.lastCastRank = spellRank
    self.lastCastIcon = icon

    local now = GetTime()
    local newest = self.recentCasts[1]
    local isDuplicate = newest
        and newest.name == spellName
        and tostring(newest.rank or "") == tostring(spellRank or "")
        and (now - (newest.time or 0)) < 0.75
    local record
    if isDuplicate then
        record = newest
        record.id = resolvedID or record.id
        record.icon = icon or record.icon
        record.rawEventSpellID = eventSpellID
        record.time = now
    else
        self.castSerial = self.castSerial + 1
        record = {
            serial = self.castSerial,
            id = resolvedID,
            name = spellName,
            rank = spellRank,
            icon = icon,
            rawEventSpellID = eventSpellID,
            time = now,
        }
        table.insert(self.recentCasts, 1, record)
        while #self.recentCasts > 10 do table.remove(self.recentCasts) end
    end
    self.lastCastRecord = record
    -- The Spells page refreshes once, in RecordCastResolution, which always follows.
    return record
end

-- Attach the detection result (natural style, override, final style) to the
-- newest history entry so the Spells page can explain it.
function SCB.Events:RecordCastResolution(eventSpellID, spellName, spellRank, finalStyle)
    local record = self.lastCastRecord
    if not record then return end

    local schools = SCB.Schools
    local naturalSchool = schools and schools.GetNaturalSchoolForSpell
        and schools:GetNaturalSchoolForSpell(self.lastCastSpellID, spellName) or nil
    record.rawEventSpellID = eventSpellID
    record.id = self.lastCastSpellID or record.id
    record.name = spellName or record.name
    record.rank = spellRank or record.rank
    record.naturalSchool = naturalSchool
    record.overrideID = schools and schools.lastOverrideMatchID or nil
    record.overrideTheme = schools and schools.lastOverrideMatchTheme or nil
    record.finalStyle = finalStyle
    self.lastResolution = record

    if SCB.Options and SCB.Options.RefreshFromConfig then
        SCB.Options.RefreshFromConfig()
    end
end

function SCB.Events:Register(frame)
    -- Player only: these events fire for every caster the client tracks
    -- (target, focus, party, ...). The unit filter drops the others before
    -- they reach Lua.
    frame:RegisterUnitEvent("UNIT_SPELLCAST_START", "player")
    frame:RegisterUnitEvent("UNIT_SPELLCAST_STOP", "player")
    -- Tells a completed cast (SUCCEEDED, then STOP) from a cancelled one.
    frame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    frame:RegisterUnitEvent("UNIT_SPELLCAST_FAILED", "player")
    frame:RegisterUnitEvent("UNIT_SPELLCAST_INTERRUPTED", "player")
    frame:RegisterUnitEvent("UNIT_SPELLCAST_DELAYED", "player")
    frame:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", "player")
    frame:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_STOP", "player")
    frame:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_UPDATE", "player")
    frame:RegisterEvent("SPELLS_CHANGED")
    -- UNIT_SPELLCAST_* args: unit, spellName, rank, castID, spellID
    -- (castID and spellID can be nil; Dispatch handles both).
    frame:SetScript("OnEvent", function(self, event, unit, spellName, spellRank, castID, spellID)
        SCB.Events:Dispatch(event, unit, castID, spellID, spellName, spellRank)
    end)
end

-- Fishing channels: the bar is a fixed 30 s when the client reports no
-- usable timing, and a fishing channel always ends as a completion (it
-- normally ends early, on a catch). Every rank shares the name.
local FISHING_IDS = { [7620]=true, [7731]=true, [7732]=true, [18248]=true,
                      [33095]=true, [51294]=true }
local function IsFishing(spellID, name)
    if FISHING_IDS[tonumber(spellID) or 0] then return true end
    return name ~= nil and name == GetSpellInfo(7620)
end

-- STOP / CHANNEL_STOP fire whether the spell completed or was cut short
-- (a channel is never followed by INTERRUPTED, and a cancelled cast's STOP
-- may arrive before its INTERRUPTED). Decide which one it was, so a cut
-- short spell plays the cancel animation (flash of what was revealed)
-- rather than the completion flash:
--   * a cast completed if SUCCEEDED fired for it;
--   * otherwise (and for every channel, whose SUCCEEDED fires at its
--     start) it completed only if it stopped at, or within this margin
--     of, its scheduled end. Event timing is not exact, so the margin
--     keeps a spell that ends on time from reading as cancelled.
local EARLY_STOP_MARGIN = 0.25   -- seconds

function SCB.Events:IsCompletedStop(event)
    local a = self.active
    if event == "UNIT_SPELLCAST_CHANNEL_STOP" then
        if a and a.fishing then return true end
    elseif a and a.succeeded then
        return true
    end
    local bar = SCB.Bar
    if not (bar and bar.isActive and bar.castEnd) then return true end
    return (bar.castEnd - GetTime()) <= EARLY_STOP_MARGIN
end

-- ---- Waiting for a spell's school --------------------------------
-- A spell that is styled by its school, but whose school has never been
-- seen yet (SpellData.lua learns it from the combat log), waits up to
-- SCHOOL_WAIT seconds for the combat log entry of its own start before
-- the bar is shown. The combat log normally reports it at once, so the
-- bar starts in the same moment; the bar uses the cast's own start and
-- end times, so a short wait never shifts it. Only the first cast of a
-- spell ever waits: the school is remembered across sessions. A cast
-- whose spell ID is not known (not in the spellbook) also learns its
-- ID from that entry, matched by name.
local SCHOOL_WAIT = 0.25

local pendingDriver = CreateFrame("Frame")
pendingDriver:Hide()
pendingDriver:SetScript("OnUpdate", function(self)
    local p = SCB.Events.pending
    if not p then self:Hide() return end
    if GetTime() >= p.deadline then SCB.Events:StartPending() end
end)

function SCB.Events:OnCastLogged(spellID, spellName, isCast)
    local p = self.pending
    if not p then return end
    if not p.spellID and isCast and spellName == p.name then
        local idName, idRank = GetSpellIdentityByID(spellID)
        if SpellIdentityMatches(idName, idRank, p.name, p.rank) then
            p.spellID = spellID
            self.lastCastSpellID = spellID
            if self.lastCastRecord and self.lastCastRecord.name == p.name then
                self.lastCastRecord.id = spellID
            end
        end
    end
    if p.spellID == spellID
       or (spellName and spellName == p.name
           and SCB.SpellData and SCB.SpellData:GetSchoolMask(p.spellID, p.name)) then
        self:StartPending()
    end
end

function SCB.Events:CancelPending()
    self.pending = nil
    pendingDriver:Hide()
end

-- Start the waiting cast now (school learned or wait over), with fresh
-- timing; dropped if the cast is no longer running.
function SCB.Events:StartPending()
    local p = self.pending
    self:CancelPending()
    if not p then return end
    local name, texture, startMS, endMS, isTradeSkill = self:ReadCastInfo(p.isChannel)
    if not name or name ~= p.name then return end
    self:BeginCast(p, texture, startMS, endMS, isTradeSkill)
end

-- name, icon, start and end (ms) and trade-skill flag of the player's
-- current cast or channel.
function SCB.Events:ReadCastInfo(isChannel)
    local _, name, texture, startMS, endMS, isTradeSkill
    if isChannel then
        name, _, _, texture, startMS, endMS, isTradeSkill = UnitChannelInfo("player")
    else
        name, _, _, texture, startMS, endMS, isTradeSkill = UnitCastingInfo("player")
    end
    return name, texture, startMS, endMS, isTradeSkill and true or false
end

-- Show the bar for a cast that has started (c: isChannel, castID, spellID,
-- name, rank; texture and timing from ReadCastInfo).
function SCB.Events:BeginCast(c, texture, startMS, endMS, isTradeSkill)
    local isChannel, castID, spellID, name, spellRank = c.isChannel, c.castID, c.spellID, c.name, c.rank
    local fishing = isChannel and IsFishing(spellID, name)

    local duration
    if fishing and not (startMS and endMS and endMS > startMS) then
        duration = 30
        startMS  = GetTime() * 1000
        endMS    = startMS + 30000
    else
        duration = math.max(((endMS or 0) - (startMS or 0)) / 1000, 0)
        -- Timing can be missing right after a cancel + instant recast.
        -- Reuse this spell's last known duration so StartCast does not
        -- receive 0 and bail out.
        local durKey = spellID or name   -- never index with nil
        if duration <= 0 then
            duration = (self._lastDuration and self._lastDuration[durKey]) or 0
            startMS  = nil
            endMS    = nil
        else
            self._lastDuration = self._lastDuration or {}
            self._lastDuration[durKey] = duration
        end
    end

    local school = SCB.Schools:DetectFromSpell(spellID, name, spellRank, isTradeSkill)
    self:RecordCastResolution(c.eventSpellID, name, spellRank, school)

    -- A new cast makes any late FAILED/INTERRUPTED for the previous
    -- one irrelevant; without this, such an event would stop this cast.
    self.lastStoppedID = nil

    self.active = { isChannel = isChannel, castID = castID, name = name,
                    fishing = fishing, succeeded = false }

    if school == "blizzard" then
        -- This spell is assigned to the default Blizzard bar.
        self.active.blizzard = true
        if SCB._blizzardDynamic then SCB.HideBlizzardBarFrames(false) end
        return
    end

    -- A spell the player has learned and a trade skill cast are never an
    -- item's use effect: skip the equipment and bag scan for them.
    -- IsPlayerSpell (WrathClassicAPI) also knows profession recipes, which
    -- IsSpellKnown does not.
    local numericID = tonumber(spellID)
    local learned = isTradeSkill
        or (numericID and (IsPlayerSpell or IsSpellKnown)(numericID))
    local barIcon = learned and texture or self:ResolveCastIcon(texture)
    SCB.Bar:StartCast(name, duration, school, isChannel, barIcon, startMS, endMS, numericID)
end

function SCB.Events:Dispatch(event, unit, castID, spellID, spellName, spellRank)
    if event == "SPELLS_CHANGED" then
        self.spellIdentityCache = {}
        return
    end

    if unit ~= "player" then return end

    if event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_CHANNEL_START" then
        local isChannel = (event == "UNIT_SPELLCAST_CHANNEL_START")

        -- Name/rank come with the event; timing and icon from
        -- UnitCastingInfo / UnitChannelInfo.
        local n, texture, startMS, endMS, isTradeSkill = self:ReadCastInfo(isChannel)
        local name = spellName or n
        if not name then return end

        self:CancelPending()
        self:RememberLastCast(spellID, name, spellRank, texture)

        -- The event's spell ID when it names this spell, else the one
        -- resolved from the name and rank (spellbook, recipes, spell table).
        local resolvedID = self.lastCastSpellID or tonumber(spellID)
        local c = { isChannel = isChannel, castID = castID, spellID = resolvedID,
                    eventSpellID = spellID, name = name, rank = spellRank }

        if SCB.Schools:WaitsForSchool(resolvedID, name, spellRank, isTradeSkill) then
            -- The previous cast (if still shown) has ended.
            self.active = nil
            c.deadline = GetTime() + SCHOOL_WAIT
            self.pending = c
            pendingDriver:Show()
            return
        end
        self:BeginCast(c, texture, startMS, endMS, isTradeSkill)

    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        -- Casts: SUCCEEDED comes right before STOP when the spell goes off.
        -- (A channel fires it at its start, so it says nothing there.)
        local a = self.active
        if a and not a.isChannel and castID == a.castID then
            a.succeeded = true
        end

    elseif event == "UNIT_SPELLCAST_STOP"
        or event == "UNIT_SPELLCAST_CHANNEL_STOP" then
        local isChannelStop = (event == "UNIT_SPELLCAST_CHANNEL_STOP")
        local p = self.pending
        if p and p.isChannel == isChannelStop and (isChannelStop or castID == p.castID) then
            -- Ended before its bar was shown.
            self:CancelPending()
            return
        end
        local a = self.active
        if not a or a.isChannel ~= isChannelStop then return end
        if not isChannelStop and castID ~= a.castID then return end
        local completed = self:IsCompletedStop(event)
        self.active = nil
        if not isChannelStop then self.lastStoppedID = castID end
        SCB.Bar:StopCast(completed)

    elseif event == "UNIT_SPELLCAST_FAILED"
        or event == "UNIT_SPELLCAST_INTERRUPTED" then
        local p = self.pending
        if p and not p.isChannel and castID == p.castID then
            self:CancelPending()
            return
        end
        -- Casts only: a channel always ends with CHANNEL_STOP. A failure
        -- normally precedes STOP. One that arrives after STOP for the cast
        -- that just ended (lastStoppedID) is still accepted, but the end
        -- animation STOP chose keeps playing.
        local a = self.active
        local current = a and not a.isChannel and castID == a.castID
        if not current and (castID == nil or castID ~= self.lastStoppedID) then return end
        if current then self.active = nil end
        self.lastStoppedID = nil
        SCB.Bar:StopCast(false)

    elseif event == "UNIT_SPELLCAST_DELAYED"
        or event == "UNIT_SPELLCAST_CHANNEL_UPDATE" then
        -- Pushback: the event carries no timing, so re-read it for the
        -- spell that is shown.
        local isChannel = (event == "UNIT_SPELLCAST_CHANNEL_UPDATE")
        local a = self.active
        if not a or a.isChannel ~= isChannel then return end
        local name, _, sms, ems = self:ReadCastInfo(isChannel)
        if name and name == a.name and sms and ems then
            SCB.Bar:ApplyPushback(sms / 1000, ems / 1000)
        end
    end
end

-- ============================================================
--  HIDE BLIZZARD CAST BAR
-- ============================================================

local BLIZZARD_BARS = {
    "CastingBarFrame",
}

-- Two hiding modes:
--   static  : the Blizzard bar is always hidden (alpha 0).
--   dynamic : used when some school/profession is assigned to the
--             "Blizzard UI" style; the bar is hidden or shown per cast.
SCB._blizzardDynamic = false
local _blizzStaticHide = false
local _blizzHooked = {}

-- Static hide: hook the Blizzard bar's own OnShow/OnUpdate so the cost is
-- only paid while that bar is shown, and its scripts stay intact so it
-- can be restored when the option is turned off.
local function HookBlizzardBars()
    for _, name in ipairs(BLIZZARD_BARS) do
        local f = _G[name]
        if f and not _blizzHooked[name] then
            _blizzHooked[name] = true
            local function enforce()
                if _blizzStaticHide and f:GetAlpha() ~= 0 then f:SetAlpha(0) end
            end
            f:HookScript("OnShow", enforce)
            f:HookScript("OnUpdate", enforce)
        end
    end
end

-- True when any school or profession is assigned to the Blizzard bar.
local function HasBlizzardAssignments()
    if not (SCB.Config and SCB.Config:Get("useThemeAssignments")) then return false end
    local assignments = SCB.Config:Get("themeAssignments") or {}
    for _, v in pairs(assignments) do
        if v == "blizzard" then return true end
    end
    local profs = SCB.Config:Get("professionAssignments") or {}
    for skillID, v in pairs(profs) do
        -- Skip keys that are not a listed profession (e.g. from a shared
        -- profile written by another version of the addon).
        if v == "blizzard" and SCB.Schools:IsProfessionAvailable(skillID) then
            return true
        end
    end
    return false
end

function SCB.HideBlizzardBarFrames(hide)
    local a = hide and 0 or 1
    for _, name in ipairs(BLIZZARD_BARS) do
        local f = _G[name]
        if f then f:SetAlpha(a) end
    end
end

function SCB.ApplyHideBlizzardBar(hide)
    if hide then
        if HasBlizzardAssignments() then
            SCB._blizzardDynamic = true
            _blizzStaticHide = false
            SCB.HideBlizzardBarFrames(true)
        else
            SCB._blizzardDynamic = false
            _blizzStaticHide = true
            HookBlizzardBars()
            SCB.HideBlizzardBarFrames(true)
        end
    else
        SCB._blizzardDynamic = false
        _blizzStaticHide = false
        for _, name in ipairs(BLIZZARD_BARS) do
            local f = _G[name]
            if f then
                f:SetAlpha(1)
                for _, child in ipairs({f:GetChildren()}) do child:SetAlpha(1) end
                for _, region in ipairs({f:GetRegions()}) do region:SetAlpha(1) end
            end
        end
    end
end

-- ============================================================
--  INIT
-- ============================================================

-- ADDON_LOADED (ours): SavedVariables are available -> load settings.
-- PLAYER_LOGIN: every addon is loaded -> build the bar and the UI.
local initFrame = CreateFrame("Frame")
initFrame:RegisterEvent("ADDON_LOADED")
initFrame:RegisterEvent("PLAYER_LOGIN")

initFrame:SetScript("OnEvent", function(self, event, addonName)

    if event == "ADDON_LOADED" and addonName == ADDON_NAME then
        SCB.Config:Init()
        SCB.SpellData:Init()

        -- Public spell-override API (OCBSpellOverrides), also used by the
        -- Spells page. OCBSpellOverridesDB always points at the live
        -- spellThemeOverrides table of the current settings.
        local function SyncSpellOverridesDB()
            local db = SCB.Config:Get("spellThemeOverrides")
            if type(db) ~= "table" then
                db = {}
                SCB.Config:Set("spellThemeOverrides", db)
            end
            OCBSpellOverridesDB = db
            return db
        end

        SyncSpellOverridesDB()
        OCBSpellOverrides = OCBSpellOverrides or {}
        OCBSpellOverrides.Sync = SyncSpellOverridesDB
        function OCBSpellOverrides.Set(spellID, school)
            spellID = tonumber(spellID)
            if not spellID or spellID <= 0 then return false end
            if not school or (SCB.Schools and not SCB.Schools:Exists(school)) then return false end
            local db = SyncSpellOverridesDB()
            db[tostring(spellID)] = nil
            db[spellID] = school
            SCB.Config:Set("spellThemeOverrides", db)
            return true
        end
        function OCBSpellOverrides.Remove(spellID)
            spellID = tonumber(spellID)
            if not spellID then return end
            local db = SyncSpellOverridesDB()
            db[spellID] = nil
            db[tostring(spellID)] = nil
            SCB.Config:Set("spellThemeOverrides", db)
        end
        function OCBSpellOverrides.Clear()
            SCB.Config:Set("spellThemeOverrides", {})
            SyncSpellOverridesDB()
        end

    elseif event == "PLAYER_LOGIN" then
        initFrame:UnregisterEvent("ADDON_LOADED")
        initFrame:UnregisterEvent("PLAYER_LOGIN")
        -- Mask textures, C_Timer and unit-filtered events come from
        -- WrathClassicAPI; without them the bar cannot be drawn.
        if not SCB.HasRequiredAPI() then
            SCB.disabled = true
            print("|cffFF4444Opulent Casting Bars|r -- " .. SCB.L["WrathClassicAPI is required. The addon is disabled."])
            return
        end
        SCB.Bar:Create()
        SCB.Profiles:Init()      -- loads this character's profile first,
        SCB.Options:Create()     -- so the pages start with its values
        if OCBSpellOverrides and OCBSpellOverrides.Sync then
            OCBSpellOverrides.Sync()
        end
        SCB.Commands:Register()

        local bar = SCB.Bar.frame
        SCB.Bar:ApplyScale()
        bar:ClearAllPoints()
        bar:SetPoint(
            SCB.Config:Get("anchor"), UIParent, SCB.Config:Get("anchor"),
            SCB.Config:Get("x"), SCB.Config:Get("y"))
        -- The bar was kept shown (transparent) while it was built and set
        -- up (see SCB.Bar:Create); it now waits hidden for the first cast.
        bar:EnableMouse(false)
        bar:Hide()

        SCB.ApplyHideBlizzardBar(SCB.Config:Get("hideBlizzardBar"))
        SCB.MinimapButton_Init()

        -- Init is done: Register() replaces this handler with the cast-event
        -- dispatcher (ADDON_LOADED and PLAYER_LOGIN were unregistered above).
        SCB.Events:Register(initFrame)

        if SCB.Precache and SCB.Config:Get("precacheOnLogin") then
            C_Timer.After(10, function() SCB.Precache:Start() end)
        end

        -- Inferno and Void are the heaviest styles: unless the full pre-warm
        -- option already covers them, warm both styles' textures (Void's
        -- include the fill vortex). Their FX are NOT built here: a style's
        -- reveal masks must be created while the bar is visible (see
        -- SCB.Bar:StartCast), and at login the bar is hidden.
        C_Timer.After(2, function()
            if SCB.Precache and SCB.Precache.StartSchool and not SCB.Config:Get("precacheOnLogin") then
                SCB.Precache:StartSchool("inferno", 1)
                SCB.Precache:StartSchool("void", 1)
            end
        end)

    end
end)
