-- Wild Cards of Azeroth: the shared look (dark stone and gold) and widgets.
--
-- Textures\*.tga are drawn by tools/build-wildcards-textures.py. Every window
-- is made with WC.UI.Window and its pieces with the helpers below, so the
-- pick screen, the card book, the lobby and the GM menu all match.

WC.UI = {}
local UI = WC.UI

UI.TEX = "Interface\\AddOns\\WildCards\\Textures\\"
UI.CARD_V = 390 / 512          -- the card art fills the top 390 of its 512 rows
UI.WHITE = "Interface\\Buttons\\WHITE8X8"
UI.TITLE_FONT = "Fonts\\MORPHEUS.TTF"
UI.BODY_FONT = "Fonts\\FRIZQT__.TTF"
UI.GOLD = { r = 1.00, g = 0.82, b = 0.30 }
UI.MUTED = { r = 0.62, g = 0.58, b = 0.50 }

-- The class icons sheet of the character creation screen.
local CLASS_COORDS = {
    [1] = { 0, 0.25, 0, 0.25 },        -- Warrior
    [8] = { 0.25, 0.5, 0, 0.25 },      -- Mage
    [4] = { 0.5, 0.75, 0, 0.25 },      -- Rogue
    [11] = { 0.75, 1, 0, 0.25 },       -- Druid
    [3] = { 0, 0.25, 0.25, 0.5 },      -- Hunter
    [7] = { 0.25, 0.5, 0.25, 0.5 },    -- Shaman
    [5] = { 0.5, 0.75, 0.25, 0.5 },    -- Priest
    [9] = { 0.75, 1, 0.25, 0.5 },      -- Warlock
    [2] = { 0, 0.25, 0.5, 0.75 },      -- Paladin
}

function UI.ClassIcon(texture, classId)
    local coords = CLASS_COORDS[classId]
    if coords then
        texture:SetTexture("Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes")
        texture:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
        texture:Show()
    else
        texture:Hide()
    end
end

-- A spell's description as its tooltip prints it (the last gold line), read
-- off a hidden tooltip; nil until the client has the text (ask again later).
local scan
local descriptions = {}
function UI.SpellDescription(spellId)
    if not spellId or spellId == 0 or not GameTooltip.SetSpellByID then
        return nil
    end
    if descriptions[spellId] then
        return descriptions[spellId]
    end
    if not scan then
        scan = CreateFrame("GameTooltip", "WildCardsScanTooltip", UIParent, "GameTooltipTemplate")
    end
    scan:SetOwner(UIParent, "ANCHOR_NONE")
    scan:ClearLines()
    scan:SetSpellByID(spellId)
    local text
    for index = scan:NumLines(), 2, -1 do
        local line = getglobal("WildCardsScanTooltipTextLeft" .. index)
        local words = line and line:GetText()
        if words and words ~= "" then
            local r, g, b = line:GetTextColor()
            if not b or (r > 0.9 and g > 0.7 and g < 0.9 and b < 0.25) then
                text = words
                break
            end
        end
    end
    scan:Hide()
    if text then
        descriptions[spellId] = text
    end
    return text
end

-- Text cut to about `limit` characters at a word break, with "..." (the full
-- text is in the tooltip).
function UI.Shorten(text, limit)
    if not text or strlen(text) <= limit then
        return text
    end
    local cut = strsub(text, 1, limit)
    local space = 0
    local index = 1
    while true do
        local found = strfind(cut, " ", index, true)
        if not found then break end
        space = found
        index = found + 1
    end
    if space > limit * 0.6 then cut = strsub(cut, 1, space - 1) end
    return cut .. "..."
end

-- A spell's full tooltip on GameTooltip, by id (the Wild Cards client), else a name and a line.
function UI.SpellTooltip(owner, spellId, name, line, anchor)
    GameTooltip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
    if GameTooltip.SetSpellByID and GameTooltip:SetSpellByID(spellId) and GameTooltip:NumLines() > 0 then
        return
    end
    GameTooltip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
    GameTooltip:AddLine(name or "?", 1, 1, 1)
    if line and line ~= "" then
        GameTooltip:AddLine(line, 0.8, 0.8, 0.8, 1)
    end
end

-- A hover highlight shown on mouse-over, drawn by hand: the client draws the
-- HIGHLIGHT layer of script-made frames all the time.
function UI.Hover(frame, texture)
    local hover = frame:CreateTexture(nil, "OVERLAY")
    hover:SetTexture(texture or "Interface\\QuestFrame\\UI-QuestTitleHighlight")
    hover:SetBlendMode("ADD")
    hover:SetAllPoints(frame)
    hover:SetAlpha(0.45)
    hover:Hide()
    frame.hoverTexture = hover
    frame:SetScript("OnEnter", function() this.hoverTexture:Show() end)
    frame:SetScript("OnLeave", function() this.hoverTexture:Hide() end)
    return hover
