-- Wild Cards of Azeroth: the host's GM menu (/wc gm, or the GM Menu button in
-- the Esc menu and the Lobby panel), for the host and co-hosts.
--
--   Commands  every GM command your account can use, searchable, with its
--             help; type the arguments and Run (or use your target's name)
--   Players   who's online; go to, summon, revive, level up, repair, kick
--   Cards     give or take an ability card, deal picks, add stat cards, reset
--   World     the host's settings for this world (XP rate, cards per offer...)
--   Log       GM actions that touched other players (everyone can read it)
--
-- Also here: the [Host] / [Co-host] tags on chat lines and unit tooltips.

local ROWS = 13
local ROW_HEIGHT = 18

local gm = {
    security = 0,
    role = "",
    staff = {},
    commands = {}, incomingCommands = nil,
    players = {}, incomingPlayers = nil,
    settings = {},
    log = {}, incomingLog = nil,
    filter = "",
    offset = 0,
    selected = nil,
    selectedPlayer = nil,
}

local function Run(text)
    SendChatMessage("." .. text, "SAY")
end

local function IsStaff()
    return gm.security >= 3
end

-- ---------------------------------------------------------------------------
-- [Host] / [Co-host] tags
-- ---------------------------------------------------------------------------

local TAG_COLOR = { Host = "ff8000", ["Co-host"] = "ffd100" }
local CHAT_EVENTS = {
    CHAT_MSG_SAY = true, CHAT_MSG_YELL = true, CHAT_MSG_PARTY = true, CHAT_MSG_RAID = true,
    CHAT_MSG_GUILD = true, CHAT_MSG_OFFICER = true, CHAT_MSG_WHISPER = true, CHAT_MSG_CHANNEL = true,
    CHAT_MSG_EMOTE = true, CHAT_MSG_RAID_LEADER = true,
}

local TaggedChatFrame_OnEvent = ChatFrame_OnEvent
function ChatFrame_OnEvent(event)
    if CHAT_EVENTS[event] and arg2 and gm.staff[arg2] and arg1 then
        local role = gm.staff[arg2]
        local original = arg1
        arg1 = "|cff" .. (TAG_COLOR[role] or "ffd100") .. "[" .. role .. "]|r " .. arg1
        TaggedChatFrame_OnEvent(event)
        arg1 = original
        return
    end
    TaggedChatFrame_OnEvent(event)
end

local tooltipWatch = CreateFrame("Frame")
tooltipWatch:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
tooltipWatch:SetScript("OnEvent", function()
    if not UnitIsPlayer("mouseover") then return end
    local role = gm.staff[UnitName("mouseover") or ""]
    if role then
        GameTooltip:AddLine("|cff" .. (TAG_COLOR[role] or "ffd100") .. "Wild Cards " .. role .. "|r")
        GameTooltip:Show()
    end
end)

-- ---------------------------------------------------------------------------
-- Frame and tabs
-- ---------------------------------------------------------------------------

local frame = CreateFrame("Frame", "WildCardsGMFrame", UIParent)
frame:SetWidth(560)
frame:SetHeight(480)
frame:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
frame:SetBackdrop({
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 32,
    insets = { left = 11, right = 12, top = 12, bottom = 11 },
})
frame:SetFrameStrata("DIALOG")
frame:SetMovable(true)
frame:EnableMouse(true)
frame:RegisterForDrag("LeftButton")
frame:SetScript("OnDragStart", function() this:StartMoving() end)
frame:SetScript("OnDragStop", function() this:StopMovingOrSizing() end)
frame:Hide()
tinsert(UISpecialFrames, "WildCardsGMFrame")

frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
frame.title:SetPoint("TOP", frame, "TOP", 0, -18)
frame.title:SetText("Wild Cards GM Menu")

frame.close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
frame.close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -6, -6)

frame.note = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
frame.note:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 20, 18)
frame.note:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -20, 18)
frame.note:SetJustifyH("LEFT")

local function Note(text, r, g, b)
    frame.note:SetText(text or "")
    frame.note:SetTextColor(r or 1, g or 0.82, b or 0)
end

local function Button(parent, label, width, onClick)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetWidth(width)
    button:SetHeight(22)
    button:SetText(label)
    button:SetScript("OnClick", onClick)
    return button
end

local function Label(parent, text, template)
    local label = parent:CreateFontString(nil, "OVERLAY", template or "GameFontNormal")
    label:SetText(text)
    label:SetJustifyH("LEFT")
    return label
