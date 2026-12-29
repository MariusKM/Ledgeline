-- Scoring rules. No game API calls in here, so this file can be tested outside WoW.
--
-- The client does not tell add-ons how high the player is or what they stand on.
-- Height is worked out from time in the air: a jump on level ground always lasts
-- the same time, so landing early means you landed higher, and late means lower.
local _, ns = ...

local E = {}
E.__index = E
ns.Engine = E

local C = {
    GRAVITY = 19.29,        -- yards per second squared
    JUMP_SPEED = 7.956,     -- upward speed of a normal jump, yards per second
    MAX_FALL_SPEED = 60.15,
    MIN_AIR = 0.2,          -- shorter than this is a bump in the ground
    HOP_UP = 0.5,           -- yards gained to count as standing on something
    DROP_RAISED = 1.0,      -- drop needed when we saw you hop up
    DROP_UNSEEN = 3.0,      -- drop needed when we did not (stairs, ramps, hills)
    COMBO_WINDOW = 2.0,     -- seconds to start the next jump after coming down
    RAISED_IDLE = 20,       -- seconds without a jump before a raised line expires
    GRIND_MIN = 2, GRIND_CAP = 60, LEDGE_RUN_CAP = 30,
    MAX_MULT = 20, FLAT_LINKS = 2,
    -- Tricks done during a jump or right after landing, on top of the jump itself.
    EXTRA = { Moonflip = 150, Spellflip = 100, ["Weapon Flip"] = 100, ["Weapon Swap"] = 100,
        Fakie = 100, ["Take a Seat"] = 100 },
    TAKEOFF = { backwards = 50, sideways = 25 }, -- extra points for jumping off that way
    TURN = 150,             -- degrees that count as a half turn
    BLUR = 90,              -- degrees in one frame above which the direction is a guess
    CLEAN = 30, SKETCHY = 60, -- degrees off a straight landing
    FLIP_TIME = 0.4,        -- seconds a trick in the air needs before landing
    HEAT_PER_TRICK = 8,     -- special meter, out of 100, per different trick banked
    HOT_SECONDS = 15,
    REMEMBER = 8,           -- how many banked tricks the repeat penalty looks back on
}
ns.C = C
C.FLAT_AIR = 2 * C.JUMP_SPEED / C.GRAVITY

local REPEAT = { 1, 0.75, 0.5, 0.25, 0.1 } -- within one combo
local LANDING = { clean = 1.25, normal = 1, sketchy = 0.5 }
local STALE = { 1, 0.9, 0.8, 0.7, 0.6, 0.5 } -- across recent combos

-- Every line needs these, so doing them again is not lack of imagination.
local function Structural(name)
    return name == "Hop Up" or name == "Grind" or name == "Ledge Run"
end

-- Yards below the take-off point after t seconds. Negative means above it.
function ns.DropAfter(t, jumped)
    local v0 = jumped and C.JUMP_SPEED or 0
    local tMax = (C.MAX_FALL_SPEED + v0) / C.GRAVITY
    if t <= tMax then return 0.5 * C.GRAVITY * t * t - v0 * t end
    return 0.5 * C.GRAVITY * tMax * tMax - v0 * tMax + C.MAX_FALL_SPEED * (t - tMax)
end

-- Nearest-step rounding with 30 degrees of forgiveness: 150 counts as a 180.
function ns.SpinSteps(degrees)
    return math.floor((math.abs(degrees) + 30) / 180)
end

-- Watches for a Revert: at least a half turn one way and then at least a half turn back.
-- Feed it every turn during a jump. t.revert is then the smaller of the two turns, in degrees,
-- for the best pair so far, or nil. Turning back less than a half turn is only a wobble.
function ns.TrackTurn(t, degrees)
    -- A very fast spin or a stutter can look like a turn the other way for a frame.
    if math.abs(degrees) > C.BLUR then return end
    local at = (t.at or 0) + degrees
    t.at = at
    if not t.way then
        t.low, t.high = math.min(t.low or 0, at), math.max(t.high or 0, at)
        if at - t.low >= C.TURN then t.way, t.from, t.far = 1, t.low, at
        elseif t.high - at >= C.TURN then t.way, t.from, t.far = -1, t.high, at end
    elseif (at - t.far) * t.way > 0 then
        t.far = at
    elseif (t.far - at) * t.way >= C.TURN then
        t.last = math.abs(t.far - t.from)
        t.from, t.far, t.way = t.far, at, -t.way
    end
    if t.last then t.revert = math.max(t.revert or 0, math.min(t.last, math.abs(t.far - t.from))) end
end

