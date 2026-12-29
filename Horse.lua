-- H-O-R-S-E: one player sets a chain of tricks, everyone else gets one try to copy it.
--
-- One player's add-on, the host, keeps time and deals out letters. It sends the whole
-- game state after every change, so any other player can take over if the host goes away,
-- and a player who reloads can pick the game up again.
local _, ns = ...

local Horse = {}
ns.Horse = Horse

local WORDS = { "HORSE", "PONY", "PIG" }
local LOBBY, SET_TIME, COPY_TIME, PAUSE = 20, 30, 45, 4
local GRACE = 20        -- extra time to finish a combo that was already going
local MAX_CHAIN, MAX_PLAYERS = 5, 5
local HEARTBEAT, SILENCE, GONE_AFTER = 10, 22, 30
local SPOT_RADIUS = 20
local MODE = { f = "foot", m = "mount" }
local CODE = { foot = "f", mount = "m" }
local MODE_WORD = { foot = "on foot", mount = "mounted" }

-- Player status letters: "-" not done yet, "1" copied it, "0" missed, "s" setter,
-- "x" out of the game, "g" gone.
local function Playing(p) return p.status ~= "x" and p.status ~= "g" end

---------------------------------------------------------------- tricks as short codes
local KIND = { H = "Hop Up", G = "Grind", R = "Ledge Run", L = "Line Hop", F = "Flat Spin",
    D = "Drop", W = "Splashdown", M = "Moonflip", S = "Spellflip", E = "Weapon Swap", P = "Weapon Flip",
    K = "Fakie", T = "Take a Seat", V = "Revert" }
-- Raise this when a trick is added above. Versions that expect another number, or none,
-- ignore the invitation, because they could not read the chains.
local TRICKS = 4

local function Token(trick)
    local kind
    if trick.drop then
        kind = trick.name:find("Splashdown", 1, true) and "W" or "D"
    else
        for k, name in pairs(KIND) do
            if trick.name:find(name, 1, true) then kind = k end
        end
    end
    local t = { kind = kind, steps = math.min(9, math.floor((trick.spin or 0) / 180)) }
    if trick.drop then t.height = math.min(99, math.floor(trick.drop + 0.5)) end
    return t
end

local function Encode(chain)
    local out = {}
    for i, t in ipairs(chain) do
        out[i] = t.kind .. t.steps .. (t.height and "." .. t.height or "")
    end
    return #out > 0 and table.concat(out, ",") or "-"
end

