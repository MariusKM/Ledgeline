local _, ns = ...

local UI = {}
ns.UI = UI

local MINT, CORAL, PAPER, DIM = { 0.36, 0.90, 0.75 }, { 1.0, 0.48, 0.38 }, { 0.95, 0.94, 0.90 }, { 0.60, 0.64, 0.68 }

local function Commas(n)
    local s = tostring(math.floor(n + 0.5))
    repeat
        local k
        s, k = s:gsub("^(%d+)(%d%d%d)", "%1,%2")
    until k == 0
    return s
end
ns.Commas = Commas

local function Text(parent, size, color, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    local font = fs:GetFont()
    fs:SetFont(font, size, "OUTLINE")
    fs:SetTextColor(color[1], color[2], color[3])
    fs:SetJustifyH(justify or "LEFT")
    return fs
end

local MEDIA = "Interface\\AddOns\\Ledgeline\\"
local graffiti = {} -- text that switches between the two lettering styles

local function Lettering(fs, size, big)
    graffiti[#graffiti + 1] = { fs = fs, plain = fs:GetFont(), size = size, big = big }
end

function UI:ApplyFont()
    for _, g in ipairs(graffiti) do
        -- The lettering runs small, so it gets a larger size than the plain font.
        local ok = ns.db.graffiti and g.fs:SetFont(MEDIA .. "Fonts\\SedgwickAveDisplay.ttf", g.big, "OUTLINE")
        if ok == false or not ns.db.graffiti then g.fs:SetFont(g.plain, g.size, "OUTLINE") end
    end
end

local function Block(parent, layer, r, g, b, a)
    local t = parent:CreateTexture(nil, layer)
    t:SetColorTexture(r, g, b, a or 1)
    return t
end

local function Movable(frame, key)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(f)
        f:StopMovingOrSizing()
        f:SetUserPlaced(false) -- we save the position ourselves
        local point, _, rel, x, y = f:GetPoint()
        ns.db[key] = { point, rel, x, y }
    end)
end

local function Place(frame, key, point, x, y)
    local p = ns.db[key] or { point, point, x, y }
    frame:ClearAllPoints()
    frame:SetPoint(p[1], UIParent, p[2], p[3], p[4])
end

---------------------------------------------------------------- trick effects
local GOLD = { 1.0, 0.80, 0.31 }
local POP_COLOR = { clean = MINT, sketchy = CORAL, normal = PAPER }
local LANDING_WORD = { clean = "Clean ", sketchy = "Sketchy " }
local POP_IN, POP_HOLD, POP_OUT = 0.16, 0.9, 0.35 -- seconds
local BIG_COMBO = 5000 -- also where the bigger bank sound starts
local GLOW_EDGE, GLOW_ALPHA = 110, 0.2

-- A point that grows past its full size and settles. k: 0 to 1.
local function Overshoot(k) return 0.4 + 0.6 * k + 0.25 * math.sin(k * math.pi) end

function UI:BuildPop(h)
    -- The frame scales, so it hangs on an anchor that does not. Otherwise it would drift.
    local anchor = CreateFrame("Frame", nil, h)
    anchor:SetSize(1, 1)
    anchor:SetPoint("BOTTOM", h, "TOP", 0, 32)
    local p = CreateFrame("Frame", nil, h)
    p:SetSize(1, 1)
    p:SetPoint("CENTER", anchor, "CENTER")
    p.text = Text(p, 24, PAPER, "CENTER")
    Lettering(p.text, 24, 36)
    p.text:SetPoint("CENTER")
    p:Hide()
    h.pop = p
end

-- One landing can score several tricks at once. The one worth most gets the lettering.
function UI:Pop(trick, now)
    if not ns.db.fx then return end
    local pop = self.pop
    if not pop or pop.at ~= now then pop = { at = now } end
    self.pop = pop
    pop.landing = trick.landing or pop.landing
    if not pop.trick or trick.points > pop.trick.points then pop.trick = trick end
    local p = self.hud.pop
    local c = POP_COLOR[pop.landing or "normal"]
    p.text:SetText((LANDING_WORD[pop.trick.landing] or "") .. pop.trick.name)
    p.text:SetTextColor(c[1], c[2], c[3])
    p:SetScale(Overshoot(0))
    p:SetAlpha(1)
    p:Show()
end

function UI:EndPop()
    self.pop = nil
    self.hud.pop:Hide()
end

function UI:TickPop(now)
    if not self.pop then return end
    local p, age = self.hud.pop, now - self.pop.at
    local out = (age - POP_IN - POP_HOLD) / POP_OUT
    if out >= 1 or not ns.db.fx then return self:EndPop() end
    p:SetScale(Overshoot(math.min(1, age / POP_IN)))
    p:SetAlpha(1 - math.max(0, out))
end

-- Four strips that fade from the edge of the screen inwards.
function UI:BuildGlow()
    local g = CreateFrame("Frame", nil, UIParent)
    g:SetAllPoints(UIParent)
    g:SetFrameStrata("BACKGROUND")
    g:EnableMouse(false)
    local edge, clear = CreateColor(GOLD[1], GOLD[2], GOLD[3], 1), CreateColor(GOLD[1], GOLD[2], GOLD[3], 0)
    local function Strip(from, to, way, first, last)
        local t = Block(g, "BACKGROUND", 1, 1, 1)
        t:SetPoint(from)
        t:SetPoint(to)
        t:SetSize(GLOW_EDGE, GLOW_EDGE) -- the two points stretch the other direction
        t:SetBlendMode("ADD")
        t:SetGradient(way, first, last)
    end
    Strip("TOPLEFT", "BOTTOMLEFT", "HORIZONTAL", edge, clear)
    Strip("TOPRIGHT", "BOTTOMRIGHT", "HORIZONTAL", clear, edge)
    Strip("BOTTOMLEFT", "BOTTOMRIGHT", "VERTICAL", edge, clear)
    Strip("TOPLEFT", "TOPRIGHT", "VERTICAL", clear, edge)
    g:Hide()
    self.glow = g
end

-- hot: seconds of double points left, or nil. The glow breathes slowly and never flashes.
function UI:TickGlow(now, hot)
    local g = self.glow
    if not (hot and ns.db.fx) then
        self.glowAt = nil
        g:Hide()
        return
    end
    self.glowAt = self.glowAt or now
    local fade = math.min(1, (now - self.glowAt) / 0.5, hot / 3)
    g:SetAlpha(GLOW_ALPHA * fade * (0.8 + 0.2 * math.cos((now - self.glowAt) * 2 * math.pi / 3)))
    g:Show()
end

---------------------------------------------------------------- live combo
function UI:BuildHud()
    local h = CreateFrame("Frame", "LedgelineHud", UIParent)
    h:SetSize(460, 96)
    Movable(h, "hudPos")
    Place(h, "hudPos", "CENTER", 0, -170)
    h:EnableMouse(false)

    h.handle = Block(h, "BACKGROUND", 0.05, 0.08, 0.10, 0.7)
    h.handle:SetAllPoints()
    h.handle:Hide()
    h:SetScript("OnMouseUp", function(_, button)
        if self.moving and button == "RightButton" then self:ToggleMove() end
    end)

    h.splash = h:CreateTexture(nil, "BORDER")
    h.splash:SetPoint("CENTER", 0, 8)
    h.splash:Hide()
    h.burst = h:CreateTexture(nil, "BACKGROUND") -- second layer of paint behind big combos
    h.burst:SetPoint("CENTER", h.splash, "CENTER")
    h.burst:Hide()

    h.big = Text(h, 26, PAPER, "CENTER")
    Lettering(h.big, 26, 38)
    h.big:SetPoint("TOP", 0, -4)
    h.list = Text(h, 13, MINT, "CENTER")
    h.list:SetPoint("TOP", h.big, "BOTTOM", 0, -6)
    Lettering(h.list, 13, 19)
    h.list:SetWidth(450)
    h.list:SetHeight(30)

    h.track = Block(h, "ARTWORK", 0, 0, 0, 0.5)
    h.track:SetSize(200, 4)
    h.track:SetPoint("BOTTOM", 0, 6)
    h.fill = Block(h, "OVERLAY", CORAL[1], CORAL[2], CORAL[3])
    h.fill:SetPoint("LEFT", h.track, "LEFT")
    h.fill:SetHeight(4)
    h.heat = Block(h, "OVERLAY", MINT[1], MINT[2], MINT[3])
    h.heat:SetPoint("TOPLEFT", h.track, "BOTTOMLEFT", 0, -1)
    h.heat:SetHeight(2)
    self:BuildPop(h)
    h:Hide()
    self.hud = h
    self:BuildGlow()

    -- Stays up between combos for run time and double points.
    local s = CreateFrame("Frame", nil, UIParent)
    s:SetSize(460, 62)
    s:SetPoint("TOP", h, "BOTTOM", 0, -2)
    s.text = Text(s, 15, CORAL, "CENTER")
    Lettering(s.text, 15, 22)
    s.text:SetPoint("TOP")
    -- Only used during H-O-R-S-E: the chain to copy, then everyone's letters.
    s.chain = Text(s, 13, PAPER, "CENTER")
    s.chain:SetPoint("TOP", 0, -26)
    s.score = Text(s, 12, PAPER, "CENTER")
    s.score:SetPoint("TOP", 0, -44)
    s:Hide()
    self.status = s
    self:ApplyFont()
end

function UI:SetStatus(text, chain, score)
    local all = (text or "") .. "\n" .. (chain or "") .. "\n" .. (score or "")
    if all == self.statusText then return end
    self.statusText = all
    self.status.text:SetText(text or "")
    self.status.chain:SetText(chain or "")
    self.status.score:SetText(score or "")
    self.status:SetShown(text ~= nil)
end

local SPLASH_COLORS = { CORAL, MINT, GOLD }

local function Paint(t, shape, color, alpha)
    local c = SPLASH_COLORS[color]
    t:SetTexture(MEDIA .. "Art\\splash" .. shape .. ".tga")
    t:SetVertexColor(c[1], c[2], c[3], alpha)
    t:Show()
end

-- Grows with the combo, up to half as large again at BIG_COMBO points. From there on, or for a
-- new record, a second color bursts out behind it.
function UI:Splash(now, points, record)
    if not ns.db.splash or self.moving then return end
    local h, shape, color = self.hud, math.random(3), math.random(3)
    local fx = ns.db.fx
    self.splashSize = 220 * (fx and 1 + 0.5 * math.min(1, points / BIG_COMBO) or 1)
    Paint(h.splash, shape, color, 0.9)
    self.splashAt = now
    if fx and (record or points >= BIG_COMBO) then
        Paint(h.burst, shape % 3 + 1, color % 3 + 1, 1)
        self.burstAt = now
    end
end

function UI:ClearPaint()
    self.hud.splash:Hide()
    self.hud.burst:Hide()
    self.splashAt, self.burstAt = nil, nil
end

function UI:TickPaint(now)
    local h = self.hud
    if self.splashAt then -- a quick pop that overshoots and settles
        local k = math.min(1, (now - self.splashAt) / 0.18)
        local size = self.splashSize * Overshoot(k)
        h.splash:SetSize(size, size)
        if k == 1 then self.splashAt = nil end
    end
    if self.burstAt then -- races outwards and thins out
        local k = math.min(1, (now - self.burstAt) / 0.7)
        local size = self.splashSize * (0.6 + 1.1 * (1 - (1 - k) ^ 3))
        h.burst:SetSize(size, size)
        h.burst:SetAlpha(0.8 * (1 - k))
        if k == 1 then
            self.burstAt = nil
            h.burst:Hide()
        end
    end
end

local LANDING_COLOR = { clean = "|cff5ce6bf", sketchy = "|cffff7a61" }

function UI:ShowCombo(combo, now)
    if self.moving then return end
    local h, names = self.hud, {}
    self:ClearPaint()
    self:Pop(combo.tricks[#combo.tricks], now)
    local latest = #combo.tricks -- the last landing, which a Moonflip or Fakie may follow
    while latest > 1 and not combo.tricks[latest].landing do latest = latest - 1 end
    for i = math.max(1, #combo.tricks - 4), #combo.tricks do
        local t = combo.tricks[i]
        local color = LANDING_COLOR[t.landing]
        local name = (i == latest and LANDING_WORD[t.landing] or "") .. t.name .. (t.takeoff and " (" .. t.takeoff .. ")" or "")
        names[#names + 1] = color and color .. name .. "|r" or name
    end
    h.big:SetText(Commas(combo.base) .. "  |cffff7a61x" .. combo.mult .. "|r")
    h.list:SetText((#combo.tricks > 5 and "... > " or "") .. table.concat(names, " > "))
    h:SetAlpha(1)
    h:Show()
    self.fadeAt = nil
end

function UI:ShowResult(text, detail, now)
    if self.moving then return end
    local h = self.hud
    self:ClearPaint()
    self:EndPop()
    h.big:SetText(text)
    h.list:SetText(detail)
    h.track:Hide()
    h.fill:Hide()
    h:SetAlpha(1)
    h:Show()
    self.fadeAt = now + 2
end

-- left: 0 to 1, how much of the combo timer remains. hot: seconds of double points left, or nil.
function UI:Tick(now, left, hot)
    local h = self.hud
    self:TickGlow(now, hot)
    if self.moving then return end
    self:TickPaint(now)
    self:TickPop(now)
    local heat = ns.engine.rules.heat and ns.engine.heat or 0
    h.heat:SetShown(heat > 0)
    h.heat:SetWidth(math.max(1, 2 * heat))
    if self.fadeAt then
        local a = 1 - (now - self.fadeAt) / 0.6
        if a <= 0 then
            self.fadeAt = nil
            h:Hide()
        else
            h:SetAlpha(math.min(a, 1))
        end
    elseif left then
        h.track:Show()
        h.fill:Show()
        h.fill:SetWidth(math.max(1, 200 * left))
    end
end

function UI:ToggleMove()
    local h = self.hud
    self.moving = not self.moving
    h:EnableMouse(self.moving)
    h.handle:SetShown(self.moving)
    h:SetShown(self.moving)
    h:SetAlpha(1)
    self:ClearPaint()
    self:EndPop()
    self.fadeAt = nil
    if self.moving then
        h.big:SetText("Drag me anywhere")
        h.list:SetText("Right-click here when done")
    end
    self:Refresh()
end

---------------------------------------------------------------- scoreboard
local ROWS, MIN_ROWS, WIDTH = 10, 3, 400
local CHROME = 176 -- height of everything except the rows
local MODE_NAME = { foot = "On foot", mount = "Mounted" }

local function Clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

local function Row(parent, y)
    local r = {}
    r.stripe = Block(parent, "BORDER", 1, 1, 1, 0.04)
    r.stripe:SetPoint("TOPLEFT", 12, y + 4)
    r.stripe:SetSize(376, 22)
    r.a = Text(parent, 13, PAPER)
    r.a:SetPoint("TOPLEFT", 20, y)
    r.b = Text(parent, 13, DIM, "RIGHT")
    r.b:SetPoint("TOPRIGHT", -130, y)
    r.c = Text(parent, 13, MINT, "RIGHT")
    r.c:SetPoint("TOPRIGHT", -20, y)
    r.btn = CreateFrame("Button", nil, parent)
    r.btn:SetPoint("TOPLEFT", 12, y + 4)
    r.btn:SetSize(376, 22)
    r.btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r.btn:Hide()
    return r
end

local function Button(parent, label, width, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width, 24)
    b.bg = Block(b, "BACKGROUND", 0.14, 0.18, 0.22)
    b.bg:SetAllPoints()
    b.text = Text(b, 13, PAPER, "CENTER")
    b.text:SetPoint("CENTER")
    b.text:SetText(label)
    b:SetScript("OnClick", onClick)
    return b
end

function UI:BuildBoard()
    local f = CreateFrame("Frame", "LedgelineBoard", UIParent)
    f:SetFrameStrata("HIGH")
    f:EnableMouse(true)
    Movable(f, "boardPos")
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta)
        self.scroll = self.scroll - delta
        self:Refresh()
    end)
    Block(f, "BACKGROUND", 0.05, 0.08, 0.10, 0.94):SetAllPoints()
    local bar = Block(f, "ARTWORK", CORAL[1], CORAL[2], CORAL[3])
    bar:SetPoint("TOPLEFT")
    bar:SetSize(WIDTH, 3)

    local title = Text(f, 18, PAPER)
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("LEDGELINE")
    Lettering(title, 18, 26)
    f.total = Text(f, 13, DIM)
    f.total:SetPoint("TOPLEFT", 16, -42)
    local close = Button(f, "x", 24, function() f:Hide() end)
    close:SetPoint("TOPRIGHT", -12, -14)

    f.reset = Button(f, "", 120, function() self:ActionClicked() end)
    f.reset:SetPoint("TOPRIGHT", -12, -40)
    self.modes = {}
    for i, mode in ipairs({ "mount", "foot" }) do
        local b = Button(f, MODE_NAME[mode], 76, function() self:Show(mode, self.tab) end)
        b:SetPoint("TOPRIGHT", -44 - (i - 1) * 80, -14)
        self.modes[mode] = b
    end

    self.tabs = {}
    for i, t in ipairs({ { "session", "Session" }, { "tricks", "All time" },
        { "party", "Party" }, { "records", "Records" }, { "spots", "Spots" }, { "goals", "Goals" } }) do
        local b = Button(f, t[2], 59, function() self:Show(self.mode, t[1]) end)
        b:SetPoint("TOPLEFT", 12 + (i - 1) * 63.4, -70)
        b.text:SetFont(b.text:GetFont(), 11, "OUTLINE")
        self.tabs[t[1]] = b
    end

    f.head = Row(f, -102)
    f.head.stripe:Hide()
    for _, k in ipairs({ "a", "b", "c" }) do f.head[k]:SetTextColor(DIM[1], DIM[2], DIM[3]) end
    f.rows = {}
    for i = 1, ROWS do
        local row = Row(f, -102 - i * 25)
        row.btn:SetScript("OnClick", function(_, button) self:RowClicked(row.key, button) end)
        f.rows[i] = row
    end
    f.note = Text(f, 11, DIM)
    f.note:SetPoint("BOTTOMLEFT", 16, 42)

    f.mounted = Button(f, "", 122, ns.ToggleMounted)
    f.mounted:SetPoint("BOTTOMLEFT", 12, 10)
    f.move = Button(f, "", 122, function() self:ToggleMove() end)
    f.move:SetPoint("BOTTOMLEFT", 138, 10)
    f.options = Button(f, "Options", 90, function() self:Show(self.mode, "options") end)
    f.options:SetPoint("BOTTOMLEFT", 264, 10)

    -- Corner grip: sideways changes the scale, up and down changes the row count.
    local grip = CreateFrame("Button", nil, f)
    grip:SetSize(22, 22)
    grip:SetPoint("BOTTOMRIGHT")
    for i = 1, 3 do
        local line = Block(grip, "OVERLAY", CORAL[1], CORAL[2], CORAL[3])
        line:SetSize(i * 5, 2)
        line:SetPoint("BOTTOMRIGHT", -3, 18 - i * 5)
    end
    local function Drag()
        local s, ui = f:GetScale(), UIParent:GetEffectiveScale()
        local left, top = f:GetLeft() * s, f:GetTop() * s
        local cx, cy = GetCursorPosition()
        self:SetBoardSize(left, top, cx / ui - left, top - cy / ui)
    end
    grip:SetScript("OnMouseDown", function() grip:SetScript("OnUpdate", Drag) end)
    grip:SetScript("OnMouseUp", function() grip:SetScript("OnUpdate", nil) end)
    grip:SetScript("OnHide", function() grip:SetScript("OnUpdate", nil) end)

    f:Hide()
    UISpecialFrames[#UISpecialFrames + 1] = "LedgelineBoard" -- Escape closes it
    self.board, self.tab, self.mode, self.scroll = f, "session", "foot", 0
    self:LayOut()
    self:ApplyFont()
end

function UI:LayOut()
    local f = self.board
    f:SetScale(ns.db.boardScale)
    f:SetSize(WIDTH, CHROME + ns.db.boardRows * 25)
    Place(f, "boardPos", "CENTER", 320, 40)
end

-- left and top stay put; width and height follow the mouse. All in screen units.
function UI:SetBoardSize(left, top, width, height)
    local s = Clamp(width / WIDTH, 0.5, 1.5)
    ns.db.boardScale = s
    ns.db.boardRows = Clamp(math.floor((height / s - CHROME) / 25 + 0.5), MIN_ROWS, ROWS)
    ns.db.boardPos = { "TOPLEFT", "BOTTOMLEFT", left / s, top / s }
    self:LayOut()
    self:Refresh()
end

function UI:ResetLayout()
    ns.db.boardScale, ns.db.boardRows, ns.db.boardPos, ns.db.hudPos = 1, ROWS, nil, nil
    self:LayOut()
    Place(self.hud, "hudPos", "CENTER", 0, -170)
    self:Refresh()
end

function UI:Show(mode, tab)
    self.mode, self.tab, self.scroll, self.armed = mode, tab, 0, nil
    self:Refresh()
end

-- The top right button does what fits the open tab.
function UI:Action()
    if self.tab == "party" then
        if ns.Horse:Busy() then return "Leave game", function() ns.Horse:Leave() end end
        if ns.Horse:Offered() then return "Join game", function() ns.Horse:Join() end end
        if ns.Run:Active() then return "Leave run", function() ns.Run:Leave() end end
        if ns.Run:Offered() then return "Join run", function() ns.Run:Join() end end
        return "Start 2-min run", function() ns.Run:Start() end
    elseif self.tab == "spots" then
        if ns.Spots.offer then return "Add shared spot", function() ns.Spots:Accept() end end
        return "Save spot here", function() ns.Spots:Save() end
    elseif self.tab == "goals" or self.tab == "options" then
        return
    end
    return self.armed and "Click to confirm" or "Reset session", function() self:ResetClicked() end
end

function UI:ActionClicked()
    local _, run = self:Action()
    if run then run() end
end

function UI:RowClicked(key, button)
    if not key then return end
    if type(key) == "function" then key()
    elseif self.tab == "options" then ns.ToggleOption(key)
    elseif button ~= "RightButton" then ns.Spots:Share(key)
    elseif IsShiftKeyDown() then ns.Spots:Delete(key) end
end

-- Two clicks, so a stray one does not wipe the session.
function UI:ResetClicked()
    if self.armed then
        self.armed = nil
        ns.ResetSession(self.mode)
        return
    end
    local token = {}
    self.armed = token
    C_Timer.After(4, function()
        if self.armed == token then
            self.armed = nil
            self:Refresh()
        end
    end)
    self:Refresh()
end

function UI:TrickRows(data, empty)
    local list = {}
    for name, t in pairs(data) do list[#list + 1] = { name, t.count, t.best } end
    table.sort(list, function(a, b)
        if a[3] ~= b[3] then return a[3] > b[3] end
        return a[1] < b[1]
    end)
    local rows = {}
    for i = 1, #list do
        rows[i] = { list[i][1], "x" .. list[i][2], Commas(list[i][3]) }
    end
    return rows, { "Trick", "Landed", "Best" }, #list == 0 and empty or #list .. " tricks, by best score."
end

function UI:SessionRows()
    return self:TrickRows(ns.db[self.mode].session.list, "Hop onto something, run along it, jump off.")
end

function UI:AllTimeRows()
    return self:TrickRows(ns.db[self.mode].tricks, "Nothing banked yet.")
end

local function PartyName(i, p)
    return i .. ". " .. p.name .. (p.me and " (you)" or "") .. (p.rank and " |cff99a3ad" .. p.rank .. "|r" or "")
end

function UI:RunRows()
    local rows = {}
    for i, p in ipairs(ns.Run:Standings()) do
        rows[i] = { PartyName(i, p), ns.Run.now.done and not p.final and "last known" or "", Commas(p.score) }
    end
    local note = ns.Run.now.done and "Final scores." or "Same rules for everyone. Bail: " .. ns.BailText(ns.Run.now.bailAt) .. "."
    return rows, { "2-minute run, " .. MODE_NAME[ns.Run.now.mode]:lower(), "", "Score" }, note
end

function UI:PartyRows()
    if ns.Horse.game then return ns.Horse:Rows() end
    if ns.Run.now then return self:RunRows() end
    local rows = {}
    for i, p in ipairs(ns.Comm:Leaderboard(self.mode)) do
        rows[i] = { PartyName(i, p), p.best and Commas(p.best) or "", p.score and Commas(p.score) or p.installed and "no score" or "no Ledgeline" }
    end
    if not ns.Horse:Busy() and not ns.Horse:Offered() then
        rows[#rows + 1] = { "|cffff7a61Start a game of " .. ns.Horse:WordName() .. "|r", "", "click",
            function() ns.Horse:Start() end }
    end
    return rows, { "Player", "Best combo", "This session" }, self.mode == "mount" and "Party members need mounted mode on too." or "Party members need Ledgeline too."
end

function UI:SpotRows()
    local list, rows = {}, {}
    for _, s in ipairs(ns.db.spots) do list[#list + 1] = { s, ns.Spots:Distance(s) } end
    table.sort(list, function(a, b)
        if a[2] ~= b[2] then return (a[2] or math.huge) < (b[2] or math.huge) end
        return a[1].name < b[1].name
    end)
    for i, e in ipairs(list) do
        local s, rival = e[1], e[1].rival
        local theirs = rival and rival[self.mode] or 0
        rows[i] = { s.name .. (theirs > 0 and " |cff99a3ad" .. rival.name .. " " .. Commas(theirs) .. "|r" or ""),
            e[2] and ("%.0f yd"):format(e[2]) or "far away", Commas(s[self.mode]), s }
    end
    return rows, { "Spot", "Distance", "Your best" },
        #rows == 0 and "Stand at a good line and press Save spot here." or "Click: share with party. Shift + right-click: delete."
end

function UI:GoalRows()
    local rows = {}
    local picks, state = ns.Goals:Today()
    for i, goal in ipairs(picks) do
        rows[i] = { goal[1], "", state.done[i] and "Done" or Commas(state.progress[i]) .. " / " .. Commas(goal[2]) }
    end
    local rank, points, nextAt = ns.Rank()
    rows[4] = { "Rank: " .. ns.RankName(rank), "", nextAt and Commas(points) .. " / " .. Commas(nextAt) or Commas(points) }
    return rows, { "Today", "", "Progress" }, "Each goal adds " .. Commas(ns.Goals.REWARD) .. " towards your rank. New goals daily."
end

function UI:OptionRows()
    local rows = {}
    for i, o in ipairs(ns.OPTIONS) do rows[i] = { o[2], "", ns.db[o[1]] and "on" or "off", o[1] } end
    rows[#rows + 1] = { "Bail limit (runs use the starter's)", "", ns.BailText(ns.db.bailAt), function()
        ns.NextBailLimit()
        self:Refresh()
    end }
    rows[#rows + 1] = { "Game word", "", ns.Horse:WordName(), function()
        ns.Horse:NextWord()
        self:Refresh()
    end }
    if ns.IsNightElf() then
        rows[#rows + 1] = { "Moonflip key", "", ns.MoonKey() or "not set", function()
            ns.Say("type /ledge key X, with the key you want instead of X")
        end }
    end
    return rows, { "Option", "", "" }, "Click a line to switch it."
end

function UI:RecordRows()
    local r = ns.db[self.mode].records
    return {
        { "Best combo", "x" .. r.mult, Commas(r.combo) },
        { "Highest drop", "", ("%.1f yd"):format(r.drop) },
        { "Biggest spin", "", r.spin .. " deg" },
        { "Longest grind", "", ("%.0f yd"):format(r.grind) },
        { "Combos banked", "", Commas(r.banked) },
    }, { "Record", "", "All time" }, "Heights are worked out from air time."
end

local function Lit(b, on)
    if on then b.bg:SetColorTexture(0.16, 0.42, 0.37, 1)
    else b.bg:SetColorTexture(0.14, 0.18, 0.22, 1) end
end

function UI:Refresh()
    local f = self.board
    if not (f and f:IsShown()) then return end
    if not ns.db.mounted then self.mode = "foot" end
    local data = ns.db[self.mode]
    f.total:SetText("Session " .. Commas(data.session.score) .. "   All time " .. Commas(data.total))
    for key, b in pairs(self.tabs) do Lit(b, key == self.tab) end
    for key, b in pairs(self.modes) do
        Lit(b, key == self.mode)
        b:SetShown(ns.db.mounted)
    end
    Lit(f.mounted, ns.db.mounted)
    Lit(f.move, self.moving)
    Lit(f.options, self.tab == "options")
    f.mounted.text:SetText("Mounted: " .. (ns.db.mounted and "on" or "off"))
    f.move.text:SetText(self.moving and "Done moving" or "Move counter")
    local action = self:Action()
    f.reset:SetShown(action ~= nil)
    f.reset.text:SetText(action or "")
    local build = { session = self.SessionRows, tricks = self.AllTimeRows,
        spots = self.SpotRows, goals = self.GoalRows, options = self.OptionRows, party = self.PartyRows, records = self.RecordRows }
    local rows, head, note = build[self.tab](self)
    f.head.a:SetText(head[1])
    f.head.b:SetText(head[2])
    f.head.c:SetText(head[3])
    local visible = ns.db.boardRows
    self.scroll = Clamp(self.scroll, 0, math.max(0, #rows - visible))
    if #rows > visible then note = note .. " Scroll for more." end
    f.note:SetText(note)
    for i, row in ipairs(f.rows) do
        local entry = i <= visible and rows[i + self.scroll] or nil
        local d = entry or { "", "", "" }
        row.a:SetText(d[1])
        row.b:SetText(d[2])
        row.c:SetText(d[3])
        row.stripe:SetShown(entry ~= nil)
        row.key = d[4]
        row.btn:SetShown(d[4] ~= nil)
    end
end

function UI:ToggleBoard()
    self.board:SetShown(not self.board:IsShown())
    self.armed = nil
    if ns.db.mounted and self.board:IsShown() then self.mode = ns.mode end
    self:Refresh()
end