end

local function EditBox(parent, width)
    local box = CreateFrame("EditBox", nil, parent)
    box:SetWidth(width)
    box:SetHeight(22)
    box:SetAutoFocus(false)
    box:SetFontObject(ChatFontNormal)
    box:SetTextInsets(6, 6, 0, 0)
    box:SetBackdrop({
        bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    box:SetBackdropColor(0, 0, 0, 0.6)
    box:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
    box:SetScript("OnEscapePressed", function() this:ClearFocus() end)
    return box
end

local panels, tabs = {}, {}
local TAB_NAMES = { "Commands", "Players", "Cards", "World", "Log" }

local function ShowTab(name)
    gm.tab = name
    for _, tabName in ipairs(TAB_NAMES) do
        if tabName == name then
            panels[tabName]:Show()
            tabs[tabName]:LockHighlight()
        else
            panels[tabName]:Hide()
            tabs[tabName]:UnlockHighlight()
        end
    end
    Note("")
    if name == "Commands" and getn(gm.commands) == 0 then
        Run("wc gm list")
    elseif name == "Players" or name == "Cards" then
        Run("wc gm players")
    elseif name == "World" then
        Run("wc settings")
    elseif name == "Log" then
        Run("wc gm log")
    end
end

for index, name in ipairs(TAB_NAMES) do
    local tabName = name
    local tab = Button(frame, name, 96, function() ShowTab(tabName) end)
    tab:SetPoint("TOPLEFT", frame, "TOPLEFT", 22 + (index - 1) * 104, -44)
    tabs[name] = tab
    local panel = CreateFrame("Frame", nil, frame)
    panel:SetPoint("TOPLEFT", frame, "TOPLEFT", 22, -76)
    panel:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -22, 40)
    panel:Hide()
    panels[name] = panel
end

-- A list of clickable rows with mouse-wheel scrolling.
local function ScrollList(parent, top, height, rowCount, onClick)
    local list = { rows = {}, offset = 0, items = {} }
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, top)
    holder:SetWidth(parent:GetWidth() > 0 and parent:GetWidth() or 516)
    holder:SetHeight(height)
    holder:EnableMouseWheel(true)
    list.holder = holder
    for index = 1, rowCount do
        local row = CreateFrame("Button", nil, holder)
        row:SetHeight(ROW_HEIGHT)
        row:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -(index - 1) * ROW_HEIGHT)
        row:SetPoint("RIGHT", holder, "RIGHT", -20, 0)
        row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.text:SetPoint("LEFT", row, "LEFT", 4, 0)
        row.text:SetPoint("RIGHT", row, "RIGHT", -4, 0)
        row.text:SetJustifyH("LEFT")
        row.highlight = row:CreateTexture(nil, "HIGHLIGHT")
        row.highlight:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
        row.highlight:SetBlendMode("ADD")
        row.highlight:SetAllPoints(row)
        row:SetScript("OnClick", function()
            if this.item and onClick then onClick(this.item) end
        end)
        list.rows[index] = row
    end
    function list:Refresh(format)
        local count = getn(self.items)
        self.offset = max(0, min(self.offset, count - rowCount))
        for index = 1, rowCount do
            local row, item = self.rows[index], self.items[self.offset + index]
            row.item = item
            if item then
                row.text:SetText(format(item))
                row:Show()
            else
                row:Hide()
            end
        end
        self.format = format
    end
    holder:SetScript("OnMouseWheel", function()
        list.offset = list.offset - arg1 * 3
        list:Refresh(list.format)
    end)
    return list
end

-- ---------------------------------------------------------------------------
-- Commands
-- ---------------------------------------------------------------------------

local commandsPanel = panels.Commands
local search = EditBox(commandsPanel, 220)
search:SetPoint("TOPLEFT", commandsPanel, "TOPLEFT", 0, 0)
local searchLabel = Label(commandsPanel, "Search", "GameFontHighlightSmall")
searchLabel:SetPoint("LEFT", search, "RIGHT", 6, 0)

local QUICK = { "all", "tele", "modify", "learn", "character", "cheat", "npc", "lookup", "wc" }
for index, word in ipairs(QUICK) do
    local filter = word
    local quick = Button(commandsPanel, word, 30 + strlen(word) * 5, nil)
    quick:SetPoint("TOPLEFT", commandsPanel, "TOPLEFT", 0 + (index - 1) * 57, -26)
    quick:SetWidth(54)
    quick:SetScript("OnClick", function()
        search:SetText(filter == "all" and "" or (filter .. " "))
        search:ClearFocus()
    end)
