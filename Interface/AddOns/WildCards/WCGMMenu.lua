-- Wild Cards of Azeroth: the GM Menu, tabs in the lobby window (/wc gm, or
-- the GM Menu button in the Esc menu) for the host and co-hosts.
--
-- Everything is clicks: each tab is a column of actions, and an action opens a
-- panel of choices (who, where, what, how much) with a Do it button. The
-- panel shows the command it will run.
--
--   Players   go to, bring here, revive, heal, repair, level, speed, flying,
--             god mode, invisible, mute, kick
--   Teleport  send anyone to a city, zone, dungeon or raid; go to or bring a player
--   Items     gold, gear by slot/level/rarity, gear sets, mounts, bags, card packs
--   Cards     give or take ability cards (by class), deal picks, stat cards, reset
--   World     the host's world settings, weather, announcements, world boss,
--             affixes, spawning monsters, respawning
--   Advanced  every GM command your account can use, searchable (type its arguments)
--   GM Log    GM actions that touched other players
--
-- A co-host sees only the tabs the host gave them (the server checks it too).
-- Also here: the [Host] / [Co-host] tags on chat lines and unit tooltips.

local UI = WC.UI
local window, tabs = WC.LobbyWindow, WC.LobbyTabs

local LEFT_W = 172          -- the column of action buttons
local PANEL_X = 186         -- the chosen action's panel
local PANEL_W = 528
local COL_W = 260           -- the panel's two columns
local COL2_X = 268

local gm = {
    security = 0,
    role = "",
    allowed = "*",
    staff = {},
    commands = {}, incomingCommands = nil,
    players = {}, incomingPlayers = nil,
    settings = {},
    log = {}, incomingLog = nil,
    items = {}, incomingItems = nil,
    npcs = {}, incomingNpcs = nil,
    book = {}, incomingBook = nil,
    selected = nil,
}

local function Run(text)
    SendChatMessage("." .. text, "SAY")
end

local function IsStaff()
    return gm.security >= 3
end

-- The host has every tab; a co-host the ones the host ticked.
local function MayUse(tab)
    if not IsStaff() then return false end
    if gm.role == "Host" or not gm.allowed or gm.allowed == "*" then return true end
    return strfind("," .. gm.allowed .. ",", "," .. tab .. ",", 1, true) ~= nil
end

local function Note(text, r, g, b) window:Status(text, r or 0.8, g or 0.8, b or 0.8) end
local function Good(text) Note(text, 0.3, 1, 0.3) end
local function Bad(text) Note(text, 1, 0.35, 0.3) end

local function Confirm(text, onYes)
    StaticPopupDialogs["WILDCARDS_GM_CONFIRM"] = {
        text = text, button1 = YES, button2 = NO, OnAccept = onYes,
        timeout = 0, whileDead = 1, hideOnEscape = 1,
    }
    StaticPopup_Show("WILDCARDS_GM_CONFIRM")
end

local function Me() return UnitName("player") end

local function LevelOf(name)
    if not name then return nil end
    if name == Me() then return UnitLevel("player") end
    for _, player in ipairs(gm.players) do
        if player.name == name then return player.level end
    end
    if UnitName("target") == name then return UnitLevel("target") end
    return nil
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
-- Pieces for the action panels
-- ---------------------------------------------------------------------------

local function UpdatePreview(page)
    local action = page.selected
    if not action or not action.command then
        page.preview:SetText("")
        return
    end
    local command, problem = action.command(action)
    if command then
        page.preview:SetText("|cff8a8478Runs|r  |cffd9cdb9." .. command .. "|r")
    else
        page.preview:SetText("|cff8a8478" .. (problem or "") .. "|r")
    end
end

local function Changed(action)
    if action.page and action.page.selected == action then UpdatePreview(action.page) end
end

-- A row (or grid) of buttons; the chosen one stays lit.
local function Picker(parent, values, names, width, perRow, onPick)
    local picker = { buttons = {}, value = nil, width = width, perRow = perRow or getn(values) }
    for index = 1, getn(values) do
        local button = UI.Button(parent, names and names[index] or tostring(values[index]), width, nil, 22)
        button.value = values[index]
        button:SetScript("OnClick", function()
            PlaySound("igMainMenuOptionCheckBoxOn")
            picker:Set(this.value)
            if onPick then onPick(this.value) end
        end)
        tinsert(picker.buttons, button)
    end
    function picker:Set(value)
        self.value = value
        for _, button in ipairs(self.buttons) do
            if value ~= nil and tostring(button.value) == tostring(value) then button:LockHighlight() else button:UnlockHighlight() end
        end
    end
    function picker:Anchor(relative, x, y)
        for index, button in ipairs(self.buttons) do
            local column, row = mod(index - 1, self.perRow), floor((index - 1) / self.perRow)
            button:ClearAllPoints()
            button:SetPoint("TOPLEFT", relative, "TOPLEFT", x + column * (self.width + 4), y - row * 26)
        end
        return floor((getn(self.buttons) - 1) / self.perRow) + 1
    end
    return picker
end

-- Fields stack down the panel's two columns.
local function Layout(frame)
    return { frame = frame, y = { 0, 0 }, x = { 0, COL2_X } }
end

local function Head(L, col, text)
    local heading = UI.Heading(L.frame, text, COL_W - 8)
    heading:SetPoint("TOPLEFT", L.frame, "TOPLEFT", L.x[col], L.y[col])
    L.y[col] = L.y[col] - 22
    return heading
end

local whoPickers = {}

local function PaintPlayer(row, item)
    local class = WC.PlayerClass(item.class)
    row.text:SetText("|cffffffff" .. item.name .. "|r  |cff" .. (class and class.hex or "aaaaaa") .. item.level .. " "
        .. (class and class.name or "") .. "|r" .. (item.role ~= "" and ("  |cff" .. (TAG_COLOR[item.role] or "ffd100") .. "[" .. item.role .. "]|r") or ""))
end

-- Who: you, your target, or anyone online. others: not yourself.
local function AddWho(L, col, action, others, rows)
    local who = { value = nil, others = others }
    Head(L, col, others and "Which player" or "Who")
    local x = L.x[col]
    if not others then
        local me = UI.Button(L.frame, "Me", 64, function() who:Set(Me()) end, 22)
        me:SetPoint("TOPLEFT", L.frame, "TOPLEFT", x, L.y[col])
        x = x + 68
    end
    local target = UI.Button(L.frame, "My target", 90, function()
        if UnitExists("target") and UnitIsPlayer("target") then
            who:Set(UnitName("target"))
        else
            Bad("Target a player first.")
        end
    end, 22)
    target:SetPoint("TOPLEFT", L.frame, "TOPLEFT", x, L.y[col])
    local refresh = UI.Button(L.frame, "Refresh", 70, function() Run("wc gm players") end, 22)
    refresh:SetPoint("LEFT", target, "RIGHT", 4, 0)
    L.y[col] = L.y[col] - 28
    who.list = UI.List(L.frame, COL_W - 8, 18, rows or 6, function(item) who:Set(item.name) end)
    who.list.frame:SetPoint("TOPLEFT", L.frame, "TOPLEFT", L.x[col], L.y[col])
    L.y[col] = L.y[col] - ((rows or 6) * 18 + 16)

    function who:Refresh()
        local items = {}
        for _, player in ipairs(gm.players) do
            if not (self.others and player.name == Me()) then tinsert(items, player) end
        end
        self.list.items = items
        self.list.selected = nil
        for _, item in ipairs(items) do
            if item.name == self.value then self.list.selected = item end
        end
        self.list:Refresh(PaintPlayer)
    end
    function who:Set(name)
        self.value = name
        self:Refresh()
        if action.onWho then action.onWho(action, name) end
        Changed(action)
    end
    action.who = who
    tinsert(whoPickers, who)
    if not others then who.value = Me() end
    who:Refresh()
    return who
