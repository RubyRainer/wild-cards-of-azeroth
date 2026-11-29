-- Wild Cards of Azeroth: the lobby panel (Esc menu > Wild Cards Lobby, or /wc lobby).
--
-- Host my world: opens your world to friends and shows the lobby codes to
-- give them; lists who joined, with kick, ban and co-host (GM on your world).
-- Join a friend: enter their code (and password) to play in their world; your
-- characters there stay in their world. Leave takes you back home.
--
-- The panel talks to the Wild Cards agent through the client's WC_Lobby_*
-- functions (crates/wildcards/src/lobby.rs); the stock client has none, so
-- there the panel only explains that hosting needs the Wild Cards client.

local POLL_SECONDS = 4
local MAX_ROWS = 8

local lobby = { tab = "host", host = nil, calls = {} }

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
-- Frame
-- ---------------------------------------------------------------------------

local frame = CreateFrame("Frame", "WildCardsLobbyFrame", UIParent)
frame:SetWidth(400)
frame:SetHeight(470)
frame:SetPoint("CENTER", UIParent, "CENTER", 0, 30)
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
tinsert(UISpecialFrames, "WildCardsLobbyFrame")

frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
frame.title:SetPoint("TOP", frame, "TOP", 0, -18)
frame.title:SetText("Wild Cards Lobby")

frame.close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
frame.close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -6, -6)

frame.status = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
frame.status:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 20, 18)
frame.status:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -20, 18)
frame.status:SetJustifyH("LEFT")

local function Status(text, r, g, b)
    frame.status:SetText(text or "")
    frame.status:SetTextColor(r or 1, g or 0.82, b or 0)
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
    box:SetScript("OnEnterPressed", function() this:ClearFocus() end)
    return box
end

-- Tabs
local hostPanel = CreateFrame("Frame", nil, frame)
hostPanel:SetPoint("TOPLEFT", frame, "TOPLEFT", 20, -76)
hostPanel:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -20, 40)
local joinPanel = CreateFrame("Frame", nil, frame)
joinPanel:SetAllPoints(hostPanel)

local function ShowTab(tab)
    lobby.tab = tab
    if tab == "host" then
        hostPanel:Show()
        joinPanel:Hide()
        frame.hostTab:LockHighlight()
        frame.joinTab:UnlockHighlight()
    else
        hostPanel:Hide()
        joinPanel:Show()
        frame.joinTab:LockHighlight()
        frame.hostTab:UnlockHighlight()
    end
end

frame.hostTab = Button(frame, "Host my world", 170, function() ShowTab("host") end)
frame.hostTab:SetPoint("TOPLEFT", frame, "TOPLEFT", 22, -44)
frame.joinTab = Button(frame, "Join a friend", 170, function() ShowTab("join") end)
frame.joinTab:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -22, -44)

-- ---------------------------------------------------------------------------
-- Host my world
-- ---------------------------------------------------------------------------

local host = {}

host.passwordLabel = Label(hostPanel, "Lobby password (optional)", "GameFontHighlightSmall")
host.passwordLabel:SetPoint("TOPLEFT", hostPanel, "TOPLEFT", 0, 0)
host.password = EditBox(hostPanel, 200)
host.password:SetPoint("TOPLEFT", host.passwordLabel, "BOTTOMLEFT", 0, -4)

host.maxLabel = Label(hostPanel, "Max players", "GameFontHighlightSmall")
host.maxLabel:SetPoint("TOPLEFT", hostPanel, "TOPLEFT", 230, 0)
host.max = EditBox(hostPanel, 60)
host.max:SetPoint("TOPLEFT", host.maxLabel, "BOTTOMLEFT", 0, -4)
host.max:SetText("10")

host.toggle = Button(hostPanel, "Start hosting", 150, nil)
host.toggle:SetPoint("TOPLEFT", host.password, "BOTTOMLEFT", 0, -10)

host.codesLabel = Label(hostPanel, "Give your friends a code:", "GameFontNormal")
host.codesLabel:SetPoint("TOPLEFT", host.toggle, "BOTTOMLEFT", 0, -14)

host.codeRows = {}
for index = 1, 3 do
    local row = {}
    row.kind = Label(hostPanel, "", "GameFontHighlightSmall")
    row.kind:SetWidth(70)
    row.kind:SetPoint("TOPLEFT", host.codesLabel, "BOTTOMLEFT", 0, -8 - (index - 1) * 26)
    row.box = EditBox(hostPanel, 270)
    row.box:SetPoint("LEFT", row.kind, "RIGHT", 6, 0)
    row.box:SetScript("OnEditFocusGained", function() this:HighlightText() end)
    row.box:SetScript("OnTextChanged", function()
        if this.code and this:GetText() ~= this.code then this:SetText(this.code) this:HighlightText() end
    end)
    host.codeRows[index] = row
end

host.notes = Label(hostPanel, "", "GameFontHighlightSmall")
host.notes:SetPoint("TOPLEFT", host.codesLabel, "BOTTOMLEFT", 0, -88)
host.notes:SetWidth(356)
host.notes:SetTextColor(1, 0.6, 0.3)

