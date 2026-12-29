-- Run from the addon folder with Lua 5.1: lua tests/revert_takeoff_test.lua
-- Revert, and extra points for jumping off backwards or sideways.
local fails = 0
local function Test(name, fn)
    local ok, err = pcall(fn)
    if not ok then fails = fails + 1 end
    print((ok and "ok    " or "FAIL  ") .. name .. (ok and "" or "\n        " .. tostring(err)))
end
local function Equal(got, want, what)
    if got ~= want then error(("%s: expected %s, got %s"):format(what or "value", tostring(want), tostring(got)), 2) end
end
local Game = dofile("tests/game.lua")

local HOP, DROP, FLAT = 6, 12, 8 -- frames of 0.1 seconds in the air

-- turns: degrees turned in each frame. north, west: yards moved per frame.
local function Jump(g, frames, turns, north, west)
    g.falling = true
    for i = 1, frames + 1 do
        g.north, g.west = g.north + (north or 0), g.west + (west or 0)
        g.facing = (g.facing + math.rad(turns and turns[i] or 0)) % (2 * math.pi)
        if i > frames then g.falling = false end
        g.Frame()
    end
end

-- Turns(4, 90, 4, -90): four frames of 90 degrees one way, then four the other way.
local function Turns(...)
    local list, args = {}, { ... }
    for i = 1, #args, 2 do
        for _ = 1, args[i] do list[#list + 1] = args[i + 1] end
    end
    return list
end

local function Tricks(g)
    local names, combo = {}, g.ns.engine.combo
    for i, t in ipairs(combo and combo.tricks or {}) do names[i] = t.name end
    return table.concat(names, ", ")
end

local function Last(g)
    local tricks = g.ns.engine.combo.tricks
    return tricks[#tricks]
end

---------------------------------------------------------------- Revert
Test("spinning one way and then back is a Revert, either way round", function()
    for _, way in ipairs({ 1, -1 }) do
        local g = Game()
        Jump(g, HOP, Turns(3, 60 * way, 3, -60 * way))
        Equal(Tricks(g), "Hop Up, 180 Revert")
        Equal(Last(g).landing, "clean")
        Equal(Last(g).points, 250, "both turns, clean")
        Equal(Last(g).spin, 180, "spin")
    end
end)

Test("a Revert is as big as the smaller turn", function()
    local g = Game()
    Jump(g, DROP, Turns(6, 60, 6, -60))
    Equal(Tricks(g), "Drop, 360 Revert")
    g = Game()
    Jump(g, DROP, Turns(6, 60, 3, -60))
    Equal(Tricks(g), "180 Drop, 180 Revert")
end)

Test("spinning on in one direction is never a Revert and has no limit", function()
    local g = Game()
    Jump(g, DROP, Turns(12, 85))
    Equal(Tricks(g), "900 Drop")
    local ns, t = g.ns, {}
    for _ = 1, 10000 do ns.TrackTurn(t, 80) end
    Equal(t.revert, nil)
    for _ = 1, 10000 do ns.TrackTurn(t, -80) end
    Equal(ns.SpinSteps(t.revert), math.floor((800000 + 30) / 180), "a huge Revert")
end)

Test("small turns back are no Revert and do not split a turn", function()
    local g = Game()
    Jump(g, DROP, Turns(6, 60, 2, -60))
    Equal(Tricks(g), "180 Drop")
    g = Game()
    Jump(g, DROP, Turns(3, 60, 1, -40, 3, 73.4, 5, -72))
    Equal(Tricks(g), "Drop, 360 Revert", "with a wobble on the way")
end)

Test("a very fast spin that looks like a turn back for a frame is no Revert", function()
    local g = Game()
    Jump(g, DROP, Turns(4, 80, 1, 200, 4, 80))
    assert(not Tricks(g):find("Revert"), Tricks(g))
end)

Test("one Revert per jump, the best one, and a new jump starts over", function()
    local t, g = {}, Game()
    for _, d in ipairs(Turns(3, 60, 3, -60, 3, 60, 6, -60, 6, 60, 3, -60)) do g.ns.TrackTurn(t, d) end
    Equal(math.floor(t.revert + 0.5), 360)
    Jump(g, DROP, Turns(3, 60))
    Jump(g, DROP, Turns(3, -60))
    Equal(Tricks(g), "180 Drop, 180 Drop")
end)

Test("a sketchy Revert pays half", function()
    local g = Game()
    Jump(g, HOP, Turns(3, 60, 3, -85))
    Equal(Last(g).name, "180 Revert")
    Equal(Last(g).landing, "sketchy")
    Equal(Last(g).points, 100)
end)

Test("height makes a Revert pay more, like any spin", function()
    local g = Game()
    Jump(g, DROP, Turns(3, 60, 3, -60))
    local drop = g.ns.engine.combo.tricks[1].drop
    Equal(Last(g).points, math.floor(200 * (1 + drop / 10) * 1.25 + 0.5))
end)

Test("on level ground a Revert holds a combo, but only twice in a row and not alone", function()
    local g, back = Game(), Turns(3, 60, 3, -60)
    Jump(g, FLAT, back)
    Equal(Tricks(g), "")
    Jump(g, DROP)
    for _ = 1, 3 do Jump(g, FLAT, back) end
    Equal(Tricks(g), "Drop, 180 Revert, 180 Revert")
end)

---------------------------------------------------------------- take-off
Test("jumping off backwards or sideways pays extra, forwards and on the spot do not", function()
    local function Points(north, west, frames)
        local g = Game()
        Jump(g, frames or DROP, nil, north, west)
        return Last(g).points, Last(g).takeoff, Tricks(g)
    end
    for _, frames in ipairs({ HOP, DROP }) do
        local plain = Points(0, 0, frames)
        for _, case in ipairs({ { 0.7, 0, 0 }, { 0.5, 0.5, 0 }, { 0.5, -0.5, 0 }, { 0, 0.7, 25, "sideways" }, { 0, -0.7, 25, "sideways" },
            { -0.45, 0, 50, "backwards" }, { -0.3, 0.3, 50, "backwards" }, { -0.3, -0.3, 50, "backwards" } }) do
            local points, takeoff, names = Points(case[1], case[2], frames)
            local what = ("%s north, %s west"):format(case[1], case[2])
            Equal(points, plain + case[3], what)
            Equal(takeoff, case[4], what)
            Equal(names, frames == HOP and "Hop Up" or "Drop", what)
        end
    end
end)

Test("the facing at take-off counts, not the one at landing", function()
    local g = Game()
    Jump(g, DROP, Turns(3, 60), 0.7)
    Equal(Last(g).takeoff, nil, "forwards, landing backwards")
end)

Test("walking off an edge backwards pays nothing extra", function()
    local g = Game()
    g.ns.engine:Land(1.5, false, 0, 1, false, nil, nil, "backwards")
    Equal(Last(g).takeoff, nil)
end)

Test("a backwards jump on level ground does not hold a combo by itself", function()
    local g = Game()
    Jump(g, DROP)
    Jump(g, FLAT, nil, -0.45)
    Equal(Tricks(g), "Drop")
end)

---------------------------------------------------------------- playing together
local function NewHorse()
    local ns = { db = { bailAt = 50, word = 1, spots = {} }, mode = "foot", Say = function() end, Sound = function() end,
        UI = { Refresh = function() end }, Run = { Active = function() return false end },
        BailText = tostring, BailCode = function() return 0 end, BailFromCode = function() return 50 end, sent = {} }
    ns.Comm = { Label = tostring, UnitKey = function() return "Me" end, InParty = function() return true end,
        Queue = function(_, key, msg) ns.sent[key] = msg end }
    setfenv(assert(loadfile("Horse.lua")), setmetatable({ GetTime = function() return 100 end }, { __index = _G }))("Ledgeline", ns)
    return ns
end

local function Play(phase, tricks, chain)
    local ns = NewHorse()
    ns.Horse.game = { id = 123456, mode = "foot", word = 1, phase = phase, round = 1, setter = phase == "S" and 1 or 2,
        me = 1, host = 2, chain = chain or {}, players = { { key = "Me", letters = 0, status = phase == "S" and "s" or "-" },
        { key = "You", letters = 0, status = phase == "S" and "-" or "s" } } }
    local combo = { tricks = {}, count = 0, safeCount = 0 }
    for i, t in ipairs(tricks) do
        combo.tricks[i], combo.count, combo.safeCount = t, i, i
        ns.Horse:OnTrick(t, combo)
    end
    ns.Horse:OnBank(combo)
    return ns.sent.K and ns.sent.K:match("^K:%d+:%d+:([^:]+):"), ns
end

Test("a Revert can be set and copied in H-O-R-S-E, and a smaller one is a miss", function()
    local function Chain(size) return { { name = "Drop", drop = 5, takeoff = "backwards" }, { name = size .. " Revert", spin = size } } end
    local sent = Play("S", Chain(360))
    Equal(sent, "D0.5,V2")
    local other = NewHorse()
    other.Horse.game = { id = 123456, phase = "S", round = 1, setter = 2, me = 1, host = 2, chain = {},
        players = { { key = "Me", status = "-" }, { key = "You", status = "s" } } }
    other.Horse:Receive("K", "You", "123456:1:" .. sent .. ":-")
    local chain = other.Horse.game.chain
    Equal(#chain, 2, "chain length")
    Equal(Play("C", Chain(360), chain), "1", "same")
    Equal(Play("C", Chain(540), chain), "1", "bigger")
    Equal(Play("C", Chain(180), chain), "0", "smaller")
end)

Test("H-O-R-S-E and runs ignore 0.7.0 invitations", function()
    local ns = NewHorse()
    ns.Horse:Receive("G", "You", "123456:f:20:1:0:3")
    Equal(ns.Horse:Offered(), false, "game")
    setfenv(assert(loadfile("Challenge.lua")), setmetatable({ GetTime = function() return 100 end }, { __index = _G }))("Ledgeline", ns)
    ns.Run:ReceiveOffer("You", "123456:f:130:0:5")
    Equal(ns.Run:Offered(), false, "run")
end)

print(fails == 0 and "all passed" or fails .. " failed")
return fails > 0