end

local function AddPicker(L, col, action, key, heading, values, names, width, perRow, default, onPick)
    if heading then Head(L, col, heading) end
    local picker = Picker(L.frame, values, names, width, perRow, function(value)
        if onPick then onPick(action, value) end
        Changed(action)
    end)
    local rows = picker:Anchor(L.frame, L.x[col], L.y[col])
    L.y[col] = L.y[col] - rows * 26 - 6
    if default ~= nil then picker:Set(default) end
    action[key] = picker
    return picker
end

local function AddList(L, col, action, key, heading, rows, paint)
    if heading then Head(L, col, heading) end
    local list
    list = UI.List(L.frame, COL_W - 8, 18, rows, function(item)
        list.selected = item
        list:Refresh()
        Changed(action)
    end)
    list.frame:SetPoint("TOPLEFT", L.frame, "TOPLEFT", L.x[col], L.y[col])
    list.paint = paint
    L.y[col] = L.y[col] - (rows * 18 + 16)
    action[key] = list
    return list
end

local function AddText(L, col, text, height)
    local label = UI.Label(L.frame, text, "GameFontHighlightSmall")
    label:SetPoint("TOPLEFT", L.frame, "TOPLEFT", L.x[col], L.y[col])
    label:SetWidth(COL_W - 8)
    L.y[col] = L.y[col] - (height or 30)
    return label
end

local function SelectAction(page, action)
    if page.selected and page.selected.frame then page.selected.frame:Hide() end
    for _, other in ipairs(page.actions) do
        if other == action then other.button:LockHighlight() else other.button:UnlockHighlight() end
    end
    if not action.frame then
        action.frame = CreateFrame("Frame", nil, page.panel)
        action.frame:SetPoint("TOPLEFT", page.panel, "TOPLEFT", 0, -58)
        action.frame:SetPoint("BOTTOMRIGHT", page.panel, "BOTTOMRIGHT", 0, 36)
        if action.build then action.build(action.frame, action) end
    end
    action.frame:Show()
    page.selected = action
    page.title:SetText(action.label)
    page.help:SetText(action.help or "")
    if action.command then page.run:Show() else page.run:Hide() end
    page.run:SetText(action.runLabel or "Do it")
    if action.onSelect then action.onSelect(action) end
    UpdatePreview(page)
end

local function DoAction(page)
    local action = page.selected
    if not action or not action.command then return end
    local command, problem = action.command(action)
    if not command then
        Bad(problem or "Pick the options first.")
        return
    end
    local function Go()
        Run(command)
        Good(action.done and action.done(action) or ("Done: ." .. command))
    end
    local question = action.confirm and action.confirm(action)
    if question then Confirm(question, Go) else Go() end
end

local pages = {}

local function ActionPage(key, label, onShow)
    local page
    page = tabs:Add(key, label, function()
        Run("wc gm players")
        if onShow then onShow(page) end
        if not page.selected and page.actions[1] then SelectAction(page, page.actions[1]) end
    end, function() return MayUse(key) end)
    page.actions = {}
    page.panel = CreateFrame("Frame", nil, page)
    page.panel:SetPoint("TOPLEFT", page, "TOPLEFT", PANEL_X, 0)
    page.panel:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
    local line = page:CreateTexture(nil, "ARTWORK")
    line:SetTexture(UI.WHITE)
    line:SetVertexColor(0.55, 0.42, 0.22, 0.6)
    line:SetWidth(1)
    line:SetPoint("TOPLEFT", page, "TOPLEFT", PANEL_X - 8, 0)
    line:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", PANEL_X - 8, 0)
    page.title = page.panel:CreateFontString(nil, "OVERLAY")
    UI.Font(page.title, 18, true)
    page.title:SetTextColor(1, 0.86, 0.45)
    page.title:SetPoint("TOPLEFT", page.panel, "TOPLEFT", 0, -2)
    page.help = UI.Label(page.panel, "", "GameFontHighlightSmall")
    page.help:SetPoint("TOPLEFT", page.title, "BOTTOMLEFT", 0, -6)
    page.help:SetWidth(PANEL_W)
    page.run = UI.Button(page.panel, "Do it", 150, nil, 28)
    page.run:SetPoint("BOTTOMLEFT", page.panel, "BOTTOMLEFT", 0, 2)
    page.run:SetScript("OnClick", function()
        PlaySound("igMainMenuOptionCheckBoxOn")
        DoAction(page)
    end)
    page.preview = UI.Label(page.panel, "", "GameFontHighlightSmall")
    page.preview:SetPoint("LEFT", page.run, "RIGHT", 12, 0)
    page.preview:SetWidth(PANEL_W - 166)
    pages[key] = page
    return page
end

local function AddAction(page, action)
    local index = getn(page.actions) + 1
    action.page = page
    action.button = UI.Button(page, action.label, LEFT_W, nil, 26)
    action.button:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -(index - 1) * 30)
    action.button:SetScript("OnClick", function()
        PlaySound("igMainMenuOptionCheckBoxOn")
        SelectAction(page, action)
    end)
    tinsert(page.actions, action)
    return action
end

-- "Pick a player." until one is chosen.
local function Who(action)
    return action.who and action.who.value
end

local function NeedWho(action)
    if not Who(action) then return nil, "Pick a player." end
    return Who(action)
end

-- ---------------------------------------------------------------------------
-- Players
-- ---------------------------------------------------------------------------

local playersPage = ActionPage("players", "Players")

local function SimplePlayerAction(label, help, others, build)
    AddAction(playersPage, {
        label = label, help = help,
        build = function(frame, action) AddWho(Layout(frame), 1, action, others, 9) end,
        command = function(action)
            local name, problem = NeedWho(action)
            if not name then return nil, problem end
            return build(name)
        end,
    })
end

SimplePlayerAction("Go to them", "Teleport yourself to a player.", true, function(name) return "goname " .. name end)
SimplePlayerAction("Bring them here", "Teleport a player to you.", true, function(name) return "namego " .. name end)
SimplePlayerAction("Revive", "Bring a dead player back to life where their body is.", false, function(name) return "revive " .. name end)
SimplePlayerAction("Heal fully", "Full health and mana for a player.", false, function(name) return "wc @" .. name .. " heal" end)
SimplePlayerAction("Repair gear", "Repairs everything a player wears and carries, for free.", false, function(name) return "repairitems " .. name end)

