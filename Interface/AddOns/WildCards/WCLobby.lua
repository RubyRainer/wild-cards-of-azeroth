-- Wild Cards of Azeroth: the lobby window (Esc menu > Wild Cards Lobby, the
-- minimap button's right click, or /wc lobby).
--
-- One window with tabs: Host (open your world, the lobby codes, who joined,
-- with kick, ban and co-host) and Join (enter a friend's code; Leave takes you
-- home). For the host and co-hosts the GM tabs (WCGMMenu.lua) join them.
--
-- Hosting talks to the Wild Cards agent through the client's WC_Lobby_*
-- functions (crates/wildcards/src/lobby.rs); the stock client has none, so
-- there the window only explains that hosting needs the Wild Cards client.

local UI = WC.UI
local POLL_SECONDS = 4
local MAX_ROWS = 7

local lobby = { host = nil, calls = {} }

-- ---------------------------------------------------------------------------
-- Talking to the agent
-- ---------------------------------------------------------------------------

local function Encode(text)
    text = tostring(text or "")
    text = gsub(text, "([^%w%-_%.])", function(c) return format("%%%02X", strbyte(c)) end)
    return text
end

local function Form(fields)
    local parts = {}
    for key, value in pairs(fields) do
        tinsert(parts, key .. "=" .. Encode(value))
    end
    return table.concat(parts, "&")
end

local function Lines(answer)
    local lines = {}
    for line in string.gfind(answer or "", "[^\n]+") do
        tinsert(lines, WC.Split(line, "\t"))
    end
    return lines
end

local function Available()
    return WC_Lobby_Start ~= nil
end

-- Calls run on a background thread; done(lines, error) runs when the answer comes.
local function Call(method, path, fields, done)
    if not Available() then
        done(nil, "Hosting and joining need the Wild Cards client.")
        return
    end
    tinsert(lobby.calls, { id = WC_Lobby_Start(method, path, fields and Form(fields) or ""), done = done })
end

local poller = CreateFrame("Frame")
poller:SetScript("OnUpdate", function()
    for index = getn(lobby.calls), 1, -1 do
        local call = lobby.calls[index]
        local waiting, answer, problem = WC_Lobby_Take(call.id)
        if not waiting then
            tremove(lobby.calls, index)
            call.done(answer and Lines(answer) or nil, problem)
        end
    end
end)

-- ---------------------------------------------------------------------------
-- The window (shared with the GM tabs)
-- ---------------------------------------------------------------------------

local window = UI.Window("WildCardsLobbyFrame", 760, 560, "Wild Cards Lobby")
local tabs = UI.Tabs(window)
WC.LobbyWindow, WC.LobbyTabs = window, tabs

local function Status(text, r, g, b)
    window:Status(text, r, g, b)
end
local function Problem(text) Status(text, 1, 0.35, 0.3) end
local function Good(text) Status(text, 0.3, 1, 0.3) end

-- ---------------------------------------------------------------------------
-- Host
-- ---------------------------------------------------------------------------

local hostPage = tabs:Add("host", "Host", function() if Available() then lobby.Refresh() end end)
local host = {}

host.heading = UI.Heading(hostPage, "Open your world to friends", 280)
host.heading:SetPoint("TOPLEFT", hostPage, "TOPLEFT", 2, -4)

host.passwordLabel = UI.Label(hostPage, "Lobby password (optional)", "GameFontHighlightSmall")
host.passwordLabel:SetPoint("TOPLEFT", host.heading, "BOTTOMLEFT", 0, -14)
host.password = UI.EditBox(hostPage, 190)
host.password:SetPoint("TOPLEFT", host.passwordLabel, "BOTTOMLEFT", 0, -4)

host.maxLabel = UI.Label(hostPage, "Max players", "GameFontHighlightSmall")
host.maxLabel:SetPoint("LEFT", host.passwordLabel, "LEFT", 206, 0)
host.max = UI.EditBox(hostPage, 60)
host.max:SetPoint("TOPLEFT", host.maxLabel, "BOTTOMLEFT", 0, -4)
host.max:SetText("10")

host.toggle = UI.Button(hostPage, "Start hosting", 170, nil, 28)
host.toggle:SetPoint("TOPLEFT", host.password, "BOTTOMLEFT", 0, -12)

host.lamp = hostPage:CreateTexture(nil, "ARTWORK")
host.lamp:SetTexture(UI.TEX .. "SoftCircle")
host.lamp:SetWidth(18)
host.lamp:SetHeight(18)
host.lamp:SetPoint("LEFT", host.toggle, "RIGHT", 12, 0)
host.lampText = UI.Label(hostPage, "", "GameFontHighlight")
host.lampText:SetPoint("LEFT", host.lamp, "RIGHT", 4, 0)

host.codesHeading = UI.Heading(hostPage, "Lobby codes", 290)
host.codesHeading:SetPoint("TOPLEFT", hostPage, "TOPLEFT", 312, -4)
host.codesHint = UI.Label(hostPage, "", "GameFontHighlightSmall")
host.codesHint:SetPoint("TOPLEFT", host.codesHeading, "BOTTOMLEFT", 0, -12)
host.codesHint:SetWidth(290)

host.codeRows = {}
for index = 1, 3 do
    local row = {}
    row.kind = UI.Label(hostPage, "", "GameFontNormalSmall")
    row.kind:SetWidth(66)
    row.kind:SetPoint("TOPLEFT", host.codesHeading, "BOTTOMLEFT", 0, -16 - (index - 1) * 30)
    row.box = UI.EditBox(hostPage, 220)
    row.box:SetPoint("LEFT", row.kind, "RIGHT", 4, 0)
    row.box:SetScript("OnEditFocusGained", function() this:HighlightText() this:SetBackdropBorderColor(1, 0.85, 0.4, 1) end)
    row.box:SetScript("OnTextChanged", function()
        if this.code and this:GetText() ~= this.code then this:SetText(this.code) this:HighlightText() end
    end)
    host.codeRows[index] = row
end

host.notes = UI.Label(hostPage, "", "GameFontHighlightSmall")
host.notes:SetPoint("TOPLEFT", host.codesHeading, "BOTTOMLEFT", 0, -110)
host.notes:SetWidth(290)
host.notes:SetTextColor(1, 0.65, 0.35)

host.playersHeading = UI.Heading(hostPage, "Players in your world", 596)
host.playersHeading:SetPoint("TOPLEFT", hostPage, "TOPLEFT", 2, -196)

host.list = UI.Inset(hostPage)
host.list:SetPoint("TOPLEFT", hostPage, "TOPLEFT", 0, -218)
host.list:SetPoint("RIGHT", hostPage, "RIGHT", 0, 0)
host.list:SetHeight(MAX_ROWS * 28 + 10)
host.empty = UI.Label(host.list, "", "GameFontDisable")
host.empty:SetPoint("CENTER", host.list, "CENTER", 0, 0)

host.rows = {}
for index = 1, MAX_ROWS do
    local row = CreateFrame("Frame", nil, host.list)
    row:SetHeight(26)
    row:SetPoint("TOPLEFT", host.list, "TOPLEFT", 6, -6 - (index - 1) * 28)
    row:SetPoint("RIGHT", host.list, "RIGHT", -6, 0)
    row.stripe = row:CreateTexture(nil, "BACKGROUND")
    row.stripe:SetTexture(UI.WHITE)
    row.stripe:SetAllPoints(row)
    row.stripe:SetVertexColor(1, 1, 1, mod(index, 2) == 0 and 0.035 or 0)
    row.dot = row:CreateTexture(nil, "ARTWORK")
    row.dot:SetTexture(UI.TEX .. "SoftCircle")
    row.dot:SetWidth(14)
    row.dot:SetHeight(14)
    row.dot:SetPoint("LEFT", row, "LEFT", 6, 0)
    row.name = UI.Label(row, "", "GameFontHighlight")
    row.name:SetPoint("LEFT", row.dot, "RIGHT", 6, 0)
    row.name:SetWidth(240)
    row.cohost = UI.Button(row, "Co-host", 110, function()
        local parent = this:GetParent()
        WC.LobbyCoHostPicker(parent)
    end)
    row.cohost:SetPoint("RIGHT", row, "RIGHT", -2, 0)
    row.ban = UI.Button(row, "Ban", 70, function()
        local parent = this:GetParent()
        WC.LobbyHostAction(parent.banned and "unban" or "ban", parent.id)
    end)
    row.ban:SetPoint("RIGHT", row.cohost, "LEFT", -4, 0)
    row.kick = UI.Button(row, "Kick", 60, function() WC.LobbyHostAction("kick", this:GetParent().id) end)
    row.kick:SetPoint("RIGHT", row.ban, "LEFT", -4, 0)
    row:Hide()
    host.rows[index] = row
end

local function ShowHostState(lines)
    local state = { hosting = false, codes = {}, notes = {}, players = {} }
    for _, f in ipairs(lines or {}) do
        if f[1] == "host" then
            state.hosting = f[2] == "1"
            state.connected = tonumber(f[3]) or 0
            state.max = tonumber(f[4]) or 10
            state.server = f[7] == "server"
        elseif f[1] == "code" then
            tinsert(state.codes, { kind = f[2], code = f[3], address = f[4] })
        elseif f[1] == "note" then
            tinsert(state.notes, f[2])
        elseif f[1] == "player" then
            tinsert(state.players, { id = f[2], name = f[3], online = f[4] == "1", cohost = f[5] == "1", banned = f[6] == "1", tabs = f[7] or "" })
        end
    end
    lobby.host = state

    host.toggle:SetText(state.server and "Server running" or (state.hosting and "Stop hosting" or "Start hosting"))
    if state.server then host.toggle:Disable() else host.toggle:Enable() end
    for _, part in ipairs({ host.passwordLabel, host.password, host.maxLabel, host.max }) do
        if state.server then part:Hide() else part:Show() end
    end
    host.heading:SetText(state.server and "Your world is a server" or "Open your world to friends")
    host.codesHeading:SetText(state.server and "Server address" or "Lobby codes")
    host.playersHeading:SetText(state.server and "Players on your server" or "Players in your world")
    if state.server then
        host.lamp:SetVertexColor(0.3, 1, 0.3)
        host.lampText:SetText("Online:  " .. state.connected .. " / " .. state.max .. " friends")
    elseif state.hosting then
        host.lamp:SetVertexColor(0.3, 1, 0.3)
        host.lampText:SetText("Hosting:  " .. (state.connected + 1) .. " / " .. state.max .. " players")
    else
        host.lamp:SetVertexColor(0.5, 0.45, 0.4)
        host.lampText:SetText("|cff999999Not hosting|r")
    end
    local kinds = { internet = "Internet", vpn = "VPN", lan = "Same home", server = "Address" }
    for index = 1, 3 do
        local row, code = host.codeRows[index], state.codes[index]
        if state.hosting and code then
            row.kind:SetText(kinds[code.kind] or code.kind)
            row.box.code = code.code
            row.box:SetText(code.code)
            row.kind:Show()
            row.box:Show()
        else
            row.kind:Hide()
            row.box:Hide()
        end
    end
    host.codesHint:SetText(state.hosting and "" or "Start hosting to get a code for your friends. They type it in their Join tab.")
    host.notes:SetText(state.hosting and table.concat(state.notes, "\n") or "")

    for index = 1, MAX_ROWS do
        local row, player = host.rows[index], state.players[index]
        if player then
            row.id, row.banned, row.isCohost, row.tabs, row.playerName = player.id, player.banned, player.cohost, player.tabs, player.name
            if player.banned then row.dot:SetVertexColor(1, 0.25, 0.2)
            elseif player.online then row.dot:SetVertexColor(0.3, 1, 0.3)
            else row.dot:SetVertexColor(0.45, 0.45, 0.45) end
            row.name:SetText((player.banned and "|cffff6060" or (player.online and "|cffffffff" or "|cff999999")) .. player.name .. "|r"
                .. (player.cohost and "  |cffffd100[Co-host]|r" or "") .. (player.banned and "  |cffff6060banned|r" or ""))
            row.ban:SetText(player.banned and "Unban" or "Ban")
            row.cohost:SetText(player.cohost and "Co-host..." or "Co-host")
            if player.online then row.kick:Enable() else row.kick:Disable() end
            row:Show()
        else
            row:Hide()
        end
    end
    host.empty:SetText(getn(state.players) == 0 and (state.hosting and "Nobody has joined yet." or "Friends who join your world show up here.") or "")
end

ShowHostState(nil)     -- not hosting until the agent says otherwise

function lobby.Refresh()
    Call("GET", "/host", nil, function(lines, problem)
        if problem then
            Problem(problem)
            return
        end
        ShowHostState(lines)
    end)
end

function WC.LobbyHostAction(action, id, on, tabs)
    Call("POST", "/host/" .. action, { id = id, on = on, tabs = tabs }, function(lines, problem)
        if problem then
            Problem(problem)
            return
        end
        ShowHostState(lines)
        local done = { kick = "Kicked.", ban = "Banned: they can't rejoin this world.", unban = "Unbanned.",
            cohost = on == "1" and "Co-host saved: they get the GM Menu after their next login." or "No longer a co-host." }
        Good(done[action] or "")
    end)
end

host.toggle:SetScript("OnClick", function()
    PlaySound("igMainMenuOptionCheckBoxOn")
    if lobby.host and lobby.host.hosting then
        Status("Stopping...")
        Call("POST", "/host/close", nil, function(lines, problem)
            if problem then Problem(problem) return end
            ShowHostState(lines)
            Status("You stopped hosting. Friends in your world were sent home.")
        end)
    else
        Status("Opening your world to friends...")
        Call("POST", "/host/open", { password = host.password:GetText(), max = host.max:GetText(), name = UnitName("player") }, function(lines, problem)
            if problem then Problem(problem) return end
            ShowHostState(lines)
            Good("You're hosting! Friends join with a code. You have GM powers in your world.")
            PlaySound("igQuestListComplete")
        end)
    end
end)

-- ---------------------------------------------------------------------------
-- Co-host: which GM Menu tabs they get
-- ---------------------------------------------------------------------------

local COHOST_TABS = {
    { "players", "Players" }, { "teleport", "Teleport" }, { "items", "Items & gold" },
    { "cards", "Cards" }, { "world", "World" }, { "advanced", "Advanced commands" },
}

local picker = CreateFrame("Frame", nil, window)
picker:SetWidth(320)
picker:SetHeight(292)
picker:SetPoint("CENTER", window, "CENTER", 0, 0)
picker:SetFrameStrata("DIALOG")
picker:EnableMouse(true)
picker:SetBackdrop({
    bgFile = UI.WHITE, edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 },
})
picker:SetBackdropColor(0.06, 0.045, 0.035, 0.97)
picker:SetBackdropBorderColor(0.85, 0.68, 0.32, 1)
picker:Hide()
picker.title = picker:CreateFontString(nil, "OVERLAY")
UI.Font(picker.title, 16, true)
picker.title:SetTextColor(1, 0.86, 0.45)
picker.title:SetPoint("TOPLEFT", picker, "TOPLEFT", 16, -14)
picker.hint = UI.Label(picker, "They get the GM Menu with the tabs you tick. They see the change at their next login.", "GameFontHighlightSmall")
picker.hint:SetPoint("TOPLEFT", picker.title, "BOTTOMLEFT", 0, -6)
picker.hint:SetWidth(288)
picker.ticks = {}
for index, tab in ipairs(COHOST_TABS) do
    local tick = CreateFrame("CheckButton", "WildCardsCoHostTab" .. index, picker, "UICheckButtonTemplate")
    tick:SetWidth(24)
    tick:SetHeight(24)
    tick:SetPoint("TOPLEFT", picker, "TOPLEFT", 16 + mod(index - 1, 2) * 148, -74 - floor((index - 1) / 2) * 28)
    getglobal("WildCardsCoHostTab" .. index .. "Text"):SetText(tab[2])
    tick.key = tab[1]
    picker.ticks[index] = tick
