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
        [32] = "Interface\\Icons\\Ability_Rogue_SliceDice",
        [13] = "Interface\\Icons\\Ability_Rogue_Feint",
        [22] = "Interface\\Icons\\Spell_Fire_Fireball02",
        [23] = "Interface\\Icons\\Ability_Marksmanship",
        [24] = "Interface\\Icons\\Spell_Fire_FlameBolt",
        [25] = "Interface\\Icons\\Spell_Holy_Heal02",
        [26] = "Interface\\Icons\\Spell_Nature_Bloodlust",
        [27] = "Interface\\Icons\\Ability_Rogue_Sprint",
        [28] = "Interface\\Icons\\INV_Misc_PocketWatch_01",
        [40] = "Interface\\Icons\\Spell_Holy_SealOfWisdom",
        [41] = "Interface\\Icons\\INV_Misc_Gem_Topaz_01",
        [42] = "Interface\\Icons\\Spell_Shadow_LifeDrain",
    },
    UNKNOWN_ICON = "Interface\\Icons\\INV_Misc_QuestionMark",
    -- Picks waiting, rerolls and banishes, as the server last reported them.
    state = { abilityPicks = 0, statPicks = 0, rerolls = 0, banishes = 0, offerKind = 0, bank = 0, bankMax = 0, otherPicks = 0 },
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
        -- Quest text appears at once, so Accept and Complete work without
        -- waiting for it to type itself out (the game's "Instant Quest Text"
        -- option; set again here because the saved settings load over it).
        QUEST_FADING_DISABLE = "1"
        if WC.OnVariablesLoaded then
            for _, callback in ipairs(WC.OnVariablesLoaded) do
                callback()
            end
        end
    elseif event == "PLAYER_ENTERING_WORLD" then
        QUEST_FADING_DISABLE = "1"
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
    s.otherPicks = tonumber(f[9]) or 0      -- talent, ultimate, team and pack offers waiting
    if WC.OnStateChanged then
        WC.OnStateChanged()
    end
end)

-- ---------------------------------------------------------------------------
-- What you own: ability cards and stat card totals, for the deck, the book
-- and the pick screen's before/after numbers.
-- ---------------------------------------------------------------------------

WC.owned = {}           -- list of { cardId, spellId, rank, classId, iconId, name }
WC.ownedById = {}       -- cardId -> entry
WC.stats = {}           -- list of { statId, total, cards, name }
WC.statTotals = {}      -- statId -> total percent
WC.OnCardsChanged = {}  -- callbacks after either list changes

local ownedIncoming, statsIncoming

local function CardsChanged()
    for _, callback in ipairs(WC.OnCardsChanged) do
        callback()
    end
end

WC.On("cards", function(f)
    if f[2] == "begin" then
        ownedIncoming = {}
    elseif f[2] == "end" and ownedIncoming then
        WC.owned = ownedIncoming
        WC.ownedById = {}
        for _, card in ipairs(WC.owned) do
            WC.ownedById[card.cardId] = card
            if WildCardsCharDB then
                WildCardsCharDB.seen = WildCardsCharDB.seen or {}
                WildCardsCharDB.seen[card.cardId] = true
            end
        end
        ownedIncoming = nil
        CardsChanged()
    end
end)

WC.On("card", function(f)
    if ownedIncoming then
        tinsert(ownedIncoming, {
            cardId = tonumber(f[2]) or 0,
            spellId = tonumber(f[3]) or 0,
            rank = tonumber(f[4]) or 1,
            classId = tonumber(f[5]) or 0,
            iconId = tonumber(f[6]) or 0,
            name = f[7] or "?",
            talent = f[8] == "t",
            maxRank = tonumber(f[9]) or 0,
            rarity = tonumber(f[10]) or 0,
            school = tonumber(f[11]) or 0,
        })
    end
end)

-- School sets: several ability cards of one school raise its damage.
WC.sets = {}
local setsIncoming
WC.On("sets", function(f)
    if f[2] == "begin" then
        setsIncoming = {}
    elseif f[2] == "end" and setsIncoming then
        WC.sets = setsIncoming
        setsIncoming = nil
        CardsChanged()
    end
end)
WC.On("set", function(f)
    if setsIncoming then
        tinsert(setsIncoming, { school = tonumber(f[2]) or 0, name = f[3] or "?", cards = tonumber(f[4]) or 0,
            bonus = tonumber(f[5]) or 0, nextAt = tonumber(f[6]) or 0, nextBonus = tonumber(f[7]) or 0 })
    end
end)