AddAction(playersPage, {
    label = "Set level",
    help = "Raise (or lower) a player's level. Each level up deals their card picks as usual.",
    build = function(frame, action)
        local L = Layout(frame)
        AddWho(L, 1, action, false, 9)
        AddPicker(L, 2, action, "level", "Level", { "+1", "+5", "+10", "10", "20", "30", "40", "50", "60" },
            { "+1", "+5", "+10", "10", "20", "30", "40", "50", "60" }, 60, 3, "+1")
        action.note = AddText(L, 2, "", 40)
    end,
    onWho = function(action, name)
        local level = LevelOf(name)
        action.note:SetText(level and ("They're level " .. level .. ".") or "")
    end,
    onSelect = function(action) action.onWho(action, Who(action)) end,
    command = function(action)
        local name, problem = NeedWho(action)
        if not name then return nil, problem end
        local value = action.level.value or "+1"
        local delta
        if strsub(value, 1, 1) == "+" then
            delta = tonumber(strsub(value, 2))
        else
            local level = LevelOf(name)
            if not level then return nil, "Their level isn't known: click Refresh." end
            delta = tonumber(value) - level
            if delta == 0 then return nil, name .. " is level " .. level .. " already." end
        end
        return "levelup " .. name .. " " .. delta
    end,
    confirm = function(action)
        local value = action.level.value or "+1"
        local level = LevelOf(Who(action))
        if strsub(value, 1, 1) ~= "+" and level and tonumber(value) < level then
            return "Lower " .. Who(action) .. " from level " .. level .. " to " .. value .. "?"
        end
    end,
})

AddAction(playersPage, {
    label = "Run speed",
    help = "How fast a player runs and swims, until they log out.",
    build = function(frame, action)
        local L = Layout(frame)
        AddWho(L, 1, action, false, 9)
        AddPicker(L, 2, action, "speed", "Speed", { "1", "1.5", "2", "3", "5" }, { "Normal", "1.5x", "2x", "3x", "5x" }, 60, 3, "2")
    end,
    command = function(action)
        local name, problem = NeedWho(action)
        if not name then return nil, problem end
        return "wc @" .. name .. " speed " .. (action.speed.value or "1")
    end,
})

AddAction(playersPage, {
    label = "Flying",
    help = "Let a player fly: jump to go up. Off again with Off.",
    build = function(frame, action)
        local L = Layout(frame)
        AddWho(L, 1, action, false, 9)
        AddPicker(L, 2, action, "on", "Flying", { "on", "off" }, { "On", "Off" }, 70, 2, "on")
    end,
    command = function(action)
        local name, problem = NeedWho(action)
        if not name then return nil, problem end
        return "wc @" .. name .. " fly " .. (action.on.value or "on")
    end,
})

AddAction(playersPage, {
    label = "Can't die (god mode)",
    help = "A player takes no damage while it's on.",
    build = function(frame, action)
        local L = Layout(frame)
        AddWho(L, 1, action, false, 9)
        AddPicker(L, 2, action, "on", "God mode", { "on", "off" }, { "On", "Off" }, 70, 2, "on")
    end,
    command = function(action)
        local name, problem = NeedWho(action)
        if not name then return nil, problem end
        return "cheat god " .. (action.on.value or "on") .. " " .. name
    end,
})

AddAction(playersPage, {
    label = "Invisible",
    help = "Hide yourself from other players (monsters still see you).",
    build = function(frame, action)
        local L = Layout(frame)
        AddPicker(L, 1, action, "on", "Invisible", { "on", "off" }, { "On", "Off" }, 70, 2, "on")
    end,
    command = function(action)
        return "gm visible " .. ((action.on.value or "on") == "on" and "off" or "on")
    end,
})

AddAction(playersPage, {
    label = "Mute",
    help = "Stop a player from chatting for a while, or let them talk again.",
    build = function(frame, action)
        local L = Layout(frame)
        AddWho(L, 1, action, true, 9)
        AddPicker(L, 2, action, "minutes", "For", { "5", "15", "60", "1440", "0" }, { "5 min", "15 min", "1 hour", "1 day", "Unmute" }, 70, 3, "15")
    end,
    command = function(action)
        local name, problem = NeedWho(action)
        if not name then return nil, problem end
        if action.minutes.value == "0" then return "unmute " .. name end
        return "mute " .. name .. " " .. (action.minutes.value or "15")
    end,
})

AddAction(playersPage, {
    label = "Kick",
    help = "Disconnect a player. They can come back. (Bans are on the Host tab, or your server's admin page.)",
    build = function(frame, action) AddWho(Layout(frame), 1, action, true, 9) end,
    command = function(action)
        local name, problem = NeedWho(action)
        if not name then return nil, problem end
        return "kick " .. name
    end,
    confirm = function(action) return "Kick " .. Who(action) .. "?" end,
})

-- ---------------------------------------------------------------------------
-- Teleport
-- ---------------------------------------------------------------------------

