-- Shared by the tests: a stand-in for the game with just enough in it to run Main.lua.
local SECRET = {}
local function Nothing() end
local function No() return false end

-- Loads the add-on into a small stand-in for the game.
-- extra: optional function that gets the game and returns more functions for it.
local function Game(extra)
    local g = { clock = 0, falling = false, facing = 0, north = 0, west = 0, sheath = 1, said = {}, frames = {} }
    local env = {
        GetTime = function() return g.clock end, IsFalling = function() return g.falling end,
        GetPlayerFacing = function() return g.facing end, UnitPosition = function() return g.north, g.west, 0, 1 end,
        IsMounted = No, InCombatLockdown = No, IsInInstance = No, UnitOnTaxi = No, UnitIsDeadOrGhost = No,
        IsSwimming = No, IsPlayerMoving = function() return g.moving end, PlaySoundFile = Nothing, SlashCmdList = {},
        issecretvalue = function(v) return v == SECRET end,
        GetSheathState = function() return g.sheath end, ToggleSheath = Nothing, SitStandOrDescendStart = Nothing,
        C_ChatInfo = { PerformEmote = Nothing },
        C_Spell = { GetSpellName = function(id) return id == 604 and "Test Spell" or nil end },
        print = function(s) g.said[#g.said + 1] = s end,
    }
    for k, v in pairs(extra and extra(g) or {}) do env[k] = v end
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
    local ns = { UI = stub, Comm = stub, Run = stub, Horse = stub, Spots = stub, Goals = stub, CheckRank = Nothing, Commas = tostring }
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
    g.env, g.ns, g.SECRET = env, ns, SECRET
    g.Event("ADDON_LOADED", "Ledgeline")
    g.Event("PLAYER_ENTERING_WORLD", false)
    g.Frame()
    return g
end

return Game
