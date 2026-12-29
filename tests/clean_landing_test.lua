-- Run from the addon folder with Lua 5.1: lua tests/clean_landing_test.lua
-- The game never loads this file, because it is not listed in Ledgeline.toc.
local fails = 0
local function Test(name, fn)
    local ok, err = pcall(fn)
    if not ok then fails = fails + 1 end
    print((ok and "ok    " or "FAIL  ") .. name .. (ok and "" or "\n        " .. tostring(err)))
end
local function Equal(got, want, what)
    if got ~= want then error(("%s: expected %s, got %s"):format(what or "value", tostring(want), tostring(got)), 2) end
end
local function Load(file, ns) assert(loadfile(file))("Ledgeline", ns) end

---------------------------------------------------------------- scoring
local HOP, DROP, FLAT = 0.6, 1.5, 0.825 -- seconds in the air

local function NewEngine()
    local ns = {}
    Load("Engine.lua", ns)
    return ns.Engine.New({}), ns
end

local function Land(air, spin)
    local e = NewEngine()
    e:Land(air, true, spin, 1, false)
    return e.combo and e.combo.tricks[#e.combo.tricks], e
end

Test("landings are rated by distance from the nearest 180", function()
    for spin, want in pairs({ [0] = "normal", [30] = "normal", [31] = "normal", [60] = "normal",
        [61] = "sketchy", [90] = "sketchy", [119] = "sketchy", [120] = "normal", [150] = "clean",
        [180] = "clean", [210] = "clean", [270] = "sketchy", [330] = "clean", [360] = "clean", [540] = "clean" }) do
        Equal(Land(HOP, spin).landing, want, spin .. " degrees")
        Equal(Land(HOP, -spin).landing, want, -spin .. " degrees")
    end
end)

Test("a normal landing pays what it did before", function()
    local _, ns = NewEngine()
    Equal(Land(HOP, 45).points, math.floor(30 - 40 * ns.DropAfter(HOP, true) + 0.5))
end)

Test("landing straight without a spin pays no bonus", function()
    Equal(Land(HOP, 0).points, Land(HOP, 45).points)
end)

Test("a clean spin pays 25% more", function()
    local _, ns = NewEngine()
    Equal(Land(HOP, 180).points, math.floor((30 - 40 * ns.DropAfter(HOP, true) + ns.SpinPoints(1)) * 1.25 + 0.5))
end)

Test("a sketchy landing pays half and keeps the combo", function()
    local trick, e = Land(HOP, 90)
    local _, ns = NewEngine()
    Equal(trick.points, math.floor((30 - 40 * ns.DropAfter(HOP, true)) * 0.5 + 0.5))
    Equal(e.combo.count, 1, "tricks in combo")
end)

Test("drops are rated too, and keep their name", function()
    local clean, normal, sketchy = Land(DROP, 180), Land(DROP, 220), Land(DROP, 270)
    Equal(clean.landing, "clean")
    Equal(sketchy.landing, "sketchy")
    Equal(clean.name, normal.name, "name")
    Equal(sketchy.name, normal.name, "name")
    Equal(math.abs(clean.points - normal.points * 1.25) <= 1, true, "clean drop bonus")
    Equal(math.abs(sketchy.points - normal.points * 0.5) <= 1, true, "sketchy drop penalty")
end)

Test("flat spins and line hops are rated", function()
    local _, e = Land(HOP, 45)
    e:Land(FLAT, true, 270, 2, false)
    local t = e.combo.tricks[#e.combo.tricks]
    Equal(t.name, "180 Line Hop")
    Equal(t.points, 75, "sketchy line hop")
    _, e = Land(DROP, 45)
    e:Land(FLAT, true, 180, 2, false)
    t = e.combo.tricks[#e.combo.tricks]
    Equal(t.name, "180 Flat Spin")
    Equal(t.points, 125, "clean flat spin")
end)

Test("grinds and Moonflips are not rated", function()
    local e = NewEngine()
    e:Land(HOP, true, 0, 1, false)
    e:Ground(10, 0.1, 2)
    e:Land(DROP, true, 90, 3, false, { "Moonflip" })
    for _, t in ipairs(e.combo.tricks) do
        if t.name == "Moonflip" then Equal(t.landing, nil); Equal(t.points, 150) end
        if t.name == "Grind" then Equal(t.landing, nil) end
    end
    Equal(#e.combo.tricks, 4, "tricks")
end)

---------------------------------------------------------------- reading movement
-- Plays one jump through Main.lua and returns the spin handed to the engine.
local function Jump(facings)
    local env, script, onEvent = {}, nil, nil
    local clock, falling, facing = 0, false, 0
    local function No() return false end
    local function Nothing() end
    for k, v in pairs({
        GetTime = function() return clock end, IsFalling = function() return falling end,
        GetPlayerFacing = function() return facing end, UnitPosition = function() return 0, 0, 0, 1 end,
        IsMounted = No, InCombatLockdown = No, IsInInstance = No, UnitOnTaxi = No, UnitIsDeadOrGhost = No,
        IsSwimming = No, IsPlayerMoving = No, hooksecurefunc = Nothing, SlashCmdList = {}, print = Nothing,
        CreateFrame = function()
            return { RegisterEvent = Nothing, SetScript = function(_, what, fn)
                if what == "OnUpdate" then script = fn else onEvent = fn end
            end }
        end,
    }) do env[k] = v end
    setmetatable(env, { __index = _G })
    local stub = setmetatable({}, { __index = function() return Nothing end })
    local ns = { UI = stub, Comm = stub, Run = stub, Horse = stub, Spots = stub, Goals = stub, CheckRank = Nothing }
    Load("Engine.lua", ns)
    setfenv(assert(loadfile("Main.lua")), env)("Ledgeline", ns)
    onEvent(nil, "ADDON_LOADED", "Ledgeline")
    onEvent(nil, "PLAYER_ENTERING_WORLD", false)
    local spin
    ns.engine.Land = function(_, _, _, s) spin = s end
    for i, deg in ipairs(facings) do
        clock, facing = clock + 0.1, math.rad(deg % 360)
        falling = i > 1 and i < #facings
        script(nil, 0.1)
    end
    return spin
end

Test("the turn in the landing frame counts", function()
    Equal(math.floor(Jump({ 0, 40, 80, 120, 160, 180 }) + 0.5), 180)
end)

Test("turning through north adds up", function()
    Equal(math.floor(Jump({ 300, 340, 380, 420, 480 }) + 0.5), 180)
end)

---------------------------------------------------------------- party runs
local function NewRun()
    local ns = { db = { bailAt = 50 }, mode = "foot", Say = function() end, Sound = function() end,
        Horse = { Busy = function() return false end }, UI = { Refresh = function() end },
        BailText = tostring, BailCode = function() return 0 end, BailFromCode = function() return 50 end }
    ns.Comm = { Label = tostring, Queue = function(_, _, msg) ns.sent = msg end }
    Load("Challenge.lua", ns)
    return ns
end

_G.GetTime = _G.GetTime or function() return 100 end

Test("a run invitation reaches players with the same scoring", function()
    local a, b = NewRun(), NewRun()
    a.Run:Start()
    b.Run:ReceiveOffer("A", a.sent:sub(3))
    Equal(b.Run:Offered(), true)
end)

Test("runs do not mix with versions that score differently", function()
    local a, b = NewRun(), NewRun()
    a.Run:Start()
    Equal(a.sent:sub(3):match("^(%d%d%d%d%d%d):([fm]):(%d%d?%d?):([0-5])$"), nil, "0.4.1 reads our invitation")
    b.Run:ReceiveOffer("A", "123456:f:130:0")
    Equal(b.Run:Offered(), false, "we take a 0.4.1 invitation")
    b.Run:ReceiveOffer("A", "123456:f:130:0:2")
    Equal(b.Run:Offered(), false, "we take a 0.5.0 invitation")
    b.Run:ReceiveOffer("A", "123456:f:130:0:3")
    Equal(b.Run:Offered(), false, "we take a 0.5.1 invitation")
    b.Run:ReceiveOffer("A", "123456:f:130:0:4")
    Equal(b.Run:Offered(), false, "we take a 0.6.0 invitation")
end)

---------------------------------------------------------------- combo counter
Test("the counter colors landings and names the latest one", function()
    local env = setmetatable({ CreateFrame = function() return {} end }, { __index = _G })
    local _, ns = NewEngine()
    ns.Comm, ns.Run, ns.Horse, ns.db = {}, {}, {}, {}
    setfenv(assert(loadfile("UI.lua")), env)("Ledgeline", ns)
    local shown
    local none = function() end
    local frame = { SetText = none, Hide = none, Show = none, SetAlpha = none }
    ns.UI.hud = { big = frame, splash = frame, burst = frame, list = { SetText = function(_, s) shown = s end }, SetAlpha = none, Show = none }
    ns.UI:ShowCombo({ base = 1, mult = 4, tricks = { { name = "Hop Up", landing = "clean" }, { name = "Grind" },
        { name = "Drop", landing = "sketchy" }, { name = "Moonflip" } } })
    Equal(shown, "|cff5ce6bfHop Up|r > Grind > |cffff7a61Sketchy Drop|r > Moonflip")
    ns.UI:ShowCombo({ base = 1, mult = 2, tricks = { { name = "Hop Up", landing = "clean" }, { name = "Drop", landing = "normal" } } })
    Equal(shown, "|cff5ce6bfHop Up|r > Drop")
end)

print(fails == 0 and "all passed" or fails .. " failed")
return fails > 0
