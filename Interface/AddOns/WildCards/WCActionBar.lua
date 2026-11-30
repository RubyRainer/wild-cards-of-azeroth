-- Wild Cards of Azeroth: new abilities go straight onto the action bar.
--
-- When a card teaches a brand-new active spell the server sends
-- WC~learn~<spellId>~<name>. This finds the spell in the spellbook and puts
-- it on the first empty slot of the main bar, then of the bottom left and
-- bottom right bars (showing that bar if it was hidden). Rank-ups need
-- nothing: the game swaps the new rank onto the bar by itself.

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
        if Place(item.name) or item.age >= GIVE_UP_AFTER then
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
