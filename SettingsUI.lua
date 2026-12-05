-- ============================================================
--  Opulent Casting Bars -- SettingsUI.lua
--
--  Builds OCB's pages in the game's Interface Options window
--  (AddOns tab) when !!!ClassicAPI has enlarged it, otherwise in
--  a window of OCB's own with the same size and layout. Every
--  page is an options panel; the overview page is the addon's
--  entry and the other pages are listed under it.
--
--  A page is a list of rows, built the first time the page is
--  shown and laid out top to bottom in a scroll frame: section
--  headers, notes, checkboxes, sliders with a box to type an
--  exact value, dropdowns (with an optional button after them),
--  a color swatch, buttons, plain text, a spell ID box and list
--  boxes. Most rows show a label on the left and the control on
--  the right.
--
--  Settings are proxies: get() reads the value, set(value)
--  stores it, so a change applies at once. Okay and Cancel of the
--  window change nothing more. Defaults resets the shown page
--  ("These Settings") or every page ("All Settings").
-- ============================================================

SCB.UI = SCB.UI or {}
local UI = SCB.UI
local L  = SCB.L

-- variable -> setting, for NotifyUpdate / NotifyAll / SetValue.
UI.variables = {}
UI.pages = {}

-- ---- Layout ---------------------------------------------------
local PANEL_W_FALLBACK = 413   -- the window's panel area
local ROW_H      = 26
local LABEL_X    = 8
local LABEL_W    = 142
local CONTROL_X  = LABEL_X + LABEL_W + 6
local DROPDOWN_W = 136
local SLIDER_W   = 144
local LIST_ROW_H = 20

local nameCount = 0
-- Widgets built on templates whose parts are found by name ($parent...)
-- get a unique global name.
local function NewName(kind)
    nameCount = nameCount + 1
    return "OCBOptions" .. kind .. nameCount
end

local function SetEnabled(widget, enabled)
    if enabled then widget:Enable() else widget:Disable() end
end

-- Width a button needs for its text.
local function FitButton(button, minWidth)
    local w = button:GetTextWidth() or 0
    button:SetWidth(math.max(minWidth or 0, math.ceil(w) + 24))
end

local function NewButton(parent, text)
    local b = CreateFrame("Button", NewName("Button"), parent, "UIPanelButtonTemplate")
    b:SetHeight(22)
    b:SetText(text or "")
    FitButton(b, 70)
    return b
end

-- ---- Tooltips ---------------------------------------------------
local function ShowTooltip(owner, title, text)
    if not title and not text then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    if title and title ~= "" then
        GameTooltip:SetText(title, 1, 0.82, 0, 1, true)
        if text and text ~= "" then GameTooltip:AddLine(text, 1, 1, 1, true) end
    else
        GameTooltip:SetText(text, 1, 1, 1, 1, true)
    end
    GameTooltip:Show()
end

local function HideTooltip() GameTooltip:Hide() end

local function AttachTooltip(frame, title, text)
    frame:SetScript("OnEnter", function(self)
        local t = type(text) == "function" and text() or text
        ShowTooltip(self, title, t)
    end)
    frame:SetScript("OnLeave", HideTooltip)
end

-- ---- Edit box focus ---------------------------------------------
-- Edit boxes keep the focus until something else takes it; drop it
-- when the mouse is pressed anywhere else, or when the box is hidden.
-- Box scripts use the box they were set on, never the script's argument.
local focusWatcher = CreateFrame("Frame")
focusWatcher:Hide()
focusWatcher:SetScript("OnUpdate", function()
    local eb = focusWatcher.editBox
    if not eb or not eb:IsVisible() then
        if eb then eb:ClearFocus() end
        focusWatcher:Hide()
    elseif IsMouseButtonDown("LeftButton") and not MouseIsOver(eb) then
        eb:ClearFocus()
    end
end)

local function WatchFocus(eb, onGained)
    eb:SetScript("OnEditFocusGained", function()
        eb:HighlightText()
        focusWatcher.editBox = eb
        focusWatcher:Show()
        if onGained then onGained() end
    end)
end

local function UnwatchFocus(eb)
    eb:HighlightText(0, 0)
    if focusWatcher.editBox == eb then
        focusWatcher.editBox = nil
        focusWatcher:Hide()
    end
end

local function NewEditBox(parent, width, letters, numeric)
    local eb = CreateFrame("EditBox", NewName("EditBox"), parent, "InputBoxTemplate")
    eb:SetWidth(width)
    eb:SetHeight(20)
    eb:SetAutoFocus(false)
    eb:SetMaxLetters(letters or 8)
    if numeric then eb:SetNumeric(true) end
    return eb
end

