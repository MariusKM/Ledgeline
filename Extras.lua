-- Ranks, daily goals and spots.
local _, ns = ...

---------------------------------------------------------------- ranks
local RANKS = {
    { 0, "Curb Walker" }, { 5000, "Fence Hopper" }, { 20000, "Rail Runner" }, { 60000, "Ledge Lurker" },
    { 150000, "Roof Rat" }, { 400000, "Gutter Ghost" }, { 1000000, "Skyline Drifter" }, { 2500000, "Gravity's Rival" },
}

function ns.RankName(i) return RANKS[i] and RANKS[i][2] end

-- Rank number, points so far, and points needed for the next rank (nil at the top).
function ns.Rank()
    local points = ns.db.foot.total + ns.db.mount.total + ns.db.bonus
    local rank = 1
    while RANKS[rank + 1] and points >= RANKS[rank + 1][1] do rank = rank + 1 end
    return rank, points, RANKS[rank + 1] and RANKS[rank + 1][1]
end

local lastRank
function ns.CheckRank()
    local rank = ns.Rank()
    if lastRank and rank > lastRank then
        ns.Say("new rank: " .. ns.RankName(rank) .. "!")
        ns.Sound("goal")
        ns.Comm:SendScore()
    end
    lastRank = rank
end

---------------------------------------------------------------- daily goals
local Goals = {}
ns.Goals = Goals
Goals.REWARD = 1000

local function Sum(field)
    return function(tricks)
        local n = 0
        for _, t in ipairs(tricks) do n = n + (t[field] or 0) end
        return n
    end
end
local function CountIf(test)
    return function(tricks)
        local n = 0
        for _, t in ipairs(tricks) do if test(t) then n = n + 1 end end
        return n
    end
end