-- { shown name, the server's teleport name }
local PLACES = {
    cities = {
        { "Stormwind", "Stormwind" }, { "Ironforge", "Ironforge" }, { "Darnassus", "Darnassus" },
        { "Orgrimmar", "Orgrimmar" }, { "Undercity", "Undercity" }, { "Thunder Bluff", "ThunderBluff" },
        { "Booty Bay", "BootyBay" }, { "Gadgetzan", "Gadgetzan" }, { "Ratchet", "Ratchet" }, { "Everlook", "Everlook" },
        { "Theramore", "Theramore" }, { "Menethil Harbor", "MenethilHarbor" }, { "Southshore", "Southshore" },
        { "Tarren Mill", "TarrenMill" }, { "Goldshire", "Goldshire" }, { "Kharanos", "Kharanos" }, { "Brill", "Brill" },
        { "Razor Hill", "RazorHill" }, { "The Crossroads", "TheCrossroads" }, { "Bloodhoof Village", "BloodhoofVillage" },
        { "Dolanaar", "Dolanaar" }, { "Auberdine", "Auberdine" }, { "Astranaar", "Astranaar" }, { "Sentinel Hill", "SentinelHill" },
        { "Lakeshire", "Lakeshire" }, { "Darkshire", "Darkshire" }, { "Thelsamar", "Thelsamar" }, { "Stonard", "Stonard" },
        { "Kargath", "Kargath" }, { "Hammerfall", "Hammerfall" }, { "Aerie Peak", "AeriePeak" },
        { "Light's Hope Chapel", "LightsHopeChapel" }, { "Cenarion Hold", "CenarionHold" }, { "Nighthaven", "Nighthaven" },
        { "Feathermoon Stronghold", "FeathermoonStronghold" }, { "Camp Mojache", "CampMojache" },
        { "Freewind Post", "FreewindPost" }, { "Marshal's Refuge", "MarshalsRefuge" }, { "Gurubashi Arena", "GurubashiArena" },
    },
    east = {
        { "Elwynn Forest", "ElwynnForest" }, { "Dun Morogh", "DunMorogh" }, { "Tirisfal Glades", "TirisfalGlades" },
        { "Westfall", "Westfall" }, { "Loch Modan", "LochModan" }, { "Silverpine Forest", "SilverpineForest" },
        { "Redridge Mountains", "RedridgeMountains" }, { "Duskwood", "Duskwood" }, { "Wetlands", "Wetlands" },
        { "Hillsbrad Foothills", "HillsbradFoothills" }, { "Alterac Mountains", "AlteracMountains" },
        { "Arathi Highlands", "ArathiHighlands" }, { "Stranglethorn Vale", "StranglethornVale" }, { "Badlands", "Badlands" },
        { "Swamp of Sorrows", "SwampOfSorrows" }, { "The Hinterlands", "TheHinterlands" }, { "Searing Gorge", "SearingGorge" },
        { "Blasted Lands", "BlastedLands" }, { "Burning Steppes", "BurningSteppes" }, { "Deadwind Pass", "DeadwindPass" },
        { "Western Plaguelands", "WesternPlaguelands" }, { "Eastern Plaguelands", "EasternPlaguelands" },
    },
    kalimdor = {
        { "Durotar", "Durotar" }, { "Mulgore", "Mulgore" }, { "Teldrassil", "Teldrassil" }, { "Darkshore", "Darkshore" },
        { "The Barrens", "TheBarrens" }, { "Stonetalon Mountains", "StonetalonMountains" }, { "Ashenvale", "Ashenvale" },
        { "Thousand Needles", "ThousandNeedles" }, { "Desolace", "Desolace" }, { "Dustwallow Marsh", "DustwallowMarsh" },
        { "Feralas", "Feralas" }, { "Tanaris", "Tanaris" }, { "Azshara", "Azshara" }, { "Felwood", "Felwood" },
        { "Un'Goro Crater", "UnGoroCrater" }, { "Moonglade", "Moonglade" }, { "Winterspring", "Winterspring" },
        { "Silithus", "Silithus" },
    },
    dungeons = {
        { "Ragefire Chasm (13)", "rfc" }, { "Wailing Caverns (17)", "wc" }, { "The Deadmines (17)", "deadmines" },
        { "Shadowfang Keep (22)", "sfk" }, { "Blackfathom Deeps (24)", "bfd" }, { "The Stockade (24)", "StormwindStockade" },
        { "Gnomeregan (29)", "gnome" }, { "Razorfen Kraul (29)", "rfk" }, { "SM Graveyard (32)", "smgy" },
        { "SM Library (35)", "smlib" }, { "SM Armory (38)", "smarmory" }, { "SM Cathedral (40)", "smcath" },
        { "Razorfen Downs (37)", "rfd" }, { "Uldaman (42)", "ulda" }, { "Zul'Farrak (44)", "ZulFarrak" },
        { "Maraudon (46)", "maraorange" }, { "Sunken Temple (50)", "st" }, { "Blackrock Depths (52)", "brd" },
        { "Lower Blackrock Spire (55)", "lbrs" }, { "Upper Blackrock Spire (58)", "ubrs" }, { "Dire Maul East (56)", "dmeast" },
        { "Dire Maul West (58)", "dmwest" }, { "Dire Maul North (58)", "dmnorth" }, { "Scholomance (58)", "scholo_kirtonos" },
        { "Stratholme (58)", "strat" },
    },
    raids = {
        { "Molten Core", "mc" }, { "Onyxia's Lair", "onyxia" }, { "Zul'Gurub", "zg" }, { "Blackwing Lair", "bwl" },
        { "Ruins of Ahn'Qiraj", "aq20" }, { "Temple of Ahn'Qiraj", "aq40" }, { "Naxxramas", "nax" },
    },
}

local teleportPage = ActionPage("teleport", "Teleport")

local function ShowPlaces(action, region)
    local items = {}
    for _, place in ipairs(PLACES[region] or {}) do
        tinsert(items, { name = place[1], tele = place[2] })
    end
    action.place.items = items
    action.place.selected = nil
    action.place.offset = 0
    action.place:Refresh()
end

AddAction(teleportPage, {
    label = "Send to a place",
    help = "Send yourself or anyone to a city, zone, dungeon or raid.",
    build = function(frame, action)
        local L = Layout(frame)
        AddWho(L, 1, action, false, 9)
        AddPicker(L, 2, action, "region", "Where", { "cities", "east", "kalimdor", "dungeons", "raids" },
            { "Cities & towns", "Eastern Kingdoms", "Kalimdor", "Dungeons", "Raids" }, 124, 2, "cities",
            function(a, region) ShowPlaces(a, region) end)
        AddList(L, 2, action, "place", nil, 11, function(row, item) row.text:SetText("|cffffffff" .. item.name .. "|r") end)
        ShowPlaces(action, "cities")
    end,
    command = function(action)
        local name, problem = NeedWho(action)
        if not name then return nil, problem end
        local place = action.place.selected
        if not place then return nil, "Pick a place." end
        if name == Me() then return "tele " .. place.tele end
        return "tele name " .. name .. " " .. place.tele
    end,
})

AddAction(teleportPage, {
    label = "Go to a player",
    help = "Teleport yourself to a player.",
    build = function(frame, action) AddWho(Layout(frame), 1, action, true, 9) end,
    command = function(action)
        local name, problem = NeedWho(action)
        if not name then return nil, problem end
        return "goname " .. name
    end,
})

AddAction(teleportPage, {
    label = "Bring a player here",
    help = "Teleport a player to you.",
    build = function(frame, action) AddWho(Layout(frame), 1, action, true, 9) end,
    command = function(action)
        local name, problem = NeedWho(action)
        if not name then return nil, problem end
        return "namego " .. name
    end,
})

AddAction(teleportPage, {
    label = "Undo a teleport",
    help = "Send a player back to where they were before their last teleport.",
    build = function(frame, action) AddWho(Layout(frame), 1, action, false, 9) end,
    command = function(action)
        local name, problem = NeedWho(action)
        if not name then return nil, problem end
        return "recall " .. name
    end,
})

-- ---------------------------------------------------------------------------
-- Items
-- ---------------------------------------------------------------------------

local QUALITY_HEX = { [2] = "1eff00", [3] = "0070dd", [4] = "a335ee" }
local BANDS = { "1", "11", "21", "31", "41", "51" }
local BAND_NAMES = { "1-10", "11-20", "21-30", "31-40", "41-50", "51-60" }

local function BandFor(level)
    level = tonumber(level) or 1
    return tostring(floor((max(1, min(60, level)) - 1) / 10) * 10 + 1)
end

local itemsPage = ActionPage("items", "Items")
local gearAction

AddAction(itemsPage, {
    label = "Give gold",
    help = "Gold straight into a player's bags.",
    build = function(frame, action)
        local L = Layout(frame)
        AddWho(L, 1, action, false, 9)
        AddPicker(L, 2, action, "gold", "How much", { "1", "10", "50", "100", "500", "1000" },
            { "1g", "10g", "50g", "100g", "500g", "1000g" }, 60, 3, "10")
    end,
    command = function(action)
        local name, problem = NeedWho(action)
        if not name then return nil, problem end
        return "wc @" .. name .. " gold " .. (action.gold.value or "10")
    end,
})

local function SearchGear(action)
    if action.slot.value and action.band.value and action.quality.value then
        local low = tonumber(action.band.value)
        action.list.items = {}
        action.list.selected = nil
        action.list:Refresh()
        action.searching = true
        Run("wc gm items " .. action.slot.value .. " " .. low .. " " .. (low + 9) .. " " .. action.quality.value)
    end
end

gearAction = AddAction(itemsPage, {
    label = "Give gear",
    help = "Pick a slot, a level and a rarity, then a piece from the list. Heroes can wear any armor and use any weapon.",
    build = function(frame, action)
        local L = Layout(frame)
        AddWho(L, 1, action, false, 5)
        AddList(L, 1, action, "list", "Pieces", 8, function(row, item)
            row.text:SetText("|cff" .. (QUALITY_HEX[item.quality] or "ffffff") .. item.name .. "|r  |cff8a8478level " .. item.level .. "|r")
        end)
        AddPicker(L, 2, action, "slot", "Slot",
            { "head", "neck", "shoulder", "back", "chest", "wrist", "hands", "waist", "legs", "feet", "finger", "trinket", "onehand", "offhand", "twohand", "ranged" },
            { "Head", "Neck", "Shoulder", "Back", "Chest", "Wrist", "Hands", "Waist", "Legs", "Feet", "Ring", "Trinket", "1-hand", "Off hand", "2-hand", "Ranged" },
            61, 4, "chest", function(a) SearchGear(a) end)
        AddPicker(L, 2, action, "band", "Level", BANDS, BAND_NAMES, 39, 6, BandFor(UnitLevel("player")), function(a) SearchGear(a) end)
        AddPicker(L, 2, action, "quality", "Rarity", { "2", "3", "4" }, { "Green", "Blue", "Epic" }, 60, 3, "2", function(a) SearchGear(a) end)
    end,
    onWho = function(action, name)
        local level = LevelOf(name)
        if level and action.band then
            action.band:Set(BandFor(level))
            SearchGear(action)
        end
    end,
    onSelect = function(action) if getn(action.list.items) == 0 then SearchGear(action) end end,
    command = function(action)
        local name, problem = NeedWho(action)
        if not name then return nil, problem end
        local item = action.list.selected
        if not item then return nil, "Pick a piece from the list." end
        return "wc @" .. name .. " item " .. item.entry
    end,
})

AddAction(itemsPage, {
    label = "Gear set for their level",
    help = "A whole set (every slot, a two-handed weapon and a ranged one) for the player's level. What doesn't fit in their bags comes by mail.",
    build = function(frame, action)
        local L = Layout(frame)
        AddWho(L, 1, action, false, 9)
        AddPicker(L, 2, action, "quality", "Rarity", { "2", "3", "4" }, { "Green", "Blue", "Epic" }, 60, 3, "2")
    end,
    command = function(action)
        local name, problem = NeedWho(action)
        if not name then return nil, problem end
        return "wc @" .. name .. " gear " .. (action.quality.value or "2")
    end,
})

AddAction(itemsPage, {
    label = "Give a mount",
    help = "A mount their race can ride, and the riding skill for it. Normal mounts work from level 40, swift ones from 60.",
    build = function(frame, action)
        local L = Layout(frame)
        AddWho(L, 1, action, false, 9)
        AddPicker(L, 2, action, "kind", "Mount", { "40", "60" }, { "Normal", "Swift" }, 80, 2, "40")
    end,
    command = function(action)
        local name, problem = NeedWho(action)
        if not name then return nil, problem end
        return "wc @" .. name .. " mount " .. (action.kind.value or "40")
    end,
})

AddAction(itemsPage, {
    label = "Give bags",
    help = "Bags for a player.",
    build = function(frame, action)
        local L = Layout(frame)
        AddWho(L, 1, action, false, 9)
        AddPicker(L, 2, action, "bag", "Size", { "4245", "10050", "14046", "14155" }, { "10 slots", "12 slots", "14 slots", "16 slots" }, 80, 2, "14155")
        AddPicker(L, 2, action, "count", "How many", { "1", "4" }, { "1", "4" }, 60, 2, "4")
    end,
    command = function(action)
        local name, problem = NeedWho(action)
        if not name then return nil, problem end
        return "wc @" .. name .. " item " .. (action.bag.value or "14155") .. " " .. (action.count.value or "1")
    end,
})

AddAction(itemsPage, {
    label = "Give card packs",
    help = "Wild Card Packs hold gear for the opener's level; Sealed Card Packs deal ability cards.",
    build = function(frame, action)
        local L = Layout(frame)
        AddWho(L, 1, action, false, 9)
        AddPicker(L, 2, action, "pack", "Pack", { "990300", "990310", "990311", "990312" },
            { "Wild Card Pack", "Common Sealed", "Rare Sealed", "Epic Sealed" }, 124, 2, "990300")
        AddPicker(L, 2, action, "count", "How many", { "1", "3", "5" }, { "1", "3", "5" }, 60, 3, "1")
    end,
    command = function(action)
        local name, problem = NeedWho(action)
        if not name then return nil, problem end
        return "wc @" .. name .. " item " .. (action.pack.value or "990300") .. " " .. (action.count.value or "1")
    end,
})

-- ---------------------------------------------------------------------------
-- Cards
-- ---------------------------------------------------------------------------

local CLASSES = { 1, 2, 3, 4, 5, 7, 8, 9, 11 }
local CLASS_NAMES = { "Warrior", "Paladin", "Hunter", "Rogue", "Priest", "Shaman", "Mage", "Warlock", "Druid" }

local cardsPage = ActionPage("cards", "Cards", function()
    if getn(gm.book) == 0 then Run("wc book") end
end)

local function ShowCards(action)
    local kind = action.kind.value or "a"
    local class = tonumber(action.class.value)
    local items = {}
    for _, card in ipairs(gm.book) do
        if card.kind == kind and ((kind ~= "a" and kind ~= "t") or card.classId == class) then
            tinsert(items, card)
        end
    end
    table.sort(items, function(a, b)
        if a.minLevel ~= b.minLevel then return a.minLevel < b.minLevel end
        return a.name < b.name
    end)
    action.card.items = items
    action.card.selected = nil
    action.card.offset = 0
    action.card:Refresh()
end

local function PaintCard(row, card)
    local rarity = WC.RARITY[card.rarity] or WC.RARITY[0]
    row.text:SetText("|cff" .. rarity.hex .. card.name .. "|r  |cff8a8478level " .. card.minLevel .. "|r")
end

local cardActions = {}
local function CardAction(label, help, verb)
    local action = AddAction(cardsPage, {
        label = label, help = help,
        build = function(frame, action)
            local L = Layout(frame)
            AddWho(L, 1, action, false, 4)
            AddList(L, 1, action, "card", "Card", 9, PaintCard)
            AddPicker(L, 2, action, "kind", "Kind", { "a", "t", "r", "c", "e", "k", "x" },
                { "Abilities", "Talents", "Racials", "Wild Cards", "Evolutions", "Class spells", "Ultimates" }, 82, 3, "a", function(a) ShowCards(a) end)
            AddPicker(L, 2, action, "class", "Class (abilities and talents)", CLASSES, CLASS_NAMES, 82, 3, 8, function(a) ShowCards(a) end)
            ShowCards(action)
        end,
        command = function(action)
            local name, problem = NeedWho(action)
            if not name then return nil, problem end
            local card = action.card.selected
            if not card then return nil, "Pick a card." end
            return "wc @" .. name .. " " .. verb .. " " .. card.spellId
        end,
    })
    tinsert(cardActions, action)
end

CardAction("Give a card", "Give a player any ability card: it's learned (or ranked up) at once.", "give")
CardAction("Take a card", "Take an ability card away from a player.", "take")

AddAction(cardsPage, {
    label = "Deal picks",
    help = "Extra card picks for a player, waiting in their card button.",
    build = function(frame, action)
        local L = Layout(frame)
        AddWho(L, 1, action, false, 9)
        AddPicker(L, 2, action, "kind", "Pick", { "ability", "stat", "talent", "ultimate", "team" },
            { "Ability", "Stat", "Talent", "Ultimate", "Team card" }, 82, 3, "ability")
        AddPicker(L, 2, action, "count", "How many", { "1", "3", "5" }, { "1", "3", "5" }, 60, 3, "1")
    end,
    command = function(action)
        local name, problem = NeedWho(action)
        if not name then return nil, problem end
        return "wc @" .. name .. " deal " .. (action.kind.value or "ability") .. " " .. (action.count.value or "1")
    end,
})

local STATS = {
    { 1, "Strength" }, { 2, "Agility" }, { 3, "Stamina" }, { 4, "Intellect" }, { 5, "Spirit" }, { 10, "Health" },
    { 11, "Armor" }, { 12, "Resistances" }, { 13, "Dodge" }, { 20, "Weapon damage" }, { 21, "Critical strike" },
    { 22, "Spell critical" }, { 23, "Hit" }, { 24, "Spell damage" }, { 25, "Healing" }, { 26, "Haste" },
    { 27, "Movement speed" }, { 28, "Cooldowns" }, { 30, "Mana" }, { 31, "Rage" }, { 32, "Energy" },
    { 40, "Experience" }, { 41, "Gold find" }, { 42, "Lifesteal" },
}

AddAction(cardsPage, {
    label = "Add a stat card",
    help = "A stat bonus for a player, like a stat card pick. Minus takes some away.",
    build = function(frame, action)
        local L = Layout(frame)
        AddWho(L, 1, action, false, 9)
        local list = AddList(L, 2, action, "stat", "Stat", 8, function(row, item) row.text:SetText("|cffffffff" .. item.name .. "|r") end)
        local items = {}
        for _, stat in ipairs(STATS) do tinsert(items, { id = stat[1], name = stat[2] }) end
        list.items = items
        list:Refresh()
        AddPicker(L, 2, action, "amount", "How much", { "3", "6", "10", "15", "-5", "-10" },
            { "+3%", "+6%", "+10%", "+15%", "-5%", "-10%" }, 60, 4, "6")
    end,
    command = function(action)
        local name, problem = NeedWho(action)
        if not name then return nil, problem end
        local stat = action.stat.selected
        if not stat then return nil, "Pick a stat." end
        return "wc @" .. name .. " stat " .. stat.id .. " " .. (action.amount.value or "6")
    end,
})

AddAction(cardsPage, {
    label = "Show their cards",
    help = "A summary of a player's cards in your chat.",
    build = function(frame, action) AddWho(Layout(frame), 1, action, false, 9) end,
    command = function(action)
        local name, problem = NeedWho(action)
        if not name then return nil, problem end
        return "wc @" .. name .. " info"
    end,
})

AddAction(cardsPage, {
    label = "Reset all their cards",
    help = "Removes every card a player has; every level becomes a pick again.",
    build = function(frame, action) AddWho(Layout(frame), 1, action, false, 9) end,
    command = function(action)
        local name, problem = NeedWho(action)
        if not name then return nil, problem end
        return "wc @" .. name .. " reset"
    end,
    confirm = function(action)
        return "Reset every card " .. Who(action) .. " has? Their abilities and stat cards are removed, and every level becomes a pick again."
    end,
})

-- ---------------------------------------------------------------------------
-- World
-- ---------------------------------------------------------------------------

local SETTINGS = {
    { key = "xprate", label = "Experience rate", values = { "1", "2", "3", "5", "10" }, suffix = "x", column = 1 },
    { key = "cards", label = "Cards per offer", values = { "3", "4", "5", "6" }, suffix = "", column = 1 },
    { key = "statevery", label = "Stat offer every", values = { "3", "5", "10" }, suffix = " lvl", column = 1 },
    { key = "curse", label = "Cursed stat cards", values = { "0", "10", "25", "50" }, suffix = "%", column = 1 },
    { key = "talents", label = "Talent cards (level 10+)", values = { "1", "0" }, names = { "On", "Off" }, column = 1 },
    { key = "hero", label = "Heroes: no classes", values = { "1", "0" }, names = { "On", "Off" }, column = 1 },
    { key = "team", label = "Team cards", values = { "1", "0" }, names = { "On", "Off" }, column = 1 },
    { key = "partyxp", label = "Party XP per member", values = { "0", "10", "20" }, suffix = "%", column = 1 },
    { key = "friendly", label = "Friendly factions", values = { "1", "0" }, names = { "On", "Off" }, column = 2 },
    { key = "revive", label = "Friends can revive you", values = { "1", "0" }, names = { "On", "Off" }, column = 2 },
    { key = "scaling", label = "Dungeons scale to group", values = { "1", "0" }, names = { "On", "Off" }, column = 2 },
    { key = "difficulty", label = "Dungeon difficulty", values = { "75", "100", "125", "150" }, suffix = "%", column = 2 },
    { key = "guardians", label = "Card Guardians: 1 in", values = { "0", "50", "150", "400" }, names = { "Off", "50", "150", "400" }, column = 2 },
    { key = "champions", label = "World boss every", values = { "0", "45", "90", "180" }, names = { "Off", "45m", "90m", "3h" }, column = 2 },
    { key = "affixes", label = "Monster affixes: 1 in", values = { "0", "4", "8", "16" }, names = { "Off", "4", "8", "16" }, column = 2 },
}
WC.GMSettings = SETTINGS
local choices = {}
local settingsHint

local worldPage = ActionPage("world", "World", function() Run("wc settings") end)

AddAction(worldPage, {
    label = "World settings",
    help = "Your world's settings. They change at once and are saved with your world.",
    build = function(frame, action)
        settingsHint = UI.Label(frame, "", "GameFontHighlightSmall")
        settingsHint:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 4)
        local rows = { 0, 0 }
        for _, setting in ipairs(SETTINGS) do
            local column = setting.column or 1
            rows[column] = rows[column] + 1
            local heading = UI.Heading(frame, setting.label, COL_W - 8)
            heading:SetPoint("TOPLEFT", frame, "TOPLEFT", (column - 1) * COL2_X, -12 - (rows[column] - 1) * 40)
            local names = {}
            for position, value in ipairs(setting.values) do
                names[position] = setting.names and setting.names[position] or (value .. (setting.suffix or ""))
            end
            local key = setting.key
            local width = floor((COL_W - 8) / max(4, getn(setting.values))) - 4
            local choice = UI.Choice(frame, setting.values, names, width, function(value)
                Run("wc set " .. key .. " " .. value)
            end)
            choice:Anchor("TOPLEFT", heading, "BOTTOMLEFT", 0, -5)
            choices[key] = choice
        end
        WC.GMRefreshSettings()
    end,
    onSelect = function() Run("wc settings") end,
})