-- Returns nil for anything that is not a proper chain.
local function Decode(text)
    if text == "-" then return {} end
    local chain = {}
    for part in (text .. ","):gmatch("([^,]*),") do
        local kind, steps, height = part:match("^([HGRLFDWMSEPKTV])(%d)%.?(%d?%d?)$")
        local isDrop = kind == "D" or kind == "W"
        if not kind or isDrop ~= (height ~= "") or #chain >= MAX_CHAIN then return end
        chain[#chain + 1] = { kind = kind, steps = tonumber(steps), height = tonumber(height) }
    end
    return chain
end

local function Label(t)
    return (t.steps > 0 and t.steps * 180 .. " " or "") .. KIND[t.kind] .. (t.height and " " .. t.height .. " yd" or "")
end

-- Same trick, at least as much spin, and roughly the same height, since height is estimated.
local function Matches(want, got)
    if want.kind ~= got.kind or got.steps < want.steps then return false end
    return not want.height or math.abs(want.height - got.height) <= math.max(2, want.height * 0.3)
end

---------------------------------------------------------------- small helpers
local function Short(key) return ns.Comm.Label(key) end
local function Me() return ns.Comm.UnitKey("player") end

local function Roster()
    local units = {}
    for key, p in pairs(ns.Comm.Roster()) do units[key] = p.unit end
    return units
end

local function IsNightElf(unit)
    local _, race = UnitRace(unit)
    return ns.Plain(race) == "NightElf"
end

local function IndexOf(g, key)
    for i, p in ipairs(g.players) do if p.key == key then return i end end
end

function Horse:Active() return self.game ~= nil and self.game.phase ~= "E" end
function Horse:Offered() return self.offer ~= nil and self.offer.deadline > GetTime() + 2 end
function Horse:Busy() return self:Active() or self.lobby ~= nil end
function Horse:Word(g) return WORDS[g.word] end

function Horse:NextWord()
    ns.db.word = ns.db.word % #WORDS + 1
end
function Horse:WordName() return WORDS[ns.db.word] end

function Horse:Letters(g, p)
    local got = WORDS[g.word]:sub(1, p.letters):gsub("(.)", "%1-"):gsub("%-$", "")
    return got
end

-- Same rules for everyone while a game is on.
function Horse:Rules()
    if self:Active() then return { bail = true, bailAt = self.game.bailAt, heat = false, stale = false } end
end

function Horse:MoonAllowed()
    return not self:Active() or self.game.moon
end

---------------------------------------------------------------- lobby
function Horse:Start()
    if self:Busy() or ns.Run:Active() then return ns.Say("finish the game you are in first") end
    if not ns.Comm.InParty() then return ns.Say("you need a party for H-O-R-S-E") end
    self.offer = nil
    self.lobby = { id = math.random(100000, 999999), mode = ns.mode, word = ns.db.word, bailAt = ns.db.bailAt, host = true,
        deadline = GetTime() + LOBBY, joined = { [Me()] = true } }
    self:Invite()
    ns.Say(("%s game (%s, bail: %s) starts in %d seconds. Waiting for players to join."):format(
        WORDS[ns.db.word], MODE_WORD[ns.mode], ns.BailText(ns.db.bailAt), LOBBY))
    ns.UI:Refresh()
end

function Horse:Invite()
    local l = self.lobby
    local left = math.floor(l.deadline - GetTime())
    if left > 2 then ns.Comm:Queue("G", ("G:%d:%s:%d:%d:%d:%d"):format(l.id, CODE[l.mode], left, l.word, ns.BailCode(l.bailAt), TRICKS)) end
end

function Horse:Join()
    if self:Busy() or ns.Run:Active() then return ns.Say("finish the game you are in first") end
    if not self:Offered() then return ns.Say("nobody has started a game") end
    if self.offer.mode == "mount" and not ns.db.mounted then
        return ns.Say("this is a mounted game. Turn mounted mode on first, then join.")
    end
    self.lobby, self.offer = self.offer, nil
    ns.db.horseId = self.lobby.id -- lets us rejoin after a reload
    ns.Comm:Queue("J", "J:" .. self.lobby.id)
    ns.Say("you joined the game")
    ns.UI:Refresh()
end

function Horse:Leave()
    local g = self.game
    if self:Active() then
        ns.Comm:Queue("Q", "Q:" .. g.id)
    elseif self.lobby then
        ns.Comm:Queue("Q", "Q:" .. self.lobby.id)
    else
        return
    end
    self.game, self.lobby, ns.db.horseId = nil, nil, nil
    ns.Say("you left the game")
    ns.UI:Refresh()
end

function Horse:Begin()
    local l, units = self.lobby, Roster()
    self.lobby = nil
    local keys, moon = {}, true
    for key in pairs(l.joined) do
        if units[key] and #keys < MAX_PLAYERS then
            keys[#keys + 1] = key
            moon = moon and IsNightElf(units[key])
        end
    end
    if #keys < 2 then
        ns.Say("nobody joined, so the game is off")
        return ns.UI:Refresh()
    end
    table.sort(keys)
    for i = #keys, 2, -1 do -- shuffle the turn order
        local j = math.random(1, i)
        keys[i], keys[j] = keys[j], keys[i]
    end
    local g = { id = l.id, mode = l.mode, word = l.word, bailAt = l.bailAt, moon = moon, players = {}, round = 0, seq = 0,
        fails = 0, setter = 0, chain = {}, phase = "T", deadline = 0, heard = GetTime() }
    local roster = ns.Comm.Roster()
    for i, key in ipairs(keys) do g.players[i] = { key = key, full = roster[key].full, name = Short(key), letters = 0, status = "-" } end
    g.me = IndexOf(g, Me())
    g.host = g.me
    self.game, ns.db.horseId = g, g.id
    self:SendPlayers()
    self:NextSetter()
end

---------------------------------------------------------------- host: running the game
function Horse:IsHost() return self.game.host == self.game.me end

function Horse:SendPlayers()
    local g = self.game
    for i, p in ipairs(g.players) do
        ns.Comm:Queue("O" .. i, ("O:%d:%d:%d:%s"):format(g.id, i, #g.players, p.full))
    end
end

function Horse:SendState()
    local g = self.game
    local letters, status = "", ""
    for _, p in ipairs(g.players) do letters, status = letters .. p.letters, status .. p.status end
    local s = g.spot
    ns.Comm:Queue("B", ("B:%d:%d:%s:%d:%d:%d:%s%d%d%d:%d:%s:%s:%s:%s"):format(g.id, g.seq, g.phase, g.round, g.setter,
        math.max(0, math.floor(g.deadline - GetTime() + 0.5)), CODE[g.mode], g.word, g.moon and 1 or 0, ns.BailCode(g.bailAt), g.fails,
        letters, status, Encode(g.chain), s and ("%d/%.1f/%.1f/%s"):format(s.map, s.x, s.y, s.name) or "-"))
    g.sentAt = GetTime()
end

function Horse:SetPhase(phase, seconds)
    local g = self.game
    g.phase, g.deadline, g.seq = phase, GetTime() + seconds, g.seq + 1
    self:SendState()
    self:PhaseChanged()
end

local function CountPlaying(g)
    local n, last = 0, nil
    for i, p in ipairs(g.players) do
        if Playing(p) then n, last = n + 1, i end
    end
    return n, last
end

function Horse:NextSetter()
    local g = self.game
    -- Everyone failed to set something three times over: call it off.
    if CountPlaying(g) < 2 or g.fails >= 3 * CountPlaying(g) then return self:SetPhase("E", 0) end
    repeat g.setter = g.setter % #g.players + 1 until Playing(g.players[g.setter])
    for i, p in ipairs(g.players) do
        if Playing(p) then p.status = i == g.setter and "s" or "-" end
    end
    g.round, g.chain, g.spot = g.round + 1, {}, nil
    self:SetPhase("S", SET_TIME)
end

-- Host only: move on when everyone needed has answered.
function Horse:Advance()
    local g = self.game
    if g.phase == "S" then
        if not Playing(g.players[g.setter]) or g.setFailed then
            g.setFailed = nil
            g.fails = g.fails + 1
            self:SetPhase("T", 2)
        elseif #g.chain > 0 then
            g.fails = 0
            self:SetPhase("C", COPY_TIME)
        end
    elseif g.phase == "C" then
        for _, p in ipairs(g.players) do if p.status == "-" then return end end
        for _, p in ipairs(g.players) do
            if p.status == "0" then
                p.letters = p.letters + 1
                if p.letters >= #WORDS[g.word] then p.status = "x" end
            end
        end
        self:SetPhase(CountPlaying(g) < 2 and "E" or "T", PAUSE)
    end
end

function Horse:HostTick(now)
    local g = self.game
    local units, changed = Roster(), false
    for i, p in ipairs(g.players) do
        if Playing(p) and i ~= g.me then
            local unit = units[p.key]
            if unit and UnitIsConnected(unit) then p.missing = nil
            else
                p.missing = p.missing or now
                -- Out of the party is final. Offline gets time to come back.
                if not unit or now - p.missing > GONE_AFTER then p.status, changed = "g", true end
            end
        end
    end
    if changed and CountPlaying(g) < 2 then return self:SetPhase("E", 0) end
    local late = now - g.deadline
    if g.phase == "T" then
        if late >= 0 then return self:NextSetter() end
    elseif g.phase == "S" and late > GRACE then g.setFailed = true
    elseif g.phase == "C" and late > GRACE then
        for _, p in ipairs(g.players) do if p.status == "-" then p.status = "0" end end
    end
    self:Advance()
    if changed or now - g.sentAt > HEARTBEAT then
        g.seq = g.seq + 1
        self:SendState()
        ns.UI:Refresh()
    end
end

-- The host went quiet: the next player in turn order carries on.
function Horse:TakeOver()
    local g = self.game
    g.host, g.seq = g.me, g.seq + 1
    self:SendPlayers()
    self:SendState()
end

local function RankAfterHost(g)
    local rank, i = 0, g.host
    for _ = 1, #g.players do
        i = i % #g.players + 1
        if i == g.me then return rank end
        if Playing(g.players[i]) then rank = rank + 1 end
    end
    return rank
end

---------------------------------------------------------------- messages
function Horse:Receive(letter, sender, rest)
    if letter == "G" then return self:ReceiveInvite(sender, rest) end
    if letter == "O" then return self:ReceivePlayer(rest) end
    if letter == "B" then return self:ReceiveState(sender, rest) end
    local id = tonumber(rest:match("^(%d%d%d%d%d%d)%f[%D]"))
    local g = self.game
    if letter == "J" then
        if self.lobby and self.lobby.host and self.lobby.id == id and not self.lobby.joined[sender] then
            self.lobby.joined[sender] = true
            ns.Say(Short(sender) .. " joined")
        end
        return
    end
    if self.lobby and self.lobby.id == id and letter == "Q" then
        self.lobby.joined[sender] = nil
        if sender == self.lobby.from then
            self.lobby = nil
            ns.Say("the game was called off")
            ns.UI:Refresh()
        end
        return
    end
    if not self:Active() or g.id ~= id then return end
    local i = IndexOf(g, sender)
    if not i or not Playing(g.players[i]) then return end
    if letter == "Q" then
        g.players[i].status = "g"
        ns.Say(Short(sender) .. " left the game")
        if i == g.host and RankAfterHost(g) == 0 then self:TakeOver() end
        if self:IsHost() then
            if CountPlaying(g) < 2 then self:SetPhase("E", 0) else self:Advance() end
        end
        ns.UI:Refresh()
    elseif letter == "K" then
        local round, result, spot = rest:match("^%d+:(%d+):([^:]+):(.+)$")
        if tonumber(round) == g.round then self:Result(i, result, spot) end
    end
end

function Horse:ReceiveInvite(sender, rest)
    local id, code, left, word, bail, tricks = rest:match("^(%d%d%d%d%d%d):([fm]):(%d%d?):([1-3]):([0-5]):(%d+)$")
    if not id or tonumber(tricks) ~= TRICKS then return end
    id = tonumber(id)
    if self.offer and self.offer.id == id or self.lobby and self.lobby.id == id then return end
    if self:Active() or self:Offered() then return end
    if self.lobby then
        -- Two players pressed start together: the lower number wins.
        if not self.lobby.host or next(self.lobby.joined, next(self.lobby.joined)) or id > self.lobby.id then return end
        self.lobby = nil
    end
    self.offer = { id = id, mode = MODE[code], word = tonumber(word), bailAt = ns.BailFromCode(bail), from = sender, joined = {},
        deadline = GetTime() + math.min(LOBBY, tonumber(left)) }
    ns.Say(("%s started a game of %s (%s, bail: %s). Type /ledge join to play."):format(
        Short(sender), WORDS[self.offer.word], MODE_WORD[self.offer.mode], ns.BailText(self.offer.bailAt)))
    ns.Sound("link3")
    ns.UI:Refresh()
end

-- Only listen to games this player agreed to join.
function Horse:ReceivePlayer(rest)
    local id, i, count, full = rest:match("^(%d+):([1-5]):([2-5]):([^|%c:]+)$")
    if not id or tonumber(id) ~= ns.db.horseId then return end
    local list = self.incoming
    if not list or list.id ~= id or list.count ~= tonumber(count) then
        list = { id = id, count = tonumber(count), keys = {} }
        self.incoming = list
    end
    list.keys[tonumber(i)] = full
end

function Horse:BuildGame(id)
    local list = self.incoming
    if not list or tonumber(list.id) ~= id or ns.Run:Active() then return end
    local g = { id = id, players = {}, round = -1, seq = -1, chain = {}, heard = GetTime() }
    for i = 1, list.count do
        if not list.keys[i] then return end
        local key = ns.Comm.KeyOf(list.keys[i])
        g.players[i] = { key = key, full = list.keys[i], name = Short(key), letters = 0, status = "-" }
    end
    g.me = IndexOf(g, Me())
    return g.me and g
end

function Horse:ReceiveState(sender, rest)
    local id, seq, phase, round, setter, left, mode, word, moon, bail, fails, letters, status, chain, spot =
        rest:match("^(%d+):(%d+):([SCTE]):(%d+):([1-5]):(%d+):([fm])([1-3])([01])([0-5]):(%d+):(%d+):([-10sxg]+):([^:]+):(.+)$")
    id, seq = tonumber(id), tonumber(seq)
    if not id or id ~= ns.db.horseId or #rest > 250 then return end
    local g = self.game
    if not g or g.id ~= id then
        g = self:BuildGame(id)
        if not g then return end
    end
    if g.phase == "E" then return end
    local from, n = IndexOf(g, sender), #g.players
    chain, setter = Decode(chain), tonumber(setter)
    if not from or not chain or #letters ~= n or #status ~= n or setter > n then return end
    -- Old news, or a tie between two hosts, which the earlier player wins.
    if seq < g.seq or seq == g.seq and g.host and from > g.host then return end
    if status:sub(g.me, g.me) == "g" then
        -- The others gave up on us while we were away.
        self.game, ns.db.horseId = nil, nil
        ns.Say("the game went on without you")
        return ns.UI:Refresh()
    end
    local isNew = phase ~= g.phase or tonumber(round) ~= g.round
    local mine = g.players[g.me].status
    self.game, self.lobby = g, nil
    g.host, g.seq, g.phase, g.round, g.setter = from, seq, phase, tonumber(round), setter
    g.mode, g.word, g.moon, g.fails = MODE[mode], tonumber(word), moon == "1", tonumber(fails)
    g.bailAt = ns.BailFromCode(bail)
    g.chain, g.heard = chain, GetTime()
    g.spot = ns.Horse.ReadSpot(spot)
    g.deadline = GetTime() + math.min(COPY_TIME, tonumber(left))
    for i, p in ipairs(g.players) do
        p.letters = math.min(tonumber(letters:sub(i, i)), #WORDS[g.word])
        p.status = status:sub(i, i)
    end
    -- Our answer may still be on its way to the host.
    if not isNew and g.phase == "C" and g.players[g.me].status == "-" and (mine == "1" or mine == "0") then
        g.players[g.me].status = mine
        self:SendAnswer()
    end
    if isNew then self:PhaseChanged() else ns.UI:Refresh() end
end

function Horse.ReadSpot(text)
    local map, x, y, name = text:match("^(%d+)/(%-?%d+%.%d)/(%-?%d+%.%d)/(.+)$")
    name = name and ns.CleanName(name)
    if not name or #map > 6 or #x > 9 or #y > 9 then return end
    return { map = tonumber(map), x = tonumber(x), y = tonumber(y), name = name }
end

-- Someone's add-on just started up.
function Horse:Hello(sender)
    if self.lobby and self.lobby.host then self:Invite() end
    if not self:Active() then return end
    local g = self.game
    if IndexOf(g, sender) == g.host then
        -- The host reloaded and lost the game, so the next player runs it from here.
        if RankAfterHost(g) == 0 then self:TakeOver() end
    elseif self:IsHost() then
        self:SendPlayers()
        self:SendState()
    end
end

---------------------------------------------------------------- answers
-- Applied by every client, so whoever takes over as host knows them too.
function Horse:Result(i, result, spotText)
    local g = self.game
    local p = g.players[i]
    if g.phase == "S" and i == g.setter then
        if result == "0" then g.setFailed = true
        else
            local chain = Decode(result)
            if not chain or #chain == 0 then return end
            g.chain, g.spot = chain, Horse.ReadSpot(spotText)
        end
    elseif g.phase == "C" and p.status == "-" and (result == "1" or result == "0") then
        p.status = result
    else
        return
    end
    if self:IsHost() then self:Advance() end
    ns.UI:Refresh()
end

function Horse:SendAnswer()
    if self.answer then ns.Comm:Queue("K", self.answer) end
end

function Horse:Answer(result, spot)
    local g = self.game
    if self.answeredRound == g.round .. g.phase then return end
    self.answeredRound = g.round .. g.phase
    local spotText = spot and ("%d/%.1f/%.1f/%s"):format(spot.map, spot.x, spot.y, spot.name) or "-"
    self.answer = ("K:%d:%d:%s:%s"):format(g.id, g.round, result, spotText)
    self:SendAnswer()
    if g.phase == "C" then ns.Sound(result == "1" and "goal" or "lost") end
    self:Result(g.me, result, spotText)
end

---------------------------------------------------------------- your own tricks
function Horse:MyTurn()
    if not self:Active() then return end
    local g = self.game
    if ns.mode ~= g.mode or self.answeredRound == g.round .. g.phase then return end
    if g.phase == "S" then return g.setter == g.me end
    return g.phase == "C" and g.players[g.me].status == "-"
end

local function Near(pos, spot)
    return pos and pos.map == spot.map and (pos.x - spot.x) ^ 2 + (pos.y - spot.y) ^ 2 <= SPOT_RADIUS ^ 2
end

function Horse:OnTrick(trick, combo)
    if #combo.tricks == 1 and self:MyTurn() then
        local g = self.game
        combo.try = { round = g.round .. g.phase, done = 0, pos = ns.pos }
        if g.phase == "C" and g.spot and not Near(ns.pos, g.spot) then combo.try = nil end
    end
    local try, g = combo.try, self.game
    if not try or not self:Active() or g.phase ~= "C" or try.round ~= g.round .. g.phase then return end
    local want = g.chain[try.done + 1]
    if not want then return end -- finished, anything extra is free
    local got = Token(trick)
    if Matches(want, got) then
        try.done, try.need = try.done + 1, combo.count
    elseif got.kind == "G" or got.kind == "R" or got.kind == "K" then
        return -- a short run or a few steps back between tricks are easy to do by accident
    elseif try.done == 0 then
        combo.try = nil -- a wrong start is not a try
    else
        self:Answer("0")
    end
end

function Horse:OnBank(combo)
    local try, g = combo.try, self.game
    if not try or not self:Active() or try.round ~= g.round .. g.phase then return end
    if g.phase == "S" then
        local chain, spot = {}, nil
        for i = 1, math.min(MAX_CHAIN, combo.safeCount) do chain[i] = Token(combo.tricks[i]) end
        if ns.db.horseLock then
            for _, s in ipairs(ns.db.spots) do if not spot and Near(try.pos, s) then spot = s end end
        end
        self:Answer(Encode(chain), spot)
    elseif try.done == #g.chain and try.need <= combo.safeCount then
        self:Answer("1")
    elseif try.done > 0 then
        self:Answer("0")
    end
end

function Horse:OnLost(combo, reason)
    local try, g = combo.try, self.game
    if not try or not self:Active() or try.round ~= g.round .. g.phase then return end
    if g.phase == "C" and try.done > 0 or g.phase == "S" and reason then self:Answer("0") end
end

-- Combat, mounting up and the like: the try does not count, but the clock keeps going.
function Horse:Interrupt(combo)
    if combo then combo.try = nil end
end

---------------------------------------------------------------- showing it
function Horse:PhaseChanged()
    local g = self.game
    if g.phase == "E" then
        ns.db.horseId = nil
        local n, last = CountPlaying(g)
        g.removeAt = GetTime() + 60
        if n == 1 then
            ns.Say(last == g.me and "you win the game!" or g.players[last].name .. " wins the game!")
            ns.Sound(last == g.me and "bankbig" or "bank")
        else
            ns.Say("the game ended without a winner")
        end
    elseif self:MyTurn() then
        ns.engine:Finish() -- start clean
        ns.Sound("hot")
    end
    ns.UI:Refresh()
end

local function Clock(seconds)
    seconds = math.max(0, math.ceil(seconds))
    return ("%d:%02d"):format(math.floor(seconds / 60), seconds % 60)
end

-- Returns up to three lines for under the combo counter: turn, chain, letters.
function Horse:Tick(now)
    if self.lobby then
        if not ns.Comm.InParty() then
            self.lobby = nil
            return ns.UI:Refresh()
        end
        local left = self.lobby.deadline - now
        if self.lobby.host and left <= 0 then self:Begin()
        elseif left < -15 then
            self.lobby = nil
            ns.Say("the game did not start")
            ns.UI:Refresh()
        end
        return self.lobby and "Game starts in " .. math.max(0, math.ceil(left))
    end
    local g = self.game
    if not g then return end
    if g.phase == "E" then
        if now > g.removeAt then
            self.game = nil
            ns.UI:Refresh()
        end
        return
    end
    if not ns.Comm.InParty() then
        self.game, ns.db.horseId = nil, nil
        ns.Say("you left the party, so the game is over")
        return ns.UI:Refresh()
    end
    if self:IsHost() then self:HostTick(now)
    elseif Playing(g.players[g.me]) and now - g.heard > SILENCE + 4 * RankAfterHost(g) then self:TakeOver() end
    if g.phase == "E" then return end

    local left = g.deadline - now
    local combo = ns.engine.combo
    if self:MyTurn() and left <= 0 and not (combo and combo.try) then self:Answer("0") end
    return self:Turn(left), self:Chain(), self:Score()
end

function Horse:Turn(left)
    local g = self.game
    local me, setter = g.players[g.me], g.players[g.setter]
    if self:MyTurn() then
        if g.phase == "S" then return "Your turn to set   " .. Clock(left) end
        return "Copy it   " .. Clock(left)
    elseif g.phase == "S" then
        if g.setter == g.me then
            return ns.mode ~= g.mode and "Your turn, but this game is " .. MODE_WORD[g.mode] or "Sending your chain"
        end
        return setter.name .. " is setting   " .. Clock(left)
    elseif g.phase == "C" then
        if g.setter == g.me then return "Watch them copy it   " .. Clock(left)
        elseif me.status == "1" then return "Copied it!"
        elseif me.status == "0" then return "Missed it"
        elseif me.status == "-" then return "Copy it, but this game is " .. MODE_WORD[g.mode] end
        return "You are out, watching   " .. Clock(left)
    end
    return #g.chain == 0 and "No chain set, next player" or "Next player coming up"
end

function Horse:Chain()
    local g = self.game
    if #g.chain == 0 then return end
    local combo = ns.engine.combo
    local done = combo and combo.try and combo.try.done or 0
    if g.players[g.me].status == "1" then done = #g.chain end
    local out = {}
    for i, t in ipairs(g.chain) do
        out[i] = (i <= done and "|cff5ce6bf" or "|cfff2f0e6") .. Label(t) .. "|r"
    end
    return table.concat(out, " > ") .. (g.spot and " |cffffcc4fat " .. g.spot.name .. "|r" or "")
end

function Horse:Score()
    local g, out = self.game, {}
    for i, p in ipairs(g.players) do
        local color = not Playing(p) and "|cff6b7278" or i == g.setter and "|cffff7a61" or "|cfff2f0e6"
        local letters = self:Letters(g, p)
        out[i] = color .. (i == g.me and "You" or p.name) .. (letters ~= "" and " " .. letters or "") .. "|r"
    end
    return table.concat(out, "   ")
end

local STATUS = { ["-"] = "to go", ["1"] = "copied", ["0"] = "missed", s = "setter", x = "out", g = "gone" }

function Horse:Rows()
    local g, rows = self.game, {}
    for i, p in ipairs(g.players) do
        local letters = self:Letters(g, p)
        rows[i] = { i .. ". " .. p.name .. (i == g.me and " (you)" or ""),
            g.phase == "E" and (Playing(p) and "winner" or STATUS[p.status]) or STATUS[p.status],
            letters ~= "" and letters or "clean" }
    end
    return rows, { WORDS[g.word], "This round", "Letters" }, "Same tricks, same order. More spin is fine."
end
