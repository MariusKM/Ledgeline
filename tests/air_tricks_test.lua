-- Run from the addon folder with Lua 5.1: lua tests/air_tricks_test.lua
-- Spellflip, Weapon Flip, Weapon Swap, Fakie and Take a Seat.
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

-- during: what to do on which frame. step: yards north per frame. turn: degrees by the landing.
local function Jump(g, frames, during, step, turn)
    local from = g.facing
    g.falling = true
    for i = 1, frames do
        g.north = g.north + (step or 0)
        g.facing = from + math.rad(turn or 0) * i / frames
        g.Frame()
        if during and during[i] then during[i]() end
    end
    g.falling, g.north = false, g.north + (step or 0)
    g.Frame()
end

local function Walk(g, frames, step)
    g.moving = step ~= 0
    for _ = 1, frames do
        g.north = g.north + step
        g.Frame()
    end
end

local function Tricks(g)
    local names, combo = {}, g.ns.engine.combo
    for i, t in ipairs(combo and combo.tricks or {}) do names[i] = t.name end
    return table.concat(names, ", ")
end

local function Cast(g, guid, result)
    return function()
        g.Event("UNIT_SPELLCAST_SENT", "player", "", guid or "a", 604)
        g.Event("UNIT_SPELLCAST_SUCCEEDED", "player", result or guid or "a", 604)
    end
end
local function Swap(g, slot) return function() g.Event("PLAYER_EQUIPMENT_CHANGED", slot or 16, false) end end

---------------------------------------------------------------- in the air
Test("an instant spell in the air is a Spellflip", function()
    local g = Game()
    Jump(g, HOP, { Cast(g) })
    Equal(Tricks(g), "Hop Up, Spellflip")
    Equal(g.ns.engine.combo.tricks[2].points, 100, "points")
end)

Test("swapping a weapon in the air is a Weapon Swap", function()
    for _, slot in ipairs({ 16, 17, 18 }) do
        local g = Game()
        Jump(g, HOP, { Swap(g, slot) })
        Equal(Tricks(g), "Hop Up, Weapon Swap", "slot " .. slot)
    end
end)

Test("other gear is not a Weapon Swap", function()
    local g = Game()
    Jump(g, HOP, { Swap(g, 11) })
    Equal(Tricks(g), "Hop Up")
end)

-- Z: the state may change at once or a moment later.
local function Z(g) return function() g.env.ToggleSheath() g.sheath = g.sheath == 1 and 2 or 1 end end

Test("drawing or sheathing with the key in the air is a Weapon Flip", function()
    local g = Game()
    Jump(g, HOP, { Z(g) })
    Equal(Tricks(g), "Hop Up, Weapon Flip", "state changes after the key")
    Equal(g.ns.engine.combo.tricks[2].points, 100, "points")
    g = Game(function(game) return { ToggleSheath = function() game.sheath = 2 end } end)
    Jump(g, HOP, { function() g.env.ToggleSheath() end })
    Equal(Tricks(g), "Hop Up, Weapon Flip", "state changes with the key")
end)

Test("the weapon key without a change does not count", function()
    local g = Game()
    Jump(g, DROP, { function() g.env.ToggleSheath() end })
    Equal(Tricks(g), "Drop")
end)

Test("a spell that draws or sheathes the weapon is no Weapon Flip", function()
    local g = Game()
    Jump(g, DROP, { function() Cast(g)() g.sheath = 2 end })
    Equal(Tricks(g), "Drop, Spellflip")
end)

Test("the weapon key pressed on the ground does not count", function()
    local g = Game()
    g.env.ToggleSheath()
    Jump(g, DROP, { function() g.sheath = 2 end })
    Equal(Tricks(g), "Drop")
end)

Test("a Weapon Flip close to the ground does not count", function()
    local g = Game()
    Jump(g, DROP, { [10] = Z(g) })
    Equal(Tricks(g), "Drop")
end)

Test("each counts once per jump, in a fixed order", function()
    local g = Game()
    Jump(g, DROP, { Swap(g, 16), Swap(g, 17), Z(g), Z(g), Cast(g, "a"), Cast(g, "b") })
    Equal(Tricks(g), "Drop, Spellflip, Weapon Flip, Weapon Swap")
end)

Test("too close to the ground does not count, but does not bail either", function()
    local g = Game()
    Jump(g, DROP, { [10] = Cast(g), [11] = Swap(g) })
    Equal(Tricks(g), "Drop")
end)