end

function UI.Font(fontString, size, title, flags)
    fontString:SetFont(title and UI.TITLE_FONT or UI.BODY_FONT, size, flags or "")
end

function UI.Label(parent, text, template, layer)
    local label = parent:CreateFontString(nil, layer or "OVERLAY", template or "GameFontNormal")
    label:SetText(text or "")
    label:SetJustifyH("LEFT")
    return label
end

function UI.Button(parent, label, width, onClick, height)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetWidth(width)
    button:SetHeight(height or 22)
    button:SetText(label)
    if onClick then
        button:SetScript("OnClick", function()
            PlaySound("igMainMenuOptionCheckBoxOn")
            onClick()
        end)
    end
    return button
end

function UI.EditBox(parent, width)
    local box = CreateFrame("EditBox", nil, parent)
    box:SetWidth(width)
    box:SetHeight(24)
    box:SetAutoFocus(false)
    box:SetFontObject(ChatFontNormal)
    box:SetTextInsets(8, 8, 0, 0)
    box:SetBackdrop({
        bgFile = UI.WHITE,
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    box:SetBackdropColor(0.03, 0.025, 0.02, 0.9)
    box:SetBackdropBorderColor(0.75, 0.6, 0.3, 0.9)
    box:SetScript("OnEscapePressed", function() this:ClearFocus() end)
    box:SetScript("OnEnterPressed", function() this:ClearFocus() end)
    box:SetScript("OnEditFocusGained", function() this:SetBackdropBorderColor(1, 0.85, 0.4, 1) end)
    box:SetScript("OnEditFocusLost", function() this:SetBackdropBorderColor(0.75, 0.6, 0.3, 0.9) end)
    return box
end

-- A thin gold line with a diamond in the middle.
function UI.Divider(parent, width, layer)
    local line = parent:CreateTexture(nil, layer or "ARTWORK")
    line:SetTexture(UI.TEX .. "Divider")
    line:SetWidth(width)
    line:SetHeight(12)
    return line
end

-- A section heading: gold text over a fading line.
function UI.Heading(parent, text, width)
    local label = UI.Label(parent, text, "GameFontNormal")
    UI.Font(label, 13, false)
    label:SetTextColor(UI.GOLD.r, UI.GOLD.g, UI.GOLD.b)
    local line = parent:CreateTexture(nil, "ARTWORK")
    line:SetTexture(UI.WHITE)
    line:SetGradientAlpha("HORIZONTAL", 0.9, 0.7, 0.3, 0.7, 0.9, 0.7, 0.3, 0)
    line:SetHeight(1)
    line:SetWidth(width or 200)
    line:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -3)
    label.line = line
    return label
end

-- A dark inset box for lists and groups.
function UI.Inset(parent)
    local inset = CreateFrame("Frame", nil, parent)
    inset:SetBackdrop({
        bgFile = UI.WHITE,
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    inset:SetBackdropColor(0, 0, 0, 0.45)
    inset:SetBackdropBorderColor(0.55, 0.45, 0.28, 0.8)
    return inset
end

-- ---------------------------------------------------------------------------
-- Windows
-- ---------------------------------------------------------------------------

-- A draggable window with a stone background, gold edge, title plate and close
-- button. window.content is the area inside the frame.
function UI.Window(name, width, height, title)
    local window = CreateFrame("Frame", name, UIParent)
    window:SetWidth(width)
    window:SetHeight(height)
    window:SetPoint("CENTER", UIParent, "CENTER", 0, 30)
    window:SetFrameStrata("DIALOG")
    window:SetToplevel(true)
    window:SetMovable(true)
    window:SetClampedToScreen(true)
    window:EnableMouse(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", function() this:StartMoving() end)
    window:SetScript("OnDragStop", function() this:StopMovingOrSizing() end)
    window:SetBackdrop({
        bgFile = UI.TEX .. "PanelBg",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 256, edgeSize = 32,
        insets = { left = 11, right = 12, top = 12, bottom = 11 },
    })
    window:SetBackdropBorderColor(1, 0.86, 0.55, 1)
    window:Hide()
    tinsert(UISpecialFrames, name)

    -- Light from above and a darker floor.
    window.topShade = window:CreateTexture(nil, "BORDER")
    window.topShade:SetTexture(UI.WHITE)
    window.topShade:SetPoint("TOPLEFT", window, "TOPLEFT", 12, -12)
    window.topShade:SetPoint("TOPRIGHT", window, "TOPRIGHT", -12, -12)
    window.topShade:SetHeight(90)
    window.topShade:SetGradientAlpha("VERTICAL", 0, 0, 0, 0, 0.45, 0.32, 0.15, 0.16)

    window.header = window:CreateTexture(nil, "OVERLAY")
    window.header:SetTexture(UI.TEX .. "HeaderPlate")
    window.header:SetWidth(min(width - 40, 380))
    window.header:SetHeight(46)
    window.header:SetPoint("TOP", window, "TOP", 0, 14)

    window.title = window:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    UI.Font(window.title, 17, true)
    window.title:SetTextColor(1, 0.86, 0.45)
    window.title:SetShadowOffset(1, -1)
    window.title:SetPoint("CENTER", window.header, "CENTER", 0, 1)
    window.title:SetText(title or "")

    window.close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
    window.close:SetPoint("TOPRIGHT", window, "TOPRIGHT", -5, -5)

    window.content = CreateFrame("Frame", nil, window)
    window.content:SetPoint("TOPLEFT", window, "TOPLEFT", 22, -40)
    window.content:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -22, 22)

    window.status = window:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    window.status:SetPoint("BOTTOMLEFT", window, "BOTTOMLEFT", 22, 18)
    window.status:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -22, 18)
    window.status:SetJustifyH("LEFT")
    function window:Status(text, r, g, b)
        self.status:SetText(text or "")
        self.status:SetTextColor(r or 1, g or 0.82, b or 0)
    end

    window:SetScript("OnShow", function() PlaySound("igCharacterInfoOpen") end)
    window:SetScript("OnHide", function() PlaySound("igCharacterInfoClose") end)
    return window
end

-- Tabs along a window's bottom edge, like the character window's. Each tab
-- has a page (a frame over window.content). tabs:Add(key, label, onShow,
-- visible) adds one; tabs:Select(key) switches; visible() hides a tab when
-- it returns false (e.g. GM tabs for players).
function UI.Tabs(window)
    local tabs = { list = {}, byKey = {}, selected = nil }

    local function Paint(tab, selected)
        if selected then
            tab.bg:SetVertexColor(0.30, 0.22, 0.12, 1)
            tab.text:SetTextColor(1, 0.86, 0.45)
            tab.edge:SetVertexColor(1, 0.82, 0.35, 1)
        else
            tab.bg:SetVertexColor(0.10, 0.08, 0.06, 1)
            tab.text:SetTextColor(0.75, 0.70, 0.60)
            tab.edge:SetVertexColor(0.55, 0.42, 0.22, 0.9)
        end
    end

    function tabs:Layout()
        local x = 14
        for _, tab in ipairs(self.list) do
            if not tab.visible or tab.visible() then
                tab:ClearAllPoints()
                tab:SetPoint("TOPLEFT", window, "BOTTOMLEFT", x, 8)
                tab:Show()
                x = x + tab:GetWidth() + 4
            else
                tab:Hide()
                if self.selected == tab.key then self.selected = nil end
            end
        end
    end

    function tabs:Add(key, label, onShow, visible)
        local tab = CreateFrame("Button", nil, window)
        tab.key, tab.onShow, tab.visible = key, onShow, visible
        tab:SetHeight(28)
        tab:SetFrameLevel(window:GetFrameLevel() - 1 >= 0 and window:GetFrameLevel() - 1 or 0)
        tab.bg = tab:CreateTexture(nil, "BACKGROUND")
        tab.bg:SetTexture(UI.WHITE)
        tab.bg:SetAllPoints(tab)
        tab.edge = tab:CreateTexture(nil, "BORDER")
        tab.edge:SetTexture(UI.WHITE)
        tab.edge:SetPoint("BOTTOMLEFT", tab, "BOTTOMLEFT", 0, 0)
        tab.edge:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", 0, 0)
        tab.edge:SetHeight(2)
        tab.frame = CreateFrame("Frame", nil, tab)
        tab.frame:SetAllPoints(tab)
        tab.frame:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 } })
        tab.frame:SetBackdropBorderColor(0.7, 0.55, 0.3, 0.9)
        tab.text = tab:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        tab.text:SetPoint("CENTER", tab, "CENTER", 0, -2)
        tab.text:SetText(label)
        tab:SetWidth(max(70, tab.text:GetStringWidth() + 28))
        UI.Hover(tab)
        tab.page = CreateFrame("Frame", nil, window.content)
        tab.page:SetAllPoints(window.content)
        tab.page:Hide()
        tab:SetScript("OnClick", function()
            PlaySound("igCharacterInfoTab")
            tabs:Select(this.key)
        end)
        Paint(tab, false)
        tinsert(self.list, tab)
        self.byKey[key] = tab
        self:Layout()
        return tab.page
    end

    function tabs:Select(key)
        self:Layout()
        local wanted = self.byKey[key]
        if not wanted or (wanted.visible and not wanted.visible()) then
            for _, tab in ipairs(self.list) do
                if not tab.visible or tab.visible() then wanted = tab break end
            end
        end
        for _, tab in ipairs(self.list) do
            local on = tab == wanted
            Paint(tab, on)
            if on then tab.page:Show() else tab.page:Hide() end
        end
        if wanted then
            self.selected = wanted.key
            window:Status("")
            if wanted.onShow then wanted.onShow() end
        end
    end

    return tabs
