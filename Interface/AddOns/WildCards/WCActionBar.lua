-- Wild Cards of Azeroth: new abilities go straight onto the action bar.
--
-- When a card teaches a brand-new active spell the server sends
-- WC~learn~<spellId>~<name>. This finds the spell in the spellbook and puts
-- it on the first empty slot of the main bar, then of the bottom left and
-- bottom right bars (showing that bar if it was hidden).
--
-- When a card ranks a spell up the server sends
-- WC~rankup~<oldSpellId,...>~<newSpellId>~<rank>~<name>, and every slot
-- holding one of the old ranks gets the new one (the game itself only does that for a few
-- spells). The client's WC_GetActionSpell says which spell a slot holds.

local SLOT_RANGES = {
    { first = 1,  last = 12 },              -- the main bar, page 1
    { first = 61, last = 72, bar = 1 },     -- MultiBarBottomLeft
    { first = 49, last = 60, bar = 2 },     -- MultiBarBottomRight
}
local RETRY_EVERY, GIVE_UP_AFTER = 0.25, 6

local pending = {}

local function FindInBook(name)
    local found
    for tab = 1, GetNumSpellTabs() do
        local _, _, offset, count = GetSpellTabInfo(tab)
        for index = offset + 1, offset + count do
            if GetSpellName(index, BOOKTYPE_SPELL) == name then
                found = index   -- the book lists ranks low to high: keep the last
            end
        end
    end
    return found
end

local function EmptySlot()
    for _, range in ipairs(SLOT_RANGES) do
        for slot = range.first, range.last do
            if not HasAction(slot) then
                return slot, range.bar
            end
        end
    end
end

local function ShowBar(bar)
    local name = "SHOW_MULTI_ACTIONBAR_" .. bar
    if getglobal(name) then
        return
    end
    setglobal(name, 1)
    if MultiActionBar_Update then MultiActionBar_Update() end
    if UIParent_ManageFramePositions then UIParent_ManageFramePositions() end
end

-- true when done (placed, or nothing to place); false to try again later.
local function Place(name)
    if (CursorHasItem and CursorHasItem()) or (CursorHasSpell and CursorHasSpell()) then
        return false    -- the player is dragging something: don't drop it
    end
    local index = FindInBook(name)
    if not index then
        return false    -- the spellbook hasn't caught up yet
    end
    if IsSpellPassive(index, BOOKTYPE_SPELL) then
        return true
    end
    local slot, bar = EmptySlot()
    if not slot then
        WC.Print(name .. " is in your spellbook: your action bars are full.")
        return true
    end
    PickupSpell(index, BOOKTYPE_SPELL)
    PlaceAction(slot)
    ClearCursor()
    if bar then
        ShowBar(bar)
    end
    return true
end

-- The spellbook's entries for a spell, the highest rank first.
local function BookEntries(name)
    local found = {}
    for tab = 1, GetNumSpellTabs() do
        local _, _, offset, count = GetSpellTabInfo(tab)
        for index = offset + 1, offset + count do
            if GetSpellName(index, BOOKTYPE_SPELL) == name then
                tinsert(found, 1, index)
            end
        end
    end
    return found
end

-- true when done; false to try again later (the spellbook hasn't the new rank yet).
local function SwapRank(item)
    if not WC_GetActionSpell then
        return true
    end
    if (CursorHasItem and CursorHasItem()) or (CursorHasSpell and CursorHasSpell()) then
        return false
    end
    local slots = {}
    for slot = 1, 120 do
        local spell = WC_GetActionSpell(slot)
        if spell and item.old[spell] then
            tinsert(slots, slot)
        end
    end
    if getn(slots) == 0 then
        return true     -- not on the bars (or the game moved it already)
    end
    local entries = BookEntries(item.name)
    -- The book's entry for the new rank: its rank text says so, and placing it
    -- shows its spell id. Try "Rank <n>" first, then the rest, highest first.
    local wanted = "Rank " .. item.rank
    table.sort(entries, function(a, b)
        local _, ra = GetSpellName(a, BOOKTYPE_SPELL)
        local _, rb = GetSpellName(b, BOOKTYPE_SPELL)
        if (ra == wanted) ~= (rb == wanted) then
            return ra == wanted
        end
        return a > b
    end)
    local first = slots[1]
    local firstSpell = WC_GetActionSpell(first)
    for _, index in ipairs(entries) do
        PickupSpell(index, BOOKTYPE_SPELL)
        PlaceAction(first)
        ClearCursor()
        if WC_GetActionSpell(first) == item.new then
            for k = 2, getn(slots) do
                PickupSpell(index, BOOKTYPE_SPELL)
                PlaceAction(slots[k])
                ClearCursor()
            end
            return true
        end
    end
    -- None of them was the new rank yet: put the old one back and wait.
    for _, index in ipairs(entries) do
        PickupSpell(index, BOOKTYPE_SPELL)
        PlaceAction(first)
        ClearCursor()
        if WC_GetActionSpell(first) == firstSpell then
            break
        end
    end
    return false
end

local frame = CreateFrame("Frame", "WildCardsActionBarPlacer")
frame:Hide()
frame:SetScript("OnUpdate", function()
    this.wait = (this.wait or 0) - arg1
    if this.wait > 0 then
        return
    end
    this.wait = RETRY_EVERY
    for i = getn(pending), 1, -1 do
        local item = pending[i]
        item.age = item.age + RETRY_EVERY
        local done
        if item.new then
            done = SwapRank(item)
        else
            done = Place(item.name)
        end
        if done or item.age >= GIVE_UP_AFTER then
            tremove(pending, i)
        end
    end
    if getn(pending) == 0 then
        this:Hide()
    end
end)

WC.On("learn", function(f)
    if WildCardsDB and WildCardsDB.autoBar == false then
        return
    end
    local name = f[3]
    if name and name ~= "" then
        tinsert(pending, { name = name, age = 0 })
        frame.wait = 0.1
        frame:Show()
    end
end)

WC.On("rankup", function(f)
    local old, new, rank, name = {}, tonumber(f[3]), f[4], f[5]
    for id in string.gfind(f[2] or "", "%d+") do
        old[tonumber(id)] = true
    end
    if next(old) and new and name and name ~= "" then
        tinsert(pending, { name = name, old = old, new = new, rank = rank or "", age = 0 })
        frame.wait = 0.1
        frame:Show()
    end
end)