Test("spells the player did not start do not count", function()
    local g = Game()
    Jump(g, DROP, { function() g.Event("UNIT_SPELLCAST_SUCCEEDED", "player", "x", 604) end, Cast(g, "a", "x") })
    Equal(Tricks(g), "Drop")
end)

Test("a spell started on the ground does not count", function()
    local g = Game()
    g.Event("UNIT_SPELLCAST_SENT", "player", "", "a", 604)
    Jump(g, DROP, { function() g.Event("UNIT_SPELLCAST_SUCCEEDED", "player", "a", 604) end })
    Equal(Tricks(g), "Drop")
end)

Test("someone else's spell does not count", function()
    local g = Game()
    Jump(g, DROP, { function()
        g.Event("UNIT_SPELLCAST_SENT", "party1", "", "a", 604)
        g.Event("UNIT_SPELLCAST_SUCCEEDED", "party1", "a", 604)
    end })
    Equal(Tricks(g), "Drop")
end)

Test("air tricks on level ground hold a combo together, but only twice in a row", function()
    local g = Game()
    Jump(g, DROP)
    for _ = 1, 3 do Jump(g, FLAT, { Cast(g) }) end
    Equal(Tricks(g), "Drop, Spellflip, Spellflip")
end)

---------------------------------------------------------------- after landing
Test("landing backwards and walking on backwards is a Fakie", function()
    local g = Game()
    Jump(g, DROP, nil, 0.7, 180)
    Walk(g, 6, 0.45)
    Equal(Tricks(g), "180 Drop, Fakie")
    Equal(g.ns.engine.combo.safeCount, 2, "earned tricks")
    Walk(g, 5, 0.45)
    Equal(Tricks(g), "180 Drop, Fakie", "after walking on")
end)

Test("a Fakie on top of something is only earned by coming down", function()
    local g = Game()
    Jump(g, HOP, nil, 0.7, 180)
    Walk(g, 6, 0.45)
    Equal(Tricks(g), "180 Hop Up, Fakie")
    Equal(g.ns.engine.combo.safeCount, 0, "earned tricks")
end)

Test("a small bump on the way does not spoil a Fakie", function()
    local g = Game()
    Jump(g, DROP, nil, 0.7, 180)
    Walk(g, 2, 0.45)
    Jump(g, 1, nil, 0.45)
    Walk(g, 5, 0.45)
    Equal(Tricks(g), "180 Drop, Fakie")
end)

Test("no Fakie for landing backwards and stopping", function()
    local g = Game()
    Jump(g, DROP, nil, 0.7, 180)
    Walk(g, 6, 0)
    Equal(Tricks(g), "180 Drop")
end)

Test("no Fakie for landing backwards and running off forwards", function()
    local g = Game()
    Jump(g, DROP, nil, 0.7, 180)
    Walk(g, 4, -0.7)
    Walk(g, 6, 0.45)
    Equal(Tricks(g), "180 Drop")
end)

Test("no Fakie for landing forwards and then walking backwards", function()
    local g = Game()
    Jump(g, DROP, nil, 0.7)
    Walk(g, 6, -0.45)
    Equal(Tricks(g), "Drop")
end)

Test("no Fakie for a jump on the spot", function()
    local g = Game()
    Jump(g, DROP, nil, 0, 180)
    Walk(g, 6, 0.45)
    Equal(Tricks(g), "180 Drop")
end)

Test("sitting down right after landing is Take a Seat", function()
    local g = Game()
    Jump(g, DROP)
    g.clock = g.clock + 0.4
    g.env.SitStandOrDescendStart()
    Equal(Tricks(g), "Drop, Take a Seat")
    Equal(g.ns.engine.combo.safeCount, 2, "earned tricks")
    g.env.SitStandOrDescendStart()
    Equal(Tricks(g), "Drop, Take a Seat", "after standing up")
end)

Test("/sit works like the key", function()
    local g = Game()
    Jump(g, DROP)
    g.env.C_ChatInfo.PerformEmote("SIT")
    Equal(Tricks(g), "Drop, Take a Seat")
end)

