-- Wild Cards of Azeroth: the quest helper's core.
--
-- Reads the quest log quest by quest id (the client's WC_GetQuestLogQuestID; 1.12
-- itself only gives titles) and WCQuestDB.lua (where each quest is done, in world
-- yards) into WC.Quests.list: the quests in the order the list on the right
-- (WCQuestList.lua) and the map (WCQuestMap.lua) number them, each with the places
-- still to go. The pointer (WCQuestPointer.lua) heads for the quest you click, or
-- the nearest one until you do.

if not WC_GetQuestLogQuestID then
    return      -- a client without the Wild Cards quest calls (the stock one)
end

local Q = { list = {}, hiddenCount = 0, listeners = {} }
WC.Quests = Q

local KIND = { monster = "m", item = "i", object = "o", event = "e" }
local FAR = 1e15
local REFRESH = 3          -- seconds between reads while nothing happens
local SETTLE = 0.3         -- seconds to wait after a quest log change

-- ---- Places ------------------------------------------------------------------------

local parsed = { c = {}, o = {}, a = {} }

-- The points of one reference from the database ("c123" a creature's spawns, "o45" an
-- object's, "a6" a place to explore), parsed once.
local function PointsOf(ref)
    local kind, id = strsub(ref, 1, 1), tonumber(strsub(ref, 2))
    local cache = parsed[kind]
    if not cache or not id or not WC_QDB then
        return nil
    end
    local points = cache[id]
    if points then
        return points
    end
    points = {}
    local text = WC_QDB[kind] and WC_QDB[kind][id]
    if text then
        if kind == "a" then
            local _, _, m, x, y, r = strfind(text, "(%-?%d+),(%-?%d+),(%-?%d+),(%d+)")
            if m then
                tinsert(points, { m = tonumber(m), x = tonumber(x), y = tonumber(y), r = tonumber(r) })
            end
        else
            for m, x, y in string.gfind(text, "(%-?%d+),(%-?%d+),(%-?%d+)") do
                tinsert(points, { m = tonumber(m), x = tonumber(x), y = tonumber(y) })
            end
        end
    end
    cache[id] = points
    return points
end

local function AddPlaces(into, refs)
    if not refs then
        return
    end
    for ref in string.gfind(refs, "[^,]+") do
        local points = PointsOf(ref)
        if points then
            for _, p in ipairs(points) do
                tinsert(into, p)
            end
        end
    end
end

-- ---- Where the player is -------------------------------------------------------------

-- map id, x, y in world yards, or nothing.
function Q.Player()
    if WC_GetPlayerWorldPosition then
        return WC_GetPlayerWorldPosition()
    end
end

-- Squared yards from (m, x, y) to a point; FAR on another map.
function Q.Distance2(m, x, y, p)
    if not m or p.m ~= m then
        return FAR
    end
    local dx, dy = p.x - x, p.y - y
    return dx * dx + dy * dy
end

-- A quest's point nearest to (m, x, y), and its squared distance.
function Q.Nearest(entry, m, x, y)
    local best, bestD = nil, FAR
    for _, p in ipairs(entry.points) do
        local d = Q.Distance2(m, x, y, p)
        if d < bestD then
            best, bestD = p, d
        end
    end
    return best, bestD
end

-- ---- Reading the quest log ----------------------------------------------------------

-- "Kobold Vermin slain: 3/10" reads "3/10 Kobold Vermin slain", as in the list.
local function Objective(text)
    local _, _, name, have = strfind(text or "", "^(.-):%s*(%d+%s*/%s*%d+)%s*$")
    if name then
        return have .. " " .. name
    end
    return text or ""
end

local readAt = 0
local said = {}     -- quest -> its objectives text, for quests with nothing to count

local function ReadLog()
    local hidden = WildCardsCharDB and WildCardsCharDB.questHidden or {}
    -- GetNumQuestLogEntries counts the rows you can see, but an index reaches every row:
    -- the quests under folded headers come after them (as in 1.12 itself), so the log is
    -- read whole without unfolding anything.
    local visible = GetNumQuestLogEntries()
    local selected = GetQuestLogSelection()
    local reselect = false

    local all, zone = {}, nil
    for i = 1, 100 do
        local title, level, _, isHeader, _, isComplete = GetQuestLogTitle(i)
        if not title then
            break
        end
        if i > visible then
            zone = nil      -- a folded quest: its header is somewhere above
        end
        if isHeader then
            zone = title
        else
            local id = WC_GetQuestLogQuestID and WC_GetQuestLogQuestID(i)
            local e = {
                index = i, id = id, title = title, level = level, zone = zone,
                complete = isComplete == 1, failed = isComplete == -1,
                hidden = id and hidden[id], lines = {}, points = {},
            }
            local boards = GetNumQuestLeaderBoards(i) or 0
            local open, openCount = {}, 0
            for j = 1, boards do
                local text, kind, done = GetQuestLogLeaderBoard(j, i)
                tinsert(e.lines, { text = Objective(text), done = done })
                local k = KIND[kind] or "?"
                open[k] = open[k] or {}
                tinsert(open[k], not done)
                if not done then
                    openCount = openCount + 1
                end
            end
            if e.failed then
                e.lines = { { text = "Failed", failed = true } }
            elseif boards == 0 then
                -- A quest with nothing to count says what to do ("Speak with ..."): the
                -- quest log tells only the selected quest's text, so it's read once.
                local key = id or title
                if not said[key] then
                    SelectQuestLogEntry(i)
                    local _, objectives = GetQuestLogQuestText()
                    said[key] = objectives or ""
                    reselect = true
                end
                e.lines = { { text = said[key] } }
            elseif e.complete or openCount == 0 then
                e.lines = { { text = "Ready to hand in" } }
            end

            local data = id and WC_QDB and WC_QDB.q[id]
            if data and not e.failed then
                if e.complete or (boards > 0 and openCount == 0) then
                    e.handIn = true
                    AddPlaces(e.points, data[1])
                else
                    -- The log counts each kind of objective in the quest's order.
                    local seen, every = {}, {}
                    for d = 2, table.getn(data) do
                        local _, _, k, refs = strfind(data[d], "^(%a):(.*)$")
                        if k then
                            seen[k] = (seen[k] or 0) + 1
                            tinsert(every, refs)
                            if boards == 0 or (open[k] and open[k][seen[k]]) then
                                AddPlaces(e.points, refs)
                            end
                        end
                    end
                    if table.getn(e.points) == 0 then
                        -- The log and the database disagree: look everywhere it's done.
                        for _, refs in ipairs(every) do
                            AddPlaces(e.points, refs)
                        end
                    end
                    if table.getn(e.points) == 0 then
                        e.handIn = true
                        AddPlaces(e.points, data[1])
                    end
                end
            end
            tinsert(all, e)
        end
    end

    if reselect and selected and selected > 0 then
        SelectQuestLogEntry(selected)
    end
    readAt = GetTime()
    return all
end

-- ---- The list and its numbers --------------------------------------------------------

local lastSet, lastZone = "", ""

function Q.Rebuild(resort)
    if not GetNumQuestLogEntries then
        return
    end
    local all = ReadLog()
    local m, x, y = Q.Player()

    local visible, set = {}, ""
    Q.hiddenCount = 0
    for _, e in ipairs(all) do
        local _, d = Q.Nearest(e, m, x, y)
        e.distance = d
        if e.hidden then
            Q.hiddenCount = Q.hiddenCount + 1
        else
            tinsert(visible, e)
            set = set .. (e.id or e.title) .. (e.handIn and "?" or "") .. ","
        end
    end

    -- Numbers stay put while you walk: the order is the nearest first, worked out again
    -- when a quest comes, goes or is done, or you change zone.
    local zone = GetRealZoneText and GetRealZoneText() or ""
    if resort or set ~= lastSet or zone ~= lastZone or not Q.order then
        table.sort(visible, function(a, b)
            if a.distance ~= b.distance then
                return a.distance < b.distance
            end
            return a.index < b.index
        end)
        Q.order = {}
        for n, e in ipairs(visible) do
            Q.order[e.id or e.title] = n
        end
        lastSet, lastZone = set, zone
    else
        table.sort(visible, function(a, b)
            local oa, ob = Q.order[a.id or a.title] or 999, Q.order[b.id or b.title] or 999
            if oa ~= ob then
                return oa < ob
            end
            return a.index < b.index
        end)
    end

    local number, shape = 0, Q.hiddenCount .. "|"
    for _, e in ipairs(visible) do
        if not e.handIn then
            number = number + 1
            e.number = number
        end
        shape = shape .. (e.id or e.title) .. ":" .. Q.Badge(e) .. ":"
        for _, l in ipairs(e.lines) do
            shape = shape .. (l.done and "+" or "-") .. l.text .. ";"
        end
    end
    Q.list = visible
    -- The list and the map only change when what they show does.
    if shape ~= Q.shape or resort then
        Q.shape = shape
        Q.Changed()
    end
end

function Q.Changed()
    for _, fn in ipairs(Q.listeners) do
        fn()
    end
end

-- Calls fn() after every read of the quest log.
function Q.OnChange(fn)
    tinsert(Q.listeners, fn)
end

-- The badge text: the quest's number, or ? where it's handed in.
function Q.Badge(e)
    return e.handIn and "?" or tostring(e.number or "")
end

-- ---- What the pointer heads for -----------------------------------------------------

function Q.Find(id)
    for _, e in ipairs(Q.list) do
        if (e.id or e.title) == id then
            return e
        end
    end
end

-- The quest you clicked, else (or while it's somewhere else in the world) the nearest
-- quest with somewhere to go.
function Q.Target()
    local m, x, y = Q.Player()
    local picked = WildCardsCharDB and WildCardsCharDB.questPicked
    local e = picked and Q.Find(picked)
    if e then
        local _, d = Q.Nearest(e, m, x, y)
        if d < FAR then
            return e
        end
    end
    local best, bestD = nil, FAR
    for _, q in ipairs(Q.list) do
        local _, d = Q.Nearest(q, m, x, y)
        if d < bestD then
            best, bestD = q, d
        end
    end
    return best
end

function Q.Pick(e)
    if not WildCardsCharDB then
        return
    end
    WildCardsCharDB.questPicked = e and (e.id or e.title) or nil
    Q.Changed()
end

function Q.IsPicked(e)
    return WildCardsCharDB and WildCardsCharDB.questPicked == (e.id or e.title)
end

-- Shift-click: out of the list (and off the map) until shift-clicked in the quest log.
function Q.SetHidden(id, hide)
    if not id or not WildCardsCharDB then
        return
    end
    WildCardsCharDB.questHidden = WildCardsCharDB.questHidden or {}
    WildCardsCharDB.questHidden[id] = hide and true or nil
    Q.Rebuild()
end

function Q.ShowAll()
    if WildCardsCharDB then
        WildCardsCharDB.questHidden = {}
    end
    Q.Rebuild()
end

-- ---- Keeping it current -------------------------------------------------------------

local driver = CreateFrame("Frame")
driver:RegisterEvent("QUEST_LOG_UPDATE")
driver:RegisterEvent("UNIT_QUEST_LOG_CHANGED")
driver:RegisterEvent("PLAYER_ENTERING_WORLD")
driver:RegisterEvent("ZONE_CHANGED_NEW_AREA")
driver:SetScript("OnEvent", function()
    Q.dueAt = math.min(Q.dueAt or 1e9, GetTime() + SETTLE)
end)
driver:SetScript("OnUpdate", function()
    local now = GetTime()
    if not WildCardsCharDB then
        return
    end
    if now >= (Q.dueAt or 0) or now - readAt >= REFRESH then
        Q.dueAt = 1e9
        Q.Rebuild()
    end
end)

-- Shift-click in the quest log puts a quest back in the list, or takes it out (it used
-- to add it to 1.12's quest watch, which the list replaces).
local OriginalTitleClick = QuestLogTitleButton_OnClick
function QuestLogTitleButton_OnClick(button)
    if IsShiftKeyDown() and not this.isHeader and not ChatFrameEditBox:IsVisible() and WC_GetQuestLogQuestID then
        local index = this:GetID() + FauxScrollFrame_GetOffset(QuestLogListScrollFrame)
        local id = WC_GetQuestLogQuestID(index)
        if id then
            local hidden = WildCardsCharDB and WildCardsCharDB.questHidden and WildCardsCharDB.questHidden[id]
            Q.SetHidden(id, not hidden)
            local title = GetQuestLogTitle(index) or ""
            UIErrorsFrame:AddMessage(hidden and (title .. ": back in your list") or (title .. ": hidden from your list"), 1, 0.82, 0, 1, 3)
            QuestLog_SetSelection(index)
            QuestLog_Update()
            return
        end
    end
    OriginalTitleClick(button)
end
