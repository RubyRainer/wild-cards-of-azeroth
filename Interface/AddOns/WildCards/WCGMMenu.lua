-- Wild Cards of Azeroth: the host's GM tabs in the lobby window (/wc gm, or
-- the GM Menu button in the Esc menu), for the host and co-hosts.
--
--   Players   who's online; go to, summon, revive, level up, repair, kick
--   Commands  every GM command your account can use, searchable, with its
--             help; type the arguments and Run (or use your target's name)
--   Cards     give or take an ability card, deal picks, add stat cards, reset
--   World     the host's settings for this world (XP rate, cards per offer...)
--   Log       GM actions that touched other players (everyone can read it)
--
-- Also here: the [Host] / [Co-host] tags on chat lines and unit tooltips.

local UI = WC.UI
local window, tabs = WC.LobbyWindow, WC.LobbyTabs

local gm = {
    security = 0,
    role = "",
    staff = {},
    commands = {}, incomingCommands = nil,
    players = {}, incomingPlayers = nil,
    settings = {},
    log = {}, incomingLog = nil,
    selected = nil,
    selectedPlayer = nil,
}

local function Run(text)
    SendChatMessage("." .. text, "SAY")
end

local function IsStaff()
    return gm.security >= 3
end

local function Note(text, r, g, b) window:Status(text, r, g, b) end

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
-- Players
-- ---------------------------------------------------------------------------

local playersPage = tabs:Add("players", "Players", function() Run("wc gm players") end, IsStaff)

local playersHeading = UI.Heading(playersPage, "Online now", 290)
playersHeading:SetPoint("TOPLEFT", playersPage, "TOPLEFT", 2, -4)
local playerList = UI.List(playersPage, 300, 22, 16, function(item)
    gm.selectedPlayer = item.name
    WC.GMRefreshPlayers()
end)
playerList.frame:SetPoint("TOPLEFT", playersPage, "TOPLEFT", 0, -26)

local who = CreateFrame("Frame", nil, playersPage)
who:SetPoint("TOPLEFT", playersPage, "TOPLEFT", 316, -4)
who:SetPoint("BOTTOMRIGHT", playersPage, "BOTTOMRIGHT", 0, 0)
who.heading = UI.Heading(who, "Selected player", 280)
who.heading:SetPoint("TOPLEFT", who, "TOPLEFT", 0, 0)
who.name = who:CreateFontString(nil, "OVERLAY")
UI.Font(who.name, 20, true)
who.name:SetPoint("TOPLEFT", who.heading, "BOTTOMLEFT", 0, -14)
who.info = UI.Label(who, "Pick a player from the list.", "GameFontHighlight")
who.info:SetPoint("TOPLEFT", who.name, "BOTTOMLEFT", 0, -4)
who.classIcon = who:CreateTexture(nil, "ARTWORK")
who.classIcon:SetWidth(36)
who.classIcon:SetHeight(36)
who.classIcon:SetPoint("TOPRIGHT", who, "TOPRIGHT", -4, -20)

local PLAYER_ACTIONS = {
    { "Go to them", function(name) return "goname " .. name end },
    { "Summon here", function(name) return "namego " .. name end },
    { "Revive", function(name) return "revive " .. name end },
    { "Repair gear", function(name) return "repairitems " .. name end },
    { "Level +1", function(name) return "levelup " .. name .. " 1" end },
    { "Level +10", function(name) return "levelup " .. name .. " 10" end },
    { "Mute 10 min", function(name) return "mute " .. name .. " 10" end },
    { "Kick", function(name) return "kick " .. name end },
}
for index, action in ipairs(PLAYER_ACTIONS) do
    local build, label = action[2], action[1]
    local b = UI.Button(who, label, 134, function()
        if not gm.selectedPlayer then
            Note("Pick a player first.", 1, 0.3, 0.3)
            return
        end
        Run(build(gm.selectedPlayer))
        Note(label .. ": " .. gm.selectedPlayer, 0.3, 1, 0.3)
    end, 26)
    local column, row = mod(index - 1, 2), floor((index - 1) / 2)
    b:SetPoint("TOPLEFT", who, "TOPLEFT", column * 142, -96 - row * 32)
end
local refreshPlayers = UI.Button(who, "Refresh list", 134, function() Run("wc gm players") end, 24)
refreshPlayers:SetPoint("TOPLEFT", who, "TOPLEFT", 0, -236)
local cardsFor = UI.Button(who, "Their cards...", 134, function() tabs:Select("cards") end, 24)
cardsFor:SetPoint("LEFT", refreshPlayers, "RIGHT", 8, 0)

function WC.GMRefreshPlayers()
    playerList.items = gm.players
    playerList.selected = nil
    for _, item in ipairs(gm.players) do
        if item.name == gm.selectedPlayer then playerList.selected = item end
    end
    playerList:Refresh(function(row, item)
        local class = WC.PlayerClass(item.class)
        local role = item.role ~= "" and ("  |cff" .. (TAG_COLOR[item.role] or "ffd100") .. "[" .. item.role .. "]|r") or ""
        row.text:SetText("|cffffffff" .. item.name .. "|r  |cff" .. (class and class.hex or "aaaaaa") .. item.level .. " "
            .. (class and class.name or "") .. "|r" .. role)
    end)
    local selected = playerList.selected
    if selected then
        local class = WC.PlayerClass(selected.class)
        who.name:SetText(selected.name)
        who.name:SetTextColor(1, 0.86, 0.45)
        who.info:SetText("Level " .. selected.level .. " " .. (class and ("|cff" .. class.hex .. class.name .. "|r") or "")
            .. (selected.role ~= "" and ("   |cff" .. (TAG_COLOR[selected.role] or "ffd100") .. selected.role .. "|r") or ""))
        UI.ClassIcon(who.classIcon, selected.class)
    else
        who.name:SetText("")
        who.info:SetText("Pick a player from the list.")
        who.classIcon:Hide()
    end
end

-- ---------------------------------------------------------------------------
-- Commands
-- ---------------------------------------------------------------------------

local commandsPage = tabs:Add("commands", "Commands", function()
    if getn(gm.commands) == 0 then Run("wc gm list") end
end, IsStaff)

local search = UI.EditBox(commandsPage, 240)
search:SetPoint("TOPLEFT", commandsPage, "TOPLEFT", 0, 0)
local searchLabel = UI.Label(commandsPage, "Search commands", "GameFontDisableSmall")
searchLabel:SetPoint("LEFT", search, "RIGHT", 8, 0)

local QUICK = { "all", "tele", "modify", "learn", "character", "cheat", "npc", "lookup", "wc" }
for index, word in ipairs(QUICK) do
    local filter = word
    local quick = UI.Button(commandsPage, word, 62, function()
        search:SetText(filter == "all" and "" or (filter .. " "))
        search:ClearFocus()
    end, 20)
    quick:SetPoint("TOPLEFT", commandsPage, "TOPLEFT", (index - 1) * 66, -30)
end

local SECURITY_COLOR = { [0] = "ffffff", [1] = "a0ffa0", [2] = "a0ffa0", [3] = "ffd100", [4] = "ff9933", [5] = "ff6060", [6] = "ff4040" }

local selectedName, selectedHelp, argsBox
local commandList = UI.List(commandsPage, 596, 18, 12, function(item)
    gm.selected = item
    selectedName:SetText("." .. item.name)
    selectedHelp:SetText(item.help ~= "" and item.help or "No help text for this command.")
    argsBox:SetText("")
    WC.GMFilterCommands(true)
end)
commandList.frame:SetPoint("TOPLEFT", commandsPage, "TOPLEFT", 0, -58)

selectedName = commandsPage:CreateFontString(nil, "OVERLAY")
UI.Font(selectedName, 15, true)
selectedName:SetTextColor(1, 0.86, 0.45)
selectedName:SetPoint("TOPLEFT", commandList.frame, "BOTTOMLEFT", 2, -10)
selectedHelp = UI.Label(commandsPage, "Pick a command from the list.", "GameFontHighlightSmall")
selectedHelp:SetPoint("TOPLEFT", selectedName, "BOTTOMLEFT", 0, -4)
selectedHelp:SetWidth(590)
argsBox = UI.EditBox(commandsPage, 330)
argsBox:SetPoint("BOTTOMLEFT", commandsPage, "BOTTOMLEFT", 0, 4)
local useTarget = UI.Button(commandsPage, "Use target", 100, function()
    local name = UnitName("target")
    if name then
        local text = argsBox:GetText()
        argsBox:SetText((text ~= "" and (text .. " ") or "") .. name)
    end
end, 24)
useTarget:SetPoint("LEFT", argsBox, "RIGHT", 6, 0)
local runButton = UI.Button(commandsPage, "Run", 90, function()
    if not gm.selected then
        Note("Pick a command first.", 1, 0.3, 0.3)
        return
    end
    local args = argsBox:GetText()
    Run(gm.selected.name .. (args ~= "" and (" " .. args) or ""))
    Note("Ran ." .. gm.selected.name .. (args ~= "" and (" " .. args) or ""), 0.3, 1, 0.3)
end, 24)
runButton:SetPoint("LEFT", useTarget, "RIGHT", 6, 0)
argsBox:SetScript("OnEnterPressed", function() this:ClearFocus() runButton:Click() end)

function WC.GMFilterCommands(keepOffset)
    local filter = strlower(search:GetText() or "")
    local items = {}
    for _, command in ipairs(gm.commands) do
        if filter == "" or strfind(strlower(command.name), filter, 1, true) or strfind(strlower(command.help), filter, 1, true) then
            tinsert(items, command)
        end
    end
    commandList.items = items
    commandList.selected = gm.selected
    if not keepOffset then commandList.offset = 0 end
    commandList:Refresh(function(row, item)
        row.text:SetText("|cff" .. (SECURITY_COLOR[item.security] or "ffffff") .. "." .. item.name .. "|r   |cff8a8478" .. strsub(item.help, 1, 80) .. "|r")
    end)
end
search:SetScript("OnTextChanged", function() WC.GMFilterCommands() end)

-- ---------------------------------------------------------------------------
-- Cards
-- ---------------------------------------------------------------------------

local cardsPage = tabs:Add("cards", "Cards", function()
    Run("wc gm players")
    WC.GMRefreshCardsWho()
end, IsStaff)

local function Who()
    return gm.selectedPlayer or UnitName("player")
end

local function CardCommand(text)
    Run("wc @" .. Who() .. " " .. text)
end

local cardsWho = cardsPage:CreateFontString(nil, "OVERLAY")
UI.Font(cardsWho, 18, true)
cardsWho:SetTextColor(1, 0.86, 0.45)
cardsWho:SetPoint("TOPLEFT", cardsPage, "TOPLEFT", 2, -2)
local cardsHint = UI.Label(cardsPage, "Acts on the player picked in the Players tab (or yourself).", "GameFontDisableSmall")
cardsHint:SetPoint("TOPLEFT", cardsWho, "BOTTOMLEFT", 0, -2)
function WC.GMRefreshCardsWho()
    cardsWho:SetText("Cards for " .. Who())
end

local abilityHeading = UI.Heading(cardsPage, "Ability cards", 596)
abilityHeading:SetPoint("TOPLEFT", cardsPage, "TOPLEFT", 2, -50)
local abilityLabel = UI.Label(cardsPage, "Spell name (like Fireball) or spell id", "GameFontHighlightSmall")
abilityLabel:SetPoint("TOPLEFT", abilityHeading, "BOTTOMLEFT", 0, -10)
local abilityBox = UI.EditBox(cardsPage, 260)
abilityBox:SetPoint("TOPLEFT", abilityLabel, "BOTTOMLEFT", 0, -4)
UI.Button(cardsPage, "Give", 80, function() CardCommand("give " .. abilityBox:GetText()) end, 24):SetPoint("LEFT", abilityBox, "RIGHT", 6, 0)
UI.Button(cardsPage, "Take", 80, function() CardCommand("take " .. abilityBox:GetText()) end, 24):SetPoint("LEFT", abilityBox, "RIGHT", 92, 0)

local picksHeading = UI.Heading(cardsPage, "Deal card picks", 596)
picksHeading:SetPoint("TOPLEFT", cardsPage, "TOPLEFT", 2, -132)
local p1 = UI.Button(cardsPage, "+1 ability pick", 130, function() CardCommand("deal ability 1") end, 24)
p1:SetPoint("TOPLEFT", picksHeading, "BOTTOMLEFT", 0, -10)
local p2 = UI.Button(cardsPage, "+5 ability picks", 130, function() CardCommand("deal ability 5") end, 24)
p2:SetPoint("LEFT", p1, "RIGHT", 6, 0)
local p3 = UI.Button(cardsPage, "+1 stat pick", 120, function() CardCommand("deal stat 1") end, 24)
p3:SetPoint("LEFT", p2, "RIGHT", 6, 0)
local p4 = UI.Button(cardsPage, "+1 talent", 80, function() CardCommand("deal talent 1") end, 24)
p4:SetPoint("LEFT", p3, "RIGHT", 6, 0)
local p5 = UI.Button(cardsPage, "+1 ultimate", 94, function() CardCommand("deal ultimate 1") end, 24)
p5:SetPoint("LEFT", p4, "RIGHT", 6, 0)

local statHeading = UI.Heading(cardsPage, "Add a stat bonus", 596)
statHeading:SetPoint("TOPLEFT", cardsPage, "TOPLEFT", 2, -196)
local statBox = UI.EditBox(cardsPage, 60)
statBox:SetPoint("TOPLEFT", statHeading, "BOTTOMLEFT", 0, -10)
local percentBox = UI.EditBox(cardsPage, 60)
percentBox:SetPoint("LEFT", statBox, "RIGHT", 6, 0)
UI.Button(cardsPage, "Add", 80, function() CardCommand("stat " .. statBox:GetText() .. " " .. percentBox:GetText()) end, 24):SetPoint("LEFT", percentBox, "RIGHT", 6, 0)
local statHelp = UI.Label(cardsPage, "Stat id, then percent (negative takes away).", "GameFontDisableSmall")
statHelp:SetPoint("LEFT", percentBox, "RIGHT", 96, 0)
local statIds = UI.Label(cardsPage, "1 Str  2 Agi  3 Sta  4 Int  5 Spi  10 Health  11 Armor  12 Resist  13 Dodge  20 Weapon dmg  21 Crit  22 Spell crit  23 Hit  24 Spell dmg  25 Healing  26 Haste  27 Speed  28 Cooldowns  30 Mana  31 Rage  32 Energy  40 XP  41 Gold  42 Lifesteal", "GameFontHighlightSmall")
statIds:SetPoint("TOPLEFT", statBox, "BOTTOMLEFT", 0, -8)
statIds:SetWidth(596)

local otherHeading = UI.Heading(cardsPage, "Other", 596)
otherHeading:SetPoint("TOPLEFT", cardsPage, "TOPLEFT", 2, -294)
local showCards = UI.Button(cardsPage, "Show their cards", 160, function() CardCommand("info") end, 24)
showCards:SetPoint("TOPLEFT", otherHeading, "BOTTOMLEFT", 0, -10)
local resetCards = UI.Button(cardsPage, "Reset all their cards", 180, function()
    StaticPopupDialogs["WILDCARDS_RESET_CARDS"] = {
        text = "Reset every card " .. Who() .. " has? Their abilities and stat cards are removed, and every level becomes a pick again.",
        button1 = YES, button2 = NO,
        OnAccept = function() CardCommand("reset") end,
        timeout = 0, whileDead = 1, hideOnEscape = 1,
    }
    StaticPopup_Show("WILDCARDS_RESET_CARDS")
end, 24)
resetCards:SetPoint("LEFT", showCards, "RIGHT", 8, 0)

-- ---------------------------------------------------------------------------
-- World (host only)
-- ---------------------------------------------------------------------------

local worldPage = tabs:Add("world", "World", function() Run("wc settings") end, IsStaff)
local worldHint = UI.Label(worldPage, "", "GameFontHighlightSmall")
worldHint:SetPoint("TOPLEFT", worldPage, "TOPLEFT", 2, -2)
worldHint:SetWidth(596)

local SETTINGS = {
    { key = "xprate", label = "Experience rate", values = { "1", "2", "3", "5", "10" }, suffix = "x", column = 1 },
    { key = "cards", label = "Cards per offer", values = { "3", "4", "5", "6" }, suffix = "", column = 1 },
    { key = "statevery", label = "Stat card offer every", values = { "3", "5", "10" }, suffix = " lvls", column = 1 },
    { key = "curse", label = "Cursed stat cards", values = { "0", "10", "25", "50" }, suffix = "%", column = 1 },
    { key = "talents", label = "Talent cards (from level 10)", values = { "1", "0" }, names = { "On", "Off" }, column = 1 },
    { key = "hero", label = "Heroes: no classes (new characters)", values = { "1", "0" }, names = { "On", "Off" }, column = 1 },
    { key = "team", label = "Team cards when a party member levels", values = { "1", "0" }, names = { "On", "Off" }, column = 1 },
    { key = "friendly", label = "Friendly factions", values = { "1", "0" }, names = { "On", "Off" }, column = 2 },
    { key = "revive", label = "Death: friends can revive you", values = { "1", "0" }, names = { "On", "Off" }, column = 2 },
    { key = "scaling", label = "Dungeons scale to your group", values = { "1", "0" }, names = { "On", "Off" }, column = 2 },
    { key = "difficulty", label = "Dungeon difficulty", values = { "75", "100", "125", "150" }, suffix = "%", column = 2, width = 64 },
    { key = "guardians", label = "Card Guardians: 1 in", values = { "0", "50", "150", "400" }, names = { "Off", "50", "150", "400" }, column = 2, width = 64 },
    { key = "champions", label = "World boss every", values = { "0", "45", "90", "180" }, names = { "Off", "45m", "90m", "3h" }, column = 2, width = 64 },
    { key = "affixes", label = "Monster affixes: 1 in", values = { "0", "4", "8", "16" }, names = { "Off", "4", "8", "16" }, column = 2, width = 64 },
    { key = "partyxp", label = "Party XP per extra member", values = { "0", "10", "20" }, suffix = "%", column = 2, width = 64 },
}
WC.GMSettings = SETTINGS
local choices = {}
function WC.GMBuildSettings()
    local rows = { 0, 0 }
    for index, setting in ipairs(SETTINGS) do
        if not choices[setting.key] then
            local column = setting.column or 1
            rows[column] = rows[column] + 1
            local heading = UI.Heading(worldPage, setting.label, 290)
            heading:SetPoint("TOPLEFT", worldPage, "TOPLEFT", 2 + (column - 1) * 306, -26 - (rows[column] - 1) * 44)
            local names = {}
            for position, value in ipairs(setting.values) do
                names[position] = setting.names and setting.names[position] or (value .. (setting.suffix or ""))
            end
            local key = setting.key
            local choice = UI.Choice(worldPage, setting.values, names, setting.width or 66, function(value)
                Run("wc set " .. key .. " " .. value)
            end)
            choice:Anchor("TOPLEFT", heading, "BOTTOMLEFT", 0, -8)
            choices[setting.key] = choice
        end
    end
end
WC.GMBuildSettings()

local summonChampion = UI.Button(worldPage, "Summon a world boss here", 200, function() Run("wc champion") end, 24)
summonChampion:SetPoint("BOTTOMRIGHT", worldPage, "BOTTOMRIGHT", -2, 4)

function WC.GMRefreshSettings()
    local isHost = gm.role == "Host"
    worldHint:SetText(isHost and "Your world's settings. They change at once and are saved with your world."
        or "|cffff6060Only the host can change these.|r")
    for key, choice in pairs(choices) do
        choice:Set(gm.settings[key], isHost)
    end
end

-- ---------------------------------------------------------------------------
-- Log
-- ---------------------------------------------------------------------------

local logPage = tabs:Add("log", "GM Log", function() Run("wc gm log") end, IsStaff)
local logHint = UI.Label(logPage, "GM actions that touched other players, newest first. Everyone in the world can read this.", "GameFontHighlightSmall")
logHint:SetPoint("TOPLEFT", logPage, "TOPLEFT", 2, -2)
local logList = UI.List(logPage, 596, 20, 19, nil)
logList.frame:SetPoint("TOPLEFT", logPage, "TOPLEFT", 0, -20)

function WC.GMRefreshLog()
    local items = {}
    for index = getn(gm.log), 1, -1 do
        tinsert(items, gm.log[index])
    end
    logList.items = items
    logList:Refresh(function(row, item)
        row.text:SetText("|cff8a8478" .. item.when .. "|r  |cff" .. (TAG_COLOR[item.role] or "ffd100") .. "[" .. item.role .. "] " .. item.actor
            .. "|r  ." .. item.command .. "  |cffaaaaaa(" .. item.target .. ")|r")
    end)
end

-- ---------------------------------------------------------------------------
-- Opening
-- ---------------------------------------------------------------------------

function WC.ToggleGMMenu()
    if not IsStaff() then
        WC.Print("The GM menu is for the host and co-hosts of this world.")
        return
    end
    if window:IsShown() and tabs.selected and tabs.selected ~= "host" and tabs.selected ~= "join" then
        window:Hide()
    else
        WC.ShowLobby("players")
    end
end

-- Esc menu: a GM Menu button under the Lobby one, shown for the host and co-hosts.
local menuButton
if GameMenuFrame and GameMenuButtonWildCardsLobby then
    menuButton = CreateFrame("Button", "GameMenuButtonWildCardsGM", GameMenuFrame, "GameMenuButtonTemplate")
    menuButton:SetText("Wild Cards GM Menu")
    menuButton:SetPoint("TOP", GameMenuButtonWildCardsLobby, "BOTTOM", 0, -1)
    menuButton:SetScript("OnClick", function()
        HideUIPanel(GameMenuFrame)
        WC.ShowLobby("players")
    end)
    menuButton:Hide()
end

local function ShowMenuButton()
    tabs:Layout()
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
    WC.role = gm.role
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
        WC.GMFilterCommands()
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
        WC.GMRefreshCardsWho()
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
        if window:IsShown() and tabs.selected == "log" then WC.GMRefreshLog() end
    end
end)
