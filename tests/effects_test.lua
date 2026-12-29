-- Run from the addon folder with Lua 5.1: lua tests/effects_test.lua
-- Trick lettering, paint bursts and the glow during double points.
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
local function Nothing() end

-- A frame, texture or text that remembers what matters here and accepts everything else.
local function Widget()
    local w = { shown = true, alpha = 1, scale = 1 }
    function w:Show() self.shown = true end
    function w:Hide() self.shown = false end
    function w:SetShown(on) self.shown = on and true or false end
    function w:IsShown() return self.shown end
    function w:SetAlpha(a) self.alpha = a end
    function w:SetScale(s) assert(s > 0, "scale must be above 0"); self.scale = s end
    function w:SetSize(x, y) self.width, self.height = x, y end
    function w:SetText(s) self.text = s end
    function w:SetTextColor(r, g, b) self.color = ("%.2f %.2f %.2f"):format(r, g, b) end
    function w:SetGradient(way, first, last)
        assert(way == "HORIZONTAL" or way == "VERTICAL")
        assert(first.a and last.a, "gradient colors need alpha")
    end
    function w:GetFont() return "font", 12, "" end
    function w:SetFont() return true end
    function w:CreateTexture() return Widget() end
    function w:CreateFontString() return Widget() end
    return setmetatable(w, { __index = function() return Nothing end })
end

local function NewUI()
    local env = setmetatable({ UIParent = Widget(), CreateFrame = Widget,
        CreateColor = function(r, g, b, a) return { r = r, g = g, b = b, a = a } end }, { __index = _G })
    local ns = { Comm = {}, Run = {}, Horse = {}, db = { fx = true, splash = true, graffiti = true } }
    setfenv(assert(loadfile("Engine.lua")), env)("Ledgeline", ns)
    ns.engine = ns.Engine.New({})
    setfenv(assert(loadfile("UI.lua")), env)("Ledgeline", ns)
    ns.UI:BuildHud()
    return ns.UI, ns
end

local function Show(ui, now, ...)
    local tricks = {}
    for _, t in ipairs({ ... }) do
        tricks[#tricks + 1] = t
        ui:ShowCombo({ base = 1, mult = #tricks, tricks = tricks }, now)
    end
end

local MINT, CORAL, PAPER = "0.36 0.90 0.75", "1.00 0.48 0.38", "0.95 0.94 0.90"

---------------------------------------------------------------- lettering
Test("the lettering is colored by the landing", function()
    for landing, want in pairs({ clean = MINT, sketchy = CORAL, normal = PAPER }) do
        local ui = NewUI()
        Show(ui, 10, { name = "360 Drop", points = 400, landing = landing })
        Equal(ui.hud.pop.text.color, want, landing)
        Equal(ui.hud.pop.shown, true)
    end
end)

Test("it pops in, settles and goes away", function()
    local ui = NewUI()
    Show(ui, 10, { name = "Drop", points = 100, landing = "clean" })
    Equal(ui.hud.pop.text.text, "Clean Drop")
    ui:Tick(10, 1)
    Equal(ui.hud.pop.scale < 0.5, true, "starts small")
    ui:Tick(10.1, 1)
    Equal(ui.hud.pop.scale > 1, true, "overshoots")
    ui:Tick(10.5, 1)
    Equal(math.abs(ui.hud.pop.scale - 1) < 0.001, true, "settles")
    Equal(ui.hud.pop.alpha, 1)
    ui:Tick(11.3, 1)
    Equal(ui.hud.pop.alpha < 1, true, "fades")
    ui:Tick(11.6, 1)
    Equal(ui.hud.pop.shown, false)
end)

Test("the biggest trick of a landing gets the lettering, in the color of the landing", function()
    local ui = NewUI()
    Show(ui, 10, { name = "Grind", points = 90 }, { name = "Drop", points = 60, landing = "clean" }, { name = "360 Revert", points = 750, landing = "clean" },
        { name = "Spellflip", points = 100 })
    Equal(ui.hud.pop.text.text, "Clean 360 Revert")
    Show(ui, 10.5, { name = "Fakie", points = 100 })
    Equal(ui.hud.pop.text.text, "Fakie", "next one starts fresh")
    Equal(ui.hud.pop.text.color, PAPER)
end)

Test("a bail or a bank takes the lettering away", function()
    local ui = NewUI()
    Show(ui, 10, { name = "Drop", points = 100 })
    ui:ShowResult("BAIL!", "", 10.1)
    Equal(ui.hud.pop.shown, false)
    ui:Tick(10.2)
    Equal(ui.hud.pop.shown, false)
end)

---------------------------------------------------------------- paint
local function Burst(points, record, fx)
    local ui, ns = NewUI()
    ns.db.fx = fx ~= false
    ui:ShowResult("+", "", 10)
    ui:Splash(10, points, record)
    local second = ui.hud.burst.shown
    ui:Tick(10.5)
    local size = ui.hud.splash.width
    ui:Tick(10.8)
    Equal(ui.hud.burst.shown, false, "second color is gone")
    Equal(ui.hud.splash.shown, true)
    return math.floor(size + 0.5), second
end

Test("paint grows with the combo up to a limit", function()
    Equal(Burst(0), 220)
    Equal(Burst(2500), 275)
    Equal(Burst(5000), 330)
    Equal(Burst(900000), 330)
end)

Test("big combos and records get a second color", function()
    Equal(select(2, Burst(4999)), false)
    Equal(select(2, Burst(5000)), true)
    Equal(select(2, Burst(300, true)), true)
end)

---------------------------------------------------------------- glow
Test("the glow follows the double points and fades with them", function()
    local ui = NewUI()
    Equal(ui.glow.shown, false)
    ui:Tick(10, nil, 15)
    ui:Tick(11, nil, 14)
    local full = ui.glow.alpha
    Equal(ui.glow.shown and full > 0.1 and full < 0.3, true, "visible but soft")
    ui:Tick(24.7, nil, 0.3)
    Equal(ui.glow.alpha < full / 2, true, "fades out")
    ui:Tick(25.1)
    Equal(ui.glow.shown, false)
end)

Test("the switch turns everything off and keeps the plain splash", function()
    local ui, ns = NewUI()
    ui:Tick(10, nil, 15)
    Show(ui, 10, { name = "Drop", points = 100 })
    ns.db.fx = false
    ui:Tick(10.1, 1, 14.9)
    Equal(ui.glow.shown, false, "glow")
    Equal(ui.hud.pop.shown, false, "lettering")
    Show(ui, 11, { name = "Drop", points = 100 })
    Equal(ui.hud.pop.shown, false, "lettering")
    local size, second = Burst(90000, true, false)
    Equal(size, 220)
    Equal(second, false)
end)

---------------------------------------------------------------- double points in the game loop
Test("double points stop showing while paused and when the time is up", function()
    local fighting = false
    local g = Game(function() return { InCombatLockdown = function() return fighting end } end)
    local hot, status
    g.ns.UI = setmetatable(g.ns.UI, nil)
    g.ns.UI.Tick = function(_, _, _, h) hot = h end
    g.ns.UI.SetStatus = function(_, s) status = s end
    setmetatable(g.ns.UI, { __index = function() return Nothing end })
    g.ns.engine.hotUntil = g.clock + 1
    g.Frame()
    Equal(hot ~= nil, true, "glow")
    Equal(status, "Double points 1")
    fighting = true
    g.Frame()
    Equal(hot, nil, "glow in combat")
    for _ = 1, 15 do g.Frame() end
    Equal(status, nil, "counter below zero")
end)

print(fails == 0 and "all passed" or fails .. " failed")
return fails > 0