end

-- ---------------------------------------------------------------------------
-- Lists
-- ---------------------------------------------------------------------------

-- A list of clickable rows in an inset, scrolled with the mouse wheel, with a
-- slim scroll thumb. list.items holds the data; list:Refresh(paint) draws
-- each row with paint(row, item); list.selected marks a row.
function UI.List(parent, width, rowHeight, rowCount, onClick)
    local list = { rows = {}, offset = 0, items = {}, rowCount = rowCount }
    local inset = UI.Inset(parent)
    inset:SetWidth(width)
    inset:SetHeight(rowCount * rowHeight + 10)
    inset:EnableMouseWheel(true)
    list.frame = inset

    list.thumb = inset:CreateTexture(nil, "OVERLAY")
    list.thumb:SetTexture(UI.WHITE)
    list.thumb:SetVertexColor(0.85, 0.68, 0.32, 0.7)
    list.thumb:SetWidth(3)

    for index = 1, rowCount do
        local row = CreateFrame("Button", nil, inset)
        row:SetHeight(rowHeight)
        row:SetPoint("TOPLEFT", inset, "TOPLEFT", 5, -5 - (index - 1) * rowHeight)
        row:SetPoint("RIGHT", inset, "RIGHT", -10, 0)
        row.stripe = row:CreateTexture(nil, "BACKGROUND")
        row.stripe:SetTexture(UI.WHITE)
        row.stripe:SetAllPoints(row)
        row.stripe:SetVertexColor(1, 1, 1, mod(index, 2) == 0 and 0.03 or 0)
        row.selected = row:CreateTexture(nil, "BORDER")
        row.selected:SetTexture(UI.WHITE)
        row.selected:SetAllPoints(row)
        row.selected:SetGradientAlpha("HORIZONTAL", 1, 0.8, 0.3, 0.35, 1, 0.8, 0.3, 0.02)
        row.selected:Hide()
        row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.text:SetPoint("LEFT", row, "LEFT", 6, 0)
        row.text:SetPoint("RIGHT", row, "RIGHT", -6, 0)
        row.text:SetJustifyH("LEFT")
        UI.Hover(row)
        row:SetScript("OnClick", function()
            if this.item and onClick then
                PlaySound("igMainMenuOptionCheckBoxOn")
                onClick(this.item)
            end
        end)
        list.rows[index] = row
    end

    function list:Refresh(paint)
        self.paint = paint or self.paint
        local count = getn(self.items)
        self.offset = max(0, min(self.offset, count - self.rowCount))
        for index = 1, self.rowCount do
            local row, item = self.rows[index], self.items[self.offset + index]
            row.item = item
            if item then
                if item == self.selected then row.selected:Show() else row.selected:Hide() end
                self.paint(row, item)
                row:Show()
            else
                row:Hide()
            end
        end
        if count > self.rowCount then
            local track = self.frame:GetHeight() - 10
            local size = max(16, track * self.rowCount / count)
            local top = (track - size) * self.offset / (count - self.rowCount)
            self.thumb:SetHeight(size)
            self.thumb:ClearAllPoints()
            self.thumb:SetPoint("TOPRIGHT", self.frame, "TOPRIGHT", -4, -5 - top)
            self.thumb:Show()
        else
            self.thumb:Hide()
        end
    end

    inset:SetScript("OnMouseWheel", function()
        list.offset = list.offset - arg1 * 3
        list:Refresh()
    end)
    return list
end

-- Picks a value from a row of buttons; the chosen one glows.
function UI.Choice(parent, values, names, width, onPick)
    local choice = { buttons = {} }
    for index, value in ipairs(values) do
        local chosen = value
        local button = UI.Button(parent, names and names[index] or value, width or 64, function() onPick(chosen) end)
        button.value = value
        tinsert(choice.buttons, button)
    end
    function choice:Anchor(point, relative, relativePoint, x, y)
        for index, button in ipairs(self.buttons) do
            button:ClearAllPoints()
            if index == 1 then
                button:SetPoint(point, relative, relativePoint, x, y)
            else
                button:SetPoint("LEFT", self.buttons[index - 1], "RIGHT", 4, 0)
            end
        end
    end
    function choice:Set(current, enabled)
        for _, button in ipairs(self.buttons) do
            if current and tonumber(current) == tonumber(button.value) then button:LockHighlight() else button:UnlockHighlight() end
            if enabled == false then button:Disable() else button:Enable() end
        end
    end
    return choice
end
