-- Wild Cards of Azeroth: the quest list on the right of the screen, under the minimap.
--
-- Every quest in the log (WC.Quests.list, nearest first), each with its number badge
-- (or ? when it's ready to hand in, as on the map), its title in gold and what's left
-- to do in white. Click a quest to point the arrow at it (click it again to go back to
-- the nearest quest), shift-click to take it out of the list, right-click to open it in
-- the quest log. It takes the place of 1.12's quest watch.

if not WC_GetQuestLogQuestID then
    return
end

local Q = WC.Quests
local UI = WC.UI

local WIDTH = 236
local BADGE = 20
local TEXT_LEFT = BADGE + 6
local LINE = 13
local TITLE_LINE = 15
local GAP = 7
local BOTTOM_SPACE = 150    -- leave the action bars clear

local list = CreateFrame("Frame", "WildCardsQuestList", UIParent)
list:SetWidth(WIDTH)
list:SetHeight(20)
list:SetFrameStrata("LOW")
list:Hide()

-- Where 1.12's quest watch sits: under the minimap, below the quest timers and the
-- durability figure (UIParent_ManageFramePositions keeps QuestWatchFrame there).
list:SetPoint("TOPRIGHT", QuestWatchFrame, "TOPRIGHT", 0, 0)

-- ---- The header --------------------------------------------------------------------

local header = CreateFrame("Button", nil, list)
header:SetHeight(18)
header:SetPoint("TOPLEFT", list, "TOPLEFT", 0, 0)
header:SetPoint("TOPRIGHT", list, "TOPRIGHT", 0, 0)
header:RegisterForClicks("LeftButtonUp")

local toggle = header:CreateTexture(nil, "ARTWORK")
toggle:SetWidth(14)
toggle:SetHeight(14)
toggle:SetPoint("RIGHT", header, "RIGHT", -2, 0)

local headerText = header:CreateFontString(nil, "OVERLAY", "GameFontNormal")
headerText:SetPoint("RIGHT", toggle, "LEFT", -4, 0)
headerText:SetJustifyH("RIGHT")

local function Collapsed()
    return WildCardsDB and WildCardsDB.questListCollapsed
end

header:SetScript("OnClick", function()
    if WildCardsDB then
        WildCardsDB.questListCollapsed = not WildCardsDB.questListCollapsed or nil
    end
    PlaySound(Collapsed() and "igMainMenuOptionCheckBoxOff" or "igMainMenuOptionCheckBoxOn")
    WC.QuestList.Update()
end)
header:SetScript("OnEnter", function()
    GameTooltip:SetOwner(this, "ANCHOR_LEFT")
    GameTooltip:AddLine("Objectives")
    GameTooltip:AddLine(Collapsed() and "Click to show your quests." or "Click to fold the list away.", 1, 1, 1)
    if Q.hiddenCount > 0 then
        GameTooltip:AddLine(Q.hiddenCount .. " hidden: shift-click them in the quest log to bring them back.", 0.7, 0.7, 0.7, 1)
    end
    GameTooltip:Show()
end)
header:SetScript("OnLeave", function() GameTooltip:Hide() end)

-- ---- Measuring text (the lines are cut by hand, so every row knows its height) ------

local measure = list:CreateFontString(nil, "BACKGROUND", "GameFontHighlightSmall")
measure:Hide()

local function Wrap(text, font, width)
    measure:SetFontObject(font)
    local lines, current = {}, nil
    for word in string.gfind(text or "", "%S+") do
        local candidate = current and (current .. " " .. word) or word
        measure:SetText(candidate)
        if current and measure:GetStringWidth() > width then
            tinsert(lines, current)
            current = word
        else
            current = candidate
        end
    end
    if current then
        tinsert(lines, current)
    end
    if table.getn(lines) == 0 then
        lines[1] = ""
    end
    return lines
end

-- ---- Rows --------------------------------------------------------------------------

local rows = {}

local function Row(n)
    local row = rows[n]
    if row then
        return row
    end
    row = CreateFrame("Button", nil, list)
    row:SetWidth(WIDTH)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    row.picked = row:CreateTexture(nil, "BACKGROUND")
    row.picked:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    row.picked:SetBlendMode("ADD")
    row.picked:SetVertexColor(1, 0.8, 0.3)
    row.picked:SetAlpha(0.35)
    row.picked:SetAllPoints(row)

    row.hover = row:CreateTexture(nil, "BORDER")
    row.hover:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    row.hover:SetBlendMode("ADD")
    row.hover:SetAlpha(0.25)
    row.hover:SetAllPoints(row)
    row.hover:Hide()

    row.badge = row:CreateTexture(nil, "ARTWORK")
    row.badge:SetTexture(UI.TEX .. "NumberBadge")
    row.badge:SetWidth(BADGE)
    row.badge:SetHeight(BADGE)
    row.badge:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 1)

    row.number = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.number:SetPoint("CENTER", row.badge, "CENTER", 0, 0)
    row.number:SetTextColor(1, 0.86, 0.3)

    row.lines = {}
    row:SetScript("OnEnter", function()
        this.hover:Show()
        local e = this.entry
        if not e then
            return
        end
        GameTooltip:SetOwner(this, "ANCHOR_LEFT")
        GameTooltip:AddLine(e.title)
        if e.zone then
            GameTooltip:AddLine(e.zone, 0.8, 0.8, 0.8)
        end
        if table.getn(e.points) == 0 then
            GameTooltip:AddLine("Not on the map.", 0.7, 0.7, 0.7)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(Q.IsPicked(e) and "Click: point at the nearest quest again" or "Click: point the arrow here", 0, 1, 0)
        GameTooltip:AddLine("Shift-click: hide (shift-click it in the quest log to bring it back)", 0, 1, 0, 1)
        GameTooltip:AddLine("Right-click: open in the quest log", 0, 1, 0)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function()
        this.hover:Hide()
        GameTooltip:Hide()
    end)
    row:SetScript("OnClick", function()
        local e = this.entry
        if not e then
            return
        end
        if arg1 == "RightButton" then
            WC.QuestList.OpenInLog(e)
        elseif IsShiftKeyDown() then
            if e.id then
                Q.SetHidden(e.id, true)
                PlaySound("igMainMenuOptionCheckBoxOff")
            end
        else
            Q.Pick(not Q.IsPicked(e) and e or nil)
            PlaySound("igMainMenuOptionCheckBoxOn")
        end
    end)
    rows[n] = row
    return row
