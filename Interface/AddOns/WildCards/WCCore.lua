-- Wild Cards of Azeroth: shared addon code.
--
-- The server talks to the addon in CHAT_MSG_SYSTEM lines that start with
-- "WC~" (fields separated by "~"), and the addon answers with ".wc ..." chat
-- commands. Written against the 1.12 interface API (Lua 5.0) so it runs in
-- the stock client as well as benilla.

WC = {
    handlers = {},
    RARITY = {
        [0] = { name = "Common",    r = 1.00, g = 1.00, b = 1.00, hex = "ffffff" },
        [1] = { name = "Rare",      r = 0.00, g = 0.44, b = 0.87, hex = "0070dd" },
        [2] = { name = "Epic",      r = 0.64, g = 0.21, b = 0.93, hex = "a335ee" },
        [3] = { name = "Legendary", r = 1.00, g = 0.50, b = 0.00, hex = "ff8000" },
    },
    CLASS = {
        [1] = { name = "Warrior", hex = "c79c6e" },
        [2] = { name = "Paladin", hex = "f58cba" },
        [3] = { name = "Hunter",  hex = "abd473" },
        [4] = { name = "Rogue",   hex = "fff569" },
        [5] = { name = "Priest",  hex = "ffffff" },
        [7] = { name = "Shaman",  hex = "0070de" },
        [8] = { name = "Mage",    hex = "69ccf0" },
        [9] = { name = "Warlock", hex = "9482c9" },
        [11] = { name = "Druid",  hex = "ff7d0a" },
    },
    SCHOOL = { [0] = "Physical", [1] = "Holy", [2] = "Fire", [3] = "Nature", [4] = "Frost", [5] = "Shadow", [6] = "Arcane" },
    POWER = { [0] = "Mana", [1] = "Rage", [2] = "Focus", [3] = "Energy" },
    STAT_ICON = {
        [1]  = "Interface\\Icons\\Spell_Holy_BlessingOfStrength",
        [2]  = "Interface\\Icons\\Spell_Holy_BlessingOfAgility",
        [3]  = "Interface\\Icons\\Spell_Holy_WordFortitude",
        [4]  = "Interface\\Icons\\Spell_Holy_MagicalSentry",
        [5]  = "Interface\\Icons\\Spell_Holy_DivineSpirit",
        [10] = "Interface\\Icons\\Spell_Nature_Regeneration",
        [11] = "Interface\\Icons\\INV_Shield_06",
        [12] = "Interface\\Icons\\Spell_Nature_ResistMagic",
        [20] = "Interface\\Icons\\Spell_Holy_SealOfMight",
        [21] = "Interface\\Icons\\Ability_CriticalStrike",
        [30] = "Interface\\Icons\\Spell_Frost_ManaRecharge",
        [31] = "Interface\\Icons\\Ability_Racial_BloodRage",
        [32] = "Interface\\Icons\\Ability_Rogue_Sprint",
        [40] = "Interface\\Icons\\Spell_Holy_SealOfWisdom",
        [41] = "Interface\\Icons\\INV_Misc_Gem_Topaz_01",
        [42] = "Interface\\Icons\\Spell_Shadow_LifeDrain",
    },
    UNKNOWN_ICON = "Interface\\Icons\\INV_Misc_QuestionMark",
    -- Picks waiting, rerolls and banishes, as the server last reported them.
    state = { abilityPicks = 0, statPicks = 0, rerolls = 0, banishes = 0, offerKind = 0, bank = 0, bankMax = 0 },
}

function WC.Split(text, separator)
    local fields = {}
    local start = 1
    while true do
        local found = strfind(text, separator, start, true)
        if not found then
            tinsert(fields, strsub(text, start))
            return fields
        end
        tinsert(fields, strsub(text, start, found - 1))
        start = found + 1
    end
end

function WC.SpellIcon(iconId)
    local path = WC_ICONS and WC_ICONS[tonumber(iconId) or 0]
    return path or WC.UNKNOWN_ICON
end

function WC.Command(text)
    SendChatMessage(".wc " .. text, "SAY")
end

function WC.Print(text)
    DEFAULT_CHAT_FRAME:AddMessage("|cffffd100Wild Cards:|r " .. text)
end

