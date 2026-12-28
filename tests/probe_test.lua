-- Run from the addon folder with Lua 5.1: lua tests/probe_test.lua
-- Checks that /ledge debug reports what the player does in mid-air.
local fails = 0
local function Test(name, fn)
    local ok, err = pcall(fn)
    if not ok then fails = fails + 1 end
    print((ok and "ok    " or "FAIL  ") .. name .. (ok and "" or "\n        " .. tostring(err)))
end

local SECRET = {}
local function Nothing() end
local function No() return false end

-- Loads Main.lua and Probe.lua into a small stand-in for the game.
local function Game()
    local g = { clock = 0, falling = false, facing = 0, north = 0, west = 0, sheath = 1, said = {}, frames = {} }
    local env = {
        GetTime = function() return g.clock end, IsFalling = function() return g.falling end,
        GetPlayerFacing = function() return g.facing end, UnitPosition = function() return g.north, g.west, 0, 1 end,
        IsMounted = No, InCombatLockdown = No, IsInInstance = No, UnitOnTaxi = No, UnitIsDeadOrGhost = No,
        IsSwimming = No, IsPlayerMoving = No, PlaySoundFile = Nothing, SlashCmdList = {},
        issecretvalue = function(v) return v == SECRET end,
        GetSheathState = function() return g.sheath end, ToggleSheath = Nothing,
        C_ChatInfo = { PerformEmote = Nothing },
        C_Spell = { GetSpellName = function(id) return id == 604 and "Test Spell" or nil end },
        print = function(s) g.said[#g.said + 1] = s end,
    }
    function env.hooksecurefunc(t, name, fn)
        if type(t) == "string" then t, name, fn = env, t, name end
        local old = t[name]
        t[name] = function(...) old(...) fn(...) end
    end
    function env.CreateFrame()
        local f = { events = {}, scripts = {} }
        function f:RegisterEvent(e) self.events[e] = true end
        function f:RegisterUnitEvent(e) self.events[e] = true end
        function f:UnregisterAllEvents() self.events = {} end
        function f:SetScript(what, fn) self.scripts[what] = fn end
        g.frames[#g.frames + 1] = f
        return f
    end
    setmetatable(env, { __index = _G })
    local stub = setmetatable({}, { __index = function() return Nothing end })
    local ns = { UI = stub, Comm = stub, Run = stub, Horse = stub, Spots = stub, Goals = stub, CheckRank = Nothing }
    for _, file in ipairs({ "Engine.lua", "Probe.lua", "Main.lua" }) do
        setfenv(assert(loadfile(file)), env)("Ledgeline", ns)
    end
    function g.Event(e, ...)
        for _, f in ipairs(g.frames) do if f.events[e] then f.scripts.OnEvent(f, e, ...) end end
    end
    function g.Frame()
        g.clock = g.clock + 0.1
        for _, f in ipairs(g.frames) do if f.scripts.OnUpdate then f.scripts.OnUpdate(f, 0.1) end end
    end
    function g.Said(text)
        for _, s in ipairs(g.said) do if s:find(text, 1, true) then return true end end
        return false
    end
    function g.Expect(text)
        if not g.Said(text) then error(("expected %q in:\n%s"):format(text, table.concat(g.said, "\n")), 2) end
    end
    g.env = env
    g.Event("ADDON_LOADED", "Ledgeline")
    g.Event("PLAYER_ENTERING_WORLD", false)
    g.Frame()
    return g
end

local function Debugging()
    local g = Game()
    g.env.SlashCmdList.LEDGELINE("debug")
    g.Frame()
    return g
end

local function Airborne()
    local g = Debugging()
    g.falling = true
    g.Frame() g.Frame()
    return g
end

Test("a spell in the air is named, with the time since take-off", function()
    local g = Airborne()
    g.Event("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 604)
    g.Expect("[air 0.10 s] spell Test Spell (604)")
end)

Test("a spell the game hides is reported as hidden", function()
    local g = Airborne()
    g.Event("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", SECRET)
    g.Expect("[air 0.10 s] spell, but the game hides which one")
end)

Test("emotes are reported", function()
    local g = Airborne()
    g.env.C_ChatInfo.PerformEmote("CHEER")
    g.Expect("[air 0.10 s] emote CHEER")
end)

Test("weapons are reported when the state changes, and the key press on its own", function()
    local g = Airborne()
    g.env.ToggleSheath()
    g.Expect("[air 0.10 s] weapon key")
    g.sheath = 2
    g.Frame()
    g.Expect("[air 0.20 s] weapon state 1 to 2 (melee)")
end)

Test("gear, forms and game errors are reported", function()
    local g = Airborne()
    g.Event("PLAYER_EQUIPMENT_CHANGED", 16, false)
    g.Event("UPDATE_SHAPESHIFT_FORM")
    g.Event("UI_ERROR_MESSAGE", 50, "You are moving")
    g.Expect("gear slot 16")
    g.Expect("form changed")
    g.Expect("game says: You are moving")
end)

Test("something that arrives late shows how long after landing", function()
    local g = Airborne()
    g.falling = false
    g.Frame()
    g.clock = g.clock + 0.05
    g.Event("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 604)
    g.Expect("[0.05 s after landing] spell")
end)

Test("actions on the ground are marked as such", function()
    local g = Debugging()
    g.env.C_ChatInfo.PerformEmote("CHEER")
    g.Expect("[ground] emote CHEER")
end)

Test("landing tells which way you travelled compared with your facing", function()
    for want, step in pairs({ forwards = { 1, 0 }, backwards = { -1, 0 }, left = { 0, 1 }, right = { 0, -1 } }) do
        local g = Debugging()
        g.falling = true
        for _ = 1, 4 do
            g.Frame()
            g.north, g.west = g.north + step[1], g.west + step[2]
        end
        g.falling = false
        g.Frame()
        g.Expect("travelled " .. want)
    end
end)

Test("nothing is reported while debug is off", function()
    local g = Game()
    local before = #g.said
    g.env.C_ChatInfo.PerformEmote("CHEER")
    g.Event("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 604)
    g.sheath = 2
    g.Frame()
    assert(#g.said == before, "said something")
    g.env.SlashCmdList.LEDGELINE("debug")
    g.env.SlashCmdList.LEDGELINE("debug")
    before = #g.said
    g.env.C_ChatInfo.PerformEmote("CHEER")
    g.Event("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 604)
    assert(#g.said == before, "said something after switching off")
end)

print(fails == 0 and "all passed" or fails .. " failed")
return fails > 0