Test("no seat when late, moving, in the air or without a combo", function()
    local g = Game()
    Jump(g, DROP)
    g.clock = g.clock + 0.8
    g.env.SitStandOrDescendStart()
    Equal(Tricks(g), "Drop", "late")
    g = Game()
    Jump(g, DROP)
    g.moving = true
    g.env.SitStandOrDescendStart()
    Equal(Tricks(g), "Drop", "moving")
    g = Game()
    Jump(g, DROP, { [12] = function() g.env.SitStandOrDescendStart() end })
    Equal(Tricks(g), "Drop", "in the air")
    g = Game()
    Jump(g, FLAT)
    g.env.SitStandOrDescendStart()
    Equal(Tricks(g), "", "no combo")
end)

---------------------------------------------------------------- H-O-R-S-E
local function NewHorse(phase)
    local ns = { db = { bailAt = 50, word = 1, spots = {} }, mode = "foot", Say = function() end, Sound = function() end,
        UI = { Refresh = function() end }, Run = { Active = function() return false end },
        BailText = tostring, BailCode = function() return 0 end, BailFromCode = function() return 50 end, sent = {} }
    ns.Comm = { Label = tostring, UnitKey = function() return "Me" end, InParty = function() return true end,
        Queue = function(_, key, msg) ns.sent[key] = msg end }
    local env = setmetatable({ GetTime = function() return 100 end }, { __index = _G })
    setfenv(assert(loadfile("Horse.lua")), env)("Ledgeline", ns)
    ns.Horse.game = { id = 123456, mode = "foot", word = 1, phase = phase, round = 1, setter = phase == "S" and 1 or 2,
        me = 1, host = 2, chain = {}, players = { { key = "Me", letters = 0, status = phase == "S" and "s" or "-" },
        { key = "You", letters = 0, status = phase == "S" and "-" or "s" } } }
    return ns
end
local function Play(ns, names)
    local combo = { tricks = {}, count = 0, safeCount = 0 }
    for i, name in ipairs(names) do
        combo.tricks[i] = { name = name, drop = name == "Drop" and 5 or nil }
        combo.count, combo.safeCount = i, i
        ns.Horse:OnTrick(combo.tricks[i], combo)
    end
    ns.Horse:OnBank(combo)
    return ns.sent.K and ns.sent.K:match("^K:%d+:%d+:([^:]+):")
end
local ALL = { "Drop", "Spellflip", "Weapon Swap", "Fakie", "Take a Seat" }

for _, tricks in ipairs({ ALL, { "Drop", "Weapon Flip" } }) do
Test("a H-O-R-S-E chain can be set and copied: " .. table.concat(tricks, ", "), function()
    local chain = Play(NewHorse("S"), tricks)
    assert(chain, "no chain was sent")
    local b = NewHorse("C")
    b.Horse.game.phase, b.Horse.game.setter = "S", 2
    b.Horse:Receive("K", "You", ("123456:1:%s:-"):format(chain))
    Equal(#b.Horse.game.chain, #tricks, "chain length")
    b.Horse.game.phase = "C"
    Equal(Play(b, tricks), "1", "copied")
end)
end

Test("an unplanned Fakie does not spoil a try, a wrong trick does", function()
    local function Copy(names)
        local ns = NewHorse("C")
        ns.Horse.game.chain = { { kind = "D", steps = 0, height = 5 }, { kind = "D", steps = 0, height = 5 } }
        return Play(ns, names)
    end
    Equal(Copy({ "Drop", "Fakie", "Drop" }), "1")
    Equal(Copy({ "Drop", "Spellflip", "Drop" }), "0")
end)

Test("H-O-R-S-E games do not mix with versions that lack the new tricks", function()
    local a, b = NewHorse("S"), NewHorse("S")
    a.Horse.game, b.Horse.game = nil, nil
    a.Horse:Start()
    Equal(a.sent.G:sub(3):match("^(%d%d%d%d%d%d):([fm]):(%d%d?):([1-3]):([0-5])$"), nil, "0.5.1 reads our invitation")
    b.Horse:Receive("G", "You", "123456:f:20:1:0")
    Equal(b.Horse:Offered(), false, "we take a 0.5.1 invitation")
    b.Horse:Receive("G", "You", "123456:f:20:1:0:2")
    Equal(b.Horse:Offered(), false, "we take a 0.6.0 invitation")
    b.Horse:Receive("G", "You", a.sent.G:sub(3))
    Equal(b.Horse:Offered(), true, "we take our own invitation")
end)

print(fails == 0 and "all passed" or fails .. " failed")
return fails > 0
