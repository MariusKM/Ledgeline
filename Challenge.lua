-- Two-minute party runs. Every player keeps their own clock and shares only their score,
-- so a run carries on if the player who started it leaves.
local _, ns = ...

local Run = {}
ns.Run = Run
local LENGTH, COUNTDOWN, WAIT_FOR_FINALS, KEEP_RESULTS = 120, 10, 5, 90
local CODE = { foot = "f", mount = "m" }
local MODE = { f = "foot", m = "mount" }
-- Raise this when tricks pay differently, so that players in a run all score alike.
-- Versions that expect another number, or none, ignore the invitation.
local SCORING = 5
local WORD = { foot = "on foot", mount = "mounted" }

local function Short(key) return ns.Comm.Label(key) end

local function New(id, mode, endsAt, host, bailAt)
    return { id = id, mode = mode, bailAt = bailAt, endsAt = endsAt, host = host, made = GetTime(), score = 0, peers = {} }
end

function Run:Active()
    return self.now ~= nil and not self.now.done
end

function Run:Offered()
    return self.offer ~= nil and self.offer.endsAt > GetTime() + 5
end

function Run:Start()
    if self:Active() or ns.Horse:Busy() then return ns.Say("finish the game you are in first") end
    self.now = New(math.random(100000, 999999), ns.mode, GetTime() + LENGTH + COUNTDOWN, true, ns.db.bailAt)
    self:Announce()
    ns.Say(("2-minute run %s starts in %d seconds. Highest score wins. Bail: %s."):format(
        WORD[ns.mode], COUNTDOWN, ns.BailText(ns.db.bailAt)))
    ns.UI:Refresh()
end

function Run:Announce()
    local r = self.now
    local left = math.floor(r.endsAt - GetTime())
    if left > 5 then ns.Comm:Queue("C", ("C:%d:%s:%d:%d:%d"):format(r.id, CODE[r.mode], left, ns.BailCode(r.bailAt), SCORING)) end
end

-- Someone new is listening, so the starter repeats the invitation.
function Run:Hello()
    if self:Active() and not self.now.over then
        if self.now.host then self:Announce() end
        self:SendScore()
    end
end

function Run:SendScore()
    local r = self.now
    ns.Comm:Queue("P", ("P:%d:%d:%d"):format(r.id, r.score, r.over and 1 or 0))
end

function Run:Join()
    if self:Active() or ns.Horse:Busy() then return ns.Say("finish the game you are in first") end
    if not self:Offered() then return ns.Say("nobody has started a run") end
    if self.offer.mode == "mount" and not ns.db.mounted then
        return ns.Say("this is a mounted run. Turn mounted mode on first, then join.")
    end
    self.now, self.offer = self.offer, nil
    self:SendScore()
    ns.Say("you joined the run")
    ns.UI:Refresh()
end

function Run:Leave()
    if not self:Active() then return end
    self.now = nil
    ns.Say("you left the run")
    ns.UI:Refresh()
end

function Run:ReceiveOffer(sender, rest)
    local id, code, left, bail, scoring = rest:match("^(%d%d%d%d%d%d):([fm]):(%d%d?%d?):([0-5]):(%d+)$")
    if not id or tonumber(scoring) ~= SCORING then return end
    id, left = tonumber(id), math.min(tonumber(left), LENGTH + COUNTDOWN)
    if self.now and self.now.id == id or self.offer and self.offer.id == id then return end
    if self:Active() then
        -- Two players pressed start together: the lower number wins.
        local r = self.now
        if not (r.host and not next(r.peers) and GetTime() - r.made < 4 and id < r.id) then return end
        self.now = nil
    elseif self:Offered() then
        return
    end
    self.offer = New(id, MODE[code], GetTime() + left, false, ns.BailFromCode(bail))
    ns.Say(("%s started a 2-minute run (%s, bail: %s). Type /ledge join to take part."):format(
        Short(sender), WORD[MODE[code]], ns.BailText(self.offer.bailAt)))
    ns.Sound("link3")
    ns.UI:Refresh()
end

function Run:ReceiveScore(sender, rest)
    local id, score, final = rest:match("^(%d+):(%d+):([01])$")
    local r = self.now or self.offer
    if not id or #score > 9 or not r or tonumber(id) ~= r.id then return end
    r.peers[sender] = { score = tonumber(score), final = final == "1" }
    ns.UI:Refresh()
end

-- Same rules for everyone in a run, whatever their own settings are.
function Run:Rules()
    if self:Active() and self.now.live then return { bail = true, bailAt = self.now.bailAt, stale = true, heat = false } end
end

function Run:Bank(points, mode)
    local r = self.now
    if self:Active() and r.live and mode == r.mode then
        r.score = r.score + points
        self:SendScore()
    elseif self:Active() and r.live then
        ns.Say(("%s points did not count, because this run is %s"):format(ns.Commas(points), WORD[r.mode]))
    end
end

function Run:Standings()
    local r, list = self.now, {}
    list[1] = { name = Short(ns.Comm.UnitKey("player")), me = true, score = r.score, final = r.over }
    for sender, p in pairs(r.peers) do
        list[#list + 1] = { name = Short(sender), score = p.score, final = p.final }
    end
    table.sort(list, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return a.name < b.name
    end)
    return list
end

function Run:Finish()
    local r = self.now
    r.done, r.removeAt = true, GetTime() + KEEP_RESULTS
    local list = self:Standings()
    local score = ns.Commas(list[1].score)
    if #list == 1 then ns.Say("run over. You scored " .. score .. ".")
    elseif list[1].score == list[2].score then ns.Say("run over. It is a tie at " .. score .. "!")
    else ns.Say(("run over. %s with %s points!"):format(list[1].me and "You win" or list[1].name .. " wins", score)) end
    ns.Sound(list[1].me and "bankbig" or "bank")
end

-- Returns the text for the line under the combo counter, or nil.
function Run:Tick(now)
    local r = self.now
    if not r then return end
    if r.done then
        if now > r.removeAt then
            self.now = nil
            ns.UI:Refresh()
        end
        return
    end
    local left = r.endsAt - now
    if r.over then
        if left < -WAIT_FOR_FINALS then
            self:Finish()
            ns.UI:Refresh()
        end
        return "Run over, collecting scores"
    end
    if left <= 0 then
        ns.engine:Finish() -- the buzzer banks whatever you had come down with
        r.live, r.over = false, true
        self:SendScore()
        return
    end
    if not r.live and left <= LENGTH then
        ns.engine:Finish() -- points from before the start do not count
        r.live = true
        ns.engine.hotUntil = nil
        ns.Sound("hot")
    end
    local shown = r.live and left or left - LENGTH
    if math.floor(shown) ~= r.shown then
        r.shown = math.floor(shown)
        ns.UI:Refresh()
    end
    if not r.live then return ("Run starts in %d"):format(math.ceil(shown)) end
    if ns.mode ~= r.mode then
        return r.mode == "mount" and "Get on your mount to score" or "Get off your mount to score"
    end
    return ("Run %d:%02d   %s"):format(math.floor(left / 60), math.floor(left % 60), ns.Commas(r.score))
end
