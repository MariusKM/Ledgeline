-- Reads the player's movement each frame and feeds it to the scoring rules.
local ADDON, ns = ...
local C, UI, Comm = ns.C, ns.UI, ns.Comm

-- The client can hand add-ons "secret" values that error when used. Treat as missing.
function ns.Plain(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end
local Plain = ns.Plain

function ns.Say(msg) print("|cff5ce6bfLedgeline|r: " .. msg) end
local Say = ns.Say

function ns.Sound(name)
    if ns.db.sound then
        PlaySoundFile("Interface\\AddOns\\" .. ADDON .. "\\Sounds\\" .. name .. ".ogg", "SFX")
    end
end
local Sound = ns.Sound

ns.OPTIONS = {
    { "graffiti", "Graffiti lettering" }, { "splash", "Paint splash" }, { "fx", "Trick effects" }, { "sound", "Sounds" },
    { "bail", "Bail: a hard fall loses the combo" }, { "heat", "Special meter: double points" },
    { "stale", "Repeat penalty between combos" }, { "horseLock", "Lock my game chains to my spots" }, { "mounted", "Mounted mode" }, { "enabled", "Scoring" },
}

-- "foot" or "mount". Each has its own scores, records and calibration.
ns.mode = "foot"

local function NewSession() return { score = 0, best = 0, tricks = 0, list = {} } end

local function Count(list, trick)
    local st = list[trick.name] or { count = 0, best = 0 }
    list[trick.name] = st
    st.count, st.best = st.count + 1, math.max(st.best, trick.points)
end

---------------------------------------------------------------- scoring results
local engine = ns.Engine.New({
    OnTrick = function(trick, combo)
        ns.Spots:Touch(combo)
        ns.Horse:OnTrick(trick, combo)
        UI:ShowCombo(combo, GetTime())
        Sound("link" .. math.min(combo.count, 6))
        if trick.drop then Sound("land") end
        if (trick.spin or 0) >= 180 then Sound("spin") end
    end,
    OnGrindStart = function() Sound("grind") end,
    OnBank = function(points, combo)
        local db = ns.db[ns.mode]
        local r, s = db.records, db.session
        for i = 1, combo.safeCount do
            local t = combo.tricks[i]
            Count(db.tricks, t)
            Count(s.list, t)
            r.drop = math.max(r.drop, t.drop or 0)
            r.spin = math.max(r.spin, t.spin or 0)
            r.grind = math.max(r.grind, t.grind or 0)
        end
        ns.Spots:Bank(combo, points, ns.mode)
        local record = points > r.combo
        if record then r.combo, r.mult = points, combo.mult end
        r.banked = r.banked + 1
        db.total = db.total + points
        s.score, s.best = s.score + points, math.max(s.best, points)
        s.tricks = s.tricks + combo.safeCount
        local landed = {}
        for i = 1, combo.safeCount do landed[i] = combo.tricks[i] end
        ns.Goals:Bank(landed, points)
        ns.Run:Bank(points, ns.mode)
        ns.Horse:OnBank(combo)
        ns.CheckRank()
        UI:ShowResult("+" .. ns.Commas(points), record and "New best combo!" or combo.safeCount .. " tricks banked", GetTime())
        UI:Splash(GetTime(), points, record)
        Sound((record or points >= 5000) and "bankbig" or "bank")
        UI:Refresh()
        Comm:SendScore()
    end,
    OnHot = function() Sound("hot") end,
    OnLost = function(combo, reason)
        ns.Horse:OnLost(combo, reason)
        if reason then
            UI:ShowResult("BAIL!", reason, GetTime())
            Sound("bail")
            return
        end
        UI:ShowResult("Lost it", "You have to come down on your feet to bank", GetTime())
        Sound("lost")
    end,
})
ns.engine = engine

---------------------------------------------------------------- reading movement
local SLOW_FALL = { 130, 1706, 12438, 16593 }

local function SlowFalling()
    local get = C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID
    if not get then return false end
    for _, id in ipairs(SLOW_FALL) do
        local ok, aura = pcall(get, id)
        if ok and Plain(aura) then return true end
    end
    return false
end

local function PauseReason()
    if not ns.db.enabled then return "switched off" end
    if InCombatLockdown() then return "in combat" end
    if IsInInstance() then return "in an instance" end
    if IsMounted() and not ns.db.mounted then return "mounted, and mounted mode is off" end
    if IsFlying and Plain(IsFlying()) then return "flying" end
    if UnitOnTaxi("player") then return "on a flight path" end
    if UnitIsDeadOrGhost("player") then return "dead" end
    if UnitInVehicle and UnitInVehicle("player") then return "in a vehicle" end
end

local lastJump = -10
local air            -- { start, jumped, spin, valid } while off the ground
local px, py, pf     -- last position and facing
local calibrating    -- list of measured flat jumps
local wasPaused

-- Until mounted jumps are calibrated, use the on-foot value.
local function LoadOffset()
    engine.airOffset = ns.db[ns.mode].airOffset or ns.db.foot.airOffset or 0
end

function ns.ResetSession(mode)
    ns.db[mode].session = NewSession()
    if ns.mode == mode then
        engine.combo = nil
        engine:ResetLine()
        if air then air.valid = false end
        if not UI.moving then UI.hud:Hide() end
    end
    UI:Refresh()
    Comm:SendScore()
end

local function ApplyRules()
    engine.rules = ns.Run:Rules() or ns.Horse:Rules() or { bail = ns.db.bail, bailAt = ns.db.bailAt, heat = ns.db.heat, stale = ns.db.stale }
end

function ns.ToggleOption(key)
    ns.db[key] = not ns.db[key]
    if key == "graffiti" then UI:ApplyFont() end
    if key == "mounted" and ns.db.mounted then Comm:SendScore() end
    UI:Refresh()
end
function ns.ToggleSound() ns.ToggleOption("sound") end
function ns.ToggleMounted() ns.ToggleOption("mounted") end

-- Add-ons cannot read health or damage amounts in this client. Fall damage is a share of
-- maximum health that grows with height, so the share is estimated from the drop. The game
-- does announce that the player was hurt, which confirms that the fall did damage at all.
local BAIL_MIN_DROP = 8    -- lower drops never hurt
function ns.FallShare(drop) return math.max(0, 1.8 * drop - 24.26) end -- percent

-- The limit runs from 50 to 100 percent and travels in messages as 0 to 5.
function ns.BailCode(limit) return limit / 10 - 5 end
function ns.BailFromCode(code) return (tonumber(code) + 5) * 10 end
function ns.BailText(limit) return limit >= 100 and "death only" or limit .. "% health" end
function ns.NextBailLimit() ns.db.bailAt = ns.db.bailAt >= 100 and 50 or ns.db.bailAt + 10 end
local landing, hurtAt = nil, -10

-- At 100 percent only dying counts, and that is handled when it happens.
local function TooHard(share)
    local r = engine.rules
    if engine.combo and r.bail and r.bailAt < 100 and share >= r.bailAt then
        engine:Bail(("That fall cost about %d%% of your health"):format(math.min(99, share)))
    end
end

local function CheckBail()
    if landing and math.abs(hurtAt - landing.at) < 1.2 then
        local share = landing.share
        ns.db.hurtSeen = true
        landing = nil
        TooHard(share)
    end
end

local function Landed(now, drop)
    if drop < BAIL_MIN_DROP or not engine.combo then return end
    landing = { at = now, share = ns.FallShare(drop) }
    CheckBail()
    if not landing or ns.db.hurtSeen then return end
    -- Never had that signal on this account: judge by height alone.
    local mine, combo = landing, engine.combo
    C_Timer.After(1.0, function()
        if landing == mine and engine.combo == combo then
            landing = nil
            TooHard(mine.share)
        end
    end)
end

local function Calibrate(seconds)
    calibrating[#calibrating + 1] = seconds
    Say(("jump %d of 3: %.2f s in the air"):format(#calibrating, seconds))
    if #calibrating < 3 then return end
    local a, b, c = calibrating[1], calibrating[2], calibrating[3]
    calibrating = nil
    local mean, spread = (a + b + c) / 3, math.max(a, b, c) - math.min(a, b, c)
    if spread > 0.12 or mean < 0.25 or mean > 1.3 then
        Say("those jumps did not match. Find level ground and type /ledge calibrate again.")
        return
    end
    ns.db[ns.mode].airOffset = C.FLAT_AIR - mean
    LoadOffset()
    Say((ns.mode == "mount" and "mounted jumps" or "jumps on foot") .. " calibrated. You are ready to go.")
end

---------------------------------------------------------------- Moonflip
-- The game does not tell add-ons when the night elf flip animation plays, so this is a
-- key press with its own timing: once per jump, and not too close to the ground.
function ns.IsNightElf()
    local _, race = UnitRace("player")
    return Plain(race) == "NightElf"
end

function ns.MoonKey() return (GetBindingKey("LEDGELINE_MOONFLIP")) end

BINDING_HEADER_LEDGELINE = "Ledgeline"
BINDING_NAME_LEDGELINE_MOONFLIP = "Moonflip (night elves, in mid-air)"

function Ledgeline_Moonflip()
    if not ns.IsNightElf() then return Say("only night elves can Moonflip") end
    if not air or not air.valid or air.flip or calibrating then return end
    if not ns.Horse:MoonAllowed() then return Say("no Moonflips in this game, not everyone is a night elf") end
    air.flip = GetTime()
    Sound("spin")
end

local function SetMoonKey(key)
    if not ns.IsNightElf() then return Say("only night elves can Moonflip") end
    if InCombatLockdown() then return Say("keys cannot be changed in combat") end
    key = key:upper()
    local used = GetBindingAction(key)
    if used and used ~= "" and used ~= "LEDGELINE_MOONFLIP" then
        return Say(key .. " is already used by the game. Pick another key.")
    end
    local old = ns.MoonKey()
    if not SetBinding(key, "LEDGELINE_MOONFLIP") then return Say(key .. " is not a key the game knows") end
    if old and old ~= key then SetBinding(old) end
    SaveBindings(GetCurrentBindingSet())
    Say("press " .. key .. " in mid-air to Moonflip")
    UI:Refresh()
end

---------------------------------------------------------------- more tricks in the air
-- Once per jump each. Unlike a late Moonflip, a late one is only ignored: the game confirms
-- these with a delay, so being late is not always the player's fault.
local AIR_TRICKS = { "Spellflip", "Weapon Flip", "Weapon Swap" }

local function AirTrick(name, at)
    if air and air.valid and not calibrating and not air[name] then air[name] = at end
end

-- Casting can draw or sheathe a weapon too, so a Weapon Flip needs the key and then a change.
local sheath      -- weapon state in the last frame
local weaponKey   -- { air, from, at } after the key was pressed in the air

local function WeaponKey()
    if air then weaponKey = { air = air, from = sheath, at = GetTime() } end
end

local function WatchWeapon()
    sheath = GetSheathState and Plain(GetSheathState())
    if not weaponKey then return end
    if weaponKey.air ~= air then weaponKey = nil
    elseif sheath ~= weaponKey.from then
        AirTrick("Weapon Flip", weaponKey.at)
        weaponKey = nil
    end
end

-- What was done early enough, as a list for the scoring rules, or nil.
local function Extras(a, now)
    local list = {}
    if a.flip then list[1] = "Moonflip" end
    for _, name in ipairs(AIR_TRICKS) do
        if a[name] and now - a[name] >= C.FLIP_TIME then list[#list + 1] = name
        elseif a[name] and ns.debug then Say(name .. " was too close to the landing") end
    end
    return #list > 0 and list or nil
end

---------------------------------------------------------------- tricks right after landing
local FAKIE_YARDS, FAKIE_TIME = 2, 1.5
local FAKIE_GRACE = 0.25   -- seconds after landing to get your feet sorted
local SEAT_TIME = 0.75
local after                -- the last landing that counted: { at, backwards, walked, seat }

-- Direction of a movement compared with a facing: 0 is ahead, 90 is left, 180 is behind.
local function Bearing(west, north, facing)
    return (math.deg(math.atan2(west, north) - facing) + 180) % 360 - 180
end

local function WentBackwards(a, f)
    if not (a.x and f and ns.pos) then return false end
    local west, north = ns.pos.x - a.x, ns.pos.y - a.y
    return west * west + north * north >= 1 and math.abs(Bearing(west, north, f)) >= 135
end

-- Called while on the ground. Landing backwards and walking on the same way is a Fakie.
local function CheckFakie(west, north, dist, f, now)
    if not after or not after.backwards then return end
    if now - after.at > FAKIE_TIME then after.backwards = false return end
    if dist == 0 or not f then return end
    if math.abs(Bearing(west, north, f)) >= 135 then
        after.walked = after.walked + dist
        if after.walked >= FAKIE_YARDS then
            after.backwards = false
            engine:AfterLanding("Fakie", now)
        end
    elseif now - after.at > FAKIE_GRACE then
        after.backwards = false
    end
end

-- The game does not say whether you sit, so this goes by the key or /sit. Both do nothing
-- while you move, and pressing twice stands you up, so only the first press counts.
local function Sit()
    local now = GetTime()
    if not after or after.seat or air or ns.mode ~= "foot" or now - after.at > SEAT_TIME then return end
    if Plain(IsPlayerMoving()) or Plain(IsFalling()) then return end
    after.seat = true
    engine:AfterLanding("Take a Seat", now)
end

-- For debug: when something happened, compared with the jump.
local landedAt
function ns.AirTag()
    local now = GetTime()
    if air then return ("air %.2f s"):format(now - air.start) end
    if landedAt and now - landedAt < 1 then return ("%.2f s after landing"):format(now - landedAt) end
    return "ground"
end

-- Which way the jump went, compared with where you faced at take-off. Running forwards or
-- backwards with a strafe key held is 45 degrees off, and still counts as that way.
local function Travel(a)
    if not (a.x and a.f and ns.pos) then return "unknown" end
    local west, north = ns.pos.x - a.x, ns.pos.y - a.y
    if west * west + north * north < 1 then return "on the spot" end
    local deg = Bearing(west, north, a.f)
    return math.abs(deg) < 67.5 and "forwards" or math.abs(deg) > 112.5 and "backwards" or deg > 0 and "left" or "right"
end

local TAKEOFF = { backwards = "backwards", left = "sideways", right = "sideways" }

local function EndAir(now, f)
    local a = air
    air, landedAt = nil, now
    if now - a.start >= C.MIN_AIR then after = nil end -- a bump does not end a Fakie
    if not a.valid then return end
    local seconds = now - a.start
    local spin = math.deg(a.spin)
    local water, travel = IsSwimming(), Travel(a)
    if ns.debug then
        local t = a.jumped and seconds + engine.airOffset or seconds
        Say(("%s, %.2f s, drop %.1f yd, turned %.0f deg (%s)"):format(a.jumped and "jump" or "walked off",
            seconds, ns.DropAfter(t, a.jumped), spin, ns.Landing(spin, a.revert))
            .. (", about %d%% fall damage, travelled %s"):format(ns.FallShare(ns.DropAfter(t, a.jumped)), travel)
            .. (a.revert and (", turned back %.0f deg"):format(a.revert) or ""))
    end
    if calibrating then
        if a.jumped then Calibrate(seconds) end
        return
    end
    if SlowFalling() then return end
    if a.flip and now - a.flip < C.FLIP_TIME then
        local reason = "Moonflip too late"
        if engine.combo then engine:Bail(reason) else UI:ShowResult("BAIL!", reason, now) end
        return
    end
    engine:Land(seconds, a.jumped, spin, now, water, Extras(a, now), a.revert, TAKEOFF[travel])
    if not water then
        if engine.combo and engine.lastLand == now then
            after = { at = now, backwards = WentBackwards(a, f), walked = 0 }
        end
        Landed(now, ns.DropAfter(a.jumped and seconds + engine.airOffset or seconds, a.jumped))
    end
end

local function AddTurn(f)
    if not (f and pf) then return end
    local d = f - pf
    if d > math.pi then d = d - 2 * math.pi elseif d < -math.pi then d = d + 2 * math.pi end
    air.spin = air.spin + d
    ns.TrackTurn(air, math.deg(d))
end

local function OnUpdate(_, dt)
    local now = GetTime()
    local falling = Plain(IsFalling()) and true or false
    local mode = IsMounted() and "mount" or "foot"
    if mode ~= ns.mode then
        -- Bank to the scoreboard the combo was made on before switching.
        ns.Horse:Interrupt(not UnitIsDeadOrGhost("player") and engine.combo)
        if UnitIsDeadOrGhost("player") then engine:Bail("You died") else engine:Finish() end
        ns.mode, calibrating, after = mode, nil, nil
        if air then air.valid = false end
        LoadOffset()
    end
    local paused = PauseReason()
    ApplyRules()
    WatchWeapon()
    local y, x, _, map = UnitPosition("player")
    local f = GetPlayerFacing()
    x, y, f, map = Plain(x), Plain(y), Plain(f), Plain(map)
    ns.pos = x and y and map and { x = x, y = y, map = map } or nil

    local dist = 0
    if x and y and px then
        dist = math.sqrt((x - px) ^ 2 + (y - py) ^ 2)
        if dist > math.max(3, 40 * dt) then -- teleport or loading screen
            dist = 0
            if air then air.valid = false end
        end
    end

    if paused then
        after = nil
        -- Mark the whole fall as void, even if the pause ends before landing.
        air = falling and { valid = false, spin = 0, start = now } or nil
        if UnitIsDeadOrGhost("player") then engine:Bail("You died")
        elseif engine.combo then
            ns.Horse:Interrupt(engine.combo)
            engine:Finish()
        else engine:ResetLine() end
    elseif falling then
        if not air then
            -- Some clients may only report the way down, so allow for a late start then.
            local grace = (calibrating or engine.airOffset > 0.25) and 0.6 or 0.35
            air = { start = now, jumped = not ns.jumpHooked or now - lastJump < grace, spin = 0, valid = not wasPaused,
                x = px, y = py, f = pf }
        end
        AddTurn(f)
    else
        if air then
            AddTurn(f) -- a fast spin turns several degrees in the landing frame alone
            EndAir(now, f)
        elseif x and px then
            CheckFakie(x - px, y - py, Plain(IsPlayerMoving()) and dist or 0, f, now)
        end
        if IsSwimming() then dist = 0 end
        if not Plain(IsPlayerMoving()) then dist = 0 end -- boats and lifts carry you
        engine:Ground(dist, dt, now)
    end
    px, py, pf, wasPaused = x, y, f, paused ~= nil

    local left
    if engine.combo then
        local span = engine.raised and C.RAISED_IDLE or C.COMBO_WINDOW
        left = air and 1 or math.max(0, 1 - (now - engine.lastLand) / span)
    end
    local status, chain, letters = ns.Run:Tick(now)
    if not status then status, chain, letters = ns.Horse:Tick(now) end
    -- The engine's clock stops while scoring is paused, so compare with the real time.
    local hot = engine:Hot() and now < engine.hotUntil and engine.hotUntil - now or nil
    if not status and hot then status = ("Double points %d"):format(math.ceil(hot)) end
    UI:SetStatus(status, chain, letters)
    UI:Tick(now, left, not paused and hot or nil)
end

---------------------------------------------------------------- commands
local function Command(input)
    local spot = (input or ""):match("^%s*[sS][pP][oO][tT]%s+(.+)$")
    if spot then return ns.Spots:Save(spot) end
    local key = (input or ""):match("^%s*[kK][eE][yY]%s+(%S+)%s*$")
    if key then return SetMoonKey(key) end
    local cmd = (input or ""):lower():match("^%s*(%S*)")
    if cmd == "" then UI:ToggleBoard()
    elseif cmd == "calibrate" then
        if PauseReason() then
            Say("cannot calibrate while " .. PauseReason())
            return
        end
        engine:ResetLine()
        engine.combo, calibrating = nil, {}
        Say((ns.mode == "mount" and "stay mounted, " or "") .. "stand on level ground and jump 3 times on the spot.")
    elseif cmd == "sound" then
        ns.ToggleSound()
        Say("sounds " .. (ns.db.sound and "on" or "off"))
    elseif cmd == "mounted" then
        ns.ToggleMounted()
        Say("mounted mode " .. (ns.db.mounted and "on" or "off"))
    elseif cmd == "run" then ns.Run:Start()
    elseif cmd == "horse" then ns.Horse:Start()
    elseif cmd == "join" then
        if ns.Horse:Offered() then ns.Horse:Join() else ns.Run:Join() end
    elseif cmd == "leave" then
        if ns.Horse:Busy() then ns.Horse:Leave() else ns.Run:Leave() end
    elseif cmd == "key" then
        Say(ns.MoonKey() and "Moonflip is on " .. ns.MoonKey() or "type /ledge key X to set your Moonflip key")
    elseif cmd == "spot" then ns.Spots:Save()
    elseif cmd == "accept" then ns.Spots:Accept()
    elseif cmd == "font" then
        ns.ToggleOption("graffiti")
        Say(ns.db.graffiti and "graffiti lettering" or "plain lettering")
    elseif cmd == "reset" then
        ns.ResetSession("foot")
        ns.ResetSession("mount")
        Say("session scores cleared. All-time scores and records are kept.")
    elseif cmd == "layout" then
        UI:ResetLayout()
        Say("windows are back to their starting size and place.")
    elseif cmd == "move" then UI:ToggleMove()
    elseif cmd == "on" or cmd == "off" then
        ns.db.enabled = cmd == "on"
        Say("scoring " .. cmd)
    elseif cmd == "status" then
        Say(PauseReason() and "paused, " .. PauseReason() or "ready")
    elseif cmd == "debug" then
        ns.debug = not ns.debug
        ns.Probe:Set(ns.debug)
        Say("landing and action details " .. (ns.debug and "on" or "off"))
    else
        Say("/ledge opens the scoreboard. Also: run, horse, join, leave, spot NAME, accept, reset, mounted, font, move, layout, calibrate, key X, sound, on, off, status, debug")
    end
end

---------------------------------------------------------------- start-up
local function Defaults(t, d)
    for k, v in pairs(d) do
        if type(v) == "table" then
            t[k] = type(t[k]) == "table" and t[k] or {}
            Defaults(t[k], v)
        elseif t[k] == nil then
            t[k] = v
        end
    end
end

local frame = CreateFrame("Frame")
local events = {}

function events.ADDON_LOADED(name)
    if name ~= ADDON then return end
    LedgelineDB = LedgelineDB or {}
    ns.db = LedgelineDB
    if not ns.db.foot and ns.db.records then -- scores saved by 0.1.0
        ns.db.foot = {}
        for _, k in ipairs({ "airOffset", "total", "tricks", "records", "session" }) do
            ns.db.foot[k], ns.db[k] = ns.db[k], nil
        end
    end
    Defaults(ns.db, { enabled = true, sound = true, mounted = false, boardScale = 1, boardRows = 10,
        graffiti = true, splash = true, fx = true, bail = true, bailAt = 50, heat = true, stale = true, horseLock = false, word = 1, bonus = 0, spots = {}, goals = {} })
    for _, mode in ipairs({ "foot", "mount" }) do
        ns.db[mode] = ns.db[mode] or {}
        Defaults(ns.db[mode], { total = 0, tricks = {}, session = NewSession(),
            records = { combo = 0, mult = 0, drop = 0, spin = 0, grind = 0, banked = 0 } })
    end
    LoadOffset()
    ns.CheckRank()
    UI:BuildHud()
    UI:BuildBoard()
    if type(JumpOrAscendStart) == "function" then
        hooksecurefunc("JumpOrAscendStart", function() lastJump = GetTime() end)
        ns.jumpHooked = true
    end
    if type(ToggleSheath) == "function" then hooksecurefunc("ToggleSheath", WeaponKey) end
    if type(SitStandOrDescendStart) == "function" then hooksecurefunc("SitStandOrDescendStart", Sit) end
    local function Emote(token)
        token = Plain(token)
        if type(token) == "string" and token:upper() == "SIT" then Sit() end
    end
    if C_ChatInfo and C_ChatInfo.PerformEmote then hooksecurefunc(C_ChatInfo, "PerformEmote", Emote)
    elseif DoEmote then hooksecurefunc("DoEmote", Emote) end
    SLASH_LEDGELINE1 = "/ledge"
    SLASH_LEDGELINE2 = "/ledgeline"
    SlashCmdList.LEDGELINE = Command
end

function events.PLAYER_ENTERING_WORLD(isLogin)
    if isLogin then ns.db.foot.session, ns.db.mount.session = NewSession(), NewSession() end
    px, py, pf = nil, nil, nil
    if air then air.valid = false end
    if not ns.started then
        ns.started = true
        Comm:Init()
        frame:SetScript("OnUpdate", OnUpdate)
        if isLogin then Say("loaded. Type /ledge for the scoreboard, /ledge calibrate the first time.") end
    end
end

function events.PLAYER_DEAD()
    engine:Bail("You died")
end

function events.UNIT_COMBAT(unit, action)
    if Plain(unit) == "player" and Plain(action) == "WOUND" then
        hurtAt = GetTime()
        CheckBail()
    end
end

-- The game also reports casts the player did not start, so a Spellflip needs both halves:
-- sent while in the air, and then succeeded.
local sent

function events.UNIT_SPELLCAST_SENT(unit, _, cast)
    if Plain(unit) == "player" then sent = { cast = Plain(cast), air = air, at = GetTime() } end
end

function events.UNIT_SPELLCAST_SUCCEEDED(unit, cast)
    if Plain(unit) ~= "player" or not sent or sent.cast ~= Plain(cast) then return end
    if air and sent.air == air then AirTrick("Spellflip", sent.at) end
    sent = nil
end

local WEAPON_SLOTS = { [16] = true, [17] = true, [18] = true }

function events.PLAYER_EQUIPMENT_CHANGED(slot)
    if WEAPON_SLOTS[Plain(slot) or 0] then AirTrick("Weapon Swap", GetTime()) end
end

function events.GROUP_ROSTER_UPDATE() Comm:RosterChanged() end
function events.CHAT_MSG_ADDON(...) Comm:Receive(...) end

frame:SetScript("OnEvent", function(_, event, ...) events[event](...) end)
for event in pairs(events) do frame:RegisterEvent(event) end