end
picker.save = UI.Button(picker, "Make co-host", 136, function()
    local chosen = {}
    for _, tick in ipairs(picker.ticks) do
        if tick:GetChecked() then tinsert(chosen, tick.key) end
    end
    picker:Hide()
    WC.LobbyHostAction("cohost", picker.id, "1", table.concat(chosen, ","))
end, 26)
picker.save:SetPoint("BOTTOMLEFT", picker, "BOTTOMLEFT", 16, 46)
picker.remove = UI.Button(picker, "Not a co-host", 136, function()
    picker:Hide()
    WC.LobbyHostAction("cohost", picker.id, "0")
end, 26)
picker.remove:SetPoint("LEFT", picker.save, "RIGHT", 8, 0)
picker.cancel = UI.Button(picker, "Cancel", 100, function() picker:Hide() end, 24)
picker.cancel:SetPoint("BOTTOMLEFT", picker, "BOTTOMLEFT", 16, 14)

function WC.LobbyCoHostPicker(row)
    picker.id = row.id
    picker.title:SetText((row.isCohost and "Co-host: " or "Make co-host: ") .. (row.playerName or ""))
    local current = "," .. (row.tabs or "") .. ","
    for _, tick in ipairs(picker.ticks) do
        tick:SetChecked((not row.isCohost or row.tabs == "" or not row.tabs) and 1 or (strfind(current, "," .. tick.key .. ",", 1, true) and 1 or nil))
    end
    picker.save:SetText(row.isCohost and "Save" or "Make co-host")
    if row.isCohost then picker.remove:Show() else picker.remove:Hide() end
    picker:Show()