WC.On("stats", function(f)
    if f[2] == "begin" then
        statsIncoming = {}
    elseif f[2] == "end" and statsIncoming then
        WC.stats = statsIncoming
        WC.statTotals = {}
        for _, stat in ipairs(WC.stats) do
            WC.statTotals[stat.statId] = tonumber(stat.total) or 0
        end
        statsIncoming = nil
        CardsChanged()
    end
end)

WC.On("stat", function(f)
    if statsIncoming then
        tinsert(statsIncoming, { statId = tonumber(f[2]) or 0, total = f[3] or "0", cards = tonumber(f[4]) or 0, name = f[5] or "?" })
    end
end)

-- Cards you have been offered or owned show in the card book; the rest are silhouettes.
function WC.MarkSeen(cardId)
    if WildCardsCharDB and cardId then
        WildCardsCharDB.seen = WildCardsCharDB.seen or {}
        WildCardsCharDB.seen[cardId] = true
    end
end

function WC.Seen(cardId)
    return WildCardsCharDB and WildCardsCharDB.seen and WildCardsCharDB.seen[cardId]
end

-- "12" or "12.5": a percent as the server writes it.
function WC.Num(value)
    value = tonumber(value) or 0
    if value == floor(value) then
        return tostring(value)
    end
    return format("%.1f", value)
end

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
        if WC.ToggleDeck then WC.ToggleDeck("deck") end
    elseif command == "book" then
        if WC.ShowBook then WC.ShowBook() end
    elseif command == "stats" then
        if WC.ToggleDeck then WC.ToggleDeck("stats") end
    elseif command == "autobar off" or command == "autobar on" then
        WildCardsDB.autoBar = command == "autobar on"
        WC.Print("New abilities " .. (WildCardsDB.autoBar and "go onto your action bar." or "stay in your spellbook."))
    elseif command == "gm" or command == "lobby" then
        if WC.ToggleGMMenu then WC.ToggleGMMenu() end
    elseif command == "bars unlock" then
        if WC.SetBarsLocked then WC.SetBarsLocked(false) end
    elseif command == "bars lock" then
        if WC.SetBarsLocked then WC.SetBarsLocked(true) end
    elseif command == "bars reset" then
        if WC.ResetBars then WC.ResetBars() end
    elseif command == "bars hide" or command == "bars show" then
        if WC.ShowBars then WC.ShowBars(command == "bars show") end
    elseif command == "quests" or command == "quests all" then
        if WC.QuestList then WC.QuestList.Command(command == "quests all" and "all" or "") end
    elseif command == "pointer" or command == "pointer reset" then
        if WC.QuestPointer then WC.QuestPointer.Command(command == "pointer reset" and "reset" or "") end
    else
        WC.Print("/wc - your card pick   /wc deck - your cards   /wc book - the card book   /wc stats - stat cards   /wc gm - GM menu (host and co-hosts)   /wc bars unlock|lock|reset|hide|show   /wc autobar on|off   /wc quests [all] - quest list on/off (all: unhide every quest)   /wc pointer [reset] - quest pointer on/off")
    end
end

-- ---------------------------------------------------------------------------
-- Heroes: no classes, so no talent window (talents come from talent cards and
-- show in the deck), and a Hero is called a Hero.
-- ---------------------------------------------------------------------------

WC.HERO = { name = "Hero", hex = "ffd100" }

-- How a player's class reads: every character is a Hero (a warrior underneath).
function WC.PlayerClass(classId)
    if classId == 1 then return WC.HERO end
    return WC.CLASS[classId]
end

function UpdateTalentButton()
    if TalentMicroButton then
        TalentMicroButton:Hide()
        if QuestLogMicroButton then
            QuestLogMicroButton:ClearAllPoints()
            QuestLogMicroButton:SetPoint("BOTTOMLEFT", "TalentMicroButton", "BOTTOMLEFT", 0, 0)
        end
    end
end
WC.AfterLoad(UpdateTalentButton)

-- A Hero is a warrior underneath, and a warrior's main bar swaps to a stance
-- page whenever a "stance" is up, which for a Hero includes paladin auras and
-- other stance-bar spells from cards. Heroes keep one main bar.
local OriginalGetBonusBarOffset = GetBonusBarOffset
function GetBonusBarOffset()
    local _, token = UnitClass("player")
    if token == "WARRIOR" then
        return 0
    end
    return OriginalGetBonusBarOffset()
end
WC.AfterLoad(function()
    if HideBonusActionBar then HideBonusActionBar() end
end)