end

local selectedName = Label(commandsPanel, "", "GameFontNormal")
selectedName:SetPoint("TOPLEFT", commandsPanel, "TOPLEFT", 0, -296)
local selectedHelp = Label(commandsPanel, "Pick a command from the list.", "GameFontHighlightSmall")
selectedHelp:SetPoint("TOPLEFT", selectedName, "BOTTOMLEFT", 0, -4)
selectedHelp:SetWidth(516)
local argsBox = EditBox(commandsPanel, 300)
argsBox:SetPoint("TOPLEFT", commandsPanel, "TOPLEFT", 0, -352)
local useTarget = Button(commandsPanel, "Use target", 90, function()
    local name = UnitName("target")
    if name then
        local text = argsBox:GetText()
        argsBox:SetText((text ~= "" and (text .. " ") or "") .. name)
    end
end)
useTarget:SetPoint("LEFT", argsBox, "RIGHT", 6, 0)
local runButton = Button(commandsPanel, "Run", 80, function()
    if not gm.selected then return end
    local args = argsBox:GetText()
    Run(gm.selected.name .. (args ~= "" and (" " .. args) or ""))
    Note("Ran ." .. gm.selected.name .. (args ~= "" and (" " .. args) or ""), 0.1, 1, 0.1)
end)
runButton:SetPoint("LEFT", useTarget, "RIGHT", 6, 0)
argsBox:SetScript("OnEnterPressed", function() this:ClearFocus() runButton:Click() end)

local SECURITY_COLOR = { [0] = "ffffff", [1] = "a0ffa0", [2] = "a0ffa0", [3] = "ffd100", [4] = "ff9933", [5] = "ff6060", [6] = "ff4040" }

local commandList = ScrollList(commandsPanel, -54, ROWS * ROW_HEIGHT, ROWS, function(item)
    gm.selected = item
    selectedName:SetText("." .. item.name)
    selectedHelp:SetText(item.help ~= "" and item.help or "No help text for this command.")
    argsBox:SetText("")
end)

local function FilterCommands()
    local filter = strlower(search:GetText() or "")
    local items = {}
    for _, command in ipairs(gm.commands) do
        if filter == "" or strfind(strlower(command.name), filter, 1, true) or strfind(strlower(command.help), filter, 1, true) then
            tinsert(items, command)
        end
    end
    commandList.items = items
    commandList.offset = 0
    commandList:Refresh(function(item)
        return "|cff" .. (SECURITY_COLOR[item.security] or "ffffff") .. "." .. item.name .. "|r  |cff888888" .. strsub(item.help, 1, 70) .. "|r"
    end)
end
search:SetScript("OnTextChanged", FilterCommands)

-- ---------------------------------------------------------------------------
-- Players
-- ---------------------------------------------------------------------------

local CLASS_NAMES = { [1] = "Warrior", [2] = "Paladin", [3] = "Hunter", [4] = "Rogue", [5] = "Priest", [7] = "Shaman", [8] = "Mage", [9] = "Warlock", [11] = "Druid" }

local playersPanel = panels.Players
local playerList = ScrollList(playersPanel, 0, 12 * ROW_HEIGHT, 12, function(item)
    gm.selectedPlayer = item.name
    WC.GMRefreshPlayers()
end)
local refreshPlayers = Button(playersPanel, "Refresh", 90, function() Run("wc gm players") end)
refreshPlayers:SetPoint("TOPLEFT", playersPanel, "TOPLEFT", 0, -224)
local selectedPlayerText = Label(playersPanel, "Pick a player.", "GameFontNormal")
selectedPlayerText:SetPoint("LEFT", refreshPlayers, "RIGHT", 12, 0)

local PLAYER_ACTIONS = {
    { "Go to them", function(name) return "goname " .. name end },
    { "Summon here", function(name) return "namego " .. name end },
    { "Revive", function(name) return "revive " .. name end },
    { "Level +1", function(name) return "levelup " .. name .. " 1" end },
    { "Level +10", function(name) return "levelup " .. name .. " 10" end },
    { "Repair gear", function(name) return "repairitems " .. name end },
    { "Mute 10 min", function(name) return "mute " .. name .. " 10" end },
    { "Kick", function(name) return "kick " .. name end },
}
for index, action in ipairs(PLAYER_ACTIONS) do
    local build = action[2]
    local button = Button(playersPanel, action[1], 120, function()
        if not gm.selectedPlayer then
            Note("Pick a player first.", 1, 0.3, 0.3)
            return
        end
        Run(build(gm.selectedPlayer))
    end)
    local column, row = mod(index - 1, 4), floor((index - 1) / 4)
    button:SetPoint("TOPLEFT", playersPanel, "TOPLEFT", column * 128, -256 - row * 28)