function WC.GMRefreshSettings()
    if not settingsHint then return end
    local isHost = gm.role == "Host"
    settingsHint:SetText(isHost and "" or "|cffff6060Only the host can change these.|r")
    for key, choice in pairs(choices) do
        choice:Set(gm.settings[key], isHost)
    end
end

AddAction(worldPage, {
    label = "Weather here",
    help = "Change the weather in the zone you're in.",
    build = function(frame, action)
        local L = Layout(frame)
        AddPicker(L, 1, action, "kind", "Weather", { "0", "1", "2", "3" }, { "Clear", "Rain", "Snow", "Storm" }, 60, 4, "1")
        AddPicker(L, 1, action, "grade", "How strong", { "0.3", "0.6", "1" }, { "Light", "Medium", "Heavy" }, 70, 3, "0.6")
    end,
    command = function(action)
        return "wchange " .. (action.kind.value or "1") .. " " .. (action.grade.value or "0.6")
    end,
})

local MESSAGES = {
    "Welcome to the server! Have fun, and say hi in chat.",
    "A world boss is coming soon. Get your friends together!",
    "The server will restart in 5 minutes. Find a safe spot.",
    "The server will restart in 1 minute.",
    "Looking for a group? Ask in chat and team up.",
    "Card Couriers in every starting area have card quests for you.",
    "Thanks for playing Wild Cards of Azeroth!",
}