end

-- ---------------------------------------------------------------------------
-- Join
-- ---------------------------------------------------------------------------

local joinPage = tabs:Add("join", "Join", function() lobby.JoinedView() end)
local join = {}

join.heading = UI.Heading(joinPage, "Play in a friend's world, or on a server", 596)
join.heading:SetPoint("TOPLEFT", joinPage, "TOPLEFT", 2, -4)

join.codeLabel = UI.Label(joinPage, "Lobby code, or a server's address (like play.example.com)", "GameFontHighlightSmall")
join.codeLabel:SetPoint("TOPLEFT", join.heading, "BOTTOMLEFT", 0, -16)
join.code = UI.EditBox(joinPage, 420)
join.code:SetPoint("TOPLEFT", join.codeLabel, "BOTTOMLEFT", 0, -4)
join.signUp = UI.Button(joinPage, "Sign up", 110, nil, 24)
join.signUp:SetPoint("LEFT", join.code, "RIGHT", 8, 0)

join.accountLabel = UI.Label(joinPage, "Account name (servers only)", "GameFontHighlightSmall")
join.accountLabel:SetPoint("TOPLEFT", join.code, "BOTTOMLEFT", 0, -12)
join.account = UI.EditBox(joinPage, 200)
join.account:SetPoint("TOPLEFT", join.accountLabel, "BOTTOMLEFT", 0, -4)