end

local function Line(row, n)
    local line = row.lines[n]
    if not line then
        line = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        line:SetJustifyH("LEFT")
        row.lines[n] = line
    end
    return line
end

-- What a row says, cut into lines that fit.
local function Layout(e)
    local out = {}
    for _, text in ipairs(Wrap(e.title, GameFontNormal, WIDTH - TEXT_LEFT)) do
        tinsert(out, { text = text, font = GameFontNormal, r = 1, g = 0.82, b = 0, height = TITLE_LINE })
    end
    for _, l in ipairs(e.lines) do
        if not l.done then
            local r, g, b = 1, 1, 1
            if l.failed then
                r, g, b = 1, 0.2, 0.2
            elseif e.handIn then
                r, g, b = 0.55, 1, 0.55
            end
            for k, text in ipairs(Wrap(l.text, GameFontHighlightSmall, WIDTH - TEXT_LEFT - 10)) do
                tinsert(out, { text = k == 1 and ("- " .. text) or ("  " .. text), font = GameFontHighlightSmall, r = r, g = g, b = b, height = LINE })
            end
        end
    end
    return out
end

-- ---- Filling it in -----------------------------------------------------------------

WC.QuestList = {}

function WC.QuestList.Update()
    local quests = Q.list
    local count = table.getn(quests)
    if count == 0 or (WildCardsDB and WildCardsDB.questListHidden) then
        list:Hide()
        return
    end
    list:Show()
    headerText:SetText("Objectives (" .. count .. ")")
    if Collapsed() then
        toggle:SetTexture("Interface\\Buttons\\UI-PlusButton-Up")
    else
        toggle:SetTexture("Interface\\Buttons\\UI-MinusButton-Up")
    end
    header:SetWidth(WIDTH)

    local y = -22
    local top = list:GetTop()
    local room = top and (top - BOTTOM_SPACE) or 600
    local shown = 0
    if not Collapsed() then
        for n, e in ipairs(quests) do
            local layout = Layout(e)
            local height = 0
            for _, l in ipairs(layout) do
                height = height + l.height
            end
            if -y + height > room and shown > 0 then
                break
            end
            local row = Row(n)
            row.entry = e
            row:ClearAllPoints()
            row:SetPoint("TOPRIGHT", list, "TOPRIGHT", 0, y)
            row:SetHeight(height)
            row.number:SetText(Q.Badge(e))
            if Q.IsPicked(e) then
                row.picked:Show()
            else
                row.picked:Hide()
            end
            local ly = 0
            for k, l in ipairs(layout) do
                local fs = Line(row, k)
                fs:SetFontObject(l.font)
                fs:SetText(l.text)
                fs:SetTextColor(l.r, l.g, l.b)
                fs:ClearAllPoints()
                fs:SetPoint("TOPLEFT", row, "TOPLEFT", TEXT_LEFT, -ly)
                fs:Show()
                ly = ly + l.height
            end
            for k = table.getn(layout) + 1, table.getn(row.lines) do
                row.lines[k]:Hide()
            end
            row:Show()
            shown = n
            y = y - height - GAP
        end
    end
    for n = shown + 1, table.getn(rows) do
        rows[n]:Hide()
        rows[n].entry = nil
    end
    list:SetHeight(-y)
    -- Quests that didn't fit wait in the quest log.
    if shown < count and not Collapsed() then
        headerText:SetText("Objectives (" .. shown .. " of " .. count .. ")")
    end