host.playersLabel = Label(hostPanel, "Players", "GameFontNormal")
host.playersLabel:SetPoint("TOPLEFT", host.notes, "BOTTOMLEFT", 0, -10)

host.rows = {}
for index = 1, MAX_ROWS do
    local row = CreateFrame("Frame", nil, hostPanel)
    row:SetWidth(360)
    row:SetHeight(20)
    row:SetPoint("TOPLEFT", host.playersLabel, "BOTTOMLEFT", 0, -4 - (index - 1) * 21)
    row.name = Label(row, "", "GameFontHighlight")
    row.name:SetPoint("LEFT", row, "LEFT", 0, 0)
    row.name:SetWidth(130)
    row.kick = Button(row, "Kick", 52, function() WC.LobbyHostAction("kick", this:GetParent().id) end)
    row.kick:SetPoint("LEFT", row, "LEFT", 134, 0)
    row.ban = Button(row, "Ban", 60, function()
        local parent = this:GetParent()
        WC.LobbyHostAction(parent.banned and "unban" or "ban", parent.id)
    end)
    row.ban:SetPoint("LEFT", row.kick, "RIGHT", 4, 0)
    row.cohost = Button(row, "Co-host", 100, function()
        local parent = this:GetParent()
        WC.LobbyHostAction("cohost", parent.id, parent.cohost and "0" or "1")
    end)
    row.cohost:SetPoint("LEFT", row.ban, "RIGHT", 4, 0)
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
        elseif f[1] == "code" then
            tinsert(state.codes, { kind = f[2], code = f[3], address = f[4] })
        elseif f[1] == "note" then
            tinsert(state.notes, f[2])
        elseif f[1] == "player" then
            tinsert(state.players, { id = f[2], name = f[3], online = f[4] == "1", cohost = f[5] == "1", banned = f[6] == "1" })
        end
    end
    lobby.host = state

    host.toggle:SetText(state.hosting and "Stop hosting" or "Start hosting")
    local kinds = { internet = "Internet", vpn = "VPN", lan = "Same home" }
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
    host.codesLabel:SetText(state.hosting and "Give your friends a code:" or "Start hosting to get a code for your friends.")
    host.notes:SetText(state.hosting and table.concat(state.notes, "\n") or "")

    host.playersLabel:SetText("Players" .. (state.hosting and (" (" .. (state.connected + 1) .. "/" .. state.max .. " with you)") or ""))
    for index = 1, MAX_ROWS do
        local row, player = host.rows[index], state.players[index]
        if player then
            row.id = player.id
            row.banned = player.banned
            row.cohost = player.cohost
            local color = player.banned and "|cffff4040" or (player.online and "|cff20ff20" or "|cff888888")
            row.name:SetText(color .. player.name .. "|r" .. (player.cohost and " |cffffd100[Co-host]|r" or ""))
            row.ban:SetText(player.banned and "Unban" or "Ban")
            row.cohost:SetText(player.cohost and "Not co-host" or "Co-host")
            if player.online then row.kick:Enable() else row.kick:Disable() end
            row:Show()
        else
            row:Hide()
        end
    end
end

local function RefreshHost()
    Call("GET", "/host", nil, function(lines, problem)
        if problem then
            Status(problem, 1, 0.3, 0.3)
            return
        end
        ShowHostState(lines)
    end)
end

function WC.LobbyHostAction(action, id, on)
    Call("POST", "/host/" .. action, { id = id, on = on }, function(lines, problem)
        if problem then
            Status(problem, 1, 0.3, 0.3)
            return
        end
        ShowHostState(lines)
        local done = { kick = "Kicked.", ban = "Banned: they can't rejoin this world.", unban = "Unbanned.",
            cohost = on == "1" and "Co-host: they get GM powers in your world after their next login." or "No longer a co-host." }
        Status(done[action] or "", 0.1, 1, 0.1)
    end)
end

host.toggle:SetScript("OnClick", function()
    if lobby.host and lobby.host.hosting then
        Status("Stopping...")
        Call("POST", "/host/close", nil, function(lines, problem)
            if problem then Status(problem, 1, 0.3, 0.3) return end
            ShowHostState(lines)
            Status("You stopped hosting. Friends in your world were sent home.")
        end)
    else
        Status("Opening your world to friends...")
        Call("POST", "/host/open", { password = host.password:GetText(), max = host.max:GetText(), name = UnitName("player") }, function(lines, problem)
            if problem then Status(problem, 1, 0.3, 0.3) return end
            ShowHostState(lines)
            Status("You're hosting! Friends join with a code. You have GM powers in your world.", 0.1, 1, 0.1)
        end)
    end
end)

-- ---------------------------------------------------------------------------
-- Join a friend
-- ---------------------------------------------------------------------------

local join = {}

join.codeLabel = Label(joinPanel, "Lobby code (or address)", "GameFontHighlightSmall")
join.codeLabel:SetPoint("TOPLEFT", joinPanel, "TOPLEFT", 0, 0)
join.code = EditBox(joinPanel, 356)
join.code:SetPoint("TOPLEFT", join.codeLabel, "BOTTOMLEFT", 0, -4)