AddAction(worldPage, {
    label = "Announce",
    help = "A message on everyone's screen. Pick one, or write your own below (optional).",
    build = function(frame, action)
        local L = Layout(frame)
        local list = AddList(L, 1, action, "message", "Message", 8, function(row, item) row.text:SetText("|cffffffff" .. item.text .. "|r") end)
        list.frame:SetWidth(PANEL_W - 8)
        local items = {}
        for _, text in ipairs(MESSAGES) do tinsert(items, { text = text }) end
        list.items = items
        list:Refresh()
        Head(L, 1, "Or your own message")
        action.own = UI.EditBox(frame, PANEL_W - 8)
        action.own:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, L.y[1])
        action.own:SetScript("OnTextChanged", function() Changed(action) end)
    end,
    command = function(action)
        local own = action.own and action.own:GetText() or ""
        if own ~= "" then return "announce " .. own end
        local message = action.message.selected
        if not message then return nil, "Pick a message." end
        return "announce " .. message.text
    end,
})

AddAction(worldPage, {
    label = "World boss here",
    help = "A Wild Card Champion appears near you now. Stand out in the world, level 10 or more, out of combat.",
    command = function() return "wc champion" end,
})

AddAction(worldPage, {
    label = "Affix my target",
    help = "Give the monster you're targeting an affix (or a random one).",
    build = function(frame, action)
        local L = Layout(frame)
        AddPicker(L, 1, action, "affix", "Affix", { "random", "molten", "vampiric", "swift", "shielded", "frenzied", "armored" },
            { "Random", "Molten", "Vampiric", "Swift", "Shielded", "Frenzied", "Armored" }, 80, 3, "random")
    end,
    command = function(action)
        if not UnitExists("target") or UnitIsPlayer("target") then return nil, "Target a monster first." end
        local affix = action.affix.value or "random"
        if affix == "random" then
            local all = { "molten", "vampiric", "swift", "shielded", "frenzied", "armored" }
            affix = all[random(1, getn(all))]
        end
        return "wc affix " .. affix
    end,
})