end

function WC.GMRefreshPlayers()
    playerList.items = gm.players
    playerList:Refresh(function(item)
        local picked = item.name == gm.selectedPlayer and "|cff20ff20> " or ""
        local role = item.role ~= "" and ("  |cff" .. (TAG_COLOR[item.role] or "ffd100") .. "[" .. item.role .. "]|r") or ""
        return picked .. item.name .. "|r  |cffaaaaaa" .. item.level .. " " .. (CLASS_NAMES[item.class] or "") .. "|r" .. role
    end)
    selectedPlayerText:SetText(gm.selectedPlayer and ("Selected: " .. gm.selectedPlayer) or "Pick a player.")
end

-- ---------------------------------------------------------------------------
-- Cards
-- ---------------------------------------------------------------------------

local cardsPanel = panels.Cards
local cardsWho = Label(cardsPanel, "", "GameFontNormal")
cardsWho:SetPoint("TOPLEFT", cardsPanel, "TOPLEFT", 0, 0)
local cardsHint = Label(cardsPanel, "Acts on the player picked in the Players tab (or yourself).", "GameFontHighlightSmall")
cardsHint:SetPoint("TOPLEFT", cardsWho, "BOTTOMLEFT", 0, -4)

local function Who()
    return gm.selectedPlayer or UnitName("player")
end

local function CardCommand(text)
    Run("wc @" .. Who() .. " " .. text)
end

local abilityLabel = Label(cardsPanel, "Ability (name like Fireball, or a spell id)", "GameFontHighlightSmall")
abilityLabel:SetPoint("TOPLEFT", cardsPanel, "TOPLEFT", 0, -50)
local abilityBox = EditBox(cardsPanel, 240)
abilityBox:SetPoint("TOPLEFT", abilityLabel, "BOTTOMLEFT", 0, -4)
Button(cardsPanel, "Give", 70, function() CardCommand("give " .. abilityBox:GetText()) end):SetPoint("LEFT", abilityBox, "RIGHT", 6, 0)
local takeButton = Button(cardsPanel, "Take", 70, function() CardCommand("take " .. abilityBox:GetText()) end)
takeButton:SetPoint("LEFT", abilityBox, "RIGHT", 82, 0)

local picksLabel = Label(cardsPanel, "Deal card picks", "GameFontHighlightSmall")
picksLabel:SetPoint("TOPLEFT", cardsPanel, "TOPLEFT", 0, -110)
Button(cardsPanel, "+1 ability pick", 130, function() CardCommand("deal ability 1") end):SetPoint("TOPLEFT", picksLabel, "BOTTOMLEFT", 0, -4)
Button(cardsPanel, "+1 stat pick", 130, function() CardCommand("deal stat 1") end):SetPoint("TOPLEFT", picksLabel, "BOTTOMLEFT", 136, -4)
Button(cardsPanel, "+5 ability picks", 130, function() CardCommand("deal ability 5") end):SetPoint("TOPLEFT", picksLabel, "BOTTOMLEFT", 272, -4)

local statLabel = Label(cardsPanel, "Add a stat bonus (stat id, percent; negative takes away)", "GameFontHighlightSmall")
statLabel:SetPoint("TOPLEFT", cardsPanel, "TOPLEFT", 0, -170)
local statBox = EditBox(cardsPanel, 60)
statBox:SetPoint("TOPLEFT", statLabel, "BOTTOMLEFT", 0, -4)
local percentBox = EditBox(cardsPanel, 60)
percentBox:SetPoint("LEFT", statBox, "RIGHT", 6, 0)
Button(cardsPanel, "Add", 70, function() CardCommand("stat " .. statBox:GetText() .. " " .. percentBox:GetText()) end):SetPoint("LEFT", percentBox, "RIGHT", 6, 0)
local statIds = Label(cardsPanel, "1 Str  2 Agi  3 Sta  4 Int  5 Spi  10 Health  11 Armor  12 Resist  20 Weapon dmg  21 Crit  30 Mana  31 Rage  32 Energy  40 XP  41 Gold  42 Lifesteal", "GameFontHighlightSmall")
statIds:SetPoint("TOPLEFT", statBox, "BOTTOMLEFT", 0, -6)
statIds:SetWidth(516)