join.passwordLabel = Label(joinPanel, "Lobby password (if they set one)", "GameFontHighlightSmall")
join.passwordLabel:SetPoint("TOPLEFT", join.code, "BOTTOMLEFT", 0, -10)
join.password = EditBox(joinPanel, 200)
join.password:SetPoint("TOPLEFT", join.passwordLabel, "BOTTOMLEFT", 0, -4)

join.button = Button(joinPanel, "Join", 150, nil)
join.button:SetPoint("TOPLEFT", join.password, "BOTTOMLEFT", 0, -12)

join.help = Label(joinPanel, "You'll log out and arrive at your friend's character screen. Characters you make there live in their world. Come back here and click Leave to go home.", "GameFontHighlightSmall")
join.help:SetPoint("TOPLEFT", join.button, "BOTTOMLEFT", 0, -14)
join.help:SetWidth(356)

join.joinedText = Label(joinPanel, "", "GameFontNormalLarge")
join.joinedText:SetPoint("TOPLEFT", joinPanel, "TOPLEFT", 0, -10)
join.joinedText:SetWidth(356)
join.leave = Button(joinPanel, "Leave and go home", 180, nil)
join.leave:SetPoint("TOPLEFT", join.joinedText, "BOTTOMLEFT", 0, -16)

local function JoinedView()
    local gate = Available() and WC_Lobby_GetGate() or nil
    local joined = gate ~= nil
    for _, part in ipairs({ join.codeLabel, join.code, join.passwordLabel, join.password, join.button, join.help }) do
        if joined then part:Hide() else part:Show() end
    end
    if joined then
        join.joinedText:SetText("You're playing in " .. (lobby.joinedName or "a friend") .. "'s world.")
        join.joinedText:Show()
        join.leave:Show()
    else
        join.joinedText:Hide()
        join.leave:Hide()
    end
    return joined
end

local function SwitchWorlds(message)
    Status(message, 0.1, 1, 0.1)
    WC_Lobby_RequestSwitch()
    Logout()
end

join.button:SetScript("OnClick", function()
    local code = join.code:GetText()
    if code == "" then
        Status("Enter the lobby code your friend gave you.", 1, 0.3, 0.3)
        return
    end
    join.button:Disable()
    Status("Asking your friend's world to let you in...")
    Call("POST", "/join", { code = code, password = join.password:GetText(), name = UnitName("player") }, function(lines, problem)
        join.button:Enable()
        local f = lines and lines[1]
        if problem or not f or f[1] ~= "joined" then
            Status(problem or "Couldn't join.", 1, 0.3, 0.3)
            return
        end
        lobby.joinedName = f[6]
        WildCardsDB.joinedName = f[6]
        WC_Lobby_SetGate(f[2], f[3], f[4], f[5])
        SwitchWorlds("Joining " .. (f[6] or "your friend") .. "'s world...")
    end)
end)

join.leave:SetScript("OnClick", function()
    Call("POST", "/join/leave", nil, function() end)
    WC_Lobby_SetGate(nil)
    lobby.joinedName = nil
    WildCardsDB.joinedName = nil
    SwitchWorlds("Going back to your own world...")
end)

-- ---------------------------------------------------------------------------
-- Opening the panel
-- ---------------------------------------------------------------------------

frame:SetScript("OnShow", function()
    Status("")
    if not Available() then
        hostPanel:Hide()
        joinPanel:Hide()
        frame.hostTab:Disable()
        frame.joinTab:Disable()
        Status("Hosting and joining need the Wild Cards client (WildCardsOfAzeroth.exe) and its launcher.", 1, 0.3, 0.3)
        return
    end
    lobby.joinedName = lobby.joinedName or WildCardsDB.joinedName
    if JoinedView() then
        ShowTab("join")
    else
        ShowTab(lobby.tab)
        RefreshHost()
    end
end)

frame:SetScript("OnUpdate", function()
    this.since = (this.since or 0) + arg1
    if this.since >= POLL_SECONDS then
        this.since = 0
        if lobby.tab == "host" and lobby.host and lobby.host.hosting and getn(lobby.calls) == 0 then
            RefreshHost()
        end
    end
end)

function WC.ToggleLobby()
    if frame:IsShown() then frame:Hide() else frame:Show() end
end

-- Esc menu button.
if GameMenuFrame and GameMenuButtonContinue then
    local menuButton = CreateFrame("Button", "GameMenuButtonWildCardsLobby", GameMenuFrame, "GameMenuButtonTemplate")
    menuButton:SetText("Wild Cards Lobby")
    menuButton:SetPoint("TOP", GameMenuButtonContinue, "BOTTOM", 0, -1)
    menuButton:SetScript("OnClick", function()
        HideUIPanel(GameMenuFrame)
        WC.ToggleLobby()
    end)
    GameMenuFrame:SetHeight(GameMenuFrame:GetHeight() + 22)
end