join.passwordLabel = UI.Label(joinPage, "Password (your account's, or the lobby's)", "GameFontHighlightSmall")
join.passwordLabel:SetPoint("LEFT", join.accountLabel, "LEFT", 216, 0)
join.password = UI.EditBox(joinPage, 200)
join.password:SetPoint("TOPLEFT", join.passwordLabel, "BOTTOMLEFT", 0, -4)
if join.password.SetPassword then join.password:SetPassword(1) end

join.button = UI.Button(joinPage, "Join", 170, nil, 28)
join.button:SetPoint("TOPLEFT", join.account, "BOTTOMLEFT", 0, -14)

join.helpBox = UI.Inset(joinPage)
join.helpBox:SetPoint("TOPLEFT", join.button, "BOTTOMLEFT", 0, -20)
join.helpBox:SetPoint("RIGHT", joinPage, "RIGHT", 0, 0)
join.helpBox:SetHeight(104)
join.helpIcon = join.helpBox:CreateTexture(nil, "ARTWORK")
join.helpIcon:SetTexture("Interface\\Icons\\INV_Misc_Note_01")
join.helpIcon:SetWidth(36)
join.helpIcon:SetHeight(36)
join.helpIcon:SetPoint("TOPLEFT", join.helpBox, "TOPLEFT", 12, -12)
join.help = UI.Label(join.helpBox, "A friend's world: type their lobby code (and their lobby password, if they set one). "
    .. "A server: type its address, your account name and your password. No account yet? Type the address and click Sign up.\n\n"
    .. "You'll log out and arrive at the character screen there. Characters you make stay in that world. Come back to this tab and click Leave to go home.", "GameFontHighlightSmall")