-- How straight you came down: degrees from the nearest half turn since take-off, so landing
-- backwards after a 180 is fine. Only spins can be clean: a straight jump is just normal.
-- reverted: there was a Revert, so it was a spin even if the turns cancel out.
function ns.Landing(degrees, reverted)
    local off = math.abs(degrees) % 180
    off = math.min(off, 180 - off)
    if off <= C.CLEAN and (reverted or ns.SpinSteps(degrees) > 0) then return "clean" end
    return off <= C.SKETCHY and "normal" or "sketchy"
end

function ns.SpinPoints(steps) return 50 * steps * (steps + 1) end
function ns.DropPoints(yards) return 25 * yards + 1.5 * yards * yards end

local function DropName(yards)
    if yards >= 30 then return "Skyfall"
    elseif yards >= 15 then return "Rooftop Drop"
    elseif yards >= 6 then return "Big Drop"
    elseif yards >= 2 then return "Drop" end
    return "Step Off"
end

-- cb: OnTrick(trick, combo), OnGrindStart(), OnBank(points, combo), OnLost(combo)
function E.New(cb)
    return setmetatable({ cb = cb, airOffset = 0, raised = false, elev = 0,
        line = 0, still = 0, lastLand = 0, now = 0,
        -- rules: heat = special meter, stale = repeat penalty across combos
        rules = {}, heat = 0, recent = {} }, E)
end

function E:Notify(name, ...)
    if self.cb[name] then self.cb[name](...) end
end

function E:Hot()
    return self.rules.heat and self.hotUntil ~= nil and self.now < self.hotUntil
end