local function SearchNpcs(action)
    if action.band.value and action.rank.value then
        local low = tonumber(action.band.value)
        action.npc.items = {}
        action.npc.selected = nil
        action.npc:Refresh()
        Run("wc gm npcs " .. low .. " " .. (low + 9) .. " " .. action.rank.value)
    end
end

local npcAction = AddAction(worldPage, {
    label = "Spawn a monster",
    help = "A monster appears next to you (until it dies or the server restarts).",
    build = function(frame, action)
        local L = Layout(frame)
        AddList(L, 1, action, "npc", "Monster", 13, function(row, item)
            row.text:SetText("|cffffffff" .. item.name .. "|r  |cff8a8478level " .. item.level .. "|r")
        end)
        AddPicker(L, 2, action, "band", "Level", BANDS, BAND_NAMES, 39, 6, BandFor(UnitLevel("player")), function(a) SearchNpcs(a) end)
        AddPicker(L, 2, action, "rank", "Kind", { "0", "1", "4", "2", "3" }, { "Normal", "Elite", "Rare", "Rare elite", "Boss" }, 82, 3, "1",
            function(a) SearchNpcs(a) end)
    end,
    onSelect = function(action) if getn(action.npc.items) == 0 then SearchNpcs(action) end end,
    command = function(action)
        local npc = action.npc.selected
        if not npc then return nil, "Pick a monster." end
        return "npc summon " .. npc.entry
    end,
})

AddAction(worldPage, {
    label = "Respawn around me",
    help = "Brings back the dead monsters near you.",
    command = function() return "respawn" end,
})

-- ---------------------------------------------------------------------------
-- Advanced: every command, typed
-- ---------------------------------------------------------------------------

local commandsPage = tabs:Add("advanced", "Advanced", function()
    if getn(gm.commands) == 0 then Run("wc gm list") end
    Run("wc gm players")
end, function() return MayUse("advanced") end)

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
local LIST_W = 460

local selectedName, selectedHelp, argsBox
local commandList = UI.List(commandsPage, LIST_W, 18, 12, function(item)
    gm.selected = item
    selectedName:SetText("." .. item.name)
    selectedHelp:SetText(item.help ~= "" and item.help or "No help text for this command.")
    argsBox:SetText("")
    WC.GMFilterCommands(true)
end)
commandList.frame:SetPoint("TOPLEFT", commandsPage, "TOPLEFT", 0, -58)