join.help:SetPoint("TOPLEFT", join.helpIcon, "TOPRIGHT", 12, 0)
join.help:SetWidth(520)

join.joinedText = UI.Label(joinPage, "", "GameFontNormalLarge")
UI.Font(join.joinedText, 18, true)
join.joinedText:SetPoint("TOPLEFT", join.heading, "BOTTOMLEFT", 0, -24)
join.joinedText:SetWidth(560)
join.leave = UI.Button(joinPage, "Leave and go home", 190, nil, 28)
join.leave:SetPoint("TOPLEFT", join.joinedText, "BOTTOMLEFT", 0, -18)

function lobby.JoinedView()
    local gate = Available() and WC_Lobby_GetGate() or nil
    local joined = gate ~= nil
    for _, part in ipairs({ join.codeLabel, join.code, join.signUp, join.accountLabel, join.account, join.passwordLabel, join.password, join.button, join.helpBox }) do
        if joined then part:Hide() else part:Show() end
    end
    if joined then
        if WildCardsDB.joinedServer then
            join.joinedText:SetText("You're playing on " .. (lobby.joinedName or "a server") .. ".")
        else
            join.joinedText:SetText("You're playing in " .. (lobby.joinedName or "a friend") .. "'s world.")
        end
        join.joinedText:Show()
        join.leave:Show()
    else
        join.joinedText:Hide()
        join.leave:Hide()
    end
    return joined
