-- Part of /ledge debug: prints what the game tells add-ons about spells, emotes, weapons and
-- gear while you jump. Nothing here scores. It is for finding out what could become a trick.
local _, ns = ...

local Probe = {}
ns.Probe = Probe
local frame = CreateFrame("Frame")
local SHEATH = { "put away", "melee", "ranged" }
local sheath

local function Report(text)
    if ns.debug then ns.Say(("[%s] %s"):format(ns.AirTag(), text)) end
end

local function SheathState()
    return GetSheathState and ns.Plain(GetSheathState())
end

local events = {}

function events.UNIT_SPELLCAST_SUCCEEDED(_, _, id)
    id = ns.Plain(id)
    if not id then return Report("spell, but the game hides which one") end
    local name = C_Spell and C_Spell.GetSpellName and ns.Plain(C_Spell.GetSpellName(id))
    Report(("spell %s (%d)"):format(name or "without a name", id))
end

function events.PLAYER_EQUIPMENT_CHANGED(slot)
    Report("gear slot " .. tostring(ns.Plain(slot) or "hidden"))
end

function events.UPDATE_SHAPESHIFT_FORM() Report("form changed") end

-- "You are moving" and the like: tells us why something did not work.
function events.UI_ERROR_MESSAGE(_, message)
    Report("game says: " .. tostring(ns.Plain(message) or "hidden message"))
end

frame:SetScript("OnEvent", function(_, event, ...) events[event](...) end)

local function Watch()
    local now = SheathState()
    if now == sheath then return end
    Report(("weapon state %s to %s (%s)"):format(tostring(sheath), tostring(now), SHEATH[now] or "unknown"))
    sheath = now
end

-- Hooks cannot be removed, so they are added once and stay quiet while debug is off.
local function Hook()
    if Probe.hooked then return end
    Probe.hooked = true
    local function Emote(token) Report("emote " .. tostring(ns.Plain(token) or "hidden")) end
    if C_ChatInfo and C_ChatInfo.PerformEmote then hooksecurefunc(C_ChatInfo, "PerformEmote", Emote)
    elseif DoEmote then hooksecurefunc("DoEmote", Emote) end
    if ToggleSheath then hooksecurefunc("ToggleSheath", function() Report("weapon key") end) end
end

function Probe:Set(on)
    frame:UnregisterAllEvents()
    frame:SetScript("OnUpdate", on and Watch or nil)
    if not on then return end
    Hook()
    sheath = SheathState()
    for event in pairs(events) do
        -- A game version without one of these events should not break the others.
        if event:find("^UNIT_") then pcall(frame.RegisterUnitEvent, frame, event, "player")
        else pcall(frame.RegisterEvent, frame, event) end
    end
end
