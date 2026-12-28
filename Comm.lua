-- Shares scores with party members who also have Ledgeline.
-- Only numbers are sent, and only over the hidden add-on channel, never in chat.
local _, ns = ...

local Comm = { peers = {} }
ns.Comm = Comm
local PREFIX = "Ledgeline"
local MIN_GAP = 3 -- seconds between score messages
local BURST = 8   -- the game allows 10 at once and then one per second

local function InParty()
    return IsInGroup(LE_PARTY_CATEGORY_HOME or 1)
end

Comm.InParty = InParty

local queue, order = {}, {}
local budget, budgetAt = BURST, 0

local function Pump()
    local now = GetTime()
    budget, budgetAt = math.min(BURST, budget + (now - budgetAt) / 1.1), now
    if not InParty() then queue, order = {}, {} end
    while #order > 0 and budget >= 1 do
        local key = table.remove(order, 1)
        C_ChatInfo.SendAddonMessage(PREFIX, queue[key], "PARTY")
        queue[key], budget = nil, budget - 1
    end
    if #order > 0 and not Comm.pumping then
        Comm.pumping = true
        C_Timer.After(1.2, function()
            Comm.pumping = false
            Pump()
        end)
    end
end

-- A newer message with the same key replaces one still waiting.
function Comm:Queue(key, msg)
    if not InParty() then return end
    if not queue[key] then order[#order + 1] = key end
    queue[key] = msg
    Pump()
end

function Comm:SendScore()
    if self.queued or not InParty() then return end
    self.queued = true
    local wait = math.max(0.1, (self.lastSent or -MIN_GAP) + MIN_GAP - GetTime())
    C_Timer.After(wait, function()
        self.queued = false
        self.lastSent = GetTime()
        -- "S" is the on-foot score, unchanged from 0.1.0. That version ignores "M".
        local s, m = ns.db.foot.session, ns.db.mount.session
        self:Queue("S", ("S:%d:%d:%d"):format(s.score, s.best, s.tricks))
        if ns.db.mounted then self:Queue("M", ("M:%d:%d:%d"):format(m.score, m.best, m.tricks)) end
        self:Queue("R", ("R:%d"):format((ns.Rank())))
    end)
end

---------------------------------------------------------------- who is who
-- WoW: Forever has first and last names: UnitName gives "Pegga", "Pete" but messages come
-- from "Pegga Pete". Other clients give "Ann", "Realm" and "Ann-Realm". Leaving out spaces
-- and dashes turns all of these into one key per player.
local function Norm(text) return (text:gsub("[%s%-]+", "")) end

local function HasSurnames()
    if RegionalUniqueNamesEnabled and RegionalUniqueNamesEnabled() then return true end
    local _, second = UnitName("player") -- never a realm for yourself
    return ns.Plain(second) ~= nil and second ~= ""
end

-- First name, second part, and the full name as text.
local function UnitNames(unit)
    local first, second = UnitName(unit)
    first, second = ns.Plain(first), ns.Plain(second)
    if not first or first == UNKNOWNOBJECT then return end
    if HasSurnames() then
        return first, second, second and second ~= "" and first .. " " .. second or first
    end
    if not second or second == "" then second = GetNormalizedRealmName and GetNormalizedRealmName() end
    return first, second, second and second ~= "" and first .. "-" .. second or first
end

function Comm.UnitKey(unit)
    local _, _, full = UnitNames(unit)
    return full and Norm(full)
end

-- You and your party: key -> { unit, first, second, full }
function Comm.Roster()
    local list = {}
    for i = 0, 4 do
        local unit = i == 0 and "player" or "party" .. i
        if i == 0 or UnitExists(unit) then
            local first, second, full = UnitNames(unit)
            if full then list[Norm(full)] = { unit = unit, first = first, second = second, full = full } end
        end
    end
    return list
end

Comm.KeyOf = Norm
local labels = {}

-- Short name for the screen: the first name, or the full name if two players share it.
function Comm.Label(key)
    local roster = Comm.Roster()
    local me = roster[key]
    if not me then return labels[key] or key end
    local label = me.first
    for other, p in pairs(roster) do
        if other ~= key and p.first == me.first then label = me.full end
    end
    labels[key] = label
    return label
end

-- Turn a message sender into the same key the party list uses.
function Comm.SenderKey(sender)
    local roster = Comm.Roster()
    local name = sender:match("^([^%-]+ [^%-]+)%-") or sender -- "First Last-Realm"
    local key = Norm(name)
    if roster[key] then return key end
    local first = name:match("^[^%s%-]+")
    local match, count
    for other, p in pairs(roster) do
        -- One side may leave the second part out. Accept that only if it is unambiguous.
        if p.first == first and (first == name or not p.second or p.second == "") then
            match, count = other, (count or 0) + 1
        end
    end
    if count == 1 then return match end
    labels[key] = name
    return key
end

function Comm:Receive(prefix, msg, channel, sender)
    if not (ns.Plain(prefix) and ns.Plain(msg) and ns.Plain(sender)) then return end
    if prefix ~= PREFIX or channel ~= "PARTY" then return end
    sender = Comm.SenderKey(sender)
    if sender == Comm.UnitKey("player") then return end -- the game echoes our own messages
    if msg == "H" then
        self:SendScore()
        ns.Run:Hello()
        ns.Horse:Hello(sender)
        return
    end
    -- C: run invitation, P: run score, T: shared spot, R: rank. Older versions ignore these.
    local letter, rest = msg:match("^([CPTR]):(.+)$")
    if letter == "C" then return ns.Run:ReceiveOffer(sender, rest)
    elseif letter == "P" then return ns.Run:ReceiveScore(sender, rest)
    elseif letter == "T" then return ns.Spots:Receive(sender, rest) end
    -- G: game invitation, J: join, Q: quit, O: players in turn order, B: state, K: answer.
    local horse, body = msg:match("^([GJQOBK]):(.+)$")
    if horse then return ns.Horse:Receive(horse, sender, body) end
    if letter == "R" then
        local peer = self.peers[sender] or {}
        self.peers[sender] = peer
        peer.rank = ns.RankName(tonumber(rest:match("^%d$")))
        return ns.UI:Refresh()
    end
    local kind, score, best, tricks = msg:match("^([SM]):(%d+):(%d+):(%d+)$")
    if not score or #msg > 60 then return end
    local peer = self.peers[sender] or {}
    self.peers[sender] = peer
    peer[kind == "M" and "mount" or "foot"] = { score = tonumber(score), best = tonumber(best), tricks = tonumber(tricks) }
    ns.UI:Refresh()
end

function Comm:RosterChanged()
    if self.pending then return end
    self.pending = true
    C_Timer.After(2, function()
        self.pending = false
        local size = GetNumGroupMembers()
        if InParty() and size > (self.size or 0) then
            self:Queue("H", "H")
            self:SendScore()
        end
        self.size = size
        ns.UI:Refresh()
    end)
end

-- You plus everyone in the party, highest score first. No data means no add-on.
function Comm:Leaderboard(mode)
    local s = ns.db[mode].session
    local list = { { name = Comm.Label(Comm.UnitKey("player")), me = true, rank = ns.RankName((ns.Rank())), score = s.score, best = s.best, tricks = s.tricks } }
    if InParty() then
        for i = 1, 4 do
            local unit = "party" .. i
            if UnitExists(unit) then
                local key = Comm.UnitKey(unit)
                local peer = key and self.peers[key]
                local p = peer and peer[mode]
                list[#list + 1] = { name = key and Comm.Label(key) or "?", installed = peer ~= nil, rank = peer and peer.rank, score = p and p.score,
                    best = p and p.best, tricks = p and p.tricks }
            end
        end
    end
    table.sort(list, function(a, b)
        if (a.score or -1) ~= (b.score or -1) then return (a.score or -1) > (b.score or -1) end
        return a.name < b.name
    end)
    return list
end

function Comm:Init()
    C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
    self:RosterChanged()
end