-- Modules register with WC.On("kind", function(fields) ... end); fields[1]
-- is the kind, fields[2..] the values.
function WC.On(kind, handler)
    if not WC.handlers[kind] then
        WC.handlers[kind] = {}
    end
    tinsert(WC.handlers[kind], handler)
end

local function Dispatch(line)
    local fields = WC.Split(strsub(line, 4), "~")
    local list = WC.handlers[fields[1]]
    if not list then
        return
    end
    for _, handler in ipairs(list) do
        handler(fields)
    end
end

-- Keep protocol lines out of the chat window.
local OriginalChatFrame_OnEvent = ChatFrame_OnEvent
function ChatFrame_OnEvent(event)
    if event == "CHAT_MSG_SYSTEM" and arg1 and strsub(arg1, 1, 3) == "WC~" then
        return
    end
    OriginalChatFrame_OnEvent(event)
end

local listener = CreateFrame("Frame", "WildCardsListener")
listener:RegisterEvent("CHAT_MSG_SYSTEM")
listener:RegisterEvent("PLAYER_ENTERING_WORLD")
listener:RegisterEvent("VARIABLES_LOADED")
listener:SetScript("OnEvent", function()
    if event == "CHAT_MSG_SYSTEM" then
        if arg1 and strsub(arg1, 1, 3) == "WC~" then
            Dispatch(arg1)
        end
    elseif event == "VARIABLES_LOADED" then
        if not WildCardsDB then WildCardsDB = {} end
        if not WildCardsCharDB then WildCardsCharDB = {} end
        if WC.OnVariablesLoaded then
            for _, callback in ipairs(WC.OnVariablesLoaded) do
                callback()
            end
        end
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- Ask for everything once the world is up (also after /reload).
        this.syncIn = 1
    end
end)
listener:SetScript("OnUpdate", function()
    if this.syncIn then
        this.syncIn = this.syncIn - arg1
        if this.syncIn <= 0 then
            this.syncIn = nil
            WC.Command("sync")
        end
    end
end)

WC.OnVariablesLoaded = {}
function WC.AfterLoad(callback)
    tinsert(WC.OnVariablesLoaded, callback)
end

WC.On("state", function(f)
    local s = WC.state
    s.abilityPicks = tonumber(f[2]) or 0
    s.statPicks = tonumber(f[3]) or 0
    s.rerolls = tonumber(f[4]) or 0
    s.banishes = tonumber(f[5]) or 0
    s.offerKind = tonumber(f[6]) or 0
    s.bank = tonumber(f[7]) or 0
    s.bankMax = tonumber(f[8]) or 0
    if WC.OnStateChanged then
        WC.OnStateChanged()
    end
end)

WC.On("picked", function(f)
    UIErrorsFrame:AddMessage(f[2] or "", 1, 0.82, 0, 1, 4)
    WC.Print(f[2] or "")
end)

WC.On("err", function(f)
    UIErrorsFrame:AddMessage(f[2] or "", 1, 0.1, 0.1, 1, 3)
end)

SLASH_WILDCARDS1 = "/wc"
SLASH_WILDCARDS2 = "/wildcards"
SlashCmdList["WILDCARDS"] = function(message)
    local command = strlower(message or "")
    if command == "" or command == "open" then
        WC.Command("open")
    elseif command == "deck" or command == "cards" then
        if WC.ToggleDeck then WC.ToggleDeck() end
    elseif command == "lobby" or command == "host" or command == "join" then
        if WC.ToggleLobby then WC.ToggleLobby() end
    elseif command == "gm" then
        if WC.ToggleGMMenu then WC.ToggleGMMenu() end
    elseif command == "bars unlock" then
        if WC.SetBarsLocked then WC.SetBarsLocked(false) end
    elseif command == "bars lock" then
        if WC.SetBarsLocked then WC.SetBarsLocked(true) end
    elseif command == "bars reset" then
        if WC.ResetBars then WC.ResetBars() end
    elseif command == "bars hide" or command == "bars show" then
        if WC.ShowBars then WC.ShowBars(command == "bars show") end
    else
        WC.Print("/wc - show your card pick   /wc deck - your cards   /wc lobby - host or join   /wc gm - GM menu (host)   /wc bars unlock|lock|reset|hide|show")
    end
end