end

local function SwitchWorlds(message)
    Good(message)
    WC_Lobby_RequestSwitch()
    Logout()
end

join.button:SetScript("OnClick", function()
    PlaySound("igMainMenuOptionCheckBoxOn")
    local code = join.code:GetText()
    if code == "" then
        Problem("Enter your friend's lobby code, or the server's address.")
        return
    end
    WildCardsDB.lastJoinCode = code
    WildCardsDB.lastJoinAccount = join.account:GetText()
    join.button:Disable()
    Status("Asking to be let in...")
    Call("POST", "/join", { code = code, password = join.password:GetText(), name = UnitName("player"), account = join.account:GetText() }, function(lines, problem)
        join.button:Enable()
        local f = lines and lines[1]
        if problem or not f or f[1] ~= "joined" then
            Problem(problem or "Couldn't join.")
            return
        end
        local server = f[7] == "server"
        lobby.joinedName = f[6]
        WildCardsDB.joinedName = f[6]
        WildCardsDB.joinedServer = server or nil
        WC_Lobby_SetGate(f[2], f[3], f[4], f[5])
        if server then
            SwitchWorlds("Joining " .. (f[6] or "the server") .. "...")
        else
            SwitchWorlds("Joining " .. (f[6] or "your friend") .. "'s world...")
        end
    end)
end)