-- ============================================================
--  DIALOGS (the game's own StaticPopup)
-- ============================================================

local pendingAccept
StaticPopupDialogs["OCB_OPTIONS_CONFIRM"] = {
    text         = "%s",
    button1      = L["Confirm"],
    button2      = L["Cancel"],
    OnAccept     = function()
        local fn = pendingAccept
        pendingAccept = nil
        if fn then fn() end
    end,
    OnCancel     = function() pendingAccept = nil end,
    timeout      = 0,
    whileDead    = 1,
    hideOnEscape = 1,
}

function UI.Confirm(text, onAccept)
    pendingAccept = onAccept
    StaticPopup_Show("OCB_OPTIONS_CONFIRM", text)
end

-- Ask for a line of text (a profile name).
local pendingText
local function PromptAccept(dialog)
    local eb = dialog and (dialog.editBox or _G[dialog:GetName() .. "EditBox"])
    local text = eb and strtrim(eb:GetText() or "") or ""
    local fn = pendingText
    pendingText = nil
    if fn and text ~= "" then fn(text) end
end
StaticPopupDialogs["OCB_OPTIONS_PROMPT"] = {
    text         = "%s",
    button1      = L["Confirm"],
    button2      = L["Cancel"],
    hasEditBox   = 1,
    maxLetters   = 32,
    OnAccept     = function(self) PromptAccept(self) end,
    EditBoxOnEnterPressed = function(self)
        local dialog = self:GetParent()
        PromptAccept(dialog)
        dialog:Hide()
    end,
    EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
    OnShow       = function(self)
        local eb = self.editBox or _G[self:GetName() .. "EditBox"]
        if eb then eb:SetText(""); eb:SetFocus() end
    end,
    OnHide       = function() pendingText = nil end,
    timeout      = 0,
    whileDead    = 1,
    hideOnEscape = 1,
}

function UI.Prompt(text, onAccept)
    pendingText = onAccept
    StaticPopup_Show("OCB_OPTIONS_PROMPT", text)
end

-- ============================================================
--  SETTINGS
-- ============================================================

local Setting = {}
Setting.__index = Setting

function Setting:GetValue() return self.get() end

-- Store a value and redraw every control of this setting.
function Setting:SetValue(value)
    self.set(value)
    UI.NotifyUpdate(self.variable)
end

function Setting:GetDefault()
    local d = self.default
    if type(d) == "function" then return d() end
    return d
end

-- fn(value) redraws one control from the setting's value.
function Setting:AddWidget(fn)
    self.widgets[#self.widgets + 1] = fn
end

local function Register(page, variable, label, default, get, set)
    local s = setmetatable({ variable = variable, label = label, default = default,
                             get = get, set = set, widgets = {}, page = page }, Setting)
    UI.variables[variable] = s
    page.settings[#page.settings + 1] = s
    return s
end

function UI.NotifyUpdate(variable)
    local s = UI.variables[variable]
    if not s or #s.widgets == 0 then return end
    local v = s.get()
    for _, fn in ipairs(s.widgets) do fn(v) end
end

-- Redraw every OCB control from the saved settings (profile change,
-- slash command, bar dragged while the window is open).
function UI.NotifyAll()
    for variable in pairs(UI.variables) do UI.NotifyUpdate(variable) end
end

function UI.SetValue(variable, value)
    local s = UI.variables[variable]
    if s then s:SetValue(value) end
end

-- True while Defaults is resetting settings.
function UI.IsSettingDefaults() return UI._defaulting and true or false end

-- ============================================================
--  DROPDOWN (Blizzard-style box with a scrolling list)
-- ============================================================

-- Dedicated Font objects for custom-font dropdown entries (e.g. the Font
-- picker). Passing info.fontObject lets Blizzard's UIDropDownMenu cleanly
-- reset pooled DropDownList buttons back to the default entry font for
-- every other dropdown, preventing font styles from leaking across menus.
local DROP_ENTRY_FONT = GameFontHighlightLeft or GameFontHighlight
local dropdownFonts = {}
local dropdownFontCount = 0

local function GetDropdownFontObject(path)
    if not path then return nil end
    local fo = dropdownFonts[path]
    if not fo then
        dropdownFontCount = dropdownFontCount + 1
        fo = CreateFont("OCBDropdownFont" .. dropdownFontCount)
        fo:CopyFontObject(DROP_ENTRY_FONT)
        local ok = fo:SetFont(path, 12)
        if not ok then
            fo:CopyFontObject(DROP_ENTRY_FONT)
        end
        dropdownFonts[path] = fo
    end
    return fo
end

function UI.CloseDropdown()
    if UI.dropList then UI.dropList:Hide() end
    CloseDropDownMenus()
end

function UI.IsDropdownOpen(owner)
    local list = UI.dropList
    return list and list:IsShown() and (owner == nil or list.owner == owner) and true or false
end

-- ---- Scrolling list (one shared popup for every OCB dropdown) -------
-- Looks like Blizzard's DropDownList (tooltip border, black backdrop),
-- but shows at most DROPLIST_ROWS entries with a scroll bar that can be
-- dragged or moved with the mouse wheel.
local DROPLIST_ROWS  = 20
local DROPLIST_ROW_H = 16

local function SetDropButtonFont(b, fontObject)
    b.Text:SetFontObject(fontObject or DROP_ENTRY_FONT)
    b.Text:SetJustifyH("LEFT")
end

local function GetDropList()
    if UI.dropList then return UI.dropList end
    local list = CreateFrame("Button", "OCBOptionsDropList", UIParent)
    list:SetFrameStrata("FULLSCREEN_DIALOG")
    list:SetToplevel(true)
    list:SetClampedToScreen(true)
    list:EnableMouse(true)
    list:SetBackdrop({
        bgFile   = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 32, edgeSize = 32,
        insets = { left = 11, right = 12, top = 12, bottom = 11 },
    })
    list:Hide()

    local scroll = CreateFrame("ScrollFrame", "OCBOptionsDropListScroll", list, "FauxScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", list, "TOPLEFT", 14, -16)
    scroll:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", -34, 14)
    list.scroll = scroll
    list.scrollBar = _G["OCBOptionsDropListScrollScrollBar"]

    list.buttons = {}
    for i = 1, DROPLIST_ROWS do
        local b = CreateFrame("Button", nil, list)
        b:SetHeight(DROPLIST_ROW_H)
        b:SetPoint("TOPLEFT", list, "TOPLEFT", 16, -16 - (i - 1) * DROPLIST_ROW_H)
        b:SetPoint("RIGHT", scroll, "RIGHT", 0, 0)
        local hl = b:CreateTexture(nil, "BACKGROUND")
        hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
        hl:SetBlendMode("ADD")
        hl:SetAllPoints(b)
        b:SetHighlightTexture(hl)
        local check = b:CreateTexture(nil, "ARTWORK")
        check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
        check:SetWidth(16) ; check:SetHeight(16)
        check:SetPoint("LEFT", b, "LEFT", 0, 0)
        b.Check = check
        local fs = b:CreateFontString(nil, "ARTWORK")
        fs:SetFontObject(DROP_ENTRY_FONT)
        fs:SetPoint("LEFT", b, "LEFT", 18, 0)
        fs:SetPoint("RIGHT", b, "RIGHT", -2, 0)
        fs:SetJustifyH("LEFT")
        b.Text = fs
        b:SetScript("OnClick", function(self)
            local owner, item = list.owner, self.item
            PlaySound("UChatScrollButton")
            list:Hide()
            if owner and item then owner:Choose(item) end
        end)
        list.buttons[i] = b
    end

    function list:Redraw()
        local items = self.items or {}
        local offset = FauxScrollFrame_GetOffset(self.scroll)
        for i, b in ipairs(self.buttons) do
            local item = items[i + offset]
            b.item = item
            if item and i <= self.numRows then
                b.Text:SetText(item.label)
                SetDropButtonFont(b, self.owner.entryFont
                    and GetDropdownFontObject(self.owner.entryFont(item.key)))
                if item.key == self.current then b.Check:Show() else b.Check:Hide() end
                b:Show()
            else
                b:Hide()
            end
        end
    end
    local function Update()
        FauxScrollFrame_Update(list.scroll, #(list.items or {}), list.numRows, DROPLIST_ROW_H)
        list:Redraw()
    end
    list.Update = Update
    scroll:SetScript("OnVerticalScroll", function(self, offset)
        FauxScrollFrame_OnVerticalScroll(self, offset, DROPLIST_ROW_H, Update)
    end)
    -- The wheel works anywhere over the list, not just over the bar.
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(self, delta)
        local bar = self.scrollBar
        if bar and bar:IsShown() then
            bar:SetValue(bar:GetValue() - delta * DROPLIST_ROW_H * 3)
        end
    end)
    -- Click anywhere else closes the list.
    list:SetScript("OnUpdate", function(self)
        if (IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton"))
            and not MouseIsOver(self) and not (self.ownerButton and MouseIsOver(self.ownerButton)) then
            self:Hide()
        end
    end)
    list:SetScript("OnHide", function(self) self.owner, self.ownerButton = nil, nil end)
    tinsert(UISpecialFrames, "OCBOptionsDropList")
    UI.dropList = list
    return list
end

local function OpenDropList(dd, button)
    local list = GetDropList()
    if list:IsShown() and list.owner == dd then list:Hide() return end
    list:Hide()
    CloseDropDownMenus()
    local items = dd.getItems() or {}
    local current = dd.getValue and dd.getValue()
    local numRows = math.max(1, math.min(DROPLIST_ROWS, #items))
    list.items, list.current, list.numRows = items, current, numRows
    list.owner, list.ownerButton = dd, button

    -- Width fits the longest entry.
    local w = math.max(DROPDOWN_W, dd.boxWidth or 0)
    local probe = list.buttons[1].Text
    for _, item in ipairs(items) do
        SetDropButtonFont(list.buttons[1], dd.entryFont and GetDropdownFontObject(dd.entryFont(item.key)))
        probe:SetText(item.label)
        w = math.max(w, math.ceil(probe:GetStringWidth() or 0) + 24)
    end
    local scrolls = #items > numRows
    list:SetWidth(w + 32 + (scrolls and 22 or 0))
    list:SetHeight(numRows * DROPLIST_ROW_H + 30)
    list.scroll:ClearAllPoints()
    list.scroll:SetPoint("TOPLEFT", list, "TOPLEFT", 14, -16)
    list.scroll:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", scrolls and -34 or -14, 14)

    -- Start scrolled so the selected entry is visible.
    local offset = 0
    for i, item in ipairs(items) do
        if item.key == current then offset = math.max(0, math.min(i - 1, #items - numRows)) break end
    end
    list:ClearAllPoints()
    list:SetPoint("TOPLEFT", dd, "BOTTOMLEFT", 16, 6)
    list:Show()
    FauxScrollFrame_SetOffset(list.scroll, offset)
    list.scrollBar:SetValue(offset * DROPLIST_ROW_H)
    list.Update()
    PlaySound("igMainMenuOptionCheckBoxOn")
end

-- A Blizzard-looking dropdown box. getItems() -> { { key=, label= }, ... }.
local function NewDropdownBox(parent, getItems, getValue, onSelect, entryFont)
    local dd = CreateFrame("Frame", NewName("Dropdown"), parent, "UIDropDownMenuTemplate")
    UIDropDownMenu_SetWidth(dd, DROPDOWN_W)
    dd:EnableMouse(true)
    local ddText = _G[dd:GetName() .. "Text"]
    if ddText then ddText:SetFontObject(GameFontHighlight) ; ddText:SetJustifyH("RIGHT") end

    dd.getItems, dd.getValue, dd.onSelect, dd.entryFont = getItems, getValue, onSelect, entryFont

    function dd:Choose(item)
        UIDropDownMenu_SetText(dd, item.label)
        if onSelect then onSelect(item.key) end
    end

    local btn = _G[dd:GetName() .. "Button"]
    if btn then
        btn:SetScript("OnClick", function(self) OpenDropList(dd, self) end)
    end

    function dd:Redraw(value)
        if value == nil then value = getValue() end
        local text = value ~= nil and tostring(value) or ""
        for _, item in ipairs(getItems() or {}) do
            if item.key == value then text = item.label break end
        end
        UIDropDownMenu_SetText(dd, text)
        if UI.IsDropdownOpen(dd) then
            UI.dropList.current = value
            UI.dropList:Redraw()
        end
    end

    dd:SetScript("OnHide", function(self)
        if UI.IsDropdownOpen(self) then UI.CloseDropdown() end
    end)
    return dd
end

-- ============================================================
--  PAGES
-- ============================================================

local Page = {}
Page.__index = Page

-- A page of the AddOns tab. parent is another page (nil = top level).
function UI.NewPage(name, parent)
    local panel = CreateFrame("Frame", NewName("Panel"), UIParent)
    panel:Hide()
    panel.name = name
    if parent then panel.parent = parent.name end
    local page = setmetatable({ name = name, parentPage = parent, category = panel, panel = panel,
                                rows = {}, settings = {}, children = {} }, Page)
    panel.okay    = function() end
    panel.cancel  = function() end
    panel.default = function() UI.DefaultPage(page) end
    panel.refresh = function() UI.RefreshPage(page) end
    panel:SetScript("OnShow", function()
        UI.BuildPage(page)
        UI.RefreshPage(page)
        if UI.onPageShown then UI.onPageShown(page) end
    end)
    panel:SetScript("OnHide", function()
        UI.CloseDropdown()
        if focusWatcher.editBox then focusWatcher.editBox:ClearFocus() end
    end)
    if parent then parent.children[#parent.children + 1] = page end
    UI.pages[#UI.pages + 1] = page
    return page
end

-- Rows are kept as descriptions until the page is first shown.
function Page:AddRow(row)
    self.rows[#self.rows + 1] = row
    return row
end

-- Build every row (once) in a scroll frame filling the panel.
function UI.BuildPage(page)
    if page.built then return end
    page.built = true
    local panel = page.panel

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -16)
    title:SetJustifyH("LEFT")
    title:SetText(page.name)
    page.title = title

    local scrollName = NewName("Scroll")
    local scroll = CreateFrame("ScrollFrame", scrollName, panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, -42)
    scroll:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -30, 8)
    page.scroll = scroll

    local pw = panel:GetWidth()
    if not pw or pw < 200 then pw = PANEL_W_FALLBACK end
    local width = pw - 38
    page.rowWidth = width

    local child = CreateFrame("Frame", nil, scroll)
    child:SetWidth(width)
    child:SetHeight(1)
    scroll:SetScrollChild(child)
    page.child = child

    local y = 4
    for _, row in ipairs(page.rows) do
        local f = CreateFrame("Frame", nil, child)
        f:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
        f:SetWidth(width)
        local h = row.build(f, width) or ROW_H
        f:SetHeight(h)
        row.frame = f
        y = y + h
    end
    child:SetHeight(y + 8)
    scroll:UpdateScrollChildRect()
end

-- Redraw a page's controls (window opened, page shown, Defaults).
function UI.RefreshPage(page)
    if not page.built then return end
    for _, s in ipairs(page.settings) do UI.NotifyUpdate(s.variable) end
    for _, row in ipairs(page.rows) do
        if row.refresh then row.refresh() end
    end
end

-- Defaults for one page: every setting back to its default, then the
-- page's own reset (UI.onPageDefault, set by Options.lua).
function UI.DefaultPage(page)
    UI._defaulting = true
    local ok, err = pcall(function()
        for _, s in ipairs(page.settings) do
            local d = s:GetDefault()
            if d ~= nil then s.set(d) end
        end
        if UI.onPageDefault then UI.onPageDefault(page) end
    end)
    UI._defaulting = nil
    if not ok then geterrorhandler()(err) end
    UI.RefreshPage(page)
end

-- ---- Row parts ---------------------------------------------------

local function Label(row, text, x, width)
    local fs = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    fs:SetPoint("LEFT", row, "LEFT", x or LABEL_X, 0)
    fs:SetWidth(width or LABEL_W)
    fs:SetJustifyH("LEFT")
    fs:SetText(text or "")
    return fs
end

-- Row height that fits a wrapped label.
local function FitHeight(...)
    local h = ROW_H
    for i = 1, select("#", ...) do
        local fs = select(i, ...)
        if fs then h = math.max(h, math.ceil(fs:GetHeight() or 0) + 10) end
    end
    return h
end

-- Mouse area over a label, for its tooltip.
local function LabelTooltip(row, fs, title, text)
    if not text or text == "" then return end
    local hit = CreateFrame("Frame", nil, row)
    hit:SetAllPoints(fs)
    hit:EnableMouse(true)
    AttachTooltip(hit, title, text)
end

-- ---- Section / note / text --------------------------------------

function Page:Section(text)
    return self:AddRow({ build = function(row, width)
        local fs = row:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
        fs:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", LABEL_X - 2, 8)
        fs:SetJustifyH("LEFT")
        fs:SetText(text or "")
        local line = row:CreateTexture(nil, "ARTWORK")
        line:SetTexture(1, 1, 1, 0.15)
        line:SetHeight(1)
        line:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", LABEL_X - 2, 4)
        line:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -4, 4)
        return 36
    end })
end

-- Wrapped text across the page.
function Page:Note(text)
    return self:AddRow({ build = function(row, width)
        local fs = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        fs:SetPoint("TOPLEFT", row, "TOPLEFT", LABEL_X, -4)
        fs:SetWidth(width - LABEL_X - 8)
        fs:SetJustifyH("LEFT")
        fs:SetText(text or "")
        return math.max(18, math.ceil(fs:GetHeight() or 14) + 8)
    end })
end

-- Label on the left, plain text in the control column. setup(frame) and
-- cleanup(frame) get the row frame (frame.Value is the text).
function Page:TextRow(label, text, tooltip, setup, cleanup, height)
    local row = { cleanup = cleanup }
    row.build = function(f, width)
        local lfs = Label(f, label)
        LabelTooltip(f, lfs, label, tooltip)
        local v = f:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        v:SetPoint("LEFT", f, "LEFT", CONTROL_X, 0)
        v:SetWidth(width - CONTROL_X - 6)
        v:SetJustifyH("LEFT")
        f.Value = v
        local t = text
        if type(t) == "function" then t = t() end
        v:SetText(t or "")
        if setup then setup(f) end
        return height or FitHeight(lfs, v)
    end
    if type(text) == "function" then
        row.refresh = function()
            if row.frame and row.frame.Value then row.frame.Value:SetText(text() or "") end
        end
    end
    return self:AddRow(row)
end

-- ---- Checkboxes ---------------------------------------------------

-- Blizzard style: the box first, its label right after it. The label is
-- part of the button's click area, like the game's own checkboxes.
local function NewCheck(row, setting, label, tooltip, x, textW)
    local cb = CreateFrame("CheckButton", NewName("Check"), row, "UICheckButtonTemplate")
    cb:SetWidth(26) ; cb:SetHeight(26)
    cb:SetPoint("LEFT", row, "LEFT", x - 4, 0)
    local fs = _G[cb:GetName() .. "Text"] or cb:CreateFontString(nil, "ARTWORK")
    fs:SetFontObject(GameFontHighlight)
    fs:ClearAllPoints()
    fs:SetPoint("LEFT", cb, "RIGHT", 2, 1)
    fs:SetWidth(textW)
    fs:SetJustifyH("LEFT")
    fs:SetText(label or "")
    local tw = math.min(textW, math.ceil(fs:GetStringWidth() or 0))
    cb:SetHitRectInsets(0, -(tw + 4), 0, 0)
    cb:SetScript("OnClick", function(self)
        local v = self:GetChecked() and true or false
        PlaySound(v and "igMainMenuOptionCheckBoxOn" or "igMainMenuOptionCheckBoxOff")
        setting:SetValue(v)
    end)
    AttachTooltip(cb, label, tooltip)
    setting:AddWidget(function(v) cb:SetChecked(v and true or false) end)
    cb.Label = fs
    return cb
end

function Page:Checkbox(variable, label, tooltip, default, get, set)
    local s = Register(self, variable, label, default, get, set)
    local row = self:AddRow({ build = function(f, width)
        local cb = NewCheck(f, s, label, tooltip, LABEL_X, width - LABEL_X - 34)
        f.Checkbox = cb
        return FitHeight(cb.Label)
    end })
    return row, s
end

-- Two checkboxes side by side. left / right: { variable, label,
-- tooltip, default, get, set }.
function Page:CheckboxPair(left, right)
    local ls = Register(self, left.variable, left.label, left.default, left.get, left.set)
    local rs = Register(self, right.variable, right.label, right.default, right.get, right.set)
    local row = self:AddRow({ build = function(f, width)
        local half = math.floor(width / 2)
        local textW = half - LABEL_X - 30
        local lcb = NewCheck(f, ls, left.label, left.tooltip, LABEL_X, textW)
        local rcb = NewCheck(f, rs, right.label, right.tooltip, half + LABEL_X, textW)
        f.Left, f.Right = lcb, rcb
        return FitHeight(lcb.Label, rcb.Label)
    end })
    return row, ls, rs
end

-- ---- Slider + value box -------------------------------------------
-- The box shows the value; Enter or a click elsewhere sets the typed
-- value (snapped to the slider's step and range), Escape puts it back.

local function FormatValue(v)
    return string.format("%g", tonumber(string.format("%.4f", v or 0)))
end

-- One slider placed at x in row f. cellW (optional): the width of its
-- cell when several share a row. button (optional): { text=, onClick=,
-- tooltip= } placed to the right of the slider.
local function BuildSliderCell(f, x, cellW, s, o)
    local minV, maxV, step, label, tooltip = o.minV, o.maxV, o.step, o.label, o.tooltip
    local function Snap(v)
        v = tonumber(v)
        if not v then return nil end
        if step and step > 0 then v = minV + math.floor((v - minV) / step + 0.5) * step end
        v = math.max(minV, math.min(maxV, v))
        return tonumber(string.format("%.4f", v))
    end
    -- Blizzard style: the name centred above the bar in yellow, the
    -- lowest and highest values under its ends, the value box between them.
    local name = NewName("Slider")
    local sl = CreateFrame("Slider", name, f, "OptionsSliderTemplate")
    local w = SLIDER_W
    if cellW then w = math.min(SLIDER_W + 30, cellW - 20) end
    sl:SetWidth(w) ; sl:SetHeight(17)
    sl:SetPoint("TOPLEFT", f, "TOPLEFT", x + 4, -20)
    sl:SetMinMaxValues(minV, maxV)
    sl:SetValueStep(step)
    _G[name .. "Text"]:SetFontObject(GameFontNormal)
    _G[name .. "Text"]:SetText(label or "")
    _G[name .. "Low"]:SetText(FormatValue(minV))
    _G[name .. "High"]:SetText(FormatValue(maxV))
    sl.tooltipText = tooltip and (label .. "\n" .. tooltip) or label
    sl:SetScript("OnValueChanged", function(self, value)
        if self.updating then return end
        local v = Snap(value)
        if v ~= nil and v ~= s:GetValue() then s:SetValue(v) end
    end)

    local box = NewEditBox(f, 44, 8)
    box:SetPoint("TOP", sl, "BOTTOM", 0, -1)
    box:SetJustifyH("CENTER")
    local button = o.button
    if button then
        local b = NewButton(f, button.text)
        b:SetPoint("LEFT", sl, "RIGHT", 16, 0)
        b:SetScript("OnClick", function() if button.onClick then button.onClick() end end)
        if button.tooltip then AttachTooltip(b, button.text, button.tooltip) end
        if not f.Button then f.Button = b end
    end
    local function ShowValue(v)
        box:SetText(FormatValue(v))
        box:SetCursorPosition(0)
    end
    WatchFocus(box, function() box.escaped = nil end)
    box:SetScript("OnEnterPressed", function() box:ClearFocus() end)
    box:SetScript("OnEscapePressed", function()
        box.escaped = true
        box:ClearFocus()
    end)
    box:SetScript("OnEditFocusLost", function()
        UnwatchFocus(box)
        local escaped = box.escaped
        box.escaped = nil
        if not escaped then
            local v = Snap(box:GetText())
            if v ~= nil and v ~= s:GetValue() then s:SetValue(v) end
        end
        ShowValue(s:GetValue())
    end)
    AttachTooltip(box, label, tooltip)

    s:AddWidget(function(v)
        sl.updating = true
        sl:SetValue(tonumber(v) or minV)
        sl.updating = nil
        if GetCurrentKeyBoardFocus() ~= box then ShowValue(v) end
    end)
    if not f.Slider then f.Slider, f.ValueBox = sl, box end
    return 66
end

-- button (optional): { text=, onClick=function(), tooltip= } placed to the
-- right of the slider.
function Page:Slider(variable, label, tooltip, minV, maxV, step, default, get, set, button)
    local s = Register(self, variable, label, default, get, set)
    local o = { label = label, tooltip = tooltip, minV = minV, maxV = maxV, step = step, button = button }
    local row = self:AddRow({ build = function(f, width)
        -- Match the width of a slider in the left cell of a SliderRow.
        local cellW = math.floor(width / 2) - LABEL_X
        return BuildSliderCell(f, LABEL_X, cellW, s, o)
    end })
    return row, s
end

-- Several sliders side by side in equal cells. specs: array of
-- { variable, label, tooltip, minV, maxV, step, default, get, set, button }.
function Page:SliderRow(specs)
    local settings = {}
    for i, o in ipairs(specs) do
        settings[i] = Register(self, o.variable, o.label, o.default, o.get, o.set)
    end
    local row = self:AddRow({ build = function(f, width)
        local n = math.max(1, #specs)
        local cellW = math.floor(width / n)
        local h = ROW_H
        for i, o in ipairs(specs) do
            h = math.max(h, BuildSliderCell(f, (i - 1) * cellW + LABEL_X, cellW - LABEL_X, settings[i], o))
        end
        return h
    end })
    return row, settings
end

-- A row of buttons side by side. buttons: array of
-- { text=, onClick=function(), tooltip= }. When they do not fit, their
-- text is drawn smaller.
function Page:ButtonRow(buttons)
    return self:AddRow({ build = function(f, width)
        local made = {}
        local function Layout()
            local x = LABEL_X
            for _, b in ipairs(made) do
                b:ClearAllPoints()
                b:SetPoint("LEFT", f, "LEFT", x, 0)
                x = x + b:GetWidth() + 4
            end
            return x - 4
        end
        for i, o in ipairs(buttons) do
            local b = NewButton(f, o.text)
            b:SetScript("OnClick", function() if o.onClick then o.onClick() end end)
            if o.tooltip then AttachTooltip(b, o.text, o.tooltip) end
            made[i] = b
        end
        if Layout() > width - 4 then
            for _, b in ipairs(made) do
                b:SetNormalFontObject(GameFontNormalSmall)
                b:SetHighlightFontObject(GameFontHighlightSmall)
                b:SetDisabledFontObject(GameFontDisableSmall)
                FitButton(b, 60)
            end
            Layout()
        end
        f.Buttons = made
        return ROW_H + 4
    end })
end

-- A multi-column grid of buttons sized to the widest button label.
-- buttons: array of { text=, onClick=function(), tooltip= }, cols: column count.
function Page:ButtonGrid(buttons, cols)
    cols = cols or 2
    return self:AddRow({ build = function(f, width)
        local made = {}
        local maxW = 70
        for i, o in ipairs(buttons) do
            local b = NewButton(f, o.text)
            b:SetScript("OnClick", function() if o.onClick then o.onClick() end end)
            if o.tooltip then AttachTooltip(b, o.text, o.tooltip) end
            local w = b:GetWidth()
            if w > maxW then maxW = w end
            made[i] = b
        end
        local gap = 10
        local maxAllowed = math.floor((width - LABEL_X - gap * (cols - 1) - 8) / cols)
        if maxW > maxAllowed then maxW = maxAllowed end
        local rowStep = ROW_H + 4
        for i, b in ipairs(made) do
            local col = (i - 1) % cols
            local row = math.floor((i - 1) / cols)
            b:SetWidth(maxW)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", f, "TOPLEFT", LABEL_X + col * (maxW + gap), -row * rowStep - 2)
        end
        f.Buttons = made
        local numRows = math.ceil(#made / cols)
        return math.max(rowStep, numRows * rowStep)
    end })
end

-- ---- Dropdowns ------------------------------------------------------

-- One dropdown placed at x in row f. Like Blizzard's dropdowns, the label
-- sits above the box in small yellow text (button.noLabel: no label).
-- button (optional): { text=, onClick=function(value), tooltip=, noLabel=,
--   enabled=function(value) (false greys the button out) }
-- Returns the height the cell needs.
local function BuildDropdownCell(f, x, s, label, tooltip, items, button, entryFont, cellW)
    local function Items()
        if type(items) == "function" then return items() end
        return items
    end
    local noLabel = button and button.noLabel
    local dd = NewDropdownBox(f, Items, function() return s:GetValue() end,
        function(v) s:SetValue(v) end, entryFont)
    -- In a half-width cell, narrow the box so it and its button fit.
    if cellW then
        local btnW = (button and button.text) and 80 or 0
        UIDropDownMenu_SetWidth(dd, math.max(80, math.min(DROPDOWN_W, cellW - btnW - 36)))
    end
    local h = ROW_H + 6
    if noLabel then
        dd:SetPoint("LEFT", f, "LEFT", x - 16, -2)
    else
        local lfs = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        lfs:SetPoint("TOPLEFT", f, "TOPLEFT", x, -4)
        lfs:SetJustifyH("LEFT")
        lfs:SetText(label or "")
        LabelTooltip(f, lfs, label, tooltip)
        dd:SetPoint("TOPLEFT", lfs, "BOTTOMLEFT", -16, -2)
        h = 52
    end
    AttachTooltip(dd, label, tooltip)
    local ddBtn = _G[dd:GetName() .. "Button"]
    if ddBtn and tooltip then AttachTooltip(ddBtn, label, tooltip) end
    if not f.Dropdown then f.Dropdown = dd end

    local b
    if button and button.text then
        b = NewButton(f, button.text)
        b:SetPoint("LEFT", dd, "RIGHT", -12, 2)
        b:SetScript("OnClick", function()
            if button.onClick then button.onClick(s:GetValue()) end
        end)
        if button.tooltip then AttachTooltip(b, button.text, button.tooltip) end
        if not f.ActionButton then f.ActionButton = b end
    end
    -- button.extra (optional): array of { text=, onClick=function(), tooltip= },
    -- more buttons chained to the right of the first one.
    if b and button.extra then
        local prev = b
        for _, o in ipairs(button.extra) do
            local eb = NewButton(f, o.text)
            eb:SetPoint("LEFT", prev, "RIGHT", 4, 0)
            eb:SetScript("OnClick", function() if o.onClick then o.onClick() end end)
            if o.tooltip then AttachTooltip(eb, o.text, o.tooltip) end
            prev = eb
        end
    end
    -- button.wide: the box takes all the room its buttons leave on the row
    -- (long "Name - Realm" entries). The first button sits 22 px past the
    -- box width (template margins), the row keeps 6 px on the right.
    if b and button.wide then
        local used = b:GetWidth()
        for _ = 1, #(button.extra or {}) do used = used + 4 end
        if button.extra then
            local n = select("#", f:GetChildren())
            for i = 1, n do
                local c = select(i, f:GetChildren())
                if c ~= b and c ~= dd and c.GetObjectType and c:GetObjectType() == "Button" then
                    used = used + c:GetWidth()
                end
            end
        end
        local rowW = f:GetWidth() or 0
        local boxW = math.floor(rowW - x - used - 28)
        if boxW > DROPDOWN_W then
            UIDropDownMenu_SetWidth(dd, boxW)
            dd.boxWidth = boxW
        end
    end
    s:AddWidget(function(v)
        dd:Redraw(v)
        if b and button.enabled then SetEnabled(b, button.enabled(v) and true or false) end
    end)
    return h
end

-- items: array of { key=, label= }, or a function that returns one.
-- button (optional): { text=, onClick=function(value), tooltip=, noLabel=,
--   enabled=function(value) (false greys the button out) }
--   noLabel: no label on the row, the dropdown takes its place.
--   Without text, no button is shown (a dropdown with no label only).
-- entryFont (optional): function(key) -> font file to draw that entry in.
function Page:Dropdown(variable, label, tooltip, items, default, get, set, button, entryFont)
    local s = Register(self, variable, label, default, get, set)
    local row = { }
    row.build = function(f)
        return BuildDropdownCell(f, LABEL_X, s, label, tooltip, items, button, entryFont)
    end
    self:AddRow(row)
    return row, s
end

-- A dropdown followed by one or two checkboxes on the same row. The checkbox
-- labels use the same font as every other checkbox.
-- right (optional): omit it for a single checkbox. checkY (optional): the
-- vertical offset of the checkboxes, for a dropdown whose label sits above
-- the box.
function Page:DropdownChecks(dropdown, left, right, checkY)
    local ds = Register(self, dropdown.variable, dropdown.label, dropdown.default, dropdown.get, dropdown.set)
    local ls = Register(self, left.variable, left.label, left.default, left.get, left.set)
    local rs = right and Register(self, right.variable, right.label, right.default, right.get, right.set)
    local function Place(cb, f, x)
        if not checkY or checkY == 0 then return end
        cb:ClearAllPoints()
        cb:SetPoint("LEFT", f, "LEFT", x - 4, checkY)
    end
    local self_ = self
    local row = { build = function(f, width)
        local self = self_
        local h = BuildDropdownCell(f, LABEL_X, ds, dropdown.label, dropdown.tooltip,
            dropdown.items, dropdown.button, dropdown.entryFont)
        -- Full-width box like every other dropdown; checkboxes go after it.
        local leftX = LABEL_X + DROPDOWN_W + 33
        local lcb = NewCheck(f, ls, left.label, left.tooltip, leftX, 200)
        lcb.Label:SetFontObject(GameFontHighlight)
        local leftTextW = math.ceil(lcb.Label:GetStringWidth() or 0)
        lcb.Label:SetWidth(leftTextW)
        lcb:SetHitRectInsets(0, -(leftTextW + 4), 0, 0)
        Place(lcb, f, leftX)
        f.Left = lcb
        if not rs then
            return math.max(h, FitHeight(lcb.Label))
        end
        -- Second checkbox sits in one column shared by every such row on
        -- the page, so checkboxes line up from row to row.
        local page = self
        page._dcRows = page._dcRows or {}
        page._dcLeftW = math.max(page._dcLeftW or 0, leftTextW)
        local rcb = NewCheck(f, rs, right.label, right.tooltip, leftX,
            math.max(40, width - leftX - 30))
        rcb.Label:SetFontObject(GameFontHighlight)
        f.Right = rcb
        page._dcRows[#page._dcRows + 1] = { f = f, cb = rcb, leftX = leftX, width = width, y = checkY or 0 }
        for _, r in ipairs(page._dcRows) do
            local rx = r.leftX + 30 + page._dcLeftW + 16
            r.cb:ClearAllPoints()
            r.cb:SetPoint("LEFT", r.f, "LEFT", rx - 4, r.y)
            r.cb.Label:SetWidth(math.max(40, r.width - rx - 30))
        end
        return math.max(h, FitHeight(lcb.Label, rcb.Label))
    end }
    self:AddRow(row)
    return row, ds, ls, rs
end

-- Two dropdowns side by side, each with its label on top. left / right:
-- { variable, label, tooltip, items, default, get, set, button, entryFont }
-- (right may be nil).
function Page:DropdownPair(left, right)
    local function Reg(o)
        if not o then return nil end
        return Register(self, o.variable, o.label, o.default, o.get, o.set)
    end
    local ls, rs = Reg(left), Reg(right)
    local row = { build = function(f, width)
        local half = math.floor(width / 2)
        local h = BuildDropdownCell(f, LABEL_X, ls, left.label, left.tooltip, left.items,
            left.button, left.entryFont, half - LABEL_X)
        if right then
            h = math.max(h, BuildDropdownCell(f, half + LABEL_X, rs, right.label, right.tooltip,
                right.items, right.button, right.entryFont, width - half - LABEL_X))
        end
        return h
    end }
    self:AddRow(row)
    return row, ls, rs
end

-- ---- Color swatch ------------------------------------------------------
-- Colors are "AARRGGBB" strings. reset (optional): text of a button right
-- of the swatch that puts the default color back. extra (optional):
-- { text=, onClick=, tooltip= } for a second button, right of the reset
-- button.

local function HexToRGB(hex)
    hex = tostring(hex or "ffffffff")
    local r = tonumber(string.sub(hex, 3, 4), 16) or 255
    local g = tonumber(string.sub(hex, 5, 6), 16) or 255
    local b = tonumber(string.sub(hex, 7, 8), 16) or 255
    return r / 255, g / 255, b / 255
end

local function RGBToHex(r, g, b)
    return string.format("ff%02x%02x%02x",
        math.floor((r or 1) * 255 + 0.5), math.floor((g or 1) * 255 + 0.5), math.floor((b or 1) * 255 + 0.5))
end

function Page:ColorSwatch(variable, label, tooltip, default, get, set, reset, extra)
    local s = Register(self, variable, label, default, get, set)
    local row = self:AddRow({ build = function(f)
        local lfs = Label(f, label)
        LabelTooltip(f, lfs, label, tooltip)
        local sw = CreateFrame("Button", NewName("Swatch"), f)
        sw:SetWidth(22) ; sw:SetHeight(22)
        sw:SetPoint("LEFT", f, "LEFT", CONTROL_X, 0)
        local border = sw:CreateTexture(nil, "BACKGROUND")
        border:SetTexture(0.6, 0.6, 0.6, 1)
        border:SetPoint("TOPLEFT", sw, "TOPLEFT", 2, -2)
        border:SetPoint("BOTTOMRIGHT", sw, "BOTTOMRIGHT", -2, 2)
        local color = sw:CreateTexture(nil, "ARTWORK")
        color:SetTexture(1, 1, 1, 1)
        color:SetPoint("TOPLEFT", sw, "TOPLEFT", 3, -3)
        color:SetPoint("BOTTOMRIGHT", sw, "BOTTOMRIGHT", -3, 3)
        sw.Color = color
        AttachTooltip(sw, label, tooltip)
        sw:SetScript("OnClick", function()
            local r, g, b = HexToRGB(s:GetValue())
            local function Apply()
                local nr, ng, nb = ColorPickerFrame:GetColorRGB()
                s:SetValue(RGBToHex(nr, ng, nb))
            end
            ColorPickerFrame:Hide()
            ColorPickerFrame.hasOpacity = nil
            ColorPickerFrame.opacityFunc = nil
            ColorPickerFrame.previousValues = { r = r, g = g, b = b }
            ColorPickerFrame.func = Apply
            ColorPickerFrame.cancelFunc = function(prev)
                prev = prev or {}
                s:SetValue(RGBToHex(prev.r, prev.g, prev.b))
            end
            ColorPickerFrame:SetColorRGB(r, g, b)
            ShowUIPanel(ColorPickerFrame)
        end)
        f.Swatch = sw
        local last = sw
        if reset then
            local b = NewButton(f, reset)
            b:SetPoint("LEFT", sw, "RIGHT", 8, 0)
            b:SetScript("OnClick", function() s:SetValue(s:GetDefault()) end)
            f.ResetButton = b
            last = b
        end
        if extra then
            local e = NewButton(f, extra.text)
            e:SetPoint("LEFT", last, "RIGHT", 4, 0)
            e:SetScript("OnClick", function() if extra.onClick then extra.onClick() end end)
            if extra.tooltip then AttachTooltip(e, nil, extra.tooltip) end
            f.ExtraButton = e
        end
        s:AddWidget(function(v)
            local r, g, b = HexToRGB(v)
            color:SetVertexColor(r, g, b)
        end)
        return FitHeight(lfs)
    end })
    return row, s
end

-- ---- Buttons -----------------------------------------------------------

-- label nil: the button is shown without a label. check (optional) adds a
-- checkbox immediately to the right of the button.
function Page:Button(label, buttonText, onClick, tooltip, check)
    local cs = check and Register(self, check.variable, check.label, check.default, check.get, check.set)
    return self:AddRow({ build = function(f, width)
        local lfs
        local x = LABEL_X
        if label then
            lfs = Label(f, label)
            LabelTooltip(f, lfs, label, tooltip)
            x = CONTROL_X
        end
        local b = NewButton(f, buttonText)
        b:SetPoint("LEFT", f, "LEFT", x, 0)
        b:SetScript("OnClick", function() if onClick then onClick() end end)
        if tooltip then AttachTooltip(b, label or buttonText, tooltip) end
        f.Button = b
        local cb
        if cs then
            cb = NewCheck(f, cs, check.label, check.tooltip, 0,
                math.max(40, width - x - b:GetWidth() - 44))
            cb:ClearAllPoints()
            cb:SetPoint("LEFT", b, "RIGHT", 10, 0)
            f.Checkbox = cb
        end
        return FitHeight(lfs, cb and cb.Label)
    end })
end

-- ---- Spell ID box --------------------------------------------------------
-- Returns data: data.state.text holds the typed ID across redraws,
-- data.frame (once built) has :Refresh(). describe(spellID) -> text shown
-- after the box; onChanged(spellID) runs as the text changes.
function Page:SpellInput(label, tooltip, describe, onChanged)
    local data = { name = label, tooltip = tooltip, state = {}, describe = describe, onChanged = onChanged }
    self:AddRow({ build = function(f)
        -- Like dropdowns: the label above the box in small yellow text.
        local lfs = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        lfs:SetPoint("TOPLEFT", f, "TOPLEFT", LABEL_X, -4)
        lfs:SetJustifyH("LEFT")
        lfs:SetText(label or "")
        LabelTooltip(f, lfs, label, tooltip)
        local eb = NewEditBox(f, 64, 7, true)
        eb:SetPoint("TOPLEFT", lfs, "BOTTOMLEFT", 6, -4)
        -- The spell's name goes directly after the edit box.
        local nameFS = f:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        nameFS:SetPoint("LEFT", eb, "RIGHT", 10, 0)
        nameFS:SetPoint("RIGHT", f, "RIGHT", -4, 0)
        nameFS:SetJustifyH("LEFT")
        nameFS:SetHeight(20)
        if tooltip then AttachTooltip(eb, label, tooltip) end
        local obj = { frame = f, EditBox = eb, SpellName = nameFS }
        function obj:Describe()
            nameFS:SetText(describe(tonumber(data.state.text)) or "")
        end
        function obj:Refresh()
            if eb:GetText() ~= (data.state.text or "") then eb:SetText(data.state.text or "") end
            self:Describe()
        end
        function obj:IsVisible() return f:IsVisible() end
        WatchFocus(eb)
        eb:SetScript("OnEnterPressed", function() eb:ClearFocus() end)
        eb:SetScript("OnEscapePressed", function() eb:ClearFocus() end)
        eb:SetScript("OnEditFocusLost", function() UnwatchFocus(eb) end)
        eb:SetScript("OnTextChanged", function()
            local text = eb:GetText()
            if text == (data.state.text or "") and data.described then return end
            data.state.text = text
            data.described = true
            obj:Describe()
            if data.onChanged then data.onChanged(tonumber(text)) end
        end)
        data.frame = obj
        obj:Refresh()
        return 50
    end })
    return data
end

-- ---- List box -------------------------------------------------------------
-- Returns data; data.frame (once built) has :Refresh(toTop), :Redraw()
-- and :IsVisible(). getEntries() -> array, initEntry(button, entry),
-- onClick(entry), emptyText.
local LIST_BACKDROP = {
    bgFile   = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 14,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

function Page:ListBox(height, getEntries, initEntry, onClick, emptyText)
    local data = { getEntries = getEntries, initEntry = initEntry, onClick = onClick, emptyText = emptyText }
    self:AddRow({ build = function(f, width)
        local box = CreateFrame("Frame", nil, f)
        box:SetPoint("TOPLEFT", f, "TOPLEFT", LABEL_X, -2)
        box:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -4, 2)
        box:SetBackdrop(LIST_BACKDROP)
        box:SetBackdropColor(0, 0, 0, 0.5)
        box:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)

        local numRows = math.max(1, math.floor((height - 12) / LIST_ROW_H))
        local scrollName = NewName("ListScroll")
        local scroll = CreateFrame("ScrollFrame", scrollName, box, "FauxScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", box, "TOPLEFT", 4, -5)
        scroll:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -26, 5)

        local empty = box:CreateFontString(nil, "OVERLAY", "GameFontDisable")
        empty:SetPoint("CENTER", box, "CENTER", 0, 0)
        empty:SetText(emptyText or "")

        local obj = { frame = f, box = box, scroll = scroll, buttons = {}, entries = {} }
        for i = 1, numRows do
            local b = CreateFrame("Button", nil, box)
            b:SetHeight(LIST_ROW_H)
            b:SetPoint("TOPLEFT", box, "TOPLEFT", 6, -5 - (i - 1) * LIST_ROW_H)
            b:SetPoint("RIGHT", scroll, "RIGHT", 0, 0)
            local sel = b:CreateTexture(nil, "BACKGROUND")
            sel:SetTexture(1, 0.82, 0, 0.2)
            sel:SetAllPoints(b)
            sel:Hide()
            b.Selected = sel
            local icon = b:CreateTexture(nil, "ARTWORK")
            icon:SetWidth(16) ; icon:SetHeight(16)
            icon:SetPoint("LEFT", b, "LEFT", 4, 0)
            b.Icon = icon
            local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            fs:SetPoint("LEFT", icon, "RIGHT", 6, 0)
            fs:SetPoint("RIGHT", b, "RIGHT", -4, 0)
            fs:SetHeight(14)
            fs:SetJustifyH("LEFT")
            b.Label = fs
            local hl = b:CreateTexture(nil, "HIGHLIGHT")
            hl:SetTexture(1, 1, 1, 0.1)
            hl:SetAllPoints(b)
            b:SetScript("OnClick", function(self)
                if self.entry and data.onClick then data.onClick(self.entry) end
            end)
            obj.buttons[i] = b
        end

        function obj:Redraw()
            local offset = FauxScrollFrame_GetOffset(scroll)
            for i, b in ipairs(self.buttons) do
                local entry = self.entries[i + offset]
                b.entry = entry
                if entry then
                    data.initEntry(b, entry)
                    b:Show()
                else
                    b:Hide()
                end
            end
        end
        local function Update()
            FauxScrollFrame_Update(scroll, #obj.entries, numRows, LIST_ROW_H)
            obj:Redraw()
        end
        -- Reload the entries; keeps the scroll position unless toTop.
        function obj:Refresh(toTop)
            self.entries = data.getEntries() or {}
            if toTop then
                FauxScrollFrame_SetOffset(scroll, 0)
                _G[scrollName .. "ScrollBar"]:SetValue(0)
            else
                local maxOffset = math.max(0, #self.entries - numRows)
                if FauxScrollFrame_GetOffset(scroll) > maxOffset then
                    FauxScrollFrame_SetOffset(scroll, maxOffset)
                    _G[scrollName .. "ScrollBar"]:SetValue(maxOffset * LIST_ROW_H)
                end
            end
            Update()
            if #self.entries == 0 then empty:Show() else empty:Hide() end
        end
        function obj:IsVisible() return f:IsVisible() end
        scroll:SetScript("OnVerticalScroll", function(self, offset)
            FauxScrollFrame_OnVerticalScroll(self, offset, LIST_ROW_H, Update)
        end)
        f:SetScript("OnShow", function() obj:Refresh(true) end)
        data.frame = obj
        obj:Refresh(true)
        return height
    end })
    return data
end

-- Icon and text of a list entry; icon may be nil.
function UI.SetListEntry(button, icon, text, selected)
    if icon then
        button.Icon:SetTexture(icon)
        button.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    else
        button.Icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
        button.Icon:SetTexCoord(0, 1, 0, 1)
    end
    button.Label:SetText(text)
    if selected then button.Selected:Show() else button.Selected:Hide() end
end

-- ============================================================
--  REGISTRATION AND STATE
-- ============================================================

-- "Spell ID:" -> "Spell ID" (row labels have no colon).
function UI.NoColon(text)
    return (string.gsub(text or "", "%s*:%s*$", ""))
end

-- ---- Window -----------------------------------------------------
-- !!!ClassicAPI enlarges the game's Interface Options window to
-- 858x660, and the pages are laid out for that size. Without it the
-- game's window is too small, so the addon's entry there only shows an
-- "Open Configuration" button, and the pages live in a window of our
-- own with the same size, layout and look.
local WIN_W, WIN_H = 858, 660
local LIST_W       = 175
local LIST_BTN_H   = 18

local function UsesGameWindow()
    if IsAddOnLoaded and IsAddOnLoaded("!!!ClassicAPI") then return true end
    local w = InterfaceOptionsFrame and InterfaceOptionsFrame:GetWidth()
    return (w or 0) >= WIN_W - 10
end

local BOX_BACKDROP = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 16,
    insets = { left = 5, right = 5, top = 5, bottom = 5 },
}
-- Same look as the game's Interface Options boxes (what is shown when
-- !!!ClassicAPI is used): copied from the live frames when possible,
-- otherwise Blizzard's OptionsFrameListTemplate values (half-transparent).
local function Box(f, source)
    local bd = source and source.GetBackdrop and source:GetBackdrop()
    f:SetBackdrop(bd or BOX_BACKDROP)
    if bd then
        local r, g, b, a = source:GetBackdropBorderColor()
        f:SetBackdropBorderColor(r or 0.4, g or 0.4, b or 0.4, a or 1)
        r, g, b, a = source:GetBackdropColor()
        f:SetBackdropColor(r or 0.15, g or 0.15, b or 0.15, a or 0.5)
    else
        f:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)
        f:SetBackdropColor(0.15, 0.15, 0.15, 0.5)
    end
end

local win            -- our window (nil while the game's window is used)
local winTop         -- the addon's top page
local winShown       -- page shown in our window

local function HideGameWindow()
    if InterfaceOptionsFrame and InterfaceOptionsFrame:IsShown() then
        InterfaceOptionsFrame.lastFrame = nil
        -- Apply the panels' settings without the Okay handler's direct
        -- frame:Hide(), which leaves Blizzard's active UIPanel slot stale.
        -- HideUIPanel must run while the frame is still shown to clear it.
        InterfaceOptionsFrameOkay_OnClick(InterfaceOptionsFrameOkay, nil, true)
        HideUIPanel(InterfaceOptionsFrame)
    end
end

local function UpdateList()
    if not win then return end
    local entries = { winTop }
    if not winTop.collapsedOwn then
        for _, c in ipairs(winTop.children) do entries[#entries + 1] = c end
    end
    for i, b in ipairs(win.buttons) do
        local page = entries[i]
        b.page = page
        if page then
            local top = page == winTop
            b.text:SetFontObject(top and GameFontNormal or GameFontHighlightSmall)
            b.text:SetPoint("LEFT", b, "LEFT", top and 8 or 16, 0)
            b.text:SetText(page.name)
            if top and #page.children > 0 then
                local t = page.collapsedOwn and "Plus" or "Minus"
                b.toggle:SetNormalTexture("Interface\\Buttons\\UI-"..t.."Button-UP")
                b.toggle:SetPushedTexture("Interface\\Buttons\\UI-"..t.."Button-DOWN")
                b.toggle:Show()
            else
                b.toggle:Hide()
            end
            if page == winShown then b:LockHighlight() else b:UnlockHighlight() end
            b:Show()
        else
            b:Hide()
        end
    end
end

local function ShowInWindow(page)
    if winShown and winShown ~= page then winShown.panel:Hide() end
    winShown = page
    local panel = page.panel
    panel:SetParent(win.container)
    panel:ClearAllPoints()
    panel:SetPoint("TOPLEFT", win.container, "TOPLEFT")
    panel:SetPoint("BOTTOMRIGHT", win.container, "BOTTOMRIGHT")
    panel:Show()
    UpdateList()
end

StaticPopupDialogs["OCB_CONFIRM_DEFAULTS"] = {
    text         = CONFIRM_RESET_SETTINGS,
    button1      = ALL_SETTINGS,
    button3      = CURRENT_SETTINGS,
    button2      = CANCEL,
    OnAccept     = function()
        for _, p in ipairs(UI.pages) do p.panel.default() end
    end,
    OnAlt        = function()
        if winShown then winShown.panel.default() end
    end,
    timeout      = 0,
    whileDead    = 1,
    hideOnEscape = 1,
    showAlert    = 1,
}

local function BuildWindow(top)
    winTop = top
    local f = CreateFrame("Frame", "OpulentCastingBarsConfigFrame", UIParent)
    win = f
    f:Hide()
    f:SetSize(WIN_W, WIN_H)
    f:SetPoint("CENTER", UIParent, "CENTER")
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:EnableMouse(true)
    f:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 32, edgeSize = 32,
        insets = { left = 11, right = 12, top = 12, bottom = 11 },
    })
    tinsert(UISpecialFrames, f:GetName())

    local header = f:CreateTexture(nil, "ARTWORK")
    header:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Header")
    header:SetSize(356, 64)
    header:SetPoint("TOP", f, "TOP", 0, 12)
    local headerText = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    headerText:SetPoint("TOP", header, "TOP", 0, -14)
    headerText:SetText(top.name)

    local list = CreateFrame("Frame", nil, f)
    list:SetPoint("TOPLEFT", f, "TOPLEFT", 22, -40)
    list:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 22, 50)
    list:SetWidth(LIST_W)
    Box(list, InterfaceOptionsFrameCategories)

    local container = CreateFrame("Frame", nil, f)
    container:SetPoint("TOPLEFT", list, "TOPRIGHT", 16, 0)
    container:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -22, 50)
    Box(container, InterfaceOptionsFramePanelContainer)
    f.container = container

    f.buttons = {}
    for i = 1, 1 + #top.children do
        local b = CreateFrame("Button", nil, list)
        b:SetHeight(LIST_BTN_H)
        b:SetPoint("TOPLEFT", list, "TOPLEFT", 4, -8 - (i - 1) * LIST_BTN_H)
        b:SetPoint("RIGHT", list, "RIGHT", -4, 0)
        b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestLogTitleHighlight", "ADD")
        b:GetHighlightTexture():SetVertexColor(0.196, 0.388, 0.8)
        b.text = b:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        b.text:SetJustifyH("LEFT")
        b.text:SetPoint("RIGHT", b, "RIGHT", -20, 0)
        b.toggle = CreateFrame("Button", nil, b)
        b.toggle:SetSize(14, 14)
        b.toggle:SetPoint("RIGHT", b, "RIGHT", -4, 0)
        b.toggle:SetHighlightTexture("Interface\\Buttons\\UI-PlusButton-Hilight", "ADD")
        b.toggle:SetScript("OnClick", function()
            winTop.collapsedOwn = not winTop.collapsedOwn
            UpdateList()
        end)
        b:SetScript("OnClick", function(self)
            if self.page then
                PlaySound("igMainMenuOptionCheckBoxOn")
                ShowInWindow(self.page)
            end
        end)
        f.buttons[i] = b
    end

    local defaults = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    defaults:SetSize(96, 22)
    defaults:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 16)
    defaults:SetText(DEFAULTS)
    defaults:SetScript("OnClick", function() StaticPopup_Show("OCB_CONFIRM_DEFAULTS") end)

    local cancel = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    cancel:SetSize(96, 22)
    cancel:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 16)
    cancel:SetText(CANCEL)
    cancel:SetScript("OnClick", function() f:Hide() end)

    local okay = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    okay:SetSize(96, 22)
    okay:SetPoint("BOTTOMRIGHT", cancel, "BOTTOMLEFT", 0, 0)
    okay:SetText(OKAY)
    okay:SetScript("OnClick", function() f:Hide() end)

    f:SetScript("OnShow", function()
        PlaySound("igMainMenuOpen")
        if winShown then winShown.panel:Show() end
    end)
    f:SetScript("OnHide", function()
        PlaySound("igMainMenuClose")
        if winShown then winShown.panel:Hide() end
    end)
end

-- The addon's entry in the game's window: just a button opening ours.
local function RegisterLauncher(top)
    local panel = CreateFrame("Frame", NewName("Panel"), UIParent)
    panel:Hide()
    panel.name = top.name
    panel.okay, panel.cancel = function() end, function() end
    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -16)
    title:SetText(top.name)
    local b = CreateFrame("Button", NewName("Button"), panel, "UIPanelButtonTemplate")
    b:SetHeight(26)
    b:SetText(L["Open Configuration"])
    FitButton(b, 160)
    b:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -16)
    b:SetScript("OnClick", function() SCB.Options:Open() end)
    InterfaceOptions_AddCategory(panel)
end

-- Add a page and its sub-pages to the window's AddOns list.
local function RegisterTree(page)
    InterfaceOptions_AddCategory(page.panel)
    for _, child in ipairs(page.children) do RegisterTree(child) end
end

-- Called once with the top page, after every addon has loaded.
function UI.Register(page)
    if UsesGameWindow() then
        RegisterTree(page)
    else
        BuildWindow(page)
        RegisterLauncher(page)
    end
end

-- The OCB page the window shows, or nil.
function UI.GetShownPage()
    if win then
        return win:IsShown() and winShown or nil
    end
    if not (InterfaceOptionsFrame and InterfaceOptionsFrame:IsShown()) then return nil end
    local shown = InterfaceOptionsFramePanelContainer and InterfaceOptionsFramePanelContainer.displayedPanel
    for _, page in ipairs(UI.pages) do
        if page.panel == shown then return page end
    end
    return nil
end

-- Open the window on a page (nil: the last page shown in our window).
-- In the game's window the AddOns list only selects entries it shows,
-- so the addon's entry is expanded and scrolled into view first.
function UI.OpenPage(page)
    if win then
        HideGameWindow()
        page = page or winShown or winTop.children[1] or winTop
        if page.parentPage and winTop.collapsedOwn then winTop.collapsedOwn = false end
        win:Show()
        ShowInWindow(page)
        return
    end
    if not page then return end
    local top = page
    while top.parentPage do top = top.parentPage end
    if top.panel.collapsed then
        top.panel.collapsed = false
        for _, child in ipairs(top.children) do child.panel.hidden = false end
    end
    InterfaceOptionsFrame_OpenToCategory(page.panel)
    if InterfaceOptionsFramePanelContainer.displayedPanel == page.panel then return end

    local index = 0
    for _, element in ipairs(INTERFACEOPTIONS_ADDONCATEGORIES) do
        if not element.hidden then
            index = index + 1
            if element == page.panel then break end
        end
    end
    local buttons = InterfaceOptionsFrameAddOns and InterfaceOptionsFrameAddOns.buttons
    local bar = InterfaceOptionsFrameAddOnsListScrollBar
    if buttons and buttons[1] and bar and index > 0 then
        local h = buttons[1]:GetHeight()
        local offset = math.max(0, index - #buttons)
        bar:SetValue(offset * h)
        InterfaceAddOnsList_Update()
    end
    InterfaceOptionsFrame_OpenToCategory(page.panel)
end

-- Close the window as its Okay button does, without opening the game
-- menu it may have been opened from.
function UI.CloseWindow()
    if win then
        if win:IsShown() then win:Hide() end
        return
    end
    HideGameWindow()
end