local namesHeading = UI.Heading(commandsPage, "Add a player's name", 230)
namesHeading:SetPoint("TOPLEFT", commandsPage, "TOPLEFT", LIST_W + 16, -58)
local namesList = UI.List(commandsPage, 230, 18, 11, function(item)
    local text = argsBox:GetText()
    argsBox:SetText((text ~= "" and (text .. " ") or "") .. item.name)
end)
namesList.frame:SetPoint("TOPLEFT", namesHeading, "BOTTOMLEFT", 0, -8)

selectedName = commandsPage:CreateFontString(nil, "OVERLAY")
UI.Font(selectedName, 15, true)
selectedName:SetTextColor(1, 0.86, 0.45)
selectedName:SetPoint("TOPLEFT", commandList.frame, "BOTTOMLEFT", 2, -10)
selectedHelp = UI.Label(commandsPage, "Pick a command from the list. Most of what you need is on the other tabs, without typing.", "GameFontHighlightSmall")
selectedHelp:SetPoint("TOPLEFT", selectedName, "BOTTOMLEFT", 0, -4)
selectedHelp:SetWidth(700)
argsBox = UI.EditBox(commandsPage, 360)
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
        Bad("Pick a command first.")
        return
    end
    local args = argsBox:GetText()
    Run(gm.selected.name .. (args ~= "" and (" " .. args) or ""))
    Good("Ran ." .. gm.selected.name .. (args ~= "" and (" " .. args) or ""))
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
        row.text:SetText("|cff" .. (SECURITY_COLOR[item.security] or "ffffff") .. "." .. item.name .. "|r   |cff8a8478" .. strsub(item.help, 1, 70) .. "|r")
    end)
end
search:SetScript("OnTextChanged", function() WC.GMFilterCommands() end)

local function RefreshNames()
    namesList.items = gm.players
    namesList:Refresh(PaintPlayer)
end

-- ---------------------------------------------------------------------------
-- GM Log
-- ---------------------------------------------------------------------------

local logPage = tabs:Add("log", "GM Log", function() Run("wc gm log") end, IsStaff)
local logHint = UI.Label(logPage, "GM actions that touched other players, newest first. Everyone in the world can read this.", "GameFontHighlightSmall")
logHint:SetPoint("TOPLEFT", logPage, "TOPLEFT", 2, -2)
local logList = UI.List(logPage, 710, 20, 20, nil)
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

-- For scripted checks: WC.GMSelect(WC.GMPages.items, WC.GMPages.items.actions[2]).
WC.GMPages, WC.GMSelect, WC.GMDo = pages, SelectAction, DoAction

local GM_TABS = { "players", "teleport", "items", "cards", "world", "advanced" }

local function FirstTab()
    for _, key in ipairs(GM_TABS) do
        if MayUse(key) then return key end
    end
    return "log"
end

function WC.ToggleGMMenu()
    if not IsStaff() then
        WC.Print("The GM menu is for the host and co-hosts of this world.")
        return
    end
    if window:IsShown() and tabs.selected and tabs.selected ~= "host" and tabs.selected ~= "join" then
        window:Hide()
    else
        WC.ShowLobby(FirstTab())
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
        WC.ShowLobby(FirstTab())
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

-- WC~me~<security>~<role>~<tabs: "*" or a comma list>
WC.On("me", function(f)
    gm.security = tonumber(f[2]) or 0
    gm.role = f[3] or ""
    gm.allowed = (f[4] and f[4] ~= "") and f[4] or "*"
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
        Note(getn(gm.commands) .. " commands. Orange and red ones are the powerful ones.")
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
        for _, who in ipairs(whoPickers) do who:Refresh() end
        RefreshNames()
    end
end)
WC.On("pl", function(f)
    if gm.incomingPlayers then
        tinsert(gm.incomingPlayers, { name = f[2], level = tonumber(f[3]) or 0, class = tonumber(f[4]) or 0, role = f[7] or "" })
    end
end)

WC.On("items", function(f)
    if f[2] == "begin" then
        gm.incomingItems = {}
    elseif f[2] == "end" and gm.incomingItems then
        gm.items = gm.incomingItems
        gm.incomingItems = nil
        if gearAction.list then
            gearAction.list.items = gm.items
            gearAction.list.selected = nil
            gearAction.list.offset = 0
            gearAction.list:Refresh()
            if getn(gm.items) == 0 then Note("Nothing like that at those levels. Try another level or rarity.") end
            Changed(gearAction)
        end
    end
end)
WC.On("itm", function(f)
    if gm.incomingItems then
        tinsert(gm.incomingItems, { entry = tonumber(f[2]) or 0, quality = tonumber(f[3]) or 2, level = tonumber(f[4]) or 0, name = f[5] or "?" })
    end
end)

WC.On("npcs", function(f)
    if f[2] == "begin" then
        gm.incomingNpcs = {}
    elseif f[2] == "end" and gm.incomingNpcs then
        gm.npcs = gm.incomingNpcs
        gm.incomingNpcs = nil
        if npcAction.npc then
            npcAction.npc.items = gm.npcs
            npcAction.npc.selected = nil
            npcAction.npc.offset = 0
            npcAction.npc:Refresh()
            Changed(npcAction)
        end
    end
end)
WC.On("npc", function(f)
    if gm.incomingNpcs then
        tinsert(gm.incomingNpcs, { entry = tonumber(f[2]) or 0, level = tonumber(f[3]) or 0, rank = tonumber(f[4]) or 0, name = f[5] or "?" })
    end
end)

-- The card book's list (WCBook.lua asks for it too), for the Cards tab.
WC.On("book", function(f)
    if f[2] == "begin" then
        gm.incomingBook = {}
    elseif f[2] == "end" and gm.incomingBook then
        gm.book = gm.incomingBook
        gm.incomingBook = nil
        for _, action in ipairs(cardActions) do
            if action.card then ShowCards(action) end
        end
    end
end)
WC.On("bk", function(f)
    if gm.incomingBook then
        tinsert(gm.incomingBook, {
            cardId = tonumber(f[2]) or 0, spellId = tonumber(f[3]) or 0, classId = tonumber(f[4]) or 0,
            rarity = tonumber(f[6]) or 0, minLevel = tonumber(f[7]) or 1, name = f[8] or "?", kind = f[9] or "a",
        })
    end
end)

WC.On("setting", function(f)
    gm.settings[f[2] or ""] = f[3]
end)
WC.On("settings", function(f)
    if f[2] == "end" then WC.GMRefreshSettings() end
end)

-- Refusals and errors show in the window too while it's open.
WC.On("err", function(f)
    if window:IsShown() and tabs.selected and tabs.selected ~= "host" and tabs.selected ~= "join" and f[2] then
        Bad(f[2])
    end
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