local otherLabel = Label(cardsPanel, "Other", "GameFontHighlightSmall")
otherLabel:SetPoint("TOPLEFT", cardsPanel, "TOPLEFT", 0, -262)
Button(cardsPanel, "Show their cards", 140, function() CardCommand("info") end):SetPoint("TOPLEFT", otherLabel, "BOTTOMLEFT", 0, -4)
Button(cardsPanel, "Reset all their cards", 170, function()
    StaticPopupDialogs["WILDCARDS_RESET_CARDS"] = {
        text = "Reset every card " .. Who() .. " has? Their abilities and stat cards are removed, and every level becomes a pick again.",
        button1 = YES, button2 = NO,
        OnAccept = function() CardCommand("reset") end,
        timeout = 0, whileDead = 1, hideOnEscape = 1,
    }
    StaticPopup_Show("WILDCARDS_RESET_CARDS")
end):SetPoint("TOPLEFT", otherLabel, "BOTTOMLEFT", 146, -4)

-- ---------------------------------------------------------------------------
-- World (host only)
-- ---------------------------------------------------------------------------

local worldPanel = panels.World
local worldHint = Label(worldPanel, "", "GameFontHighlightSmall")
worldHint:SetPoint("TOPLEFT", worldPanel, "TOPLEFT", 0, 0)
worldHint:SetWidth(516)

local SETTINGS = {
    { key = "xprate", label = "Experience rate", values = { "1", "2", "3", "5", "10" }, suffix = "x" },
    { key = "cards", label = "Cards per offer", values = { "3", "4", "5", "6" }, suffix = "" },
    { key = "statevery", label = "Stat card offer every", values = { "3", "5", "10" }, suffix = " lvls" },
    { key = "curse", label = "Cursed stat cards", values = { "0", "10", "25", "50" }, suffix = "%" },
    { key = "friendly", label = "Friendly factions", values = { "1", "0" }, names = { "On", "Off" } },
}
local settingButtons = {}
for index, setting in ipairs(SETTINGS) do
    local label = Label(worldPanel, setting.label, "GameFontNormal")
    label:SetPoint("TOPLEFT", worldPanel, "TOPLEFT", 0, -30 - (index - 1) * 44)
    settingButtons[setting.key] = {}
    for position, value in ipairs(setting.values) do
        local key, chosen = setting.key, value
        local text = setting.names and setting.names[position] or (value .. setting.suffix)
        local button = Button(worldPanel, text, 70, function()
            Run("wc set " .. key .. " " .. chosen)
        end)
        button:SetPoint("TOPLEFT", label, "BOTTOMLEFT", (position - 1) * 76, -4)
        button.value = value
        tinsert(settingButtons[setting.key], button)
    end
end

function WC.GMRefreshSettings()
    local host = gm.role == "Host"
    worldHint:SetText(host and "Your world's settings. They change at once and are saved with your world."
        or "|cffff6060Only the host can change these.|r")
    for key, buttons in pairs(settingButtons) do
        for _, button in ipairs(buttons) do
            local current = gm.settings[key]
            if current and tonumber(current) == tonumber(button.value) then button:LockHighlight() else button:UnlockHighlight() end
            if host then button:Enable() else button:Disable() end
        end
    end
end

-- ---------------------------------------------------------------------------
-- Log
-- ---------------------------------------------------------------------------

local logPanel = panels.Log
local logHint = Label(logPanel, "GM actions that touched other players, newest first. Everyone in the world can read this.", "GameFontHighlightSmall")
logHint:SetPoint("TOPLEFT", logPanel, "TOPLEFT", 0, 0)
local logList = ScrollList(logPanel, -20, 18 * ROW_HEIGHT, 18, nil)

function WC.GMRefreshLog()
    local items = {}
    for index = getn(gm.log), 1, -1 do
        tinsert(items, gm.log[index])
    end
    logList.items = items
    logList:Refresh(function(item)
        return "|cff888888" .. item.when .. "|r |cff" .. (TAG_COLOR[item.role] or "ffd100") .. "[" .. item.role .. "] " .. item.actor
            .. "|r: ." .. item.command .. "  |cffaaaaaa(" .. item.target .. ")|r"
    end)
end

-- ---------------------------------------------------------------------------
-- Opening
-- ---------------------------------------------------------------------------