-- best: the target has to be reached in one combo. Otherwise progress adds up over the day.
local POOL = {
    { "Three 360s in one combo", 3, CountIf(function(t) return (t.spin or 0) >= 360 end), best = true },
    { "Bank 10 combos", 10, function() return 1 end },
    { "Drop 60 yards in total", 60, Sum("drop") },
    { "Grind 200 yards in total", 200, Sum("grind") },
    { "Bank a combo of 6 tricks", 6, function(tricks) return #tricks end, best = true },
    { "Land a 540", 1, CountIf(function(t) return (t.spin or 0) >= 540 end) },
    { "Bank 2,500 points in one combo", 2500, function(_, points) return points end, best = true },
    { "Land 8 spins", 8, CountIf(function(t) return (t.spin or 0) >= 180 end) },
    { "Hop up onto 12 things", 12, CountIf(function(t) return t.name:find("Hop Up", 1, true) end) },
    { "5 different tricks in one combo", 5, function(tricks)
        local seen, n = {}, 0
        for _, t in ipairs(tricks) do
            if not seen[t.name] then seen[t.name], n = true, n + 1 end
        end
        return n
    end, best = true },
}

-- Three goals per calendar day, the same for everyone.
function Goals:Today()
    local day = date("%Y-%m-%d")
    local g = ns.db.goals
    if g.day ~= day then
        g = { day = day, progress = { 0, 0, 0 }, done = {} }
        ns.db.goals = g
    end
    local seed = (tonumber(date("%Y")) * 366 + tonumber(date("%j"))) * 3
    local picks = {}
    for i, step in ipairs({ 0, 3, 7 }) do picks[i] = POOL[(seed + step) % #POOL + 1] end
    return picks, g
end

function Goals:Bank(tricks, points)
    local picks, g = self:Today()
    for i, goal in ipairs(picks) do
        if not g.done[i] then
            local n = goal[3](tricks, points)
            g.progress[i] = math.min(goal[2], goal.best and math.max(g.progress[i], n) or g.progress[i] + n)
            if g.progress[i] >= goal[2] then
                g.done[i] = true
                ns.db.bonus = ns.db.bonus + self.REWARD
                ns.Say("daily goal done: " .. goal[1] .. ". +" .. ns.Commas(self.REWARD) .. " towards your next rank.")
                ns.Sound("goal")
            end
        end
    end
end

---------------------------------------------------------------- spots
-- A spot is a point on the map. The game does not tell add-ons the height, so two
-- spots directly above each other count as the same place.
local Spots = { RADIUS = 15, MAX = 50 }
ns.Spots = Spots

local function Clean(name)
    name = name:gsub("[%c|]", ""):gsub("^%s+", ""):gsub("%s+$", "")
    if #name > 24 then
        name = name:sub(1, 24):gsub("[\192-\255][\128-\191]*$", "") -- do not cut a letter in half
    end
    return name ~= "" and name or nil
end

ns.CleanName = Clean

function Spots:Distance(s)
    local p = ns.pos
    if not p or p.map ~= s.map then return end
    return math.sqrt((p.x - s.x) ^ 2 + (p.y - s.y) ^ 2)
end

local function Nearest(map, x, y, within)
    local found, best
    for _, s in ipairs(ns.db.spots) do
        local d = s.map == map and math.sqrt((x - s.x) ^ 2 + (y - s.y) ^ 2)
        if d and d <= within and (not best or d < best) then found, best = s, d end
    end
    return found
end

function Spots:Save(name)
    local p = ns.pos
    if not p then return ns.Say("your position is not available here, so spots cannot be saved") end
    name = Clean(name or "")
    local here = Nearest(p.map, p.x, p.y, 8)
    if here then
        if not name then return ns.Say("already saved as " .. here.name .. ". Rename it with /ledge spot NAME") end
        here.name = name
        ns.Say("renamed to " .. name)
    elseif #ns.db.spots >= self.MAX then
        return ns.Say("you have " .. self.MAX .. " spots already. Delete one first.")
    else
        local place = GetMinimapZoneText and ns.Plain(GetMinimapZoneText())
        name = name or Clean((place or "Spot"):sub(1, 20) .. " " .. #ns.db.spots + 1) or "Spot"
        table.insert(ns.db.spots, { name = name, map = p.map, x = p.x, y = p.y, foot = 0, mount = 0 })
        ns.Say("saved " .. name .. ". Combos here now have their own high score.")
    end
    ns.UI:Refresh()
end

-- Remember which spots a combo touched, then score them when it banks.
function Spots:Touch(combo)
    combo.spots = combo.spots or {}
    for _, s in ipairs(ns.db.spots) do
        local d = self:Distance(s)
        if d and d <= self.RADIUS then combo.spots[s] = true end
    end
end

function Spots:Bank(combo, points, mode)
    for s in pairs(combo.spots or {}) do
        if points > s[mode] then
            s[mode] = points
            ns.Say(("%s: new high score, %s"):format(s.name, ns.Commas(points)))
        end
    end
end

function Spots:Share(s)
    if not ns.Comm.InParty() then return ns.Say("join a party to share a spot") end
    ns.Comm:Queue("T", ("T:%d:%.1f:%.1f:%d:%d:%s"):format(s.map, s.x, s.y, s.foot, s.mount, s.name))
    ns.Say("shared " .. s.name .. " with your party")
end

function Spots:Delete(s)
    for i, other in ipairs(ns.db.spots) do
        if other == s then
            table.remove(ns.db.spots, i)
            ns.Say("deleted " .. s.name)
        end
    end
    ns.UI:Refresh()
end

-- Shared spots wait for the player to accept them.
function Spots:Receive(sender, rest)
    local map, x, y, foot, mount, name = rest:match("^(%d+):(%-?%d+%.%d):(%-?%d+%.%d):(%d+):(%d+):(.+)$")
    name = name and Clean(name)
    if not name or #map > 6 or #x > 9 or #y > 9 or #foot > 9 or #mount > 9 then return end
    local now = GetTime()
    if self.offer and now - self.offer.at < 5 then return end -- no flooding
    local who = ns.Comm.Label(sender)
    self.offer = { at = now, name = name, map = tonumber(map), x = tonumber(x), y = tonumber(y),
        rival = { name = who, foot = tonumber(foot), mount = tonumber(mount) } }
    ns.Say(who .. " shared a spot: " .. name .. ". Type /ledge accept to add it.")
    ns.UI:Refresh()
end

function Spots:Accept()
    local o = self.offer
    if not o then return ns.Say("nobody has shared a spot") end
    local s = Nearest(o.map, o.x, o.y, 5)
    if not s then
        if #ns.db.spots >= self.MAX then return ns.Say("you have " .. self.MAX .. " spots already. Delete one first.") end
        s = { name = o.name, map = o.map, x = o.x, y = o.y, foot = 0, mount = 0 }
        table.insert(ns.db.spots, s)
    end
    s.rival, self.offer = o.rival, nil
    ns.Say("added " .. s.name)
    ns.UI:Refresh()
end