function E:Staleness(name)
    if not self.rules.stale or Structural(name) then return 1 end
    local n = 1
    for _, old in ipairs(self.recent) do if old == name then n = n + 1 end end
    return STALE[math.min(n, #STALE)]
end

function E:ResetLine()
    self.raised, self.elev, self.line, self.still = false, 0, 0, 0
    self.grindAnnounced = false
end

function E:Add(name, points, info)
    local c = self.combo
    if not c then
        c = { base = 0, count = 0, seen = {}, tricks = {}, flat = 0, safeBase = 0, safeCount = 0 }
        self.combo = c
    end
    local trick = info or {}
    local n = (c.seen[name] or 0) + 1
    c.seen[name] = n
    points = points * REPEAT[math.min(n, #REPEAT)] * self:Staleness(name) * (LANDING[trick.landing] or 1)
    points = math.floor(points * (self:Hot() and 2 or 1) + 0.5)
    c.base, c.count = c.base + points, c.count + 1
    trick.name, trick.points = name, points
    c.tricks[#c.tricks + 1] = trick
    c.mult = math.min(c.count, C.MAX_MULT)
    self:Notify("OnTrick", trick, c)
end

-- Everything up to here is earned: you came down off the object.
function E:MarkSafe()
    local c = self.combo
    if c then c.safeBase, c.safeCount = c.base, c.count end
end

-- Called while on the ground with yards moved and seconds passed since last call.
function E:Ground(dist, dt, now)
    self.now = now
    if dist > 0 then
        self.line, self.still = self.line + dist, 0
        if self.raised and not self.grindAnnounced and self.line >= C.GRIND_MIN then
            self.grindAnnounced = true
            self:Notify("OnGrindStart")
        end
    else
        self.still = self.still + dt
        if not self.raised and self.still > 1.5 then self.line = 0 end
    end
    if self.raised then
        if now - self.lastLand > C.RAISED_IDLE then self:Finish() end
    elseif self.combo and now - self.lastLand > C.COMBO_WINDOW then
        self:Finish()
    end
end

function E:AddGrind(name, cap, rate, height)
    if self.line >= C.GRIND_MIN then
        local yards = math.min(self.line, cap)
        self:Add(name, yards * rate * (1 + height / 3), { grind = yards })
    end
end

-- revert: { steps, landing } or nil. boost: what the height does to spins.
function E:AddExtras(names, revert, boost)
    if revert then
        -- Both turns pay like spins of their own, because they cancel out in the jump itself.
        self:Add(revert.steps * 180 .. " Revert", 2 * ns.SpinPoints(revert.steps) * (boost or 1),
            { spin = revert.steps * 180, landing = revert.landing })
    end
    for _, name in ipairs(names or {}) do self:Add(name, C.EXTRA[name]) end
end

-- For tricks that finish on the ground. On top of something they still have to be earned.
function E:AfterLanding(name, now)
    if not self.combo then return end
    self.now = now
    self:Add(name, C.EXTRA[name])
    if not self.raised then self:MarkSafe() end
end

-- air: seconds airborne. jumped: jump key used. spin: net degrees turned.
-- extras: names of the tricks done on the way, or nil. turnedBack: degrees of a Revert, or nil.
-- takeoff: "backwards", "sideways" or nil.
function E:Land(air, jumped, spin, now, water, extras, turnedBack, takeoff)
    self.now = now
    local t = jumped and air + self.airOffset or air
    if t < C.MIN_AIR then return end
    local drop = ns.DropAfter(t, jumped)
    local steps = ns.SpinSteps(spin)
    local prefix = steps > 0 and (steps * 180 .. " ") or ""
    local spinPts = ns.SpinPoints(steps)
    local landing = ns.Landing(spin, turnedBack)
    local revert = turnedBack and { steps = ns.SpinSteps(turnedBack), landing = landing }
    local bonus = jumped and C.TAKEOFF[takeoff] or 0
    if bonus == 0 then takeoff = nil end
    local function Info(drop) return { spin = steps * 180, drop = drop, landing = landing, takeoff = takeoff } end
    local wasRaised = self.raised

    if jumped and -drop >= C.HOP_UP and not water then
        if wasRaised then self:AddGrind("Grind", C.GRIND_CAP, 6, self.elev) end
        local elev = self.elev - drop
        self:ResetLine()
        self.raised, self.elev = true, elev
        self:Add(prefix .. "Hop Up", 30 - 40 * drop + spinPts + bonus, Info())
        self:AddExtras(extras, revert)
    elseif wasRaised then
        self:AddGrind("Grind", C.GRIND_CAP, 6, self.elev)
        local left = math.abs(drop) >= 0.3 and self.elev - drop or self.elev
        local stillUp = left >= C.HOP_UP and not water
        self:ResetLine()
        if stillUp then self.raised, self.elev = true, left end
        if stillUp and drop < C.DROP_RAISED then
            self:Add(prefix .. "Line Hop", 50 + spinPts + bonus, Info())
            self:AddExtras(extras, revert)
        else
            self:AddDrop(math.max(drop, 0), prefix, spinPts, bonus, water, extras, revert, Info(math.max(drop, 0)))
        end
    elseif drop >= C.DROP_UNSEEN then
        self:AddGrind("Ledge Run", C.LEDGE_RUN_CAP, 3, drop)
        self:ResetLine()
        self:AddDrop(drop, prefix, spinPts, bonus, water, extras, revert, Info(drop))
    else
        self:ResetLine()
        local c = self.combo
        if not c then self.lastLand = now return end
        -- A spin or a trick in the air on level ground can hold a combo together, but only twice in a row.
        if steps == 0 and not extras and not revert or c.flat >= C.FLAT_LINKS then return end
        c.flat = c.flat + 1
        if steps > 0 then self:Add(prefix .. "Flat Spin", spinPts + bonus, Info()) end
        self:AddExtras(extras, revert)
        self:MarkSafe()
    end
    self.lastLand = now
end

function E:AddDrop(drop, prefix, spinPts, bonus, water, extras, revert, info)
    local name = prefix .. (water and "Splashdown" or DropName(drop))
    -- Height and spin multiply each other, so a high spin beats the two done apart.
    local boost = 1 + drop / 10
    self:Add(name, ns.DropPoints(drop) + spinPts * boost + bonus, info)
    self:AddExtras(extras, revert, boost)
    self.combo.flat = 0
    self:MarkSafe()
end

-- Bank what was earned by coming down. Anything after the last drop is lost.
function E:Finish()
    local c = self.combo
    self.combo = nil
    self:ResetLine()
    if not c then return end
    if c.safeCount == 0 then return self:Notify("OnLost", c) end
    c.mult = math.min(c.safeCount, C.MAX_MULT)
    self:Learn(c)
    self:Notify("OnBank", c.safeBase * c.mult, c)
end

-- Fill the special meter and remember the tricks for the repeat penalty.
function E:Learn(c)
    local different, seen = 0, {}
    for i = 1, c.safeCount do
        local name = c.tricks[i].name
        if not seen[name] then seen[name], different = true, different + 1 end
        self.recent[#self.recent + 1] = name
    end
    while #self.recent > C.REMEMBER do table.remove(self.recent, 1) end
    if self.rules.heat and not self:Hot() then
        self.heat = self.heat + different * C.HEAT_PER_TRICK
        if self.heat >= 100 then
            self.heat, self.hotUntil = 0, self.now + C.HOT_SECONDS
            self:Notify("OnHot")
        end
    end
end

function E:Bail(reason)
    local c = self.combo
    self.combo, self.heat, self.hotUntil = nil, 0, nil
    self:ResetLine()
    if c then self:Notify("OnLost", c, reason) end
end