frame:SetScript("OnShow", function()
    if not IsStaff() then
        Note("The GM menu is for the host and co-hosts of this world.", 1, 0.3, 0.3)
        for _, panel in pairs(panels) do panel:Hide() end
        return
    end
    ShowTab(gm.tab or "Commands")
end)

function WC.ToggleGMMenu()
    if frame:IsShown() then frame:Hide() else frame:Show() end
end

-- Esc menu: a GM Menu button under the Lobby one, shown for the host and co-hosts.
local menuButton
if GameMenuFrame and GameMenuButtonWildCardsLobby then
    menuButton = CreateFrame("Button", "GameMenuButtonWildCardsGM", GameMenuFrame, "GameMenuButtonTemplate")
    menuButton:SetText("Wild Cards GM Menu")
    menuButton:SetPoint("TOP", GameMenuButtonWildCardsLobby, "BOTTOM", 0, -1)
    menuButton:SetScript("OnClick", function()
        HideUIPanel(GameMenuFrame)
        WC.ToggleGMMenu()
    end)
    menuButton:Hide()
end

local function ShowMenuButton()
    if not menuButton then return end
    if IsStaff() and not menuButton:IsShown() then
        menuButton:Show()
        GameMenuFrame:SetHeight(GameMenuFrame:GetHeight() + 22)
    elseif not IsStaff() and menuButton:IsShown() then
        menuButton:Hide()
        GameMenuFrame:SetHeight(GameMenuFrame:GetHeight() - 22)
    end
end

-- ---------------------------------------------------------------------------
-- Protocol
-- ---------------------------------------------------------------------------

WC.On("me", function(f)
    gm.security = tonumber(f[2]) or 0
    gm.role = f[3] or ""
    ShowMenuButton()
end)

WC.On("staff", function(f)
    if f[2] == "begin" then
        gm.incomingStaff = {}
    elseif f[2] == "end" and gm.incomingStaff then
        gm.staff = gm.incomingStaff
        gm.incomingStaff = nil
    end
end)
WC.On("staffer", function(f)
    if gm.incomingStaff and f[2] then gm.incomingStaff[f[2]] = f[3] end
end)

WC.On("cmds", function(f)
    if f[2] == "begin" then
        gm.incomingCommands = {}
    elseif f[2] == "end" and gm.incomingCommands then
        gm.commands = gm.incomingCommands
        gm.incomingCommands = nil
        table.sort(gm.commands, function(a, b) return a.name < b.name end)
        FilterCommands()
        Note(getn(gm.commands) .. " commands. Orange and red ones are the powerful ones.", 0.8, 0.8, 0.8)
    end
end)
WC.On("cmd", function(f)
    if gm.incomingCommands then
        tinsert(gm.incomingCommands, { name = f[2] or "", security = tonumber(f[3]) or 0, help = f[4] or "" })
    end
end)

WC.On("players", function(f)
    if f[2] == "begin" then
        gm.incomingPlayers = {}
    elseif f[2] == "end" and gm.incomingPlayers then
        gm.players = gm.incomingPlayers
        gm.incomingPlayers = nil
        table.sort(gm.players, function(a, b) return a.name < b.name end)
        WC.GMRefreshPlayers()
        cardsWho:SetText("Player: " .. Who())
    end
end)
WC.On("pl", function(f)
    if gm.incomingPlayers then
        tinsert(gm.incomingPlayers, { name = f[2], level = tonumber(f[3]) or 0, class = tonumber(f[4]) or 0, role = f[7] or "" })
    end
end)

WC.On("setting", function(f)
    gm.settings[f[2] or ""] = f[3]
end)
WC.On("settings", function(f)
    if f[2] == "end" then WC.GMRefreshSettings() end
end)

WC.On("gmlogs", function(f)
    if f[2] == "begin" then
        gm.incomingLog = {}
    elseif f[2] == "end" and gm.incomingLog then
        gm.log = gm.incomingLog
        gm.incomingLog = nil
        WC.GMRefreshLog()
    end
end)
WC.On("gmlog", function(f)
    local entry = { when = f[2] or "", actor = f[3] or "", role = f[4] or "GM", command = f[5] or "", target = f[6] or "" }
    if gm.incomingLog then
        tinsert(gm.incomingLog, entry)
    else
        tinsert(gm.log, entry)
        if getn(gm.log) > 100 then tremove(gm.log, 1) end
        if frame:IsShown() and gm.tab == "Log" then WC.GMRefreshLog() end
    end
end)