end

-- Right-click: the quest log, open at this quest.
function WC.QuestList.OpenInLog(e)
    ShowUIPanel(QuestLogFrame)
    if e.index > GetNumQuestLogEntries() then
        ExpandQuestHeader(0)        -- it's under a folded header
    end
    for i = 1, GetNumQuestLogEntries() do
        local title, _, _, isHeader = GetQuestLogTitle(i)
        if not isHeader and (WC_GetQuestLogQuestID(i) or title) == (e.id or e.title) then
            QuestLog_SetSelection(i)
            local offset = FauxScrollFrame_GetOffset(QuestLogListScrollFrame)
            if i <= offset or i > offset + QUESTS_DISPLAYED then
                local target = math.max(0, i - 1)
                FauxScrollFrame_SetOffset(QuestLogListScrollFrame, target)
                QuestLogListScrollFrameScrollBar:SetValue(target * QUESTLOG_QUEST_HEIGHT)
            end
            QuestLog_Update()
            return
        end
    end
end

Q.OnChange(WC.QuestList.Update)

-- ---- Out with 1.12's quest watch ---------------------------------------------------

QuestWatchFrame:Hide()
QuestWatchFrame:SetScript("OnShow", function() this:Hide() end)
function QuestWatch_Update()
    QuestWatchFrame:Hide()
end

-- /wc quests: the list on or off; /wc quests all: every hidden quest back.
function WC.QuestList.Command(rest)
    if rest == "all" then
        Q.ShowAll()
        WC.Print("every quest is back in the list.")
        return
    end
    if WildCardsDB then
        WildCardsDB.questListHidden = not WildCardsDB.questListHidden or nil
    end
    WC.QuestList.Update()
    WC.Print(WildCardsDB and WildCardsDB.questListHidden and "quest list hidden (/wc quests to show it)." or "quest list shown.")
end