join.signUp:SetScript("OnClick", function()
    PlaySound("igMainMenuOptionCheckBoxOn")
    local code = join.code:GetText()
    if code == "" or not strfind(code, "%.") then
        Problem("Type the server's address first (like play.example.com), then click Sign up.")
        return
    end
    Status("Opening the sign-up page in your browser...")
    Call("POST", "/join/signup", { code = code }, function(lines, problem)
        if problem then Problem(problem) return end
        Good("The sign-up page is open in your browser. Come back here once the host has let you in.")
    end)
end)

join.leave:SetScript("OnClick", function()
    PlaySound("igMainMenuOptionCheckBoxOn")
    Call("POST", "/join/leave", nil, function() end)
    WC_Lobby_SetGate(nil)
    lobby.joinedName = nil
    WildCardsDB.joinedName = nil
    WildCardsDB.joinedServer = nil
    SwitchWorlds("Going back to your own world...")
end)

-- ---------------------------------------------------------------------------
-- Opening the window
-- ---------------------------------------------------------------------------

window.unavailable = UI.Label(window.content, "Hosting and joining need the Wild Cards client (WildCardsOfAzeroth.exe) and its launcher.", "GameFontHighlight")
window.unavailable:SetPoint("CENTER", window.content, "CENTER", 0, 0)
window.unavailable:SetWidth(460)
window.unavailable:SetJustifyH("CENTER")
window.unavailable:Hide()

window:SetScript("OnShow", function()
    PlaySound("igCharacterInfoOpen")
    lobby.joinedName = lobby.joinedName or WildCardsDB.joinedName
    if join.code:GetText() == "" and WildCardsDB.lastJoinCode then join.code:SetText(WildCardsDB.lastJoinCode) end
    if join.account:GetText() == "" and WildCardsDB.lastJoinAccount then join.account:SetText(WildCardsDB.lastJoinAccount) end
    if not Available() then
        window.unavailable:Show()
        hostPage:Hide()
        joinPage:Hide()
        return
    end
    window.unavailable:Hide()
end)

window:SetScript("OnUpdate", function()
    this.since = (this.since or 0) + arg1
    if this.since >= POLL_SECONDS then
        this.since = 0
        if tabs.selected == "host" and lobby.host and lobby.host.hosting and getn(lobby.calls) == 0 then
            lobby.Refresh()
        end
    end
end)

-- Opens the window on a tab (default: Join while in a friend's world, else Host).
function WC.ShowLobby(tab)
    window:Show()
    if not Available() and not tab then
        return
    end
    if not tab then
        tab = (Available() and WC_Lobby_GetGate()) and "join" or "host"
    end
    tabs:Select(tab)
end

function WC.ToggleLobby()
    if window:IsShown() then window:Hide() else WC.ShowLobby() end
end

-- Esc menu button.
if GameMenuFrame and GameMenuButtonContinue then
    local menuButton = CreateFrame("Button", "GameMenuButtonWildCardsLobby", GameMenuFrame, "GameMenuButtonTemplate")
    menuButton:SetText("Wild Cards Lobby")
    menuButton:SetPoint("TOP", GameMenuButtonContinue, "BOTTOM", 0, -1)
    menuButton:SetScript("OnClick", function()
        HideUIPanel(GameMenuFrame)
        WC.ShowLobby()
    end)
    GameMenuFrame:SetHeight(GameMenuFrame:GetHeight() + 22)
end
