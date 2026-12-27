--[[
    DCUI - DeltaCore UI library for Matcha (Drawing-based), Sierra-style look.
        local win = DCUI:CreateWindow{ title = "DeltaCore", subtitle = "V5" }
        local tab = win:Tab("Aimbot")
        local sec = tab:Section("Main", "Left")                       -- "Left" | "Right"
        local a, b = tab:MultiSection({ "Main", "Settings" }, "Left")  -- sub-tabbed section
        sec:Toggle(name, default, cb, tip)          -- :AddKeybind(key, mode, cb)
        sec:Slider(name, default, step, min, max, suffix, cb, tip)
        sec:Dropdown(name, default, choices, multi, cb, tip)   -- value is a table
        sec:Colorpicker(name, default, cb, tip)
        sec:Keybind(name, default, cb, tip, mode)   -- :IsActivated()
        sec:Textbox(name, default, cb, tip)
        sec:Button(name, cb, tip)  sec:Label(text)  sec:Divider(text)
    Flags are "Tab.Section.Row" (sub-sections after the first: "Tab.First/Sub.Row").
    DCUI:SetValue / GetValue / SaveConfig / LoadConfig / ListConfigs / DeleteConfig /
    GetAutoLoad / SetAutoLoad / SetAccent / SetMenuKey / Notify /
    Toggle / SetOpen / IsOpen / Destroy. LoadConfig fires callbacks (INS-ui did not).
]]

local RunService  = game:GetService("RunService")
local HttpService = game:GetService("HttpService")

-- game:GetService costs real time in Matcha: 1.62 ms for ReplicatedStorage, 0.19 ms for Players
-- (measured 2026-12-15, 100 calls each), and the file asked for them in 46 places, some of them
-- every frame. Svc keeps one handle per service. game.Address (0.03 ms) is checked on every call,
-- so a handle is never used on a different DataModel than the one it came from.
local svcSeen, svcGame = {}, nil
local function Svc(name)
    local g = game.Address
    if g ~= svcGame then svcSeen, svcGame = {}, g end
    local s = svcSeen[name]
    if not s then
        s = game:GetService(name)
        svcSeen[name] = s
    end
    return s
end

-- Every wait in this file goes through Sleep. For a thread started by DCUI.Loop it also keeps
-- that loop's books: how many stretches it ran between two waits, their total and their longest
-- (DCUI.Loops[name], seconds). A stretch is time the game's frame had to wait for, so the longest
-- one names the loop behind a stutter. Any other thread just waits. Cost: 0.0004 ms a call.
-- Matcha's task.wait() with no time returns at once and task.wait(nil) does the same (measured
-- 2026-12-15); the two forms are still kept apart here so nothing depends on that.
local loopOf = setmetatable({}, { __mode = "k" })
local function Sleep(t)
    local rec = loopOf[coroutine.running()]
    if rec then
        local d = os.clock() - rec.t0
        rec.n, rec.sum = rec.n + 1, rec.sum + d
        if d > rec.worst then rec.worst = d end
    end
    local r
    if t then r = task.wait(t) else r = task.wait() end
    if rec then rec.t0 = os.clock() end
    return r
end

if _G.__DCUI_CLEANUP then pcall(_G.__DCUI_CLEANUP) end

local V2, RGB, HSV = Vector2.new, Color3.fromRGB, Color3.fromHSV
local floor, max, min = math.floor, math.max, math.min
local function clamp(v, a, b) if v < a then return a elseif v > b then return b end return v end

local FONTS = Drawing.Fonts or {}
local FONT  = FONTS.UI or 0
local FS    = 13

-- Matcha Transparency: 1 = fully visible (checked on screen; its MCP doc says the reverse)
local OPACITY, TEXT_OUTLINE = 1, true
local function alpha(a) return (a or 1) * OPACITY end

---------------------------------------------------------------------------------------------
-- Theme (Sierra palette)
---------------------------------------------------------------------------------------------
local T = {
    Outer = RGB(8, 8, 8), Frame = RGB(38, 38, 38), Bg = RGB(24, 24, 24), Panel = RGB(30, 30, 30),
    Border = RGB(54, 54, 54), Row = RGB(38, 38, 38), Hover = RGB(50, 50, 50), Tab = RGB(34, 34, 34),
    Text = RGB(225, 225, 225), Sub = RGB(185, 185, 185), Dim = RGB(105, 105, 105),
    Accent = RGB(59, 84, 154), Knob = RGB(235, 235, 235),
    Ok = RGB(90, 200, 120), Warn = RGB(230, 175, 60), Err = RGB(220, 80, 80),
}

-- Box3 draws on z, z+1 and z+2: Matcha does not order objects that share a ZIndex,
-- so every stacked layer needs its own value and layers here are spaced by 3.
local Z = { box = 2, boxC = 5, boxT = 8, win = 10, inner = 13, panel = 16, row = 19, ctl = 22, knob = 25, txt = 28,
            ov = 40, ovC = 43, ovH = 46, ovT = 49, note = 60, noteC = 63, noteT = 64, tip = 70, tipT = 73 }

local HUE_N = 24
local HUE = {}
for i = 1, HUE_N do HUE[i] = HSV((i - 1) / (HUE_N - 1) * 0.999, 1, 1) end

---------------------------------------------------------------------------------------------
-- Drawing pool: immediate-mode layout every frame, objects reused, unchanged
-- properties are not rewritten.
---------------------------------------------------------------------------------------------
local Pool, Used = {}, {}
local KX = { Position = "_px", Size = "_sx", From = "_fx", To = "_tx" }
local KY = { Position = "_py", Size = "_sy", From = "_fy", To = "_ty" }

local function acquire(kind, z)
    local list = Pool[kind]
    if not list then list = {}; Pool[kind] = list; Used[kind] = 0 end
    local n = Used[kind] + 1
    local e = list[n]
    if not e then
        local ok, d = pcall(Drawing.new, kind)
        if not ok or not d then return nil end
        e = { d = d, c = {} }
        list[n] = e
    end
    Used[kind] = n
    if not e.vis then e.d.Visible = true; e.vis = true end
    if e.c.ZIndex ~= z then e.d.ZIndex = z; e.c.ZIndex = z end
    return e
end

local function P(e, k, v)
    local c = e.c
    if c[k] ~= v then c[k] = v; e.d[k] = v end
end

local function PV(e, k, x, y)
    x, y = floor(x + 0.5), floor(y + 0.5)
    local c, kx, ky = e.c, KX[k], KY[k]
    if c[kx] ~= x or c[ky] ~= y then c[kx] = x; c[ky] = y; e.d[k] = V2(x, y) end
end

local function beginFrame() for k in pairs(Used) do Used[k] = 0 end end
local function endFrame()
    for kind, list in pairs(Pool) do
        for i = (Used[kind] or 0) + 1, #list do
            local e = list[i]
            if e.vis then e.d.Visible = false; e.vis = false end
        end
    end
end

local function Rect(x, y, w, h, col, z, a)
    if w <= 0 or h <= 0 then return end
    local e = acquire("Square", z); if not e then return end
    P(e, "Filled", true)
    PV(e, "Position", x, y); PV(e, "Size", w, h)
    P(e, "Color", col); P(e, "Transparency", alpha(a))
end

-- black outer line + coloured border + fill, the Sierra "inset box"
local function Box3(x, y, w, h, border, fill, z, a)
    Rect(x - 1, y - 1, w + 2, h + 2, T.Outer, z, a)
    Rect(x, y, w, h, border, z + 1, a)
    Rect(x + 1, y + 1, w - 2, h - 2, fill, z + 2, a)
end

-- data is raw image bytes (e.g. a PNG from HttpGet); Matcha loads it asynchronously
local function Img(data, x, y, w, h, z, a)
    local e = acquire("Image", z); if not e then return end
    P(e, "Data", data); PV(e, "Position", x, y); PV(e, "Size", w, h); P(e, "Transparency", alpha(a))
end

-- outline circle centred on (x, y)
local function Circ(x, y, r, col, z, a, thick)
    local e = acquire("Circle", z); if not e then return end
    PV(e, "Position", x, y); P(e, "Radius", r); P(e, "NumSides", 64)
    P(e, "Color", col); P(e, "Transparency", alpha(a)); P(e, "Thickness", thick or 1)
end

local function Line(x1, y1, x2, y2, col, z, a, thick)
    local e = acquire("Line", z); if not e then return end
    PV(e, "From", x1, y1); PV(e, "To", x2, y2)
    P(e, "Color", col); P(e, "Transparency", alpha(a)); P(e, "Thickness", thick or 1)
end

local function Txt(s, x, y, col, z, center, a, font)
    local e = acquire("Text", z); if not e then return end
    -- callers pass the text's top edge; Matcha's Center also centres vertically
    if center then y = y + FS / 2 end
    P(e, "Text", s); PV(e, "Position", x, y)
    P(e, "Color", col); P(e, "Size", FS); P(e, "Font", font or FONT)
    P(e, "Center", center and true or false); P(e, "Outline", TEXT_OUTLINE)
    P(e, "Transparency", alpha(a))
end

-- Matcha's TextBounds is a placeholder (always 7px per character, 13px high, for every
-- font and size), so widths are estimated: UI is monospaced, the rest use per-character
-- weights scaled by a per-font average.
local FONT_FACTOR = { [0] = 7 / 13, [1] = 0.50, [2] = 0.53, [4] = 0.60, [5] = 0.60, [7] = 0.55, [8] = 0.48 }
local PROPORTIONAL = { [1] = true, [2] = true, [4] = true, [8] = true }
-- ProximaSoftBold's id comes from Matcha (11 on this build); it's a proportional bold face like
-- SystemBold, a little wider (estimated: Matcha's TextBounds ignores the font)
if FONTS.ProximaSoftBold then FONT_FACTOR[FONTS.ProximaSoftBold], PROPORTIONAL[FONTS.ProximaSoftBold] = 0.55, true end
local mcache, mcount = {}, 0
local function charUnits(c)
    if c == " " then return 0.6 end
    if c:find("[iljtfrI1%.,'!|:;%(%)%[%]]") then return 0.55 end
    if c:find("[mwMW@%%]") then return 1.45 end
    if c:find("%u") then return 1.15 end
    return 1
end
local function TW(s)
    local w = mcache[s]
    if w then return w end
    local factor = FONT_FACTOR[FONT] or 0.55
    if PROPORTIONAL[FONT] then
        local units = 0
        for i = 1, #s do units = units + charUnits(s:sub(i, i)) end
        w = units * FS * factor
    else
        w = #s * FS * factor
    end
    w = floor(w + 0.5)
    mcount = mcount + 1
    if mcount > 3000 then mcache, mcount = {}, 0 end
    mcache[s] = w
    return w
end

-- truncated strings are cached per width so the shortening loop runs once, not per frame
local fitCache = {}

-- font changes invalidate every cached width
local function setFontRaw(font, size)
    FONT, FS = font or FONT, size or FS
    mcache, mcount, fitCache = {}, 0, {}
end

local function fit(s, w)
    if TW(s) <= w then return s end
    w = floor(w)
    local byW = fitCache[w]
    if not byW then byW = {}; fitCache[w] = byW end
    local out = byW[s]
    if out then return out end
    local n = #s
    while n > 1 and TW(s:sub(1, n) .. "..") > w do n = n - 1 end
    out = s:sub(1, n) .. ".."
    byW[s] = out
    return out
end

---------------------------------------------------------------------------------------------
-- Input
---------------------------------------------------------------------------------------------
local In = { x = 0, y = 0, down = false, click = false, rdown = false, rclick = false,
             used = false, rused = false, active = false, block = false, ovClick = false }
local keyNow, keyLast = {}, {}

local KEYS, KEYLIST = {}, {}
local function addKey(name, vk) KEYS[name] = vk; KEYLIST[#KEYLIST + 1] = { name = name, vk = vk } end
for i = 0, 25 do addKey(string.char(65 + i), 0x41 + i) end
for i = 0, 9 do addKey(tostring(i), 0x30 + i) end
for i = 1, 12 do addKey("F" .. i, 0x6F + i) end
for i = 0, 9 do addKey("Num" .. i, 0x60 + i) end
for _, k in ipairs({
    { "MB2", 0x02 }, { "MB3", 0x04 }, { "MB4", 0x05 }, { "MB5", 0x06 }, { "Tab", 0x09 }, { "CapsLock", 0x14 },
    { "Space", 0x20 }, { "PageUp", 0x21 }, { "PageDown", 0x22 }, { "End", 0x23 }, { "Home", 0x24 },
    { "Left", 0x25 }, { "Up", 0x26 }, { "Right", 0x27 }, { "Down", 0x28 }, { "Insert", 0x2D }, { "Delete", 0x2E },
    { "LeftShift", 0xA0 }, { "RightShift", 0xA1 }, { "LeftControl", 0xA2 }, { "RightControl", 0xA3 },
    { "LeftAlt", 0xA4 }, { "RightAlt", 0xA5 }, { "Escape", 0x1B }, { "Backspace", 0x08 },
}) do addKey(k[1], k[2]) end

local TYPEKEYS = {}
for i = 0, 25 do TYPEKEYS[#TYPEKEYS + 1] = { 0x41 + i, string.char(97 + i), string.char(65 + i) } end
for i = 0, 9 do TYPEKEYS[#TYPEKEYS + 1] = { 0x30 + i, tostring(i), tostring(i) } end
TYPEKEYS[#TYPEKEYS + 1] = { 0x20, " ", " " }
TYPEKEYS[#TYPEKEYS + 1] = { 0xBD, "-", "_" }
TYPEKEYS[#TYPEKEYS + 1] = { 0xBE, ".", "." }

local function kdown(vk)
    local s = keyNow[vk]
    if s == nil then s = In.active and iskeypressed(vk) or false; keyNow[vk] = s end
    return s
end
local function kpress(vk) return kdown(vk) and not keyLast[vk] end

local function rawHover(x, y, w, h) return In.x >= x and In.x < x + w and In.y >= y and In.y < y + h end
local function hover(x, y, w, h) return not In.block and rawHover(x, y, w, h) end
local function takeClick() if In.click and not In.used then In.used = true; return true end return false end
local function takeRClick() if In.rclick and not In.rused then In.rused = true; return true end return false end

---------------------------------------------------------------------------------------------
-- Library state
---------------------------------------------------------------------------------------------
local DCUI = {
    Title = "DeltaCore", Subtitle = "V5",
    X = 200, Y = 100, W = 480, H = 640, MinW = 420, MinH = 360,
    Open = true, MenuKey = "Insert", Folder = "DeltaCore",
    Flags = {}, Tabs = {}, Binds = {}, Notes = {}, Feeds = {}, Huds = {},
    ActiveTab = nil, overlay = nil, drag = nil, capture = nil, focus = nil,
    hovRow = nil, hovNow = nil, hovT = 0, frame = 0, dead = false,
}
_G.DCUI = DCUI

local HEADER, GAP, PAD = 22, 8, 6
local RH = { Toggle = 19, Keybind = 19, Colorpicker = 19, Label = 17, Divider = 12,
             Button = 23, Slider = 35, Dropdown = 38, Textbox = 23 }

-- extra pixels per row when the font is larger than the 13px the layout was built for
local function EX() return max(0, FS - 13) end
local function rowH(kind)
    local base = RH[kind]
    if kind == "Divider" then return base end
    if kind == "Slider" or kind == "Dropdown" then return base + 2 * EX() end
    return base + EX()
end

local function hex(c) return string.format("#%02X%02X%02X", floor(c.R * 255 + 0.5), floor(c.G * 255 + 0.5), floor(c.B * 255 + 0.5)) end

local function isColor(v)
    local ok, r = pcall(function() return v.R end)
    return ok and type(r) == "number"
end

local function toHSV(c)
    local r, g, b = c.R, c.G, c.B
    local mx, mn = max(r, g, b), min(r, g, b)
    local d, h = mx - mn, 0
    if d > 0 then
        if mx == r then h = ((g - b) / d) % 6 elseif mx == g then h = (b - r) / d + 2 else h = (r - g) / d + 4 end
        h = h / 6
    end
    return h, (mx > 0) and d / mx or 0, mx
end

local function toColor(v)
    if v == nil then return nil end
    if type(v) == "table" then
        local a, b, c = v[1] or v.r or v.R, v[2] or v.g or v.G, v[3] or v.b or v.B
        if type(a) == "number" and type(b) == "number" and type(c) == "number" then
            if a > 1 or b > 1 or c > 1 then return RGB(a, b, c) end
            return Color3.new(a, b, c)
        end
        return nil
    end
    if type(v) == "string" then
        local s = v:gsub("#", "")
        if s:match("^%x%x%x%x%x%x$") then
            return RGB(tonumber(s:sub(1, 2), 16), tonumber(s:sub(3, 4), 16), tonumber(s:sub(5, 6), 16))
        end
        return nil
    end
    if isColor(v) then return v end
    return nil
end

local function stepFmt(step)
    if step >= 1 and step % 1 == 0 then return "%d" end
    local dec = tostring(step):match("%.(%d+)")
    return "%." .. (dec and #dec or 2) .. "f"
end

local function roundStep(r, v)
    v = clamp(tonumber(v) or r.min, r.min, r.max)
    v = floor((v - r.min) / r.step + 0.5) * r.step + r.min
    return clamp(tonumber(string.format("%.4f", v)), r.min, r.max)
end

local function listHas(list, s) for _, v in ipairs(list) do if v == s then return true end end return false end

---------------------------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------------------------
local Row = {}
Row.__index = Row

local function fire(r)
    if not r.cb then return end
    local ok, e
    if r.kind == "Button" then ok, e = pcall(r.cb) else ok, e = pcall(r.cb, r.value) end
    if not ok then warn("[DCUI] " .. r.path .. ": " .. tostring(e)) end
end

local function normalize(r, v)
    local k = r.kind
    if k == "Toggle" then return v and true or false
    elseif k == "Slider" then return roundStep(r, v)
    elseif k == "Dropdown" then
        if type(v) == "string" then v = { v } end
        local out = {}
        if type(v) == "table" then
            for _, s in ipairs(v) do
                s = tostring(s)
                if not listHas(out, s) then out[#out + 1] = s end
                if not r.multi then break end
            end
        end
        return out
    elseif k == "Colorpicker" then return toColor(v)
    elseif k == "Keybind" then
        if v == nil or v == "" then return "None" end
        v = tostring(v)
        if v ~= "None" and not KEYS[v] then return nil end
        return v
    elseif k == "Textbox" then return v ~= nil and tostring(v) or ""
    end
    return v
end

function Row:Get()
    if self.kind == "Keybind" then return self.value, self.mode end
    return self.value
end

function Row:Set(v, silent)
    local nv = normalize(self, v)
    if nv == nil then return self end
    self.value = nv
    if self.kind == "Colorpicker" then self.h, self.s, self.v = toHSV(nv) end
    if not silent then fire(self) end
    return self
end

function Row:Reset() return self:Set(self.default) end
function Row:SetText(t) self.name = tostring(t); return self end
function Row:Tooltip(t) self.tip = t; return self end
function Row:SetVisible(b) self.visible = b and true or false; return self end
function Row:DependsOn(parent) self.parent = parent; return self end
-- a toggle that can't be used right now: still shown, greyed, not clickable; why (optional) takes
-- the tooltip's place while it lasts. The row keeps its value.
function Row:SetDisabled(b, why)
    b = b and true or false
    if b == (self.disabled or false) then return self end
    self.disabled = b
    if b then
        self.tipWas, self.tip = self.tip, why or self.tip
    else
        self.tip, self.tipWas = self.tipWas, nil
    end
    return self
end
function Row:SetMode(m) self.mode = m; return self end
function Row:IsActivated()
    if self.kind == "Keybind" then return self.active end
    return self.value and true or false
end
function Row:UpdateChoices(list)
    if type(list) == "function" then list = list() end
    self.choices = type(list) == "table" and list or {}
    return self
end
function Row:AddChoice(s) if not listHas(self.choices, s) then self.choices[#self.choices + 1] = s end return self end
function Row:ClearChoices() self.choices = {}; return self end

function Row:AddKeybind(key, mode, cb)
    self.bind = { key = (key and KEYS[key]) and key or "None", mode = mode or "Toggle", cb = cb }
    DCUI.Binds[#DCUI.Binds + 1] = self
    return self
end

local function rowShown(r)
    if not r.visible then return false end
    local p = r.parent
    -- a row whose parent is itself hidden stays hidden (Tracer Outline Color under Tracer Outline)
    if p and (not p.value or not rowShown(p)) then return false end
    return true
end

---------------------------------------------------------------------------------------------
-- Window / Tab / Section
---------------------------------------------------------------------------------------------
local Win, Tab, Section = {}, {}, {}
Win.__index, Tab.__index, Section.__index = Win, Tab, Section

local function newRow(sec, kind, name, o)
    local r = setmetatable(o, Row)
    r.kind, r.name, r.section, r.visible = kind, tostring(name), sec, true
    r.path = sec.path .. "." .. r.name
    sec.rows[#sec.rows + 1] = r
    if kind ~= "Button" and kind ~= "Label" and kind ~= "Divider" then DCUI.Flags[r.path] = r end
    return r
end

function DCUI:CreateWindow(o)
    o = o or {}
    self.Title = o.title or o.name or self.Title
    self.Subtitle = o.subtitle or self.Subtitle
    if o.size then self.W, self.H = max(self.MinW, o.size[1]), max(self.MinH, o.size[2]) end
    if o.position then self.X, self.Y = o.position[1], o.position[2] end
    if o.menuKey and KEYS[o.menuKey] then self.MenuKey = o.menuKey end
    if o.configFolder then self.Folder = o.configFolder end
    if o.accent then self:SetAccent(o.accent) end
    if o.startOpen == false then self.Open = false end
    return setmetatable({}, Win)
end

function Win:Tab(name)
    local tab = setmetatable({ name = tostring(name), cols = { {}, {} }, scroll = { 0, 0 }, hs = { {}, {} } }, Tab)
    DCUI.Tabs[#DCUI.Tabs + 1] = tab
    if not DCUI.ActiveTab then DCUI.ActiveTab = tab end
    return tab
end
Win.Page = Win.Tab

local function newSection(tab, name, group)
    local s = setmetatable({ name = tostring(name), tab = tab, rows = {}, group = group }, Section)
    if group and group.list[1] then
        s.path = tab.name .. "." .. group.list[1].name .. "/" .. s.name
    else
        s.path = tab.name .. "." .. s.name
    end
    return s
end

function Tab:Section(name, side)
    local col = (side == "Right" or side == "right") and 2 or 1
    local s = newSection(self, name, nil)
    self.cols[col][#self.cols[col] + 1] = { list = { s }, active = 1 }
    return s
end

-- MultiSection({ "A", "B" }, side) or MultiSection({ sections = { ... }, side = "left" })
function Tab:MultiSection(names, side)
    if type(names) == "table" and names.sections then side = names.side; names = names.sections end
    local col = (side == "Right" or side == "right") and 2 or 1
    local group = { list = {}, active = 1 }
    for i, n in ipairs(names) do group.list[i] = newSection(self, n, group) end
    self.cols[col][#self.cols[col] + 1] = group
    return table.unpack(group.list)
end

function Section:Toggle(name, default, cb, tip)
    local r = newRow(self, "Toggle", name, { cb = cb, tip = tip })
    r.value = default and true or false
    r.default = r.value
    return r
end

function Section:Slider(name, default, step, mn, mx, suffix, cb, tip)
    local r = newRow(self, "Slider", name, { cb = cb, tip = tip, suffix = suffix or "" })
    r.step, r.min, r.max = (step and step > 0) and step or 1, mn or 0, mx or 100
    if r.max <= r.min then r.max = r.min + r.step end
    r.fmt = stepFmt(r.step)
    r.value = roundStep(r, default or r.min)
    r.default = r.value
    return r
end

function Section:Dropdown(name, default, choices, multi, cb, tip)
    local r = newRow(self, "Dropdown", name, { cb = cb, tip = tip, multi = multi and true or false })
    r:UpdateChoices(choices or {})
    r.value = normalize(r, default) or {}
    r.default = r.value
    return r
end

function Section:Colorpicker(name, default, cb, tip)
    local r = newRow(self, "Colorpicker", name, { cb = cb, tip = tip })
    r.value = toColor(default) or T.Knob
    r.h, r.s, r.v = toHSV(r.value)
    r.default = r.value
    return r
end
Section.ColorPicker = Section.Colorpicker

function Section:Keybind(name, default, cb, tip, mode)
    local r = newRow(self, "Keybind", name, { cb = cb, tip = tip, mode = mode or "Hold", active = false })
    r.value = normalize(r, default) or "None"
    r.default = r.value
    DCUI.Binds[#DCUI.Binds + 1] = r
    return r
end

function Section:Textbox(name, default, cb, tip)
    local r = newRow(self, "Textbox", name, { cb = cb, tip = tip })
    r.value = default ~= nil and tostring(default) or ""
    r.default = r.value
    return r
end

function Section:Button(name, cb, tip) return newRow(self, "Button", name, { cb = cb, tip = tip }) end
function Section:Label(text)
    local fn = type(text) == "function" and text or nil
    return newRow(self, "Label", fn and "label" or text, { fn = fn })
end
function Section:Divider(text) return newRow(self, "Divider", text or "", {}) end

---------------------------------------------------------------------------------------------
-- Public API
---------------------------------------------------------------------------------------------
function DCUI:SetValue(path, v) local r = self.Flags[path]; if r then r:Set(v) return true end return false end
function DCUI:GetValue(path) local r = self.Flags[path]; if r then return r:Get() end return nil end
function DCUI:GetRow(path) return self.Flags[path] end

function DCUI:SetAccent(c1)
    T.Accent = toColor(c1) or T.Accent
    return self
end

function DCUI:SetMenuKey(k)
    if KEYS[k] then
        self.MenuKey = k
        -- keep the settings row showing the key that is really in use
        if self.menuKeyRow then self.menuKeyRow:Set(k, true) end
    end
    return self
end
function DCUI:IsOpen() return self.Open end

function DCUI:SetOpen(b)
    self.Open = b and true or false
    if not self.Open then
        if self.focus then local f = self.focus; self.focus = nil; f:Set(f.buf or f.value) end
        self.overlay, self.drag, self.capture = nil, nil, nil
    end
    return self
end
function DCUI:Toggle() return self:SetOpen(not self.Open) end

function DCUI:Notify(title, body, dur, kind)
    local n = self.Notes
    n[#n + 1] = { title = tostring(title or ""), body = body and tostring(body) or "", t = tick(), dur = dur or 4, kind = kind }
    while #n > 6 do table.remove(n, 1) end
end

local function cfgPath(name) return DCUI.Folder .. "\\" .. name .. ".json" end
local function cleanName(name) return (tostring(name or ""):gsub("[^%w%-_ ]", "")) end

function DCUI:PackConfig()
    local flags, binds = {}, {}
    for path, r in pairs(self.Flags) do
        if not r.noSave then
            local v = r.value
            if r.kind == "Colorpicker" then v = { v.R, v.G, v.B }
            elseif r.kind == "Dropdown" then local c = {}; for i, s in ipairs(v) do c[i] = s end; v = c
            elseif r.kind == "Keybind" then binds[path] = { key = r.value, mode = r.mode } end
            flags[path] = v
            if r.bind then binds[path .. ".Bind"] = { key = r.bind.key, mode = r.bind.mode } end
        end
    end
    return { flags = flags, keybinds = binds, settings = { menuKey = self.MenuKey } }
end

function DCUI:SaveConfig(name)
    name = cleanName(name)
    if name == "" then self:Notify("Config", "Enter a config name first", 3, "warning") return false end
    local okE, json = pcall(function() return HttpService:JSONEncode(self:PackConfig()) end)
    if not okE then self:Notify("Config", "Encode failed: " .. tostring(json), 4, "error") return false end
    pcall(makefolder, self.Folder)
    local okW, err = pcall(writefile, cfgPath(name), json)
    if not okW then self:Notify("Config", "Write failed: " .. tostring(err), 4, "error") return false end
    self:Notify("Config", "Saved " .. name, 3, "success")
    return true
end

function DCUI:LoadConfig(name)
    name = cleanName(name)
    local okR, raw = pcall(readfile, cfgPath(name))
    if not okR or type(raw) ~= "string" then self:Notify("Config", "Not found: " .. name, 3, "error") return false end
    local okD, data = pcall(function() return HttpService:JSONDecode(raw) end)
    if not okD or type(data) ~= "table" then self:Notify("Config", "Corrupt: " .. name, 3, "error") return false end
    local binds = type(data.keybinds) == "table" and data.keybinds or {}
    local flags = type(data.flags) == "table" and data.flags or {}
    -- rows marked loadFirst (the theme preset) are applied before the rest so the saved
    -- individual colours, applied afterwards, keep any tweaks made on top of the preset
    for pass = 1, 2 do
        for path, v in pairs(flags) do
            local r = self.Flags[path]
            if r and not r.noSave and (pass == 1) == (r.loadFirst == true) then
                if r.kind == "Keybind" and type(binds[path]) == "table" and binds[path].mode then r.mode = binds[path].mode end
                -- a dropdown option that no longer exists (renamed or removed since the config was
                -- saved) is dropped; a single-choice dropdown left empty goes back to its default
                local pool = r.allChoices or r.choices
                if r.kind == "Dropdown" and type(v) == "table" and #pool > 0 then
                    local kept = {}
                    for _, x in ipairs(v) do if listHas(pool, x) then kept[#kept + 1] = x end end
                    if #kept == 0 and not r.multi then kept = r.default end
                    v = kept
                end
                r:Set(v)
            end
        end
    end
    for path, b in pairs(binds) do
        local base = path:match("^(.*)%.Bind$")
        local r = base and self.Flags[base]
        if r and r.bind and type(b) == "table" then
            if b.key == "None" or KEYS[b.key] then r.bind.key = b.key end
            if b.mode then r.bind.mode = b.mode end
        end
    end
    if type(data.settings) == "table" and data.settings.menuKey then self:SetMenuKey(data.settings.menuKey) end
    self:Notify("Config", "Loaded " .. name, 3, "success")
    return true
end

function DCUI:ListConfigs()
    local out = {}
    local ok, files = pcall(listfiles, self.Folder)
    if ok and type(files) == "table" then
        for _, f in ipairs(files) do
            local n = tostring(f):match("([^\\/]+)%.json$")
            if n and n:sub(1, 1) ~= "_" then out[#out + 1] = n end
        end
    end
    table.sort(out)
    return out
end

function DCUI:DeleteConfig(name)
    name = cleanName(name)
    local ok = pcall(delfile, cfgPath(name))
    self:Notify("Config", ok and ("Deleted " .. name) or ("Delete failed: " .. name), 3, ok and "success" or "error")
    return ok
end

function DCUI:GetAutoLoad()
    if self.autoName == nil then
        local ok, s = pcall(readfile, self.Folder .. "\\_autoload.txt")
        self.autoName = (ok and type(s) == "string" and s ~= "") and s or false
    end
    return self.autoName or nil
end

function DCUI:SetAutoLoad(name)
    name = cleanName(name)
    pcall(makefolder, self.Folder)
    pcall(writefile, self.Folder .. "\\_autoload.txt", name)
    self.autoName = name ~= "" and name or false
    self:Notify("Config", name ~= "" and ("Auto load: " .. name) or "Auto load cleared", 3, "success")
end

---------------------------------------------------------------------------------------------
-- Feeds (stacked toast lines anchored to the top-right, used by the hit log)
---------------------------------------------------------------------------------------------
local Feed = {}
Feed.__index = Feed

function DCUI:CreateFeed(o)
    o = o or {}
    local f = setmetatable({
        margin = o.margin or 14, y = o.y or 64, name = o.name or "Feed",
        max = o.max or 8, dur = o.duration or 4,
        visible = o.visible ~= false, items = {},
    }, Feed)
    self.Feeds[#self.Feeds + 1] = f
    return f
end

-- newest line goes on top; the oldest beyond `max` is dropped
function Feed:Push(text, color)
    table.insert(self.items, 1, { text = tostring(text), c = color, t = tick() })
    while #self.items > self.max do table.remove(self.items) end
    return self
end
function Feed:Clear() self.items = {}; return self end

-- Custom per-frame drawers (Target HUD etc). fn(now) runs inside the render callback,
-- so WorldToScreen works there.
function DCUI:AddHud(fn) self.Huds[#self.Huds + 1] = fn; return fn end
function Feed:SetMax(n)
    self.max = max(1, floor(tonumber(n) or self.max))
    while #self.items > self.max do table.remove(self.items) end
    return self
end
function Feed:SetDuration(s) self.dur = max(0.5, tonumber(s) or self.dur); return self end
function Feed:SetVisible(b) self.visible = b and true or false; return self end

---------------------------------------------------------------------------------------------
-- Row drawing (x, w are the row's inner bounds inside the section)
---------------------------------------------------------------------------------------------
local Draw = {}

local function keyText(r, key)
    if DCUI.capture and DCUI.capture.row == r then return "..." end
    if key == "None" then return "-" end
    return key
end

local function setBind(cap, name)
    local r = cap.row
    if cap.bind then
        r.bind.key = name
        if r.bind.cb then pcall(r.bind.cb, name) end
    else
        r:Set(name)
    end
end

local function keyButton(r, key, x, y)
    local cap = DCUI.capture and DCUI.capture.row == r
    local label = keyText(r, key)
    local bw = max(30, TW(label) + 12)
    local bx = x - bw
    local kh = max(14, FS + 1)
    local hov = hover(bx - 1, y - 1, bw + 2, kh + 2)
    Box3(bx, y, bw, kh, cap and T.Accent or T.Border, hov and T.Hover or T.Row, Z.ctl)
    Txt(label, bx + bw / 2, y + floor((kh - FS + 1) / 2), cap and T.Text or T.Sub, Z.txt, true)
    r.kbx, r.kby, r.kbw = bx, y, bw
    return hov, bx
end

function Draw.Toggle(r, x, y, w)
    local h = rowH("Toggle")
    local hov = hover(x, y, w, h)
    if hov then DCUI.hovNow = r end
    local on = r.value
    if r.disabled then
        Box3(x + 1, y + 4 + floor(EX() / 2), 11, 11, T.Border, T.Row, Z.ctl, 0.45)
        Txt(r.name, x + 19, y + 2, T.Dim, Z.txt, false, 0.6)
        return
    end
    Box3(x + 1, y + 4 + floor(EX() / 2), 11, 11, hov and T.Dim or T.Border, on and T.Accent or T.Row, Z.ctl)
    Txt(r.name, x + 19, y + 2, (on or hov) and T.Text or T.Sub, Z.txt)
    if r.bind then
        local bh = keyButton(r, r.bind.key, x + w - 1, y + 2)
        if bh and takeClick() then DCUI.capture = { row = r, bind = true } return end
        if bh and takeRClick() then DCUI.overlay = { kind = "mode", row = r, bind = true } return end
    end
    if hov and takeClick() then r:Set(not on) end
end

function Draw.Slider(r, x, y, w)
    local hov = hover(x, y, w, rowH("Slider"))
    if hov then DCUI.hovNow = r end
    Txt(r.name, x + 1, y + 1, hov and T.Text or T.Sub, Z.txt)
    local tx, ty, tw = x + 1, y + 17 + EX(), w - 2
    r.tx, r.tw = tx, tw
    local t = (r.value - r.min) / (r.max - r.min)
    local bh = max(14, FS + 1)
    Box3(tx, ty, tw, bh, hov and T.Dim or T.Border, T.Row, Z.ctl)
    Rect(tx + 1, ty + 1, (tw - 2) * t, bh - 2, T.Accent, Z.knob)
    if r.vsFor ~= r.value then
        r.vsFor = r.value
        r.vs = string.format(r.fmt, r.value) .. r.suffix .. "/" .. string.format(r.fmt, r.max) .. r.suffix
    end
    local vs = r.vs
    Txt(vs, tx + tw / 2, ty + floor((bh - FS + 1) / 2), T.Text, Z.txt, true)
    if hov and takeClick() then DCUI.drag = { kind = "slider", row = r } end
end

-- Set() always stores a new table, so the joined text is rebuilt only when the value changes
local function ddText(r)
    if r.ddFor ~= r.value then
        r.ddFor = r.value
        r.dd = (#r.value == 0) and "none" or table.concat(r.value, ", ")
    end
    return r.dd
end

function Draw.Dropdown(r, x, y, w)
    local hov = hover(x, y, w, rowH("Dropdown"))
    if hov then DCUI.hovNow = r end
    Txt(r.name, x + 1, y + 1, hov and T.Text or T.Sub, Z.txt)
    local bx, by, bw, bh = x + 1, y + 17 + EX(), w - 2, 18 + EX()
    local open = DCUI.overlay and DCUI.overlay.row == r
    local bhov = hover(bx, by, bw, bh)
    Box3(bx, by, bw, bh, (bhov or open) and T.Accent or T.Border, bhov and T.Hover or T.Row, Z.ctl)
    Txt(fit(ddText(r), bw - 24), bx + 5, by + 2, #r.value > 0 and T.Text or T.Dim, Z.txt)
    Txt(open and "^" or "v", bx + bw - 12, by + 1, T.Sub, Z.txt)
    r.bx, r.by, r.bw = bx, by, bw
    if bhov and takeClick() then
        if open then DCUI.overlay = nil else DCUI.overlay = { kind = "dropdown", row = r, off = 0 } end
    end
end

function Draw.Colorpicker(r, x, y, w)
    local hov = hover(x, y, w, rowH("Colorpicker"))
    if hov then DCUI.hovNow = r end
    Txt(r.name, x + 1, y + 2, hov and T.Text or T.Sub, Z.txt)
    local sx, sy, sw = x + w - 25, y + 4 + floor(EX() / 2), 24
    Box3(sx, sy, sw, 11, hov and T.Dim or T.Border, r.value, Z.ctl)
    r.sx, r.sy, r.sw = sx, sy, sw
    if hov and takeClick() then
        local open = DCUI.overlay and DCUI.overlay.row == r
        DCUI.overlay = (not open) and { kind = "color", row = r } or nil
    end
end

function Draw.Keybind(r, x, y, w)
    local hov = hover(x, y, w, rowH("Keybind"))
    if hov then DCUI.hovNow = r end
    Txt(r.name, x + 1, y + 2, hov and T.Text or T.Sub, Z.txt)
    keyButton(r, r.value, x + w - 1, y + 2)
    if hov and takeClick() then DCUI.capture = { row = r } return end
    if hov and takeRClick() then DCUI.overlay = { kind = "mode", row = r } end
end

function Draw.Textbox(r, x, y, w)
    local bx, by, bw = x + 1, y + 3, w - 2
    local foc = DCUI.focus == r
    local hov = hover(bx, by, bw, 18 + EX())
    if hov then DCUI.hovNow = r end
    Box3(bx, by, bw, 18 + EX(), (hov or foc) and T.Accent or T.Border, hov and T.Hover or T.Row, Z.ctl)
    local s, col
    if foc then
        s = (r.buf or "") .. ((tick() % 1 < 0.5) and "_" or "")
        col = T.Text
    elseif r.value ~= "" then s, col = r.value, T.Text
    else s, col = r.name, T.Dim end
    Txt(fit(s, bw - 10), bx + 5, by + 2, col, Z.txt)
    r.bx, r.by, r.bw = bx, by, bw
    if hov and takeClick() then
        DCUI.focus = r
        r.buf = r.value
    end
end

function Draw.Button(r, x, y, w)
    local bx, by, bw = x + 1, y + 3, w - 2
    local hov = hover(bx, by, bw, 18 + EX())
    if hov then DCUI.hovNow = r end
    Box3(bx, by, bw, 18 + EX(), hov and T.Accent or T.Border, (hov and In.down) and T.Accent or (hov and T.Hover or T.Row), Z.ctl)
    Txt(r.name, bx + bw / 2, by + 2, T.Text, Z.txt, true)
    if hov and takeClick() then fire(r) end
end

function Draw.Label(r, x, y, w)
    local s = r.name
    local c
    -- a label function may return (text, color)
    if r.fn then local ok, v, col = pcall(r.fn); s = ok and tostring(v) or "?"; c = ok and col end
    Txt(fit(s, w - 2), x + 1, y + 1, c or T.Dim, Z.txt)
end

function Draw.Divider(r, x, y, w)
    local cy = y + 6
    if r.name ~= "" then
        local tw = TW(r.name)
        Line(x + 1, cy, x + w / 2 - tw / 2 - 5, cy, T.Border, Z.ctl)
        Txt(r.name, x + w / 2, cy - 7, T.Dim, Z.txt, true)
        Line(x + w / 2 + tw / 2 + 5, cy, x + w - 1, cy, T.Border, Z.ctl)
    else
        Line(x + 1, cy, x + w - 1, cy, T.Border, Z.ctl)
    end
end

---------------------------------------------------------------------------------------------
-- Layout
---------------------------------------------------------------------------------------------
local function groupHeight(g)
    local s = g.list[g.active]
    local h = HEADER
    for _, r in ipairs(s.rows) do if rowShown(r) then h = h + rowH(r.kind) end end
    return h + PAD
end

local function inView(y, h, top, bot) return y >= top and y + h <= bot end

local function drawGroupHeader(g, x, y, w, top, bot)
    if not inView(y, HEADER, top, bot) then return end
    if #g.list == 1 then
        Rect(x + 1, y + 1, w - 2, 1, T.Accent, Z.row)
        Txt(g.list[1].name, x + 6, y + 4, T.Text, Z.txt)
        Line(x + 1, y + HEADER - 2, x + w - 1, y + HEADER - 2, T.Border, Z.row)
        return
    end
    -- sub-tabs share the header width evenly so long names never spill past the section
    local n = #g.list
    local each = floor((w - 2) / n)
    local tx = x + 1
    for i, s in ipairs(g.list) do
        local tw = (i == n) and (x + w - 1 - tx) or (each - 1)
        local act = i == g.active
        local hov = hover(tx, y + 1, tw, HEADER - 3)
        Rect(tx, y + 1, tw, HEADER - 3, act and T.Panel or (hov and T.Hover or T.Tab), Z.row)
        if act then
            Rect(tx, y + 1, tw, 1, T.Accent, Z.ctl)
        else
            Line(tx, y + HEADER - 2, tx + tw, y + HEADER - 2, T.Border, Z.ctl)
        end
        if i < n then Line(tx + tw, y + 1, tx + tw, y + HEADER - 2, T.Border, Z.ctl) end
        Txt(fit(s.name, tw - 6), tx + tw / 2, y + 4, act and T.Text or (hov and T.Sub or T.Dim), Z.txt, true)
        if hov and takeClick() then g.active = i; DCUI.overlay = nil end
        tx = tx + tw + 1
    end
end

local function drawGroup(g, x, y, w, h, top, bot)
    local y1, y2 = max(y, top), min(y + h, bot)
    if y2 <= y1 then return end
    Rect(x - 1, y1 - 1, w + 2, y2 - y1 + 2, T.Outer, Z.panel)
    Rect(x, y1, w, y2 - y1, T.Border, Z.panel + 1)
    Rect(x + 1, y1 + 1, w - 2, y2 - y1 - 2, T.Panel, Z.panel + 2)
    drawGroupHeader(g, x, y, w, top, bot)
    local s = g.list[g.active]
    local ry = y + HEADER
    for _, r in ipairs(s.rows) do
        if rowShown(r) then
            local rh = rowH(r.kind)
            if inView(ry, rh, top, bot) then
                r.drawn = DCUI.frame
                Draw[r.kind](r, x + 6, ry, w - 12)
            end
            ry = ry + rh
        end
    end
end

local function drawColumn(tab, col, x, top, w, bot)
    local groups = tab.cols[col]
    local hs, total = tab.hs[col], 0
    for i, g in ipairs(groups) do hs[i] = groupHeight(g); total = total + hs[i] + GAP end
    if total > 0 then total = total - GAP end
    local viewH = bot - top
    local maxScroll = max(0, total - viewH)
    local sc = clamp(tab.scroll[col], 0, maxScroll)
    tab.scroll[col] = sc
    local yy = top - sc
    for i, g in ipairs(groups) do
        drawGroup(g, x, yy, w, hs[i], top, bot)
        yy = yy + hs[i] + GAP
    end
    if maxScroll > 0 then
        local bx = x + w + 2
        local th = max(20, viewH * viewH / total)
        local ty = top + (viewH - th) * (sc / maxScroll)
        local hov = hover(bx - 2, top, 7, viewH)
        local d = DCUI.drag
        local dragging = d and d.kind == "scroll" and d.tab == tab and d.col == col
        Rect(bx, ty, 3, th, (hov or dragging) and T.Accent or T.Border, Z.ctl)
        if hov and takeClick() then
            if In.y < ty or In.y > ty + th then
                tab.scroll[col] = clamp((In.y - top - th / 2) / (viewH - th), 0, 1) * maxScroll
            end
            DCUI.drag = { kind = "scroll", tab = tab, col = col, top = top, viewH = viewH, th = th, max = maxScroll,
                          oy = In.y - (top + (viewH - th) * (tab.scroll[col] / maxScroll)) }
        end
    end
end

local function drawWindow()
    local x, y, w, h = DCUI.X, DCUI.Y, DCUI.W, DCUI.H
    Rect(x - 1, y - 1, w + 2, h + 2, T.Outer, Z.win)
    Rect(x, y, w, h, T.Frame, Z.win + 1)
    Rect(x, y, w, 1, T.Accent, Z.win + 2)
    -- bar heights follow the font size so larger fonts never overlap the borders
    local TH = max(20, FS + 7)
    local BH = max(20, FS + 7)
    local ty0 = y + floor((TH - FS) / 2)
    local tc = DCUI.titleCache
    if not tc or tc.title ~= DCUI.Title or tc.sub ~= DCUI.Subtitle or tc.key ~= DCUI.MenuKey then
        tc = { title = DCUI.Title, sub = DCUI.Subtitle, key = DCUI.MenuKey,
               text = DCUI.Title .. ((DCUI.Subtitle ~= "") and (" " .. DCUI.Subtitle) or ""),
               hint = DCUI.MenuKey .. " to hide" }
        DCUI.titleCache = tc
    end
    Txt(tc.text, x + 6, ty0, T.Text, Z.txt)
    Txt(tc.hint, x + w - 6 - TW(tc.hint), ty0, T.Dim, Z.txt)

    local ix, iy, iw, ih = x + 6, y + TH, w - 12, h - TH - 6
    Rect(ix - 1, iy - 1, iw + 2, ih + 2, T.Outer, Z.inner)
    Rect(ix, iy, iw, ih, T.Border, Z.inner + 1)
    Rect(ix + 1, iy + 1, iw - 2, ih - 2, T.Bg, Z.inner + 2)

    if hover(x, y, w, TH - 1) and takeClick() then
        DCUI.drag = { kind = "move", ox = In.x - x, oy = In.y - y }
    end

    -- top tab bar
    local n = #DCUI.Tabs
    local tbx, tby, tbw = ix + 6, iy + 6, iw - 12
    local bw = n > 0 and (tbw + 4) / n or tbw
    for i, tab in ipairs(DCUI.Tabs) do
        local bx = tbx + (i - 1) * bw
        local cw = bw - 4
        local act = tab == DCUI.ActiveTab
        local hov = hover(bx, tby, cw, BH)
        Box3(bx, tby, cw, BH, act and T.Accent or T.Border, act and T.Panel or (hov and T.Hover or T.Tab), Z.panel)
        Txt(fit(tab.name, cw - 6), bx + cw / 2, tby + floor((BH - FS) / 2), act and T.Text or (hov and T.Sub or T.Dim), Z.txt, true)
        if hov and takeClick() then DCUI.ActiveTab = tab; DCUI.overlay = nil end
    end

    local tab = DCUI.ActiveTab
    if tab then
        local top, bot = tby + BH + 9, iy + ih - 7
        local cw = floor((tbw - 10) / 2)
        drawColumn(tab, 1, tbx, top, cw, bot)
        drawColumn(tab, 2, tbx + cw + 10, top, cw, bot)
    end

    local gx, gy = x + w - 11, y + h - 5
    local ghov = hover(gx - 4, gy - 8, 14, 12)
    local gc = ghov and T.Accent or T.Dim
    Line(gx, gy, gx + 8, gy, gc, Z.ctl)
    Line(gx + 8, gy - 6, gx + 8, gy, gc, Z.ctl)
    if ghov and takeClick() then DCUI.drag = { kind = "resize", ox = x + w - In.x, oy = y + h - In.y } end
end

---------------------------------------------------------------------------------------------
-- Overlays (dropdown list, colour popup)
---------------------------------------------------------------------------------------------
local DD_ITEM, DD_MAX = 17, 10
local MODES, MODE_W = { "Toggle", "Hold", "Always" }, 70
local SV_W, SV_H, SV_GX, SV_GY, HUE_W = 150, 100, 25, 17, 14
local CP_W = 6 + SV_W + 6 + HUE_W + 6
local SWATCHES = {
    RGB(255, 255, 255), RGB(160, 160, 160), RGB(220, 70, 70), RGB(240, 150, 60), RGB(235, 210, 70),
    RGB(80, 200, 110), RGB(70, 200, 220), RGB(70, 110, 230), RGB(160, 90, 230),
}
local CP_H = 6 + SV_H + 6 + 14 + 6 + 16 + 6 + 14 + 6

local function overlayRect(o)
    local r = o.row
    if o.kind == "dropdown" then
        if not r.bx then return nil end
        local n = max(1, min(#r.choices, r.ddMax or DD_MAX))
        return r.bx, r.by + 20 + EX(), r.bw, n * DD_ITEM + 4
    elseif o.kind == "color" then
        if not r.sx then return nil end
        return r.sx + r.sw - CP_W, r.sy + 15, CP_W, CP_H
    elseif o.kind == "mode" then
        if not r.kbx then return nil end
        return r.kbx + r.kbw - MODE_W, r.kby + max(14, FS + 1) + 2, MODE_W, (#MODES + 1) * DD_ITEM + 4
    end
end

local function drawDropdown(o)
    local r = o.row
    local ox, oy, ow, oh = overlayRect(o)
    if not ox then return end
    Box3(ox, oy, ow, oh, T.Accent, T.Row, Z.ov)
    local n = #r.choices
    if n == 0 then Txt("no options", ox + 5, oy + 3, T.Dim, Z.ovT) return end
    local vis = r.ddMax or DD_MAX
    local maxOff = max(0, n - vis)
    o.off = clamp(o.off or 0, 0, maxOff)
    -- a list longer than the box gets a scrollbar on the right: click or drag it to jump
    local sbW = maxOff > 0 and 8 or 0
    if sbW > 0 then
        local tx, ty, th = ox + ow - sbW - 2, oy + 2, vis * DD_ITEM
        local thh = max(12, floor(th * vis / n))
        local thy = ty + floor((th - thh) * o.off / maxOff)
        Rect(tx, ty, sbW, th, T.Bg, Z.ovH)
        Rect(tx + 1, thy, sbW - 2, thh, (DCUI.drag and DCUI.drag.kind == "ddscroll") and T.Accent or T.Sub, Z.ovH + 1)
        if rawHover(tx - 2, ty, sbW + 4, th) and In.ovClick then
            In.ovClick = false
            DCUI.drag = { kind = "ddscroll", o = o, ty = ty, th = th, thh = thh, max = maxOff }
        end
    end
    local iw = ow - sbW
    for slot = 1, min(n, vis) do
        local iy = oy + 2 + (slot - 1) * DD_ITEM
        local isUp = (slot == 1 and o.off > 0)
        local isDown = (slot == vis and o.off < maxOff)
        local hv = rawHover(ox, iy, iw, DD_ITEM)
        if hv then Rect(ox + 2, iy, iw - 4, DD_ITEM, T.Hover, Z.ovH) end
        if isUp or isDown then
            Txt(isUp and "^ more" or "v more", ox + iw / 2, iy + 1, T.Sub, Z.ovT, true)
            if hv and In.ovClick then
                In.ovClick = false
                o.off = clamp(o.off + (isUp and -3 or 3), 0, maxOff)
            end
        else
            local item = tostring(r.choices[slot + o.off])
            local sel = listHas(r.value, item)
            -- chosen items: a white tick box (multi-select) or a tinted row (single, which has no
            -- box), and bright text; the rest dim with an empty box
            if sel and not r.multi then Rect(ox + 2, iy, iw - 4, DD_ITEM, T.Accent, Z.ovH, 0.3) end
            local tx = ox + 5
            if r.multi then
                local by = iy + floor((DD_ITEM - 9) / 2)
                Rect(tx, by, 9, 9, T.Outer, Z.ovH + 1)
                Rect(tx + 1, by + 1, 7, 7, sel and T.Knob or T.Bg, Z.ovH + 2)
                tx = tx + 14
            end
            Txt(fit(item, iw - (tx - ox) - 7), tx, iy + 1, sel and T.Text or (hv and T.Sub or T.Dim), Z.ovT)
            if hv and In.ovClick then
                In.ovClick = false
                if r.multi then
                    local out, found = {}, false
                    for _, s in ipairs(r.value) do if s == item then found = true else out[#out + 1] = s end end
                    if not found then out[#out + 1] = item end
                    r:Set(out)
                else
                    r:Set({ item })
                    DCUI.overlay = nil
                end
            end
        end
    end
end

local function drawMode(o)
    local r = o.row
    local ox, oy, ow, oh = overlayRect(o)
    if not ox then return end
    Box3(ox, oy, ow, oh, T.Accent, T.Row, Z.ov)
    local cur = o.bind and r.bind.mode or r.mode
    for i, m in ipairs(MODES) do
        local iy = oy + 2 + (i - 1) * DD_ITEM
        local hv = rawHover(ox, iy, ow, DD_ITEM)
        if hv then Rect(ox + 2, iy, ow - 4, DD_ITEM, T.Hover, Z.ovH) end
        Txt(m, ox + 6, iy + 1, (m == cur) and T.Accent or (hv and T.Text or T.Sub), Z.ovT)
        if hv and In.ovClick then
            In.ovClick = false
            if o.bind then
                r.bind.mode = m
                if m == "Always" and not r.value then r:Set(true) end
            else
                r.mode = m
                r.active = m == "Always"
            end
            DCUI.overlay = nil
        end
    end
    -- last entry: take the key off (the same as Escape or Backspace while the button listens)
    local cy = oy + 2 + #MODES * DD_ITEM
    local chv = rawHover(ox, cy, ow, DD_ITEM)
    if chv then Rect(ox + 2, cy, ow - 4, DD_ITEM, T.Hover, Z.ovH) end
    Txt("Clear", ox + 6, cy + 1, chv and T.Text or T.Sub, Z.ovT)
    if chv and In.ovClick then
        In.ovClick = false
        setBind({ row = r, bind = o.bind }, "None")
        DCUI.overlay = nil
    end
end

local function drawColor(o)
    local r = o.row
    local px, py = overlayRect(o)
    if not px then return end
    Box3(px, py, CP_W, CP_H, T.Accent, T.Panel, Z.ov)

    -- saturation / brightness square; cell colours only rebuilt when the hue moves
    local sx, sy = px + 6, py + 6
    if o.gridH ~= r.h then
        o.gridH, o.grid = r.h, {}
        for j = 1, SV_GY do
            for i = 1, SV_GX do
                o.grid[(j - 1) * SV_GX + i] = HSV(r.h, (i - 1) / (SV_GX - 1), 1 - (j - 1) / (SV_GY - 1))
            end
        end
    end
    local cw, ch = SV_W / SV_GX, SV_H / SV_GY
    Rect(sx - 1, sy - 1, SV_W + 2, SV_H + 2, T.Outer, Z.ovC)
    for j = 1, SV_GY do
        for i = 1, SV_GX do
            Rect(sx + (i - 1) * cw, sy + (j - 1) * ch, cw + 1, ch + 1, o.grid[(j - 1) * SV_GX + i], Z.ovH)
        end
    end
    local cx, cy = sx + r.s * SV_W, sy + (1 - r.v) * SV_H
    Rect(cx - 3, cy - 3, 7, 7, T.Outer, Z.ovT)
    Rect(cx - 2, cy - 2, 5, 5, T.Knob, Z.ovT + 1)
    if rawHover(sx, sy, SV_W, SV_H) and In.ovClick then
        In.ovClick = false
        DCUI.drag = { kind = "sv", row = r, x = sx, y = sy, w = SV_W, h = SV_H }
    end

    -- hue strip
    local hx = sx + SV_W + 6
    local sh = SV_H / HUE_N
    Rect(hx - 1, sy - 1, HUE_W + 2, SV_H + 2, T.Outer, Z.ovC)
    for i = 1, HUE_N do Rect(hx, sy + (i - 1) * sh, HUE_W, sh + 1, HUE[i], Z.ovH) end
    local hy = sy + r.h * SV_H
    Rect(hx - 2, hy - 2, HUE_W + 4, 4, T.Outer, Z.ovT)
    Rect(hx - 1, hy - 1, HUE_W + 2, 2, T.Knob, Z.ovT + 1)
    if rawHover(hx - 2, sy, HUE_W + 4, SV_H) and In.ovClick then
        In.ovClick = false
        DCUI.drag = { kind = "hue", row = r, y = sy, h = SV_H }
    end

    -- preview, hex (click to type a code) and RGB
    local by = sy + SV_H + 6
    Box3(sx, by, 24, 14, T.Border, r.value, Z.ovC)
    local hxb, hw = sx + 30, 64
    local foc = DCUI.focus and DCUI.focus.hexOf == r
    local hvh = rawHover(hxb, by, hw, 14)
    Box3(hxb, by, hw, 14, (hvh or foc) and T.Accent or T.Border, T.Row, Z.ovC)
    Txt(foc and ("#" .. DCUI.focus.buf .. ((tick() % 1 < 0.5) and "_" or "")) or hex(r.value), hxb + 4, by, foc and T.Text or T.Sub, Z.ovT)
    if hvh and In.ovClick and not foc then
        In.ovClick = false
        -- typed into like a textbox; Enter or clicking away applies it, Escape cancels
        DCUI.focus = { hexOf = r, buf = hex(r.value):sub(2), bx = hxb, by = by, bw = hw,
            Set = function(_, v) r:Set("#" .. tostring(v)) end }
    end
    local rgb = string.format("%d, %d, %d", floor(r.value.R * 255 + 0.5), floor(r.value.G * 255 + 0.5), floor(r.value.B * 255 + 0.5))
    Txt(rgb, px + CP_W - 6 - TW(rgb), by, T.Dim, Z.ovT)

    -- copy / paste between pickers
    local cy2 = by + 20
    local bw2 = floor((CP_W - 12 - 4) / 2)
    for i, label in ipairs({ "Copy", "Paste" }) do
        local bx2 = sx + (i - 1) * (bw2 + 4)
        local can = i == 1 or DCUI.colorClip ~= nil
        local hv = can and rawHover(bx2, cy2, bw2, 16)
        Box3(bx2, cy2, bw2, 16, hv and T.Accent or T.Border, hv and T.Hover or T.Row, Z.ovC)
        if i == 2 and DCUI.colorClip then Rect(bx2 + 4, cy2 + 4, 8, 8, DCUI.colorClip, Z.ovT) end
        Txt(label, bx2 + bw2 / 2, cy2 + 1, can and T.Text or T.Dim, Z.ovT, true)
        if hv and In.ovClick then
            In.ovClick = false
            if i == 1 then DCUI.colorClip = r.value else r:Set(DCUI.colorClip) end
        end
    end

    -- quick colours
    local qy = cy2 + 22
    local qw = floor((CP_W - 12 - (#SWATCHES - 1) * 2) / #SWATCHES)
    for i, c in ipairs(SWATCHES) do
        local qx = sx + (i - 1) * (qw + 2)
        local hv = rawHover(qx, qy, qw, 14)
        Box3(qx, qy, qw, 14, hv and T.Knob or T.Border, c, Z.ovC)
        if hv and In.ovClick then
            In.ovClick = false
            r:Set(c)
        end
    end
end

-- A server change replaces the DataModel. Instances resolved on the old one become dangling
-- pointers and reading them can take Matcha down, so the mouse and camera are re-resolved
-- whenever the JobId changes and are not read at all while no server is loaded.
local ctx = { job = nil, mouse = nil, cam = nil, vp = nil, nextCheck = 0 }

-- Movable HUD panels. With the menu open, hovering a panel outlines it and dragging moves it.
-- Positions are kept in <Folder>/hudpos.txt ("id<TAB>x<TAB>y" per line) so they survive reloads,
-- and are pulled back on screen if the resolution shrinks.
-- a first-time user has no DeltaCore folder, and writefile into a missing folder fails silently, so
-- without this the crash log, offsets cache and HUD positions are never saved for them
pcall(makefolder, DCUI.Folder)
DCUI.HudPos = {}
local function hudFile() return DCUI.Folder .. "\\hudpos.txt" end
pcall(function()
    for id, x, y in readfile(hudFile()):gmatch("([^\t\n]+)\t(%-?%d+)\t(%-?%d+)") do
        DCUI.HudPos[id] = { x = tonumber(x), y = tonumber(y) }
    end
end)
function DCUI.SaveHudPos()
    local t = {}
    for id, p in pairs(DCUI.HudPos) do t[#t + 1] = id .. "\t" .. floor(p.x) .. "\t" .. floor(p.y) end
    pcall(writefile, hudFile(), table.concat(t, "\n"))
end
-- One logger for the four diagnostic files in <Folder>. Each keeps its own rule for when it
-- reaches the disk, because each answers a different question after Matcha closes:
--   crashlog.txt  DCUI.Log.event  last 80 events, saved at most once a second (flush)
--   laststep.txt  DCUI.Log.step   last 24 reads of other players' data, saved at once
--   gunlog.txt    DCUI.Log.gun    last 300 weapon-controller events, saved at once
--   lasttrace.txt DCUI.Log.trace  per-frame stages for 2.5 s after traceOpen (off: DCUI.TraceLog)
DCUI.Log = {}
do
    local function ring(file, keep) return { file = file, keep = keep, n = 0, buf = {} } end
    local function push(r, line)
        r.n = r.n + 1
        r.buf[(r.n - 1) % r.keep + 1] = line
    end
    local function save(r, head)
        local out = head and { head } or {}
        for i = math.max(1, r.n - r.keep + 1), r.n do out[#out + 1] = r.buf[(i - 1) % r.keep + 1] end
        pcall(writefile, DCUI.Folder .. "\\" .. r.file, table.concat(out, "\n"))
    end
    local function timeOfDay()
        local ok, date = pcall(os.date, "%H:%M:%S")
        return ok and date or "?"
    end
    local events, steps, guns = ring("crashlog.txt", 80), ring("laststep.txt", 24), nil
    local lastEvent, repeats, savedAt, dirty = nil, 0, 0, false
    local traceUntil = 0

    -- Weapon pick-up history: the crash log keeps 80 events (about a minute), so a missed gun was
    -- gone from it before anyone could look. The weapon controller's events (held item changed,
    -- controller lost / found / not found, scans) also go to gunlog.txt with the time of day.
    -- They happen a few times a minute, so the write is not a per-frame cost.
    function DCUI.Log.gun(s)
        if not guns then
            -- carried over a reload or a Matcha restart
            guns = ring("gunlog.txt", 300)
            local okR, old = pcall(readfile, DCUI.Folder .. "\\gunlog.txt")
            if okR and type(old) == "string" then for line in old:gmatch("[^\n]+") do push(guns, line) end end
            push(guns, "---- DeltaCore loaded ----")
        end
        push(guns, string.format("%s %.2f %s", timeOfDay(), os.clock(), s))
        save(guns)
    end
    -- quiet: the line goes to disk with the next routine save (within 10 s) instead of asking
    -- for one this second
    function DCUI.Log.event(s, quiet)
        local head = s:match("^%a+")
        if head == "controller" or head == "near" or head == "gc" or head == "held" or head == "weapon" then DCUI.Log.gun(s) end
        -- a repeat of the last event updates its line ("x N", latest time) so a field the game
        -- fights 20 times a second doesn't push everything else out of the log
        if s == lastEvent then
            repeats = repeats + 1
            events.buf[(events.n - 1) % events.keep + 1] = string.format("%.2f %s x%d", os.clock(), s, repeats)
        else
            lastEvent, repeats = s, 1
            push(events, string.format("%.2f %s", os.clock(), s))
        end
        if not quiet then dirty = true end
    end
    -- Saves the crash log when something new was logged and a second has passed (every 10 s
    -- otherwise, to keep the time line current); force: now, as before every web request.
    function DCUI.Log.flush(force)
        local now = os.clock()
        if not force and (now - savedAt < 1 or (not dirty and now - savedAt < 10)) then return end
        savedAt, dirty = now, false
        save(events, string.format("%s  clock %.2f", timeOfDay(), now))
    end
    -- The crash log is saved once a second, so the read that closes Matcha is usually missing
    -- from it (two closes ended on routine lines). The reads of other players' data mark
    -- themselves here first, and again when done, so after a close the last line of laststep.txt
    -- names the read that was in progress (no "done" after it).
    -- A "done" is kept in memory and reaches the file with the next step: the write is what made
    -- these reads stutter (30 s profile on 2026-12-14: 250 marks cost 1489 ms, 6 ms each, while
    -- most reads between them took 0.8-3.4 ms; single writes spike to 8-22 ms). It asks for a
    -- crash log save instead (at most one a second). So after a close: a last line with no "done"
    -- names the read in progress, unless crashlog.txt's clock is later than that line - then
    -- the read had returned and the close came after it.
    function DCUI.Log.step(s)
        -- DCUI.StepLog = false (here or live as _G.DCUI.StepLog): the marks stay in memory and
        -- nothing is written, so a close is then not named. One write is 0.67 ms (measured
        -- 2026-12-16) and longer on a busy disk.
        if DCUI.StepLog == false then return end
        push(steps, string.format("%.2f %s", os.clock(), s))
        if s:sub(-5) == " done" then dirty = true return end
        save(steps)
    end
    function DCUI.Log.traceOpen(why)
        if not DCUI.TraceLog then return end
        local now = os.clock()
        local line = string.format("%.2f == %s\n", now, why)
        if now >= traceUntil then
            pcall(writefile, DCUI.Folder .. "\\lasttrace.txt", line)
        else
            pcall(appendfile, DCUI.Folder .. "\\lasttrace.txt", line)
        end
        traceUntil = now + 2.5
    end
    function DCUI.Log.trace(s)
        if not DCUI.TraceLog then return end
        local now = os.clock()
        if now >= traceUntil then return end
        pcall(appendfile, DCUI.Folder .. "\\lasttrace.txt", string.format("%.2f %s\n", now, s))
    end
end
-- One home for the background loops (16 of them: weapon mods, the Target HUD scan, alerts, both
-- inventory views ...). Each still owns its timing and its waits; DCUI.Loop adds what every one of
-- them lacked or did by hand:
--   a name and running totals in DCUI.Loops (see Sleep), readable live as _G.DCUI.Loops;
--   a restart. An error in a plain task.spawn loop ended that feature without a word until the
--   next reload. Here it is written to the crash log and the loop starts again after a second
--   (its own locals start fresh). In Matcha an error after a wait is not handed to pcall: pcall
--   returns true and the text only reaches Matcha's console (measured 2026-12-15), so any return
--   of the loop while DeltaCore is alive counts as a stop.
-- once: the loop ends itself on purpose and must not be started again.
DCUI.Loops = {}
function DCUI.Loop(name, fn, once)
    local rec = { n = 0, sum = 0, worst = 0, restarts = 0, t0 = 0 }
    DCUI.Loops[name] = rec
    task.spawn(function()
        loopOf[coroutine.running()] = rec
        while not DCUI.dead do
            rec.t0 = os.clock()
            local ok, err = pcall(fn)
            if once or DCUI.dead then break end
            rec.restarts = rec.restarts + 1
            DCUI.Log.event("loop " .. name .. " stopped" .. (ok and "" or ": " .. tostring(err)) .. ", starting it again")
            task.wait(1)
        end
    end)
end
-- One place for attribute reads (54 of them). Matcha's GetAttribute costs about 1 ms and never
-- returns on an instance the game has freed, so Attr reads nothing once the server has been left
-- (everything it would touch is being freed) and answers nil, as for a missing attribute.
-- Otherwise it is the plain call: errors pass through to the caller's pcall as before.
-- DCUI.AttrProf = {} (live, as _G.DCUI.AttrProf) makes it keep count, total and worst time per
-- attribute name, to see which reads a stutter belongs to; nil (the default) costs one field read.
local function Attr(inst, name)
    if DCUI.serverLeft then return nil end
    local prof = DCUI.AttrProf
    if not prof then return inst:GetAttribute(name) end
    local t = os.clock()
    local v = inst:GetAttribute(name)
    local ms = (os.clock() - t) * 1000
    local p = prof[name]
    if not p then
        p = { n = 0, ms = 0, worst = 0 }
        prof[name] = p
    end
    p.n, p.ms = p.n + 1, p.ms + ms
    if ms > p.worst then p.worst = ms end
    return v
end
DCUI.Attr = Attr
-- A wait with no time returns at once in Matcha (0.002 ms, measured; a wait of 0.001 takes
-- ~1.2 ms). Loops that only touch memory or static game data (No Spread's values, the weapon
-- near search, DCUI.Mem.walk) use Sleep(0.001) so they really share the frame. Loops over other
-- players, NPCs or the server list keep the bare Sleep() and so run as one burst
-- on purpose: a real pause there would let the game remove an instance between two reads.

-- The per-frame reads (aimbot, Target HUD, Hit Log) can't mark every frame: a file write costs
-- 0.5-0.8 ms. Three closes came within ~1.5 s of a player dropping off the list or
-- a new aimbot lock, so those two events open a 2.5 s window in which each stage of the frame
-- code appends its name to lasttrace.txt before it reads anything. After a close, the file's
-- last line is the stage that was running. Temporary: remove with the marks once the cause is found.
-- Off since 2026-12-14 (the user's choice: the appends cost smoothness for 2.5 s after every aim
-- lock, and the freezes found so far were named by laststep.txt, not by this). Set
-- DCUI.TraceLog = true, here or live as _G.DCUI.TraceLog, to bring it back.
DCUI.TraceLog = false
-- The weapon-mods pass marked itself twice a second and was 120 of 156 step-file writes in a
-- 30 s profile (2026-12-14). It only reads your own gun and was never the last line of a crash
-- log, so its marks are off; DCUI.WmLog = true (here or live) brings them back.
DCUI.WmLog = false
-- Other players' data, in one place. Every feature that reads another player's folder in
-- ReplicatedStorage.Players (Alerts, Target HUD stats, Inventory View, Server Inventory View)
-- asks here instead of keeping its own copy: a kept folder from a player's earlier stay is
-- freed memory once they rejoin, and Matcha's GetAttribute never returned on one (three freezes
-- on 2026-12-14, all in the Target HUD's own cache).
-- A record is reused only while all three hold, and is looked up again otherwise:
--   the player list is byte-for-byte the same (DCUI.PlayerSig: any join or leave changes it),
--   the player's folder is the same object (its address),
--   it was last checked under 8 s ago.
-- Without the offsets (no PlayerSig) nothing is kept; while leaving the server (PlayerSig
-- false) nothing is read at all. Inventories are never kept: looked up on every call.
DCUI.PD = { recs = {}, sig = nil, TTL = 8 }
-- the player-list signature; nil when it can't be had (no offsets, or its read failed), so a
-- problem there only costs the reuse and never the lookup itself
function DCUI.PD.listSig()
    if not DCUI.PlayerSig then return nil end
    local ok, sig = pcall(DCUI.PlayerSig)
    if not ok then return nil end
    return sig
end
-- Finding the "Players" folder cost 0.36 ms on top of the service lookup; the look-up of one
-- player inside it costs 0.05 ms. The folder is kept for 5 s on the same DataModel, the player
-- is still looked up by name every call (that is what notices a rejoiner's new folder).
function DCUI.PD.folder(name)
    local PD = DCUI.PD
    local g, now = game.Address, os.clock()
    if not PD.root or PD.rootGame ~= g or now - PD.rootAt > 5 then
        PD.root, PD.rootGame, PD.rootAt = Svc("ReplicatedStorage"):FindFirstChild("Players"), g, now
    end
    return PD.root and PD.root:FindFirstChild(name) or nil
end
function DCUI.PD.get(name)
    local PD = DCUI.PD
    local sig = PD.listSig()
    if sig == false then return nil end
    if sig ~= PD.sig then PD.recs, PD.sig = {}, sig end
    local folder = PD.folder(name)
    if not folder then PD.recs[name] = nil return nil end
    local addr = folder.Address
    local now = os.clock()
    local r = PD.recs[name]
    if r and sig and r.addr == addr and now - r.at < PD.TTL then
        r.at = now
        return r
    end
    local st = folder:FindFirstChild("Status")
    local journey = st and st:FindFirstChild("Journey")
    local uac = st and st:FindFirstChild("UAC")
    r = { name = name, addr = addr, at = now, folder = folder, status = st or nil,
        stats = journey and journey:FindFirstChild("Statistics") or nil,
        uac = uac or nil, reports = uac and uac:FindFirstChild("Reports") or nil,
        gv = st and st:FindFirstChild("GameplayVariables") or nil,
        tags = st and st:FindFirstChild("ChatTags") or nil }
    -- kept only once the stats are there (a player who just joined is looked up again)
    PD.recs[name] = (sig and r.stats) and r or nil
    return r
end
function DCUI.PD.inventory(name)
    if DCUI.PD.listSig() == false then return nil end
    local folder = DCUI.PD.folder(name)
    return folder and folder:FindFirstChild("Inventory") or nil
end
-- Where every other player is, from the server and not from their character, so it also covers
-- players out of render. Every player's ReplicatedStorage.Players.<name>.Status.UAC has a
-- LastVerifiedPos attribute (a table with x, y, z in Matcha). Checked live 2026-12-16 on 7 players
-- up to 2,659 studs away: 0 studs from the character's own position, and it changed in every
-- 1.5 s step for the ones moving, so it is read once a second while someone asks (the map, tracers).
-- out = not in the raid as a living player: GameplayVariables' Spawned is false or DeadState is
-- not "" (both read "true" and "" on 9 living players; one unspawned player read as out).
-- Each player's folders are kept between reads and found again when the player list changes (a
-- leave or a rejoin changes it); without the list signature they are found on every read.
-- The reading is a background loop with a pause after every player: all of them in one go cost
-- 3.7 ms for 8 players, inside whichever frame asked. A join or leave during a pause ends that
-- pass, since the folders kept may be gone, and the last full answer stays up for that second.
DCUI.ServerPos = { by = {}, wantAt = -10, nodes = {}, sig = nil, outSince = {} }
-- Render Players (Visuals, Map): off = only players with a character on your side are shown
DCUI.FarOn = true
-- the latest positions, [name] = { x, y, z, out, outSince, uid, far }; far = no character on your
-- side; outSince = when they were seen to die (os.clock), or -math.huge for a player who was
-- already dead or not spawned when first read. The map shows a dead player for 15 s after that.
-- Asking is what keeps them being read
function DCUI.ServerPos.get()
    DCUI.ServerPos.wantAt = os.clock()
    return DCUI.ServerPos.by
end
-- one player's entry, or nil when there is no usable position for them
function DCUI.ServerPos.one(name)
    local S = DCUI.ServerPos
    local n = S.nodes[name]
    if not n then
        local r = DCUI.PD.get(name)
        if not (r and r.uac) then return nil end
        n = { uac = r.uac, gv = r.gv }
        S.nodes[name] = n
    end
    local v = Attr(n.uac, "LastVerifiedPos")
    if type(v) ~= "table" or type(v.x) ~= "number" or type(v.y) ~= "number" or type(v.z) ~= "number"
        or v.x ~= v.x or v.y ~= v.y or v.z ~= v.z then return nil end
    -- dead or not spawned changes rarely: asked every 5 s per player, the position every time
    -- (all three every second cost about 15 ms a second with 19 players)
    local now = os.clock()
    if not n.outAt or now - n.outAt >= 5 then
        n.outAt = now
        local dead = n.gv and Attr(n.gv, "DeadState")
        local was = n.out
        n.out = (n.gv ~= nil and Attr(n.gv, "Spawned") == false) or (type(dead) == "string" and dead ~= "")
        -- kept by name, apart from the nodes: those are dropped on every join and leave, and a
        -- dead player's 15 s must not end (or start again) because someone else joined
        if not n.out then
            S.outSince[name] = nil
        elseif was == false then
            S.outSince[name] = now
        elseif S.outSince[name] == nil then
            S.outSince[name] = -math.huge
        end
    end
    return { x = v.x, y = v.y, z = v.z, out = n.out, outSince = S.outSince[name] }
end
DCUI.Loop("server positions", function()
    local S = DCUI.ServerPos
    while not DCUI.dead do
        if DCUI.Boot or os.clock() - S.wantAt > 3 then
            -- nobody has asked for 3 s: nothing is read and nothing old is left to show
            if next(S.by) then S.by = {} end
            Sleep(0.25)
        else
            local plist, sig = DCUI.PlayerList()
            local by = {}
            if sig ~= false then
                if not sig or sig ~= S.sig then
                    S.nodes, S.sig = {}, sig
                    -- forget the death times of players who left
                    local here = {}
                    for _, pl in ipairs(plist) do pcall(function() here[pl.Name] = true end) end
                    for name in pairs(S.outSince) do if not here[name] then S.outSince[name] = nil end end
                end
                local okMe, me = pcall(function() return Svc("Players").LocalPlayer.Name end)
                for _, pl in ipairs(plist) do
                    Sleep(0.001)
                    if DCUI.dead or DCUI.PD.listSig() ~= sig then by = nil break end
                    pcall(function()
                        local name = pl.Name
                        if okMe and name == me then return end
                        local e = DCUI.ServerPos.one(name)
                        if e then e.uid, e.far = pl.UserId, pl.Character == nil end
                        by[name] = e
                    end)
                end
            end
            if by then S.by = by end
            Sleep(1)
        end
    end
end)

function DCUI.Http(url)
    DCUI.Log.event("http " .. tostring(url):sub(1, 90))
    DCUI.Log.flush(true)
    local r = game:HttpGet(url)
    DCUI.Log.event("http done " .. (type(r) == "string" and #r or -1))
    return r
end

function DCUI.HudPlace(id, x, y, w, h)
    local p = DCUI.HudPos[id]
    local vp = ctx.vp
    if p then
        x, y = p.x, p.y
        if vp then x, y = clamp(x, 0, max(0, vp.X - w)), clamp(y, 0, max(0, vp.Y - h)) end
    end
    local d = DCUI.drag
    if DCUI.Open and (not d or (d.kind == "hud" and d.id == id))
        and (d or not rawHover(DCUI.X, DCUI.Y, DCUI.W, DCUI.H)) and (d or hover(x, y, w, h)) then
        local z = Z.tip - 1
        Rect(x - 2, y - 2, w + 4, 1, T.Accent, z); Rect(x - 2, y + h + 1, w + 4, 1, T.Accent, z)
        Rect(x - 2, y - 2, 1, h + 4, T.Accent, z); Rect(x + w + 1, y - 2, 1, h + 4, T.Accent, z)
        if not d and takeClick() then DCUI.drag = { kind = "hud", id = id, ox = In.x - x, oy = In.y - y } end
    end
    return x, y
end
local function refreshContext(now)
    if now >= ctx.nextCheck then
        ctx.nextCheck = now + 0.25
        local ok, job = pcall(function() return game.JobId end)
        if not ok or type(job) ~= "string" or job == "" then
            ctx.job, ctx.mouse, ctx.cam = nil, nil, nil
        elseif job ~= ctx.job or not ctx.mouse or not ctx.cam then
            ctx.job = job
            local okR, m, c = pcall(function()
                local plr = Svc("Players").LocalPlayer
                return plr and plr:GetMouse(), workspace.CurrentCamera
            end)
            ctx.mouse = okR and m or nil
            ctx.cam = okR and c or nil
        end
    end
    return ctx.mouse ~= nil
end

local function drawFeeds(now)
    local vp = ctx.vp
    if not vp then return end
    local h = 18 + EX()
    for fi, f in ipairs(DCUI.Feeds) do
        -- the feed's handle is a 200px block whose right edge the lines align to
        local live = 0
        if f.visible then for _, it in ipairs(f.items) do if now - it.t <= f.dur then live = live + 1 end end end
        local HW = 200
        local bh = max(live, 1) * (h + 4) - 4
        local fx, y = vp.X - f.margin - HW, f.y
        if f.visible then fx, y = DCUI.HudPlace("feed" .. fi, fx, y, HW, bh) end
        local right = fx + HW + f.margin
        if f.visible and live == 0 and DCUI.Open then
            Box3(fx, y, HW, h, T.Border, T.Bg, Z.note, 0.6)
            Txt(f.name .. " (drag to move)", fx + 8, y + floor((h - FS) / 2), T.Sub, Z.noteT, false, 0.6)
        end
        local i = 1
        while i <= #f.items do
            local it = f.items[i]
            local age = now - it.t
            if age > f.dur then
                table.remove(f.items, i)
            else
                if f.visible then
                    local a = min(1, age / 0.15, (f.dur - age) / 0.4)
                    local w = TW(it.text) + 18
                    local x = right - f.margin - w + (1 - a) * 20
                    Box3(x, y, w, h, T.Border, T.Bg, Z.note, a)
                    Rect(x + w - 3, y + 1, 2, h - 2, it.c or T.Accent, Z.noteC, a)
                    Txt(it.text, x + 8, y + floor((h - FS) / 2), T.Text, Z.noteT, false, a)
                    y = y + h + 4
                end
                i = i + 1
            end
        end
    end
end

local function drawNotes(now)
    local vp = ctx.vp
    if not vp then return end
    local w, h = 250, 40
    local y = vp.Y - 14
    local i = #DCUI.Notes
    while i >= 1 do
        local n = DCUI.Notes[i]
        local age = now - n.t
        if age > n.dur then
            table.remove(DCUI.Notes, i)
        else
            local a = min(1, age / 0.15, (n.dur - age) / 0.3)
            local x = vp.X - 14 - w + (1 - a) * 30
            y = y - h - 8
            local kc = (n.kind == "error" and T.Err) or (n.kind == "warning" and T.Warn) or (n.kind == "success" and T.Ok) or T.Accent
            Box3(x, y, w, h, T.Border, T.Bg, Z.note, a)
            Rect(x + 1, y + 1, 2, h - 2, kc, Z.noteC, a)
            Txt(fit(n.title, w - 16), x + 9, y + 4, T.Text, Z.noteT, false, a)
            Txt(fit(n.body, w - 16), x + 9, y + 20, T.Sub, Z.noteT, false, a)
            Rect(x + 1, y + h - 2, (w - 2) * (1 - age / n.dur), 1, kc, Z.noteC, a)
        end
        i = i - 1
    end
end

local function drawTooltip(now)
    local r = DCUI.hovRow
    if not r or not r.tip or not DCUI.Open or DCUI.drag or DCUI.overlay then return end
    if now - DCUI.hovT < 0.5 then return end
    local s = tostring(r.tip)
    local w = TW(s) + 12
    local x, y = In.x + 14, In.y + 16
    local h = 18 + EX()
    Box3(x, y, w, h, T.Accent, T.Bg, Z.tip)
    Txt(s, x + w / 2, y + floor((h - FS + 1) / 2), T.Text, Z.tipT, true)
end

---------------------------------------------------------------------------------------------
-- Per-frame logic
---------------------------------------------------------------------------------------------
local function readInput(now)
    local active = refreshContext(now) and isrbxactive()
    In.active = active
    if active then In.x, In.y = ctx.mouse.X, ctx.mouse.Y end
    local d = active and ismouse1pressed() or false
    In.click = d and not In.down
    In.down = d
    local rd = active and ismouse2pressed() or false
    In.rclick = rd and not In.rdown
    In.rdown = rd
    if d or rd then In.busyAt = os.clock() end
    -- a moving or turning camera counts as busy too: a frozen overlay shows as boxes and lines
    -- lagging behind the view, and not at all while the view is still (checked with Roblox in
    -- the background too: it may still be on screen)
    if ctx.cam then
        local okC, cf = pcall(function() return ctx.cam.CFrame end)
        if okC and cf then
            local p, lv = cf.Position, cf.LookVector
            if In.camP and ((p - In.camP).Magnitude > 0.02 or lv:Dot(In.camL) < 0.999999) then In.busyAt = os.clock() end
            In.camP, In.camL = p, lv
        end
    end
    In.used, In.rused, In.ovClick, In.block = false, false, false, false
end

-- True once both mouse buttons have been up, the camera still, and the aimbot without a lock,
-- for `secs`. Web requests wait for this: HttpGet freezes every Matcha script for 0.2-0.5 s a
-- request (20 s profile on 2026-12-14: 5 stalls, 86 ms average, 228 ms worst).
function DCUI.Idle(secs)
    local now = os.clock()
    if DCUI.Aim and DCUI.Aim.lock then In.busyAt = now end
    return now - (In.busyAt or 0) >= secs
end

local function commitFocus()
    local f = DCUI.focus
    if f then DCUI.focus = nil; f:Set(f.buf or f.value) end
end

local function handleKeys(now)
    if DCUI.capture then
        local cap = DCUI.capture
        for _, k in ipairs(KEYLIST) do
            if kpress(k.vk) then
                if k.name == "Escape" or k.name == "Backspace" then setBind(cap, "None") else setBind(cap, k.name) end
                DCUI.capture = nil
                break
            end
        end
        if In.click and DCUI.capture then DCUI.capture = nil; In.used = true end
        return
    end
    local f = DCUI.focus
    if f then
        local shift = kdown(0x10)
        for _, k in ipairs(TYPEKEYS) do
            if kpress(k[1]) and #f.buf < 40 then f.buf = f.buf .. (shift and k[3] or k[2]) end
        end
        if kdown(0x08) then
            if kpress(0x08) then f.buf = f.buf:sub(1, -2); f.bsT, f.bsL = now, now
            elseif now - (f.bsT or now) > 0.4 and now - (f.bsL or 0) > 0.035 then f.buf = f.buf:sub(1, -2); f.bsL = now end
        end
        if kpress(0x0D) then commitFocus()
        elseif kpress(0x1B) then DCUI.focus = nil end
        if In.click and DCUI.focus and not rawHover(f.bx or 0, f.by or 0, f.bw or 0, 18 + EX()) then commitFocus() end
        return
    end
    local mk = KEYS[DCUI.MenuKey]
    if mk and kpress(mk) then DCUI:Toggle() end
    for _, r in ipairs(DCUI.Binds) do
        if r.kind == "Keybind" then
            local vk = KEYS[r.value]
            if not vk then r.active = r.mode == "Always"
            elseif r.mode == "Toggle" then if kpress(vk) then r.active = not r.active end
            elseif r.mode == "Always" then r.active = true
            else r.active = kdown(vk) end
            -- a key that does something once per press (the Panic key)
            if r.onPress and vk and kpress(vk) then pcall(r.onPress) end
        elseif r.bind then
            local vk = KEYS[r.bind.key]
            if r.bind.mode == "Always" then
                if not r.value then r:Set(true) end
            elseif vk then
                if r.bind.mode == "Hold" then
                    local d = kdown(vk)
                    if d ~= r.value then r:Set(d) end
                elseif kpress(vk) then
                    r:Set(not r.value)
                end
            end
        end
    end
end

local function handleDrag()
    local d = DCUI.drag
    if not d then return end
    if not In.down then
        DCUI.drag = nil
        if d.kind == "sv" or d.kind == "hue" then fire(d.row) end
        if d.kind == "hud" then DCUI.SaveHudPos() end
        return
    end
    In.used = true
    In.block = true
    if d.kind == "move" then
        DCUI.X, DCUI.Y = In.x - d.ox, In.y - d.oy
    elseif d.kind == "resize" then
        DCUI.W = max(DCUI.MinW, In.x + d.ox - DCUI.X)
        DCUI.H = max(DCUI.MinH, In.y + d.oy - DCUI.Y)
    elseif d.kind == "slider" then
        local r = d.row
        if r.tw and r.tw > 0 then
            local v = roundStep(r, r.min + clamp((In.x - r.tx) / r.tw, 0, 1) * (r.max - r.min))
            if v ~= r.value then r:Set(v) end
        end
    elseif d.kind == "scroll" then
        d.tab.scroll[d.col] = clamp((In.y - d.oy - d.top) / max(1, d.viewH - d.th), 0, 1) * d.max
    elseif d.kind == "hud" then
        DCUI.HudPos[d.id] = { x = In.x - d.ox, y = In.y - d.oy }
    elseif d.kind == "ddscroll" then
        d.o.off = floor(clamp((In.y - d.ty - d.thh / 2) / max(1, d.th - d.thh), 0, 1) * d.max + 0.5)
    elseif d.kind == "sv" or d.kind == "hue" then
        local r = d.row
        if d.kind == "sv" then
            r.s = clamp((In.x - d.x) / d.w, 0, 1)
            r.v = 1 - clamp((In.y - d.y) / d.h, 0, 1)
        else
            r.h = clamp((In.y - d.y) / d.h, 0, 0.999)
        end
        r.value = HSV(r.h, r.s, r.v)
        local nowT = tick()
        if nowT - (r.lastFire or 0) > 0.05 then r.lastFire = nowT; fire(r) end
    end
end

local function overlayPre()
    local o = DCUI.overlay
    if not o then return end
    if o.row.drawn and o.row.drawn < DCUI.frame - 1 then DCUI.overlay = nil return end
    local ox, oy, ow, oh = overlayRect(o)
    if not ox then return end
    if rawHover(ox, oy, ow, oh) then
        In.block = true
        if In.click and not In.used then In.used = true; In.ovClick = true end
    elseif In.click and not In.used then
        In.used = true
        DCUI.overlay = nil
    end
end

local function readViewport() return ctx.cam.ViewportSize end

local function frame(now)
    if DCUI.ZoomCheck then DCUI.ZoomCheck() end
    DCUI.frame = DCUI.frame + 1
    beginFrame()
    readInput(now)
    ctx.vp = nil
    if ctx.cam then
        local ok, vp = pcall(readViewport)
        if ok then ctx.vp = vp end
    end
    -- while the bootstrapper is up it is the only thing drawn and keys are ignored; it is
    -- finished from here so closing it never depends on a background thread
    local b = DCUI.Boot
    if b and DCUI.Outdated then
        -- wrong Roblox build: only the notice is drawn, for as long as this copy is loaded
        if DCUI.BootDraw then pcall(DCUI.BootDraw, now) end
        endFrame()
        return
    end
    if b then
        if not b.ready and now - b.t0 >= 15 then b.ready, b.readyAt, b.failed = true, now, true end
        -- once "Loading features..." is on screen, fetch the Target HUD pictures (blocking, so
        -- the panel holds still while it runs); done from here, not a thread, see Matcha notes
        if b.ready and not b.featuresAt and now - b.t0 >= 1.9 then
            pcall(DCUI.PrefetchAvatars)
            b.featuresAt = tick()
        end
        local _, _, finish = DCUI.BootStage(b, now)
        if not (finish and now - b.t0 >= finish) then
            if DCUI.BootDraw then pcall(DCUI.BootDraw, now) end
            endFrame()
            return
        end
        DCUI.Boot, DCUI.BootDraw = nil, nil
        DCUI:SetOpen(true)
        DCUI:Notify("DeltaCore", "UI loaded | " .. DCUI.MenuKey .. " toggles the menu", 4, "success")
    end
    handleKeys(now)
    DCUI.hovNow = nil
    if DCUI.Open then
        handleDrag()
        overlayPre()
        drawWindow()
        local o = DCUI.overlay
        if o then
            if o.kind == "dropdown" then drawDropdown(o)
            elseif o.kind == "mode" then drawMode(o)
            else drawColor(o) end
        end
    else
        DCUI.drag = nil
    end
    if DCUI.ZoomCheck then DCUI.ZoomCheck() end
    DCUI.Log.flush()
    drawFeeds(now)
    DCUI.Log.trace("huds start")
    for _, fn in ipairs(DCUI.Huds) do
        local ok, err = pcall(fn, now)
        if not ok then warn("[DCUI] hud error: " .. tostring(err)) end
    end
    DCUI.Log.trace("huds end")
    drawNotes(now)
    if DCUI.hovNow ~= DCUI.hovRow then DCUI.hovRow, DCUI.hovT = DCUI.hovNow, now end
    drawTooltip(now)
    endFrame()
    if DCUI.ZoomCheck then DCUI.ZoomCheck() end
end

local function postInput()
    keyLast, keyNow = keyNow, keyLast
    for k in pairs(keyNow) do keyNow[k] = nil end
end

local lastErr = 0
-- Matcha fires RenderStepped far faster than the screen refreshes (over 1000/s seen),
-- so the UI updates at most 144 times a second; drawings persist between updates.
local FRAME_STEP, lastFrame = 1 / 144, 0
local conn, removed

-- Only one place ever frees the drawings: the render callback itself on its next tick (or a
-- fallback if rendering has stopped). Removing them from another script while a frame may be
-- writing to them is a suspected cause of Matcha crashing on reload.
local function removeAll()
    if removed then return end
    removed = true
    pcall(function() conn:Disconnect() end)
    for _, list in pairs(Pool) do
        for _, e in ipairs(list) do pcall(function() e.d:Remove() end) end
    end
    Pool, Used = {}, {}
end

conn = RunService.RenderStepped:Connect(function()
    if DCUI.dead then removeAll() return end
    local now = tick()
    if now - lastFrame < FRAME_STEP then return end
    lastFrame = now
    local ok, err = pcall(frame, now)
    if not ok then
        pcall(endFrame)
        local t = tick()
        if t - lastErr > 2 then
            lastErr = t
            warn("[DCUI] frame error: " .. tostring(err))
            DCUI.Log.event("frame error: " .. tostring(err))
        end
    end
    postInput()
end)

-- features that leave the game in a changed state register a function here; it runs on unload
-- before anything else, while the game objects are still where we left them
DCUI.OnUnload = {}

function DCUI:Destroy()
    if self.dead then return end
    -- unloaded by hand (not by leaving a server): the loader queued for the next server stays
    -- queued, so tell it not to load
    _G.__DCUI_NO_RELOAD = not self.serverLeft
    for _, fn in ipairs(self.OnUnload) do pcall(fn) end
    self.dead = true
    if _G.DCUI == self then _G.DCUI = nil end
    _G.__DCUI_CLEANUP = nil
    task.spawn(function()
        Sleep(0.5)
        removeAll()
    end)
end
_G.__DCUI_CLEANUP = function() DCUI:Destroy() end

-- Where the UI reloads itself from after a server hop. Set RELOAD_URL for hosted builds.
local RELOAD_FILE = "DeltaCore/DCUI.lua"
local RELOAD_URL = nil
-- Matcha's queue_on_teleport runs a script as soon as the next server starts;
-- tested on the user's own hops. The UI queues this loader each time it loads, so after leaving a
-- server nothing of DeltaCore polls the game during the swap (reading anything then could take
-- Matcha down): the next server loads the UI itself, once you, your character and the camera
-- have been there for 3 s. A hand unload stops it (_G.__DCUI_NO_RELOAD); a UI already running
-- stops it too. The watchdog's own wait-and-reload below stays as the fallback (no
-- queue_on_teleport, or everyone left but you stayed in the same server); after its 15 s sleep it
-- stands down if the queued loader has already loaded or is loading the UI.
-- (A DCUI field, not a local: the main chunk is at Luau's 200-local limit.)
function DCUI.QueueReload()
    if type(queue_on_teleport) ~= "function" then return false end
    local src = RELOAD_URL and ("game:HttpGet(%q)"):format(RELOAD_URL) or ("readfile(%q)"):format(RELOAD_FILE)
    local loader = [[
task.spawn(function()
    -- (this text runs on its own in the next server: only Roblox and Matcha names here, none
    -- of DeltaCore's. From r421/r424 to r449 it called Svc and Sleep, which do not exist there:
    -- the loader died and left __DCUI_QLOADING set, so nothing reloaded after a server hop)
    -- each load of the UI queues a loader, so several can run here: the first one wins
    if _G.__DCUI_NO_RELOAD or _G.DCUI or _G.__DCUI_QLOADING then return end
    _G.__DCUI_QLOADING = true
    local since
    while true do
        local ok, ready = pcall(function()
            local p = game:GetService("Players").LocalPlayer
            return game.JobId ~= "" and p ~= nil and p.Character ~= nil and workspace.CurrentCamera ~= nil
        end)
        if ok and ready then
            since = since or tick()
            if tick() - since >= 3 then break end
        else
            since = nil
        end
        task.wait(0.5)
    end
    if _G.DCUI then _G.__DCUI_QLOADING = nil return end
    local okL, err = pcall(function() loadstring(]] .. src .. [[)() end)
    _G.__DCUI_QLOADING = nil
    if not okL then warn("[DCUI] reload failed: " .. tostring(err)) return end
    -- Matcha ends threads started by a thread once that thread ends; the UI's loops were started
    -- here, so stay asleep while a DeltaCore UI is running
    while _G.DCUI or _G.__DCUI_RELOADING or _G.__DCUI_QLOADING do task.wait(1) end
end)
]]
    return pcall(queue_on_teleport, loader)
end
_G.__DCUI_NO_RELOAD = nil
-- a loader of r424-r449 that died mid-wait left this set for the rest of the Roblox session;
-- a loader still waiting sees _G.DCUI when it wakes and stands down
_G.__DCUI_QLOADING = nil
DCUI.reloadQueued = DCUI.QueueReload()

local function reloadSource()
    if RELOAD_URL then return DCUI.Http(RELOAD_URL) end
    return readfile(RELOAD_FILE)
end

-- Server-change watchdog, on its own thread so it keeps running after the UI unloads.
-- Phase 1: unload at the first sign the current server is going away (JobId changes or
-- can't be read, or the LocalPlayer object is replaced), so nothing draws or reads instances
-- while Roblox swaps the DataModel. Phase 2: once the next server has had a player, character
-- and camera for 3 seconds, load the UI again. A manual unload or a re-inject ends the loop.
do
    local function session()
        local plr = Svc("Players").LocalPlayer
        return game.JobId, plr and plr.Address
    end
    local okS, startJob, startPlr = pcall(session)
    if okS and type(startJob) == "string" and startJob ~= "" and startPlr then
        local token = {}
        _G.__DCUI_WATCH = token
        task.spawn(function()
            -- Leaving shows first as every other player vanishing (seen twice: the player list hit
            -- 0, then 0.2 s later the GUI started being torn down, then Roblox crashed). That's
            -- the moment to unload with full clean-up (visor frames back in their folder, server
            -- info text length back, world values back) while the old server still exists;
            -- waiting for the JobId to change is too late. So a drop from 3+ players to just you
            -- unloads early; the reload then waits for a different server (or 20 s, in case
            -- everyone simply left).
            local leaving, early, leftAt, prevCount = false, false, 0, nil
            local hist = {} -- player counts over the last 5 s, one a second
            while not DCUI.dead do
                local ok, job, plr = pcall(session)
                -- from memory when the offsets are in (two reads instead of GetPlayers 20 times a
                -- second); a torn-down Players service reads as -1, which also counts as leaving
                local okC, count = pcall(function()
                    local _, n = (DCUI.PlayerSig or function() end)()
                    if n then return n end
                    return #Svc("Players"):GetPlayers()
                end)
                if okC and prevCount and prevCount >= 3 and count <= 1 then -- (-1: torn down)
                    -- by now the character and GUI are usually already gone (3 hops out of 3), so
                    -- restoring anything would only be more reads into a server being torn down
                    leaving, early, leftAt = true, true, tick()
                    DCUI.serverLeft = true
                    DCUI.Log.event("players gone, unloading early")
                    DCUI.Log.flush(true)
                    DCUI:Destroy()
                    DCUI.Log.event("unloaded")
                    DCUI.Log.flush(true)
                    break
                end
                if okC then prevCount = count; DCUI.PlayerCount = count end
                -- A server shutting down (after a game update) empties in steps: 15 players to 6
                -- in 3 s, never down to just you, then Roblox and Matcha closed with
                -- DeltaCore still running. So half of a server of 8+ leaving within 5 s also
                -- unloads, with the full clean-up since the server is still intact; if it was
                -- only people leaving, the reload below brings DeltaCore back after 20 s.
                if okC and count >= 2 then
                    local t = tick()
                    if #hist == 0 or t - hist[#hist].t >= 1 then
                        hist[#hist + 1] = { t = t, n = count }
                        if #hist > 5 then table.remove(hist, 1) end
                    end
                    local peak = 0
                    for _, h in ipairs(hist) do if h.n > peak then peak = h.n end end
                    if peak >= 8 and count * 2 <= peak then
                        leaving, early, leftAt = true, true, t
                        DCUI.Log.event("half the server left (" .. peak .. " to " .. count .. "), unloading early")
                        DCUI.Log.flush(true)
                        DCUI:Destroy()
                        DCUI.Log.event("unloaded")
                        DCUI.Log.flush(true)
                        break
                    end
                end
                if not ok or job ~= startJob or plr ~= startPlr then
                    leaving = true
                    DCUI.serverLeft = true
                    DCUI.Log.event("server left")
                    DCUI.Log.flush(true)
                    DCUI:Destroy()
                    DCUI.Log.event("unloaded")
                    DCUI.Log.flush(true)
                    break
                end
                -- the frame stops during loading screens, so the crash log is also saved from here
                DCUI.Log.flush()
                Sleep(0.05)
            end
            if not leaving then return end

            _G.__DCUI_RELOADING = true
            -- Any read of the game during the swap can take Matcha down, even game.JobId: with
            -- DeltaCore unloaded by hand (watchdog stopped) hops never crashed, and the crash with
            -- only this loop running came between two JobId reads. So read nothing at all for 15 s
            -- (the swap and loading screen), then check the server id once a second.
            DCUI.Log.event("sleeping through the swap")
            DCUI.Log.flush(true)
            local slept = tick()
            while _G.__DCUI_WATCH == token and tick() - slept < 15 do Sleep(0.5) end
            DCUI.Log.event("awake")
            DCUI.Log.flush(true)
            -- the next server loaded (or is loading) the UI itself through queue_on_teleport
            if _G.DCUI or _G.__DCUI_QLOADING then
                DCUI.Log.event("queued loader took over; watchdog done")
                DCUI.Log.flush(true)
                _G.__DCUI_WATCH, _G.__DCUI_RELOADING = nil, nil
                return
            end
            local readySince
            while _G.__DCUI_WATCH == token do
                -- until a new server id shows (or 20 s pass after an early unload, in case everyone
                -- simply left), read nothing but the server id
                local okJ, jobNow = pcall(function() return game.JobId end)
                local swapped = okJ and type(jobNow) == "string" and jobNow ~= ""
                    and (jobNow ~= startJob or (early and tick() - leftAt >= 20))
                local ok, ready = pcall(function()
                    if not swapped then return false end
                    local p = Svc("Players").LocalPlayer
                    return p ~= nil and p.Character ~= nil and workspace.CurrentCamera ~= nil
                end)
                DCUI.Log.flush()
                if ok and ready then
                    if not readySince then DCUI.Log.event("new server ready") end
                    readySince = readySince or tick()
                    if tick() - readySince >= 3 then
                        DCUI.Log.event("reloading")
                        DCUI.Log.flush(true)
                        _G.__DCUI_WATCH = nil
                        local okL, err = pcall(function() loadstring(reloadSource())() end)
                        _G.__DCUI_RELOADING = nil
                        if not okL then warn("[DCUI] reload failed: " .. tostring(err)) return end
                        -- Matcha kills every thread a thread started once that thread ends, if it
                        -- has waited before. The reloaded UI's loops were started here, so this
                        -- thread sleeps for as long as a DeltaCore UI is running or reloading.
                        while _G.DCUI or _G.__DCUI_RELOADING do Sleep(1) end
                        return
                    end
                else
                    readySince = nil
                end
                Sleep(readySince and 0.25 or 1)
            end
            _G.__DCUI_RELOADING = nil
        end)
    end
end

---------------------------------------------------------------------------------------------
-- Theme customisation
---------------------------------------------------------------------------------------------
local DEFAULT_T = {}
for k, v in pairs(T) do DEFAULT_T[k] = v end

local PRESETS = {
    Sierra = {},
    Midnight = { Accent = RGB(90, 120, 255), Frame = RGB(26, 28, 40), Bg = RGB(16, 17, 26), Panel = RGB(21, 23, 34),
                 Border = RGB(44, 48, 68), Row = RGB(30, 33, 48), Tab = RGB(25, 27, 40), Hover = RGB(40, 44, 64),
                 Text = RGB(225, 228, 240), Sub = RGB(170, 175, 195), Dim = RGB(100, 105, 125) },
    Crimson = { Accent = RGB(200, 55, 70), Frame = RGB(36, 30, 30), Bg = RGB(22, 18, 18), Panel = RGB(28, 23, 23),
                Border = RGB(56, 44, 44), Row = RGB(38, 31, 31), Tab = RGB(33, 27, 27), Hover = RGB(52, 40, 40) },
    Emerald = { Accent = RGB(60, 180, 120), Frame = RGB(30, 36, 33), Bg = RGB(18, 23, 20), Panel = RGB(23, 29, 26),
                Border = RGB(44, 56, 50), Row = RGB(31, 39, 35), Tab = RGB(27, 34, 30), Hover = RGB(40, 52, 46) },
    Amethyst = { Accent = RGB(150, 95, 230), Frame = RGB(33, 30, 40), Bg = RGB(20, 18, 26), Panel = RGB(26, 23, 33),
                 Border = RGB(50, 46, 62), Row = RGB(35, 31, 44), Tab = RGB(30, 27, 38), Hover = RGB(46, 41, 58) },
    Mono = { Accent = RGB(210, 210, 210), Frame = RGB(32, 32, 32), Bg = RGB(14, 14, 14), Panel = RGB(20, 20, 20),
             Border = RGB(48, 48, 48), Row = RGB(30, 30, 30), Tab = RGB(26, 26, 26), Hover = RGB(44, 44, 44) },
}
local PRESET_ORDER = { "Sierra", "Midnight", "Crimson", "Emerald", "Amethyst", "Mono" }

local FONT_IDS = { UI = 0, System = 1, SystemBold = 2, Minecraft = 4, Monospace = 5, Pixel = 7, Fortnite = 8 }
local FONT_ORDER = { "UI", "ProximaSoftBold", "SystemBold", "Monospace", "Pixel", "Minecraft", "Fortnite" }

-- colour pickers that mirror T, kept in sync when a preset is applied
local themeRows = {}

function DCUI:ApplyTheme(name)
    local p = PRESETS[name]
    if not p then return false end
    for k, v in pairs(DEFAULT_T) do T[k] = v end
    for k, v in pairs(p) do T[k] = v end
    for key, row in pairs(themeRows) do row:Set(T[key], true) end
    return true
end

function DCUI:SetColor(key, c)
    c = toColor(c)
    if c and T[key] ~= nil then T[key] = c end
end

function DCUI:SetFont(name)
    local id = FONTS[name] or FONT_IDS[name]
    if id then setFontRaw(id, nil) end
end

function DCUI:SetFontSize(n) setFontRaw(nil, clamp(floor(tonumber(n) or 13), 10, 13)) end
function DCUI:SetOpacity(a) OPACITY = clamp(tonumber(a) or 1, 0.2, 1) end
function DCUI:SetTextOutline(b) TEXT_OUTLINE = b and true or false end

---------------------------------------------------------------------------------------------
-- Built-in Settings tab
---------------------------------------------------------------------------------------------
function Win:AddSettingsTab()
    local tab = self:Tab("Settings")

    local ui = tab:Section("Interface", "Left")
    -- A menu with no key could never be opened again, so clearing this bind (Clear, Escape or
    -- Backspace) puts the current key back on the button instead of showing "-" over a key that
    -- still worked.
    DCUI.menuKeyRow = ui:Keybind("Menu Key", DCUI.MenuKey, function(k)
        if k ~= "None" then
            DCUI.MenuKey = k
        elseif DCUI.menuKeyRow then
            DCUI.menuKeyRow:Set(DCUI.MenuKey, true)
        end
    end, "Opens and closes this menu", "Toggle")
    -- Server Browser: a panel beside the main window (right, or left if there's no room), shown
    -- while the menu is open. It lists the game's own server list (ReplicatedStorage.Servers: one
    -- folder per server, attributes JobId / PlaceId / MapId / MapName / ServerName / PlayerCount /
    -- MaxPlayers / ServerLocation / UpTime / MatchmakingType / Premium / Veteran) and joins
    -- through the game's own Remotes.Teleport, called with the same table the game's menu sends
    -- (MenuGui.Scripts.ServerList: ServerName, MapId, PlaceId, JobId). Like the menu it lists only
    -- servers with your matchmaking type and skips NotDisplay / Rebooting ones. The list is read
    -- in the background (one server a frame) when the panel opens, then every 30 s while it's
    -- open (or on Refresh); nothing is read while the menu is closed.
    ui:Toggle("Server Browser", true, function(v) DCUI.ServerBrowserOn = v end, "Shows the server list next to the menu")
    -- Matcha's Hybrid Mode (needed to call the game's remotes), asked at most once a second; shared
    -- by this label and the panel's Join button, and only asked while one of them is drawn
    DCUI.hybrid, DCUI.hybridAt = true, -99
    function DCUI.HybridOn()
        local now = os.clock()
        if now - DCUI.hybridAt >= 1 then
            DCUI.hybridAt = now
            local ok, v = pcall(function() return type(ishybridenabled) ~= "function" or ishybridenabled() end)
            DCUI.hybrid = not ok or v ~= false
        end
        return DCUI.hybrid
    end
    ui:Label(function()
        if not DCUI.InLobby then return "Server Browser works in the lobby only", T.Dim end
        if DCUI.HybridOn() then return "Hybrid Mode: on", T.Ok end
        return "Hybrid Mode: off, joining disabled", T.Err
    end)
    DCUI.ServerBrowserOn = true
    -- the server list and the Teleport remote only work in the lobby place (both lobby ids)
    local okP, place = pcall(function() return game.PlaceId end)
    DCUI.InLobby = okP and (place == 119877268660093 or place == 7336302630)
    -- remember the game server for the lobby's Rejoin button (written once, at load)
    if okP and not DCUI.InLobby then
        pcall(function() writefile("DeltaCore/lastserver.txt", game.JobId) end)
    end
    ;(function()
        local SB = { list = {}, at = -99, busy = false, page = 0, sel = nil, map = 1, high = true, status = nil, job = nil }
        local MAPS = { "All", "Estonian Border", "City-13", "Metro Tunnels PVE", "Metro Tunnels PVP", "Gun Game" }
        local ROWS = 14
        local C_PREMIUM, C_VETERAN = RGB(255, 200, 60), RGB(190, 130, 255)

        -- GetAttribute costs ~1.2 ms here (measured: 140 reads 163 ms), so reading 14 attributes for
        -- 10 servers a frame meant 160 ms frames. What can't change for a running server (map,
        -- name, place, region, size, matchmaking, Premium/Veteran) is read once per server and
        -- kept; a refresh re-reads only PlayerCount, UpTime, NotDisplay and Rebooting, one server
        -- per frame (~5 ms), and a new server's fixed details over two frames.
        local fixed = {} -- [folder name] = fixed details, or false if not listable for you
        local function readFixed(k, mine)
            local job = Attr(k, "JobId")
            if type(job) ~= "string" or job == "" then return false end
            local mm = Attr(k, "MatchmakingType")
            if not (mm == mine or (mine == 1 and mm == nil)) then return false end
            local title = Attr(k, "ServerName")
            local f = {
                -- player-made servers have their own name; official ones just the job id
                title = (type(title) == "string" and title ~= job) and title or nil,
                job = job, place = Attr(k, "PlaceId"), mapId = Attr(k, "MapId"),
                map = Attr(k, "MapName") or "?",
            }
            Sleep()
            f.premium = Attr(k, "Premium") == true
            f.veteran = Attr(k, "Veteran") == true
            f.max = tonumber(Attr(k, "MaxPlayers")) or 0
            f.region = Attr(k, "ServerLocation") or "?"
            return f
        end

        local function refresh()
            if SB.busy then return end
            SB.busy = true
            task.spawn(function()
                local list, seen = {}, {}
                pcall(function()
                    local RS = Svc("ReplicatedStorage")
                    SB.job = game.JobId
                    local mine = Attr(RS.ServerStatus, "MatchmakingType")
                    for _, k in ipairs(RS.Servers:GetChildren()) do
                        local okE, e = pcall(function()
                            local name = k.Name
                            seen[name] = true
                            local f = fixed[name]
                            if f == nil then f = readFixed(k, mine); fixed[name] = f end
                            if not f then return nil end
                            -- the game's menu hides these too
                            if Attr(k, "NotDisplay") or Attr(k, "Rebooting") then return nil end
                            return setmetatable({
                                name = name,
                                players = tonumber(Attr(k, "PlayerCount")) or 0,
                                up = Attr(k, "UpTime") or "?",
                            }, { __index = f })
                        end)
                        if okE and e then list[#list + 1] = e end
                        Sleep()
                    end
                end)
                for name in pairs(fixed) do if not seen[name] then fixed[name] = nil end end
                SB.list, SB.at, SB.busy = list, os.clock(), false
                DCUI.Log.event("server list " .. #list)
            end)
        end

        -- filtered and sorted list, rebuilt only when the list, map filter or sort changes
        local shownKey, shownList = nil, {}
        local function shown()
            local key = tostring(SB.list) .. SB.map .. tostring(SB.high)
            if key == shownKey then return shownList end
            local out, want = {}, MAPS[SB.map]
            for _, e in ipairs(SB.list) do
                if want == "All" or e.map == want then out[#out + 1] = e end
            end
            table.sort(out, function(a, b)
                if a.players ~= b.players then
                    if SB.high then return a.players > b.players end
                    return a.players < b.players
                end
                return a.job < b.job
            end)
            shownKey, shownList = key, out
            return out
        end

        local function join(e)
            SB.status = "Joining " .. e.map .. "..."
            task.spawn(function()
                local ok, res = pcall(function()
                    return Svc("ReplicatedStorage").Remotes.Teleport:InvokeServer({
                        ServerName = e.name, MapId = e.mapId, PlaceId = e.place, JobId = e.job,
                    })
                end)
                SB.status = (ok and res == true) and "Teleporting..." or ("Join failed" .. (ok and "" or ": " .. tostring(res)))
            end)
        end

        -- a clickable text button; returns true when clicked
        local function button(label, x, y, w, h)
            local hv = hover(x, y, w, h)
            Box3(x, y, w, h, T.Border, hv and T.Hover or T.Row, Z.row)
            Txt(label, x + w / 2, y + floor((h - FS) / 2), T.Text, Z.txt, true)
            return hv and takeClick()
        end

        DCUI:AddHud(function(now)
            if not (DCUI.Open and DCUI.ServerBrowserOn and DCUI.InLobby) or DCUI.Boot then return end
            if not SB.busy and now - SB.at > 30 then refresh() end
            local W, rowH = 330, FS + 7
            local x, y = DCUI.X + DCUI.W + 8, DCUI.Y
            -- no room on the right (menu near the screen edge): put it on the left instead
            local vp = ctx.vp
            if vp and x + W > vp.X then x = DCUI.X - W - 8 end
            local h = 30 + 26 + ROWS * rowH + 58
            DCUI.SidePanel = { x = x, w = W, bottom = y + h } -- the Quest Tracker panel sits under it
            Box3(x, y, W, h, T.Border, T.Bg, Z.win)
            Rect(x, y, W, 2, T.Accent, Z.panel)
            -- Join and Rejoin use the game's teleport request, which Matcha only sends with Hybrid Mode on
            local title = "Server Browser (Hybrid Needed)"
            Txt(title, x + 8, y + 8, T.Text, Z.txt)
            -- Rejoin: the last game server you were in, when it's still listed
            if SB.lastJob == nil then
                local okL, j = pcall(readfile, "DeltaCore/lastserver.txt")
                SB.lastJob = okL and j or false
            end
            local headEnd = x + 8 + TW(title)
            if SB.lastJob and DCUI.HybridOn() then
                -- looked up once per list refresh, not every frame
                if SB.lastAt ~= SB.at then
                    SB.lastAt, SB.last = SB.at, nil
                    for _, e in ipairs(SB.list) do if e.job == SB.lastJob then SB.last = e break end end
                end
                local last = SB.last
                if last then
                    local bw = TW("Rejoin") + 14
                    if button("Rejoin", x + 16 + TW(title), y + 5, bw, FS + 6) then join(last) end
                    headEnd = x + 16 + TW(title) + bw
                end
            end
            local list = shown()
            local count = (SB.busy and "loading... " or "") .. #list .. " servers"
            -- the server count only where it fits beside the title (and Rejoin)
            if x + W - 8 - TW(count) > headEnd + 6 then Txt(count, x + W - 8 - TW(count), y + 8, T.Sub, Z.txt) end

            -- filters
            local fy = y + 28
            -- widths follow the font size, so the labels fit at 13 px too; the map button takes the rest
            local rw, pw = TW("Refresh") + 14, TW("Players: High") + 14
            local mw = W - 16 - rw - pw - 12
            if button(fit("Map: " .. MAPS[SB.map], mw - 8), x + 8, fy, mw, 20) then SB.map = SB.map % #MAPS + 1; SB.page = 0 end
            if button(SB.high and "Players: High" or "Players: Low", x + 14 + mw, fy, pw, 20) then SB.high = not SB.high; SB.page = 0 end
            if button("Refresh", x + W - 8 - rw, fy, rw, 20) then refresh() end

            -- rows
            local pages = math.max(1, math.ceil(#list / ROWS))
            SB.page = clamp(SB.page, 0, pages - 1)
            local ry = fy + 26
            for i = 1, ROWS do
                local e = list[SB.page * ROWS + i]
                if not e then break end
                local yy = ry + (i - 1) * rowH
                local here = e.job == SB.job
                local sel = SB.sel and SB.sel.job == e.job
                local hv = hover(x + 4, yy, W - 8, rowH)
                if sel then Rect(x + 4, yy, W - 8, rowH, T.Accent, Z.row, 0.35)
                elseif hv then Rect(x + 4, yy, W - 8, rowH, T.Hover, Z.row) end
                local col = here and T.Accent or T.Text
                -- Premium / Veteran servers get a coloured tag in front of the name
                local tx = x + 10
                if e.premium then Txt("P", tx, yy + 3, C_PREMIUM, Z.txt); tx = tx + TW("P") + 4 end
                if e.veteran then Txt("V", tx, yy + 3, C_VETERAN, Z.txt); tx = tx + TW("V") + 4 end
                Txt(fit(e.title or e.map, 120 - (tx - x - 10)), tx, yy + 3, col, Z.txt)
                Txt(e.players .. "/" .. e.max, x + 136, yy + 3, col, Z.txt)
                Txt(e.region, x + 190, yy + 3, T.Sub, Z.txt)
                Txt(fit(tostring(e.up), 80), x + 236, yy + 3, T.Sub, Z.txt)
                if hv and takeClick() then SB.sel = e; SB.status = nil end
            end

            -- pages + join
            local by = ry + ROWS * rowH + 6
            -- "-" / "+" rather than "<" / ">": the Fortnite font has no < > glyphs
            if button("-", x + 8, by, 24, 20) then SB.page = math.max(0, SB.page - 1) end
            Txt((SB.page + 1) .. "/" .. pages, x + 52, by + 3, T.Sub, Z.txt, true)
            if button("+", x + 72, by, 24, 20) then SB.page = math.min(pages - 1, SB.page + 1) end
            local e = SB.sel
            if not DCUI.HybridOn() then
                Txt(fit("Turn on Matcha's Hybrid Mode to join", W - 112), x + 104, by + 3, T.Dim, Z.txt)
            elseif e and e.job ~= SB.job then
                if button("Join " .. fit(e.title or e.map, 120) .. " (" .. e.players .. "/" .. e.max .. ")", x + 104, by, W - 112, 20) then join(e) end
            else
                Txt(e and "You're in this server" or "Pick a server", x + 104, by + 3, T.Dim, Z.txt)
            end
            if SB.status then Txt(fit(SB.status, W - 160), x + 8, by + 26, T.Sub, Z.txt) end
            -- legend, bottom right
            local lx = x + W - 8 - TW("P Premium   V Veteran")
            Txt("P", lx, by + 26, C_PREMIUM, Z.txt)
            Txt("Premium", lx + TW("P "), by + 26, T.Dim, Z.txt)
            Txt("V", lx + TW("P Premium   "), by + 26, C_VETERAN, Z.txt)
            Txt("Veteran", lx + TW("P Premium   V "), by + 26, T.Dim, Z.txt)
        end)
    end)()
    ui:Button("Reset HUD Positions", function()
        DCUI.HudPos = {}
        DCUI.SaveHudPos()
    end, "Puts every moved HUD panel back where it started")
    ui:Button("Unload UI", function() DCUI:Destroy() end, "Removes every drawing and stops the render loop")

    local theme, colors = tab:MultiSection({ "Theme", "Colors" }, "Right")
    local preset = theme:Dropdown("Preset", { "Sierra" }, PRESET_ORDER, false, function(v)
        if v[1] then DCUI:ApplyTheme(v[1]) end
    end, "Overwrites every colour below")
    preset.loadFirst = true
    theme:Dropdown("Font", { "UI" }, FONT_ORDER, false, function(v) if v[1] then DCUI:SetFont(v[1]) end end)
    theme:Slider("Font Size", FS, 1, 11, 13, "px", function(v) DCUI:SetFontSize(v) end)
    theme:Slider("Menu Opacity", 100, 5, 30, 100, "%", function(v) DCUI:SetOpacity(v / 100) end)
    theme:Toggle("Text Outline", true, function(v) DCUI:SetTextOutline(v) end)
    theme:Button("Reset Theme", function()
        DCUI:ApplyTheme("Sierra")
        preset:Set({ "Sierra" }, true)
        DCUI:SetValue("Settings.Theme.Font", { "UI" })
        DCUI:SetValue("Settings.Theme.Font Size", 13)
        DCUI:SetValue("Settings.Theme.Menu Opacity", 100)
        DCUI:SetValue("Settings.Theme.Text Outline", true)
    end)

    for _, c in ipairs({
        { "Accent", "Accent" }, { "Background", "Bg" }, { "Frame", "Frame" }, { "Sections", "Panel" },
        { "Borders", "Border" }, { "Controls", "Row" }, { "Text", "Text" }, { "Sub Text", "Sub" },
    }) do
        local key = c[2]
        themeRows[key] = colors:Colorpicker(c[1], T[key], function(col) DCUI:SetColor(key, col) end)
    end

    local cfg = tab:Section("Config", "Right")
    local nameBox = cfg:Textbox("Config Name", "default", function() end, "Name used by Save / Load / Delete")
    nameBox.noSave = true
    local list = cfg:Dropdown("Saved Configs", {}, DCUI:ListConfigs(), false, function(sel)
        if sel[1] then nameBox:Set(sel[1], true) end
    end, "Pick one to fill the name box")
    list.noSave = true
    local function refresh() list:UpdateChoices(DCUI:ListConfigs()) end
    cfg:Button("Save", function() DCUI:SaveConfig(nameBox.value); refresh() end)
    cfg:Button("Load", function() DCUI:LoadConfig(nameBox.value) end)
    cfg:Button("Delete", function() DCUI:DeleteConfig(nameBox.value); refresh() end)
    cfg:Button("Refresh List", refresh)
    cfg:Divider("auto load")
    cfg:Button("Set Auto Load", function() DCUI:SetAutoLoad(nameBox.value) end, "Loads this config on inject")
    cfg:Button("Clear Auto Load", function() DCUI:SetAutoLoad("") end)
    cfg:Label(function() return "current: " .. (DCUI:GetAutoLoad() or "none") end)
    return tab
end

---------------------------------------------------------------------------------------------
-- DeltaCore V5 layout (a control without a callback does nothing yet).
-- Each tab's rows sit in their own do-block: Luau allows only 200 locals per function.
---------------------------------------------------------------------------------------------
local win = DCUI:CreateWindow({ title = "DeltaCore", subtitle = "V5" })

-- Bootstrapper: the menu stays closed behind a loading panel until the World offsets have
-- loaded (or failed), so every override is ready the moment the menu opens.
DCUI:SetOpen(false)
DCUI.Boot = { t0 = tick(), ready = false }

-- stages: Loading... -> Checking Roblox Version... -> Fetching offsets... -> Loading features...
-- -> Ready, about 3.3 s in total. The bar fills a fifth per stage. The version is checked when the
-- script starts (before any feature is built); on a build with no offsets the screen stops on that
-- stage with the reason and nothing else loads.
function DCUI.BootStage(b, now)
    local e = now - b.t0
    if e < 0.45 then return "Loading...", 0.2 * e / 0.45 end
    if DCUI.Outdated then return DCUI.OutdatedMsg[1], 0.4 end
    local starts = { 0.45, 1.05 }
    starts[3] = b.ready and math.max(1.8, b.readyAt - b.t0) or math.huge
    -- "Loading features..." also waits for the picture prefetch (featuresAt)
    starts[4] = math.max(starts[3] + 0.75, b.featuresAt and (b.featuresAt - b.t0) or math.huge)
    local names = { "Checking Roblox Version...", "Fetching offsets...", "Loading features...",
        b.failed and "Ready (World overrides unavailable)" or "Ready" }
    local k = 1
    while starts[k + 1] and e >= starts[k + 1] do k = k + 1 end
    return names[k], 0.2 * k + 0.2 * math.min(1, (e - starts[k]) / 0.3), starts[4] + 0.75
end

-- The DeltaCore logo for the loading screen (transparent PNG, 435x240), built into the script as
-- base64 so nobody needs a separate file and nothing is downloaded; decoded once on load.
local BOOT_LOGO = (function()
    local B64 = "iVBORw0KGgoAAAANSUhEUgAAAbMAAADwCAYAAACKVorxAAAWfmNhQlgAABZ+anVtYgAAAB5qdW1kYzJwYQARABCAAACqADibcQNjMnBhAAAAFlhqdW1iAAAAR2p1bWRjMm1hABEAEIAAAKoAOJtxA3VybjpjMnBhOmMzNzhmNDEzLWNhOWEtNGM1ZC05NWY3LTY0M2QxMDdhN2M3NwAAAAOTanVtYgAAAClqdW1kYzJhcwARABCAAACqADibcQNjMnBhLmFzc2VydGlvbnMAAAAAuGp1bWIAAABEanVtZGNib3IAEQAQgAAAqgA4m3ETYzJwYS5pbmdyZWRpZW50LnYzAAAAABhjMnNomxoeffrGTVs09VSnh/vJCgAAAGxjYm9yo2lkYzpmb3JtYXRpaW1hZ2UvcG5namluc3RhbmNlSUR4LHhtcDppaWQ6OTg4Y2U1NDMtODc5MS00NjkzLTlhYmQtYTE0MTA4YjRjMzE3bHJlbGF0aW9uc2hpcGhwYXJlbnRPZgAAAeJqdW1iAAAAQWp1bWRjYm9yABEAEIAAAKoAOJtxE2MycGEuYWN0aW9ucy52MgAAAAAYYzJzaALN63FwuL2LkdnlY+g2Lq8AAAGZY2JvcqJnYWN0aW9uc4KiZmFjdGlvbmtjMnBhLm9wZW5lZGpwYXJhbWV0ZXJzoWtpbmdyZWRpZW50c4GiY3VybHgtc2VsZiNqdW1iZj1jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzZGhhc2hYIApuQNRN5Ci6/caLSPKsGORw+oee9eapQk4C3SnjTdacpGZhY3Rpb254HWNvbS5hbnRocm9waWMuY2xhdWRlLnByb3ZpZGVkanBhcmFtZXRlcnOheB9jb20uYW50aHJvcGljLm9yaWdpbi1jb25maWRlbmNlZ3Vua25vd25rZGVzY3JpcHRpb254ZkNsYXVkZSBwcm92aWRlZCB0aGlzIGZpbGUgYXQgdGhlIHJlcXVlc3Qgb2YgYSB1c2VyIGFuZCBtYXkgaGF2ZSBjcmVhdGVkIG9yIG1vZGlmaWVkIHRoZSBmaWxlIGNvbnRlbnRzLm1zb2Z0d2FyZUFnZW50oWRuYW1lZkNsYXVkZXJhbGxBY3Rpb25zSW5jbHVkZWT1AAAAyGp1bWIAAABAanVtZGNib3IAEQAQgAAAqgA4m3ETYzJwYS5oYXNoLmRhdGEAAAAAGGMyc2gxMWky4mGz+VUA0LeFlNRTAAAAgGNib3KlY2FsZ2ZzaGEyNTZjcGFkTQAAAAAAAAAAAAAAAABkaGFzaFggsQ3L8rRIITBT5gkq3Wi78CYOQCOWqD5HyPNB+RPyLe9kbmFtZW5qdW1iZiBtYW5pZmVzdGpleGNsdXNpb25zgaJlc3RhcnQYIWZsZW5ndGgZFooAAAI+anVtYgAAACdqdW1kYzJjbAARABCAAACqADibcQNjMnBhLmNsYWltLnYyAAAAAg9jYm9ypWNhbGdmc2hhMjU2aXNpZ25hdHVyZXhNc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTpjMzc4ZjQxMy1jYTlhLTRjNWQtOTVmNy02NDNkMTA3YTdjNzcvYzJwYS5zaWduYXR1cmVqaW5zdGFuY2VJRHgseG1wOmlpZDo1NTBmYTZjYy1jOWRiLTQxNTAtODZmMS0wMjA0YzBkMmYzODhyY3JlYXRlZF9hc3NlcnRpb25zg6JjdXJseC1zZWxmI2p1bWJmPWMycGEuYXNzZXJ0aW9ucy9jMnBhLmluZ3JlZGllbnQudjNkaGFzaFggCm5A1E3kKLr9xotI8qwY5HD6h5715qlCTgLdKeNN1pyiY3VybHgqc2VsZiNqdW1iZj1jMnBhLmFzc2VydGlvbnMvYzJwYS5hY3Rpb25zLnYyZGhhc2hYIGWEC+kniVKU1IXXfCf5P4U0WyTyoCu5nFGHtkTNG8csomN1cmx4KXNlbGYjanVtYmY9YzJwYS5hc3NlcnRpb25zL2MycGEuaGFzaC5kYXRhZGhhc2hYIO2rPHODITfoyZkliQ8hYFox+q2i2RSns1bLkisiV4iidGNsYWltX2dlbmVyYXRvcl9pbmZvo2RuYW1lb0FudGhyb3BpYyBGaWxlc2d2ZXJzaW9uZTEuMC4wa3NwZWNWZXJzaW9uZTIuNC4wAAAQOGp1bWIAAAAoanVtZGMyY3MAEQAQgAAAqgA4m3EDYzJwYS5zaWduYXR1cmUAAAAQCGNib3LShFkCEqIBJhghWQIKMIICBjCCAY2gAwIBAgIUQOWgCu7COdC+uIP6BkIFPWdVEwAwCgYIKoZIzj0EAwMwSTEXMBUGA1UEChMOQW50aHJvcGljLCBQQkMxLjAsBgNVBAMTJUFudGhyb3BpYyBDb250ZW50IENyZWRlbnRpYWxzIFJvb3QgQ0EwHhcNMjYwODA3MTg0MzU2WhcNMjgwODA2MTk0MzU2WjBEMRcwFQYDVQQKEw5BbnRocm9waWMsIFBCQzEpMCcGA1UEAxMgQW50aHJvcGljIENsYXVkZSBDb250ZW50IFNpZ25pbmcwWTATBgcqhkjOPQIBBggqhkjOPQMBBwNCAASYegpry1AYBRTVNL1CpTlbROnY3dey+UrsF9C3phYrATN3ZHf93Mo8RQN0KOUuOn19P4oWNFWe5n2/She9N7eTo1gwVjAOBgNVHQ8BAf8EBAMCB4AwFQYDVR0lBA4wDAYKKwYBBAGD6F4CATAMBgNVHRMBAf8EAjAAMB8GA1UdIwQYMBaAFM5R4gSBTmRbI/jjxM+aPpzB11zCMAoGCCqGSM49BAMDA2cAMGQCMDFzHRSeAXrSy1WOzkbhPZ6Km2wGTmZ/2gK18k8BQGXyqz88Rdrz6CTX9flAnYNVxgIwcF9c3fVhqmJKpi+UhasNUMko69cyX6STPfta3Q8EjyzDjzoyrol46FP6VFHhvUcJoWNwYWRZDZ4AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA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"
    local val = {}
    local abc = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    for i = 1, 64 do val[abc:byte(i)] = i - 1 end
    local out, n, acc, bits = {}, 0, 0, 0
    for i = 1, #B64 do
        local v = val[B64:byte(i)]
        if v then
            acc, bits = acc * 64 + v, bits + 6
            if bits >= 8 then
                bits = bits - 8
                local p = 2 ^ bits
                n = n + 1
                out[n] = string.char(math.floor(acc / p) % 256)
                acc = acc % p
            end
        end
    end
    local png = table.concat(out)
    return png:sub(2, 4) == "PNG" and png or nil
end)()

local BOOT_DIM = RGB(0, 0, 0)

DCUI.BootDraw = function(now)
    local b, vp = DCUI.Boot, ctx.vp
    if not b or not vp then return end
    -- the game dimmed (black at 75%, eased in), the logo (transparent, 435x240 source) fading in,
    -- and the loading stage on a see-through panel under it; all of it fades out at the end
    local e = now - b.t0
    -- both fade out together over the last 0.4 s before the loading screen closes
    local _, _, finish = DCUI.BootStage(b, now)
    local out = finish and math.max(0, math.min(1, (finish - e) / 0.4)) or 1
    local fadeIn = math.min(1, e / 0.8)
    Rect(0, 0, vp.X, vp.Y, BOOT_DIM, Z.note - 3, 0.75 * math.min(1, e / 0.3) * out)
    local lw, lh = BOOT_LOGO and 290 or 0, BOOT_LOGO and 160 or 0
    local pw, ph = 232, 40
    local cx = math.floor(vp.X / 2)
    local y = math.floor(vp.Y / 2 - (lh + 8 + ph) / 2)
    if BOOT_LOGO then Img(BOOT_LOGO, cx - lw / 2, y, lw, lh, Z.noteC, fadeIn * out) end
    -- the stage text and bar sit straight on the dim, no panel of their own
    local a = fadeIn * out
    local py = y + lh + 8
    local stage, p = DCUI.BootStage(b, now)
    -- the loading screen is always in SystemBold, whatever font the menu is set to
    local bf = FONTS.SystemBold or 2
    Txt(stage, cx, py + 8, T.Text, Z.noteT, true, 0.9 * a, bf)
    if DCUI.Outdated and stage ~= "Loading..." then
        Txt(DCUI.OutdatedMsg[2], cx, py + 26, T.Sub, Z.noteT, true, 0.9 * a, bf)
        return
    end
    local bw = pw - 32
    local bx = cx - bw / 2
    Rect(bx, py + 28, bw, 3, T.Row, Z.noteC, 0.6 * a)
    Rect(bx, py + 28, math.max(1, math.floor(bw * p)), 3, T.Accent, Z.noteT + 3, a)
end

-- Wrong Roblox build: every memory feature depends on offsets made for one exact build, so
-- DeltaCore only loads on a build it has offsets for; otherwise nothing else loads and the
-- loading screen stops on its "Checking Roblox Version" stage with the reason (see BootStage).
-- The offsets saved for the running build (DeltaCore/offsets.txt) pass it with no request. On
-- any other build the current offsets are fetched (one blocking request): if they are for the
-- running build they're saved and loading goes on; if not, Roblox's client-version endpoint
-- tells an old Roblox ("Please Update") from a new one the offsets haven't caught up with.
-- Only when Matcha can't say which build is running is the check skipped.
DCUI.CheckVersion = true
if DCUI.CheckVersion then
    local okV, running = pcall(getrbxversion)
    local function buildOf(text) return type(text) == "string" and text:match('ClientVersion%s*=%s*"([^"]+)"') or nil end
    local okC, cached = pcall(readfile, "DeltaCore/offsets.txt")
    if okV and type(running) == "string" and (okC and buildOf(cached)) ~= running then
        local okF, got = pcall(function() return DCUI.Http("https://getvexor.fyi/offsets.hpp") end)
        local fresh = okF and type(got) == "string" and #got >= 500 and buildOf(got) or nil
        if fresh == running then
            pcall(writefile, "DeltaCore/offsets.txt", got)
        else
            local okH, raw = pcall(function()
                return DCUI.Http("https://clientsettingscdn.roblox.com/v2/client-version/WindowsPlayer")
            end)
            local live = okH and type(raw) == "string" and raw:match('"clientVersionUpload"%s*:%s*"([^"]+)"')
            DCUI.Outdated = true
            if live and live ~= running then
                DCUI.OutdatedMsg = { "Outdated Roblox Version Detected", "Please Update" }
            elseif fresh then
                DCUI.OutdatedMsg = { "Roblox Has Updated", "DeltaCore Is Not Ready For This Version Yet" }
            else
                DCUI.OutdatedMsg = { "Could Not Get Offsets", "Check Your Connection And Reload" }
            end
            DCUI.Log.event("version check: running " .. running .. ", offsets for " .. tostring(fresh) .. ", live " .. tostring(live))
        end
    end
end
if DCUI.Outdated then
    return
end

-- Gun Game (place 97143334217269) has no quests, bosses or loot: the trackers, Inventory View and
-- Server Inventory View are hidden there and do nothing (the Server Browser is lobby-only anyway)
DCUI.GunGame = select(2, pcall(function() return game.PlaceId end)) == 97143334217269
-- Matcha can't read most attributes on some Roblox builds: on version-70bb79661b974de9 only 7 of
-- 2000 ReplicatedStorage objects return any (ServerStatus does, the ammo types, player stats and
-- characters don't), while the game's own Bullet module still reads MuzzleVelocity every shot.
-- Prediction (bullet speed), Fast Bullet, AP Tracers, K/D, play time, reports, lean and crouch all
-- come from attributes, so this is checked once at load, on an ammo type's MuzzleVelocity (the
-- attribute prediction needs), and said once instead of those failing silently.
do
    local okA, v = pcall(function()
        local ammo = Svc("ReplicatedStorage"):FindFirstChild("AmmoTypes"):GetChildren()[1]
        return Attr(ammo, "MuzzleVelocity")
    end)
    DCUI.AttrsOk = okA and v ~= nil
    if not DCUI.AttrsOk then
        DCUI.Log.event("attributes unreadable")
        task.delay(8, function()
            if not DCUI.dead then
                DCUI:Notify("Matcha", "Can't read game attributes on this Roblox version: prediction, Fast Bullet, AP Tracers and K/D are off until Matcha updates", 10, "warning")
            end
        end)
    end
end
local combat = win:Tab("Combat")
;(function()
local wm = combat:Section("Weapon Mods", "Left")
wm:Toggle("No Recoil", false, nil, "Less or no camera and gun kick when firing")
wm:Slider("Recoil Reduction", 100, 1, 0, 100, "%", nil, "100% stops the kick completely")
    :DependsOn(DCUI.Flags["Combat.Weapon Mods.No Recoil"])
-- No Spread, V4's way: each gun in ReplicatedStorage.RangedWeapons has its recoil pattern (where
-- each shot in a burst lands) as NumberValues under RecoilPattern / RecoilPattern2 /
-- RecoilPatternDisabled; switching on sets them all to 0 and off puts each one back. About 3,000
-- values, so they're found once and written 200 per frame; nothing runs in between.
;(function()
    local cache, want, busy = nil, false, false
    local FOLDERS = { "RecoilPattern", "RecoilPattern2", "RecoilPatternDisabled" }
    local function build()
        cache = {}
        local rw = Svc("ReplicatedStorage"):FindFirstChild("RangedWeapons")
        for _, wep in ipairs(rw and rw:GetChildren() or {}) do
            for _, name in ipairs(FOLDERS) do
                local f = wep:FindFirstChild(name)
                for _, p in ipairs(f and f:GetChildren() or {}) do
                    for _, c in ipairs(p:GetChildren()) do
                        if c.ClassName == "NumberValue" then cache[#cache + 1] = { c, c.Value } end
                    end
                end
            end
            Sleep(0.001)
        end
    end
    -- runs until the values match the toggle, even if it's flipped mid-way
    local function sync()
        if busy then return end
        busy = true
        task.spawn(function()
            local done = nil
            while done ~= want and not DCUI.dead do
                local target = want
                if target and not cache then pcall(build) end
                for i, e in ipairs(cache or {}) do
                    pcall(function() e[1].Value = target and 0 or e[2] end)
                    if i % 200 == 0 then Sleep(0.001) end
                end
                done = target
            end
            busy = false
        end)
    end
    wm:Toggle("No Spread", false, function(v) want = v; sync() end, "Every shot of a burst lands where the first one does")
    DCUI.OnUnload[#DCUI.OnUnload + 1] = function()
        if DCUI.serverLeft or not cache then return end
        for _, e in ipairs(cache) do pcall(function() e[1].Value = e[2] end) end
    end
end)()
wm:Toggle("No Kick", false, nil,
    "Stops the gun's firing animation so fast shots go where you aim; bolt-action rifles only with Instant Bolt on")
-- Fast Bullet: each ammo type in ReplicatedStorage.AmmoTypes gets its MuzzleVelocity attribute
-- (read by the gun's Bullet module for every shot) set from the table below (the user's own
-- values), 2799 for types it doesn't list, as V4 did. One SetAttribute per type when switched on; switching off
-- or unloading puts each one's own value back.
;(function()
    local SPEED = {
        ["127x108Tracer"] = 2999, ["12gaAP"] = 1874, ["12gaBuckshot"] = 1274, ["12gaFlechette"] = 1019,
        ["12gaSlug"] = 1214, ["145x114Tracer"] = 2999, ["338AP"] = 3044, ["338T"] = 2974,
        ["45AP"] = 1544, ["45Tracer"] = 1394, ["556x45AP"] = 2999, ["556x45Tracer"] = 2798,
        ["762x25AP"] = 1449, ["762x25Tracer"] = 1379, ["762x39AP"] = 2299, ["762x39Tracer"] = 2144,
        ["762x51AP"] = 2699, ["762x51Tracer"] = 2459, ["762x54AP"] = 2819, ["762x54Tracer"] = 2654,
        ["9x18AP"] = 1148, ["9x18Tracer"] = 1075, ["9x18Z"] = 1209, ["9x19AP"] = 1497,
        ["9x19Tracer"] = 1394, ["9x39AP"] = 1269, ["9x39Z"] = 1349, ["PG7"] = 599, ["S8KO"] = 599,
    }
    local DEFAULT = 2799
    local saved = nil -- { { node, orig } }
    local function set(on)
        if saved then
            for _, e in ipairs(saved) do pcall(e[1].SetAttribute, e[1], "MuzzleVelocity", e[2]) end
            saved = nil
        end
        if not on then return end
        local okF, folder = pcall(function() return Svc("ReplicatedStorage"):FindFirstChild("AmmoTypes") end)
        if not okF or not folder then DCUI:Notify("Fast Bullet", "No AmmoTypes folder found", 4, "warning") return end
        saved = {}
        for _, node in ipairs(folder:GetChildren()) do
            local okA, v = pcall(Attr, node, "MuzzleVelocity")
            if okA and type(v) == "number" then
                saved[#saved + 1] = { node, v }
                pcall(node.SetAttribute, node, "MuzzleVelocity", SPEED[node.Name] or DEFAULT)
            end
        end
        DCUI.Log.event("fast bullet on " .. #saved)
    end
    wm:Toggle("Fast Bullet", false, function(v) pcall(set, v) end, "Bullets travel faster")
    DCUI.OnUnload[#DCUI.OnUnload + 1] = function() if not DCUI.serverLeft then pcall(set, false) end end
end)()
local irec = wm:Toggle("Instant Recovery", false, nil, "The recoil pattern resets as soon as you stop firing")
-- AP Tracers, V4's way: every ammo type in ReplicatedStorage.AmmoTypes with "AP" in its name gets
-- its Tracer attribute set true, once, when switched on; switching off puts each one's own value
-- back. A one-time write through SetAttribute; nothing runs in between.
;(function()
    local saved = nil -- { { node, orig } }
    local function set(on)
        if on then
            local okF, folder = pcall(function() return Svc("ReplicatedStorage"):FindFirstChild("AmmoTypes") end)
            if not okF or not folder then DCUI:Notify("AP Tracers", "No AmmoTypes folder found", 4, "warning") return end
            saved = {}
            for _, node in ipairs(folder:GetChildren()) do
                local okN, name = pcall(function() return node.Name end)
                if okN and name:find("AP", 1, true) then
                    local okA, v = pcall(Attr, node, "Tracer")
                    if okA and v ~= nil then
                        saved[#saved + 1] = { node, v }
                        pcall(node.SetAttribute, node, "Tracer", true)
                    end
                end
            end
            DCUI.Log.event("ap tracers on " .. #saved)
        elseif saved then
            for _, e in ipairs(saved) do pcall(e[1].SetAttribute, e[1], "Tracer", e[2]) end
            saved = nil
        end
    end
    wm:Toggle("AP Tracers", false, function(v) pcall(set, v) end, "Makes AP rounds leave tracers")
    DCUI.OnUnload[#DCUI.OnUnload + 1] = function() if not DCUI.serverLeft then pcall(set, false) end end
end)()
local iads = wm:Toggle("Instant ADS", false, nil, "Aims in and out almost instantly")
local noBob = wm:Toggle("No Weapon Bob", false, nil, "Stops the weapon swaying")
wm:Toggle("No Sway", false, nil, "The gun stays centred on your crosshair: no lag behind the camera and no free-aim drift from the hip")
local fauto = wm:Toggle("Unlock Firemodes", false, nil, "Semi-auto guns keep firing while you hold the trigger (not bolt-action guns)")
wm:Toggle("Instant Bolt", false, nil, "Bolt-action guns skip the bolt between shots (they fire while you hold the trigger)")
local fr = wm:Toggle("Fire Rate", false, nil, "Fires faster")
local frMult = wm:Slider("Fire Rate Multiplier", 1.5, 0.1, 1, 3, "x"):DependsOn(fr)
-- The weapon mods below the toggles work on the game's weapon controller: one table per
-- character in the weapon scripts that holds the live state of the weapon in your hands. Every
-- equip copies the weapon's settings into it (aim speeds, fire rate, sway), so writing there takes
-- effect at once, and re-checking it catches each equip without another scan.
-- Matcha's only way into script memory is getgc, which scans all of it (4-8 s, everything in
-- Matcha frozen), so the controller is found only once, behind the loading screen (bootstrap), and its
-- fields and springs are cached; switching a mod on or off only writes. It's the table whose AimInSpeed sits next to an "equipping" field and whose
-- "character" field is your character. Its fields are found by name
-- (each value sits in a 32-byte Luau node with its key string's pointer at +16 and the text at
-- +24). Every 0.5 s each field is read and rewritten only if an equip reset it; the game's value
-- is kept so switching off can put it back. Before every write the slot's key name is checked,
-- so nothing is ever written into freed or reused memory. A respawn makes a new controller: the
-- character check stops the old one at once, and the mods stay off until DeltaCore is reloaded.
--   Instant ADS: AimInSpeed / AimOutSpeed = 0.03 (V4's value), zoomSpeed = 0. Since the
--     December 2026 game update the aim-in no longer tweens over AimInSpeed: the view model eases
--     toward the sight at a fixed rate each frame, and snaps only when ToolStance is "Ready" and
--     zoomSpeed is 0 (Modules.FPS updateClient). AimInSpeed still sets how soon "Ready" comes;
--     zoomSpeed 0 also makes the scope zoom (CameraSystem FOV tween) instant.
--   No Weapon Bob: swayMult, WalkSwayModifer, SprintSwayModifer, IdleSwayModifier = 0 (the sway),
--     and the movement springs frozen centred (reached through the controller's springs table:
--     every spring has mass 5 at +288, Force at +416; speed +384 set to 0, Position +352
--     set to Target +480, Velocity +160 to 0; the game never writes these back, and they belong to
--     the character, so they survive weapon switches)
--   Fire Rate: FireRate (seconds between shots) divided by the multiplier
--   No Recoil at 100%: the recoilPos, recoilRot and cameraRecoil springs (the gun's kick and the
--     camera's, which every shot shoves) stopped at 0; below 100% see Recoil Reduction above.
--   No Tilt: the wallTouchTilt spring (pulls the gun back next to walls) stopped at 0.
--   No Sway: the "sway" spring stopped at 0. Its Target is set every frame from your mouse
--     movement (the gun lagging behind turns) plus the hip-fire free-aim zone (up to 0.05 rad each
--     way, kept until you aim in; _fps.txt updateSway). Unlike the movement springs it has mass 15,
--     which is why No Weapon Bob never caught it.
--   Instant Bolt: FireModeIndex = 99 too, but only while a bolt-action gun is in your hands. After
--     a shot the fire code blocks firing and sets NeedsCycle only when the mode reads "Bolt Action",
--     then plays the bolt animation; with the mode reading nil none of that happens. Bolt guns have
--     no Semi mode, so they also keep firing while held. Whether the server checks NeedsCycle is
--     unknown.
--   Instant Recovery: RecoilPatternRecoverySpeed = 0. While the trigger is up the fire code steps
--     the recoil pattern back one shot every RecoilPatternRecoverySpeed seconds (0.6, set at
--     equip); at 0 it steps back every frame, so the next burst starts from the first shot.
--   Unlock Firemodes: FireModeIndex = 99. The fire code (Modules.FPS) lets go of the trigger after each
--     shot only when FireModes[FireModeIndex] is "Semi" or "Double"; index 99 reads as nil, so
--     holding keeps firing at the gun's FireRate. Skipped while a bolt-action gun is held (its
--     bolt cycling checks the same entry); the tool's own FireMode attribute says which it is.
;(function()
    local FIELDS = {
        ads = { "AimInSpeed", "AimOutSpeed", "zoomSpeed" },
        bob = { "swayMult", "WalkSwayModifer", "SprintSwayModifer", "IdleSwayModifier" },
        rate = { "FireRate" },
        mode = { "FireModeIndex" },
        rec = { "RecoilPatternRecoverySpeed" },
        bolt = { "FireModeIndex" }, -- the same field as Unlock Firemodes, for bolt-action guns only
        wall = {}, -- springs only
        recoil = {}, -- springs only
        sway = {}, -- springs only
        kick = {}, -- No Kick: the track table, handled by stopFireAnim
        view = { "weaponOffSet" }, -- Gun Position: a CFrame, handled by guardView
        shots = { "Bullets" }, -- Bullet Tracers: only read, to see each shot (DCUI.GunBullets)
    }
    local noWall = wm:Toggle("No Tilt", false, nil, "The gun stays put next to walls instead of tilting back")
    local ctrl = nil -- { [field] = { a = address, base = game's value, wrote = our value } }
    -- spring mod -> its springs { { a, orig, force, damping } }, found once by the bootstrap scan;
    -- switching a mod on or off only applies or releases these (no walk, no scan)
    local frozen = {}
    local applied = {} -- spring mod -> springs currently held by it
    local ctrlSprings = nil -- the controller's "springs" node, so No Weapon Bob needs no new scan
    local ctrlTracks = nil -- its "clientAnimationTracks" node (No Kick)
    local ctrlAimPart = nil -- its "aimPart" node: the part the gun fires along (the aimbot reads it)
    local ctrlReloading = nil -- its "reloading" node (true while a reload plays; the aimbot reads it)

    -- the character the game's controller should belong to
    -- LocalPlayer never changes in a session, so it's looked up once
    local lpRef = nil
    local function charAddr()
        local ok, a = pcall(function()
            lpRef = lpRef or Svc("Players").LocalPlayer
            return lpRef.Character.Address
        end)
        return ok and a or 0
    end

    local function keyAt(addr)
        local okP, kp = pcall(memory_read, "uintptr", addr + 16)
        if not okP or not kp or kp == 0 then return nil end
        local okS, k = pcall(memory_read, "string", kp + 24)
        return okS and k or nil
    end
    -- the address of the part the game fires along right now: the sight's AimPart (or
    -- AimPartLong) when a sight is on, the iron sight's otherwise, swapped by the canted-sight key
    -- (_fps.txt aimParts). nil without a controller.
    -- true while the gun is reloading (the controller's reloading flag, _fps.txt reload code)
    DCUI.GunReloading = function()
        if not ctrl or not ctrlReloading or keyAt(ctrlReloading) ~= "reloading" then return false end
        local okT, tt = pcall(memory_read, "int", ctrlReloading + 12)
        local okB, b = pcall(memory_read, "byte", ctrlReloading)
        return okT and okB and tt == 1 and b ~= 0
    end
    -- for checking the mods from the Matcha console: each controller field's game value, what
    -- was written and what memory holds now, and how many springs each spring mod holds
    DCUI.WeaponDebug = function()
        local out = { ctrl = ctrl ~= nil, fields = {}, springs = {}, springsNode = ctrlSprings }
        for name, f in pairs(ctrl or {}) do
            local okR, cur = pcall(memory_read, "double", f.a)
            out.fields[name] = { a = f.a, base = f.base, wrote = f.wrote, now = okR and cur or nil, key = keyAt(f.a) }
        end
        for kind, list in pairs(frozen) do
            local held = 0
            for _, p in ipairs(list or {}) do
                local okS, sp = pcall(memory_read, "double", p.a + 384)
                if okS and sp == 0 then held = held + 1 end
            end
            out.springs[kind] = { found = #(list or {}), speed0 = held, applied = applied[kind] ~= nil }
        end
        return out
    end
    -- the rounds left in the gun (the controller's Bullets field; the fire code takes one off per
    -- shot) and the field's address, so a different gun isn't mistaken for a shot. A number's type
    -- tag is 3 (read live beside MaxAmmo); anything else and nothing is returned.
    DCUI.GunBullets = function()
        local f = ctrl and ctrl.Bullets
        if not f or keyAt(f.a) ~= "Bullets" then return nil end
        local okB, node = pcall(memory_read, "buffer", f.a, 16)
        if not okB or not node or #node < 16 then return nil end
        local left, _, tag = string.unpack("<dI4I4", node)
        if tag ~= 3 then return nil end
        return left, f.a
    end
    DCUI.GunAimPart = function()
        if not ctrl or not ctrlAimPart or keyAt(ctrlAimPart) ~= "aimPart" then return nil end
        local okT, tt = pcall(memory_read, "int", ctrlAimPart + 12)
        if not okT or tt ~= 8 then return nil end
        local okU, ud = pcall(memory_read, "uintptr", ctrlAimPart)
        local okI, inst = pcall(memory_read, "uintptr", (okU and ud or 0) + 16)
        return okU and okI and inst ~= 0 and inst or nil
    end

    -- the controller's fields by name, searching 160 nodes either side of its AimInSpeed
    local FIELD_NAMES = {}
    for _, list in pairs(FIELDS) do for _, f in ipairs(list) do FIELD_NAMES[f] = true end end
    -- The window also reaches memory beside the controller's own nodes, and that can be what is
    -- left of the node array the controller had before the game grew it: freed, but its key
    -- pointers still read as the same names. Seen live 2026-12-17 (Gun Position did nothing):
    -- such leftovers 6 nodes below the live array gave weaponOffSet, AimInSpeed and swayMult,
    -- the first of each name found, so those three were written into dead memory.
    -- A live node's key carries Luau's string type tag (5, low 4 bits of the int at +28; read
    -- live on version-dd5930ab197f4590: all 155 live keys had it, none of the leftovers), so
    -- other nodes are passed over, and of two nodes with one name the nearer to AimInSpeed wins.
    -- The tag is only trusted when the AimInSpeed node given has it itself; if that one lacks
    -- it while its neighbours have it, the node given is a leftover and nothing is mapped.
    local function keyIsString(a)
        local ok, t = pcall(memory_read, "int", a + 28)
        return ok and t % 16 == 5
    end
    -- set once a controller was mapped from a node that has the tag: from then on this build
    -- is known to keep it there
    local tagTrusted = false
    -- the slot still holds this field of a live table: the name, and the tag where it is
    -- trusted. A table the game dropped read tag 8 with the name gone (watched live 2026-12-17,
    -- 2.9 s into fast weapon switching); the tag also catches one whose name is still readable.
    local function slotIs(a, name)
        return keyAt(a) == name and (not tagTrusted or keyIsString(a))
    end
    local function mapController(a0)
        local found, dist = {}, {}
        local isCtrl, equipped, springsNode, ours = false, false, nil, false
        local me = charAddr()
        local strict, tagged = keyIsString(a0), 0
        for k = -160, 160 do
            local a = a0 + k * 32
            local key = keyAt(a)
            if key and keyIsString(a) then tagged = tagged + 1 elseif strict then key = nil end
            if key == "equipping" then isCtrl = true
            elseif key == "springs" then springsNode = a
            elseif key == "clientAnimationTracks" then found.__tracks = a
            elseif key == "aimPart" then found.__aimPart = a
            elseif key == "reloading" then found.__reloading = a
            elseif key == "FrameRateSync" then found.__frs = a
            elseif key == "character" then
                -- an Instance userdata: the Instance's address is at +16 of the userdata
                local okU, ud = pcall(memory_read, "uintptr", a)
                local okI, inst = pcall(memory_read, "uintptr", (okU and ud or 0) + 16)
                ours = okU and okI and me ~= 0 and inst == me
            elseif key == "isEquipped" then
                -- a boolean node: type tag 1 at +12, value in the first byte
                local okT, tt = pcall(memory_read, "int", a + 12)
                local okB, b = pcall(memory_read, "byte", a)
                equipped = okT and okB and tt == 1 and b ~= 0
            elseif key and FIELD_NAMES[key] and (not found[key] or math.abs(k) < dist[key]) then
                found[key], dist[key] = { a = a }, math.abs(k)
            end
        end
        if not strict and tagged > 20 then return nil end
        if strict and isCtrl then tagTrusted = true end
        return isCtrl and found or nil, equipped, springsNode, ours
    end

    -- The springs hang off the controller: its "springs" field is a table (walkCycle, jumpTilt,
    -- recoilPos, wallTouchTilt, ...) of spring tables (Modules.SpringV2: Target, Position,
    -- Velocity, Mass, Force, Damping, Speed). A table's node array pointer: see nodeArray; every key is
    -- checked by name before use.
    -- returns the node array and its length; reading past the array hands keyAt random memory
    -- to read as a string, which froze Matcha. The length is 2 ^ lsizenode. Where that
    -- byte sits in the table header differs between Roblox builds (+4 on one, +5 on another), but
    -- it always sits beside nodemask8 = 2 ^ lsizenode - 1, so the pair is looked for in the first
    -- 16 bytes and the largest match taken (capped at 64 slots, more than these tables hold)
    local function tableSize(t)
        local b = {}
        for i = 0, 15 do
            local ok, v = pcall(memory_read, "byte", t + i)
            b[i] = ok and v or 0
        end
        local best
        for i = 0, 15 do
            local l = b[i]
            if l >= 1 and l <= 6 then
                for j = 0, 15 do
                    if j ~= i and b[j] == 2 ^ l - 1 and (not best or l > best) then best = l end
                end
            end
        end
        return best and 2 ^ best
    end
    -- Where a table keeps its node array pointer moves between Roblox builds: +40 up to
    -- version-2c6fd5e09aaf4cfa, +24 on version-a6be0dc9d0dd480e, +16 on version-70bb79661b974de9, +32 on
    -- version-dd5930ab197f4590
    -- (each found live on the springs table). Each candidate is checked before use: a slot's key must point at a string object
    -- (Luau's string type tag, 5, in its header), so a wrong guess is never read as text.
    -- The offset that works is kept for the session.
    local nodeOff = nil
    local function nodeArray(t, n)
        local function valid(arr)
            if not arr or arr < 0x10000 or arr > 0x7FFFFFFFFFFF then return false end
            for j = 0, math.min(n, 16) - 1 do
                local okK, kp = pcall(memory_read, "uintptr", arr + j * 32 + 16)
                if okK and kp and kp > 0x10000 and kp < 0x7FFFFFFFFFFF then
                    -- the type tag is the first or second byte of the object header (Roblox
                    -- reorders these fields between builds: tables read 04 06 on this one)
                    local okB, tag0 = pcall(memory_read, "byte", kp)
                    local okC, tag1 = pcall(memory_read, "byte", kp + 1)
                    if (okB and tag0 == 5) or (okC and tag1 == 5) then return true end
                end
            end
            return false
        end
        for _, off in ipairs(nodeOff and { nodeOff } or { 32, 16, 24, 40 }) do
            local okN, arr = pcall(memory_read, "uintptr", t + off)
            if okN and valid(arr) then
                if nodeOff ~= off then nodeOff = off; DCUI.Log.event("table node array at +" .. off) end
                return arr
            end
        end
        if nodeOff then nodeOff = nil; return nodeArray(t, n) end
        return nil
    end
    local function nodesOf(tblNode)
        local okT, tt = pcall(memory_read, "int", tblNode + 12)
        if not okT or tt ~= 6 then return nil end
        local okP, t = pcall(memory_read, "uintptr", tblNode)
        if not okP or not t or t < 0x10000 then return nil end
        local n = tableSize(t)
        if not n then return nil end
        local nodes = nodeArray(t, n)
        if nodes then return nodes, n end
        return nil
    end
    -- only the movement springs: leanAlpha (leaning, which also tilts the aim-in) and
    -- wallTouchTilt (pulling the gun back at walls) keep working
    local BOB_SPRINGS = { walkCycle = true, sprintCycle = true, gunSway = true, strafeTilt = true,
        jumpTilt = true, jumpCameraTilt = true }
    -- each spring mod: the springs it stops, and whether at their Target (bob) or at 0
    local SPRING_MODS = {
        bob = { names = BOB_SPRINGS },
        wall = { names = { wallTouchTilt = true }, zero = true },
        recoil = { names = { recoilPos = true, recoilRot = true, cameraRecoil = true }, zero = true },
        sway = { names = { sway = true }, zero = true },
    }
    local noSway = DCUI.Flags["Combat.Weapon Mods.No Sway"]
    SPRING_MODS.sway.on = function() return noSway.value end
    local noRecoil = DCUI.Flags["Combat.Weapon Mods.No Recoil"]
    local recoilPct = DCUI.Flags["Combat.Weapon Mods.Recoil Reduction"]
    SPRING_MODS.bob.on = function() return noBob.value end
    SPRING_MODS.wall.on = function() return noWall.value end
    SPRING_MODS.recoil.on = function() return noRecoil.value and recoilPct.value > 0 end
    local function findSprings(springsNode, names)
        local outer, nOuter
        if springsNode then outer, nOuter = nodesOf(springsNode) end
        if not outer then DCUI.Log.event("springs: no springs table") return nil end
        DCUI.Log.flush(true)
        local list = {}
        for i = 0, nOuter - 1 do
            -- the type tag is checked first, so keys are only read in slots holding a table
            local inner, nInner = nodesOf(outer + i * 32)
            if inner and not names[keyAt(outer + i * 32) or ""] then inner = nil end
            if inner then
                for j = 0, nInner - 1 do
                    local a = inner + j * 32
                    if keyAt(a) == "Damping" then
                        -- every spring has the same layout (mass 5 for most; the sway spring is 15)
                        local okR, m = pcall(memory_read, "double", a + 288)
                        if okR and (m == 5 or m == 15) and keyAt(a + 288) == "Mass"
                            and keyAt(a + 384) == "Speed" and keyAt(a + 352) == "Position" and keyAt(a + 480) == "Target"
                            and keyAt(a + 160) == "Velocity" then
                            local okS, sp = pcall(memory_read, "double", a + 384)
                            local okF, f = pcall(memory_read, "double", a + 416)
                            local okD, d = pcall(memory_read, "double", a)
                            list[#list + 1] = { a = a, orig = (okS and sp and sp > 0) and sp or 4,
                                force = okF and f or nil, damping = okD and d or nil }
                        end
                        break
                    end
                end
            end
        end
        DCUI.Log.event("springs frozen " .. #list)
        return #list > 0 and list or nil
    end
    -- stops each spring (Speed 0) where it should rest: at its Target, or at 0 when zero is set
    local function freezeSprings(list, zero)
        for _, p in ipairs(list or {}) do
            if keyAt(p.a + 384) == "Speed" then
                pcall(memory_write, "double", p.a + 384, 0)
                for i = 0, 8, 4 do
                    local okT, v = pcall(memory_read, "float", p.a + 480 + i)
                    pcall(memory_write, "float", p.a + 352 + i, (not zero and okT and v) or 0)
                    pcall(memory_write, "float", p.a + 160 + i, 0)
                end
            end
        end
    end
    -- Recoil Reduction below 100%: a shove adds velocity, and how far a spring then swings is
    -- about velocity / sqrt(Force / Mass), so Force * (1/k)^2 with Damping * (1/k) gives a swing k
    -- times as big with the same feel (it just settles k times quicker). 8 steps a frame keep it
    -- stable down to k = 0.1.
    local function scaleSprings(list, k)
        for _, p in ipairs(list or {}) do
            if p.force and p.damping and keyAt(p.a + 416) == "Force" and keyAt(p.a) == "Damping" then
                pcall(memory_write, "double", p.a + 416, p.force / (k * k))
                pcall(memory_write, "double", p.a, p.damping / k)
            end
        end
    end
    local function releaseSprings(list)
        for _, p in ipairs(list or {}) do
            local okR, cur = pcall(memory_read, "double", p.a + 384)
            if okR and cur == 0 and keyAt(p.a + 384) == "Speed" then pcall(memory_write, "double", p.a + 384, p.orig) end
            if p.force and keyAt(p.a + 416) == "Force" then pcall(memory_write, "double", p.a + 416, p.force) end
            if p.damping and keyAt(p.a) == "Damping" then pcall(memory_write, "double", p.a, p.damping) end
        end
    end
    -- a spring mod's springs found: stop them, or for No Recoil below 100%, scale them
    local appliedPct = nil
    local function applySprings(kind)
        local list = frozen[kind]
        applied[kind] = list and true or nil
        if kind == "recoil" then
            local pct = recoilPct.value
            appliedPct = pct
            if pct < 100 then scaleSprings(list, math.max(0.1, 1 - pct / 100)) return end
        end
        freezeSprings(list, SPRING_MODS[kind].zero)
    end

    -- picks your controller from AimInSpeed node addresses and caches its fields and springs.
    -- Old characters' controllers can still be in memory, and right after a respawn the new one
    -- may not exist yet, so only one whose character is yours is taken (+1 if a weapon is out).
    local aimKey = nil -- the interned "AimInSpeed" string's address (the key pointer every match has)
    -- Areas of memory controllers have been seen in (any controller, old characters' included):
    -- the game reuses a few areas, so a new controller is searched for near each of them. One
    -- entry per 128 MB, most recent first, at most 8.
    local seeds = {}
    local function addSeed(a)
        local bucket = math.floor(a / 0x8000000)
        for i, sd in ipairs(seeds) do
            if math.floor(sd / 0x8000000) == bucket then table.remove(seeds, i) break end
        end
        table.insert(seeds, 1, a)
        if #seeds > 8 then seeds[9] = nil end
    end
    -- needEquipped: a weapon is in your hands, so the controller must already say isEquipped.
    -- Found mid-equip (seen live after the game update), its table still grows: the
    -- game then moves the table's nodes, the cached field addresses keep pointing at the old copy,
    -- and Instant ADS (zoomSpeed, AimOutSpeed) and No Weapon Bob's fields were missing.
    local function useController(addrs, how, needEquipped)
        local best, bestScore, bestSprings, count = nil, -1, nil, 0
        local tied = {}
        for _, a in ipairs(addrs) do
            local okM, map, equipped, sn, ours = pcall(mapController, a)
            if okM and map then
                count = count + 1
                addSeed(a)
                local score = (ours and 2 or 0) + (equipped and 1 or 0)
                if score > bestScore then best, bestScore, bestSprings, tied = map, score, sn, {} end
                if score == bestScore then tied[#tied + 1] = { map = map, sn = sn } end
            end
        end
        -- When the game grows the controller table it moves the nodes, and the old copy stays
        -- readable with the same keys, your character and isEquipped. The live copy is the one
        -- whose FrameRateSync (written every render frame by Modules.FPS updateClient) changes.
        if #tied > 1 and bestScore >= 2 then
            local before = {}
            for i, c in ipairs(tied) do
                local okF, v = pcall(memory_read, "double", c.map.__frs or 0)
                before[i] = okF and v or nil
            end
            Sleep(0.05)
            for i, c in ipairs(tied) do
                local okF, v = pcall(memory_read, "double", c.map.__frs or 0)
                if c.map.__frs and okF and before[i] and v ~= before[i] then
                    best, bestSprings = c.map, c.sn
                    break
                end
            end
        end
        if bestScore < 2 or not (best and best.AimInSpeed) then
            DCUI.Log.event("controller not found by " .. how .. " (" .. #addrs .. " candidates, " .. count .. " controllers)")
            return nil
        end
        if needEquipped and bestScore < 3 then
            DCUI.Log.event("controller found by " .. how .. " but still equipping; trying again")
            return nil
        end
        ctrlSprings = bestSprings
        ctrlTracks, best.__tracks = best.__tracks, nil
        ctrlAimPart, best.__aimPart = best.__aimPart, nil
        ctrlReloading, best.__reloading = best.__reloading, nil
        best.__frs = nil
        for kind, sm in pairs(SPRING_MODS) do
            frozen[kind] = findSprings(bestSprings, sm.names)
            if sm.on() then applySprings(kind) end
        end
        local aim = best.AimInSpeed.a
        addSeed(aim)
        local okK, k = pcall(memory_read, "uintptr", aim + 16)
        aimKey = okK and k or nil
        DCUI.Log.event(string.format("controller found by %s (%d controllers, match %d) at %x", how, count, bestScore, aim))
        return best
    end

    -- The full way: getgc walks all of the game's memory (~10 s with Matcha paused, the game
    -- keeps running). Since Roblox version-2c6fd5e09aaf4cfa a getgc with the "Damping" key closes
    -- Matcha, so only "AimInSpeed" is scanned and the springs are reached from the controller.
    local function findController()
        DCUI.Log.event("gc scan controller AimInSpeed")
        DCUI.Log.flush(true)
        local ok, nodes = pcall(getgc, { "AimInSpeed" })
        if not ok or type(nodes) ~= "table" then return nil end
        local addrs = {}
        for _, n in ipairs(nodes) do
            if n.key == "AimInSpeed" and n.addr and n.type == "number" then addrs[#addrs + 1] = n.addr end
        end
        return useController(addrs, "scan")
    end

    -- The quick way after a respawn (~0.1 s per area): every controller's AimInSpeed node seen
    -- so far sits at the same place within an 8 KB block (...f20), and new ones turn up in the
    -- areas earlier ones used (5 MB from the last one, or back in an area used before; once 27 GB
    -- away, in an area an old controller was in). Every 8 KB within 64 MB either side of each
    -- known area is checked for a slot whose key pointer is the interned "AimInSpeed" string
    -- (one pointer read each, no string reads; an unused address reads as 0), most recent area
    -- first, stopping at the first that holds your controller. Not found: the full scan runs.
    -- Every 1 MB within 64 MB of each remembered area is read in one go (memory_read "buffer",
    -- ~1 ms per MB) and searched for the interned "AimInSpeed" key pointer, so a controller is
    -- found wherever it lands. Stepping 8 KB at the old node's offset stopped working with the
    -- December 2026 game update: controllers now land at ...640 / ...e40 (mod 0x800), and the near
    -- search missed one 1.2 MB away 15 times in a row before the full scan found it.
    local NEAR_CHUNK, NEAR_RANGE = 0x100000, 64 * 1024 * 1024
    local function findNear(needEquipped)
        if not aimKey or #seeds == 0 then return nil end
        local pat = string.pack("<I8", aimKey)
        local reads = 0
        -- (a copy: useController adds to seeds while this runs)
        for _, base in ipairs({ table.unpack(seeds) }) do
            local hits = {}
            local lo = base - NEAR_RANGE
            for start = lo, base + NEAR_RANGE - 1, NEAR_CHUNK do
                local okR, raw = pcall(memory_read, "buffer", start, NEAR_CHUNK)
                reads = reads + 1
                if okR and raw then
                    local at = 1
                    while true do
                        local q = raw:find(pat, at, true)
                        if not q then break end
                        -- the key pointer sits 16 bytes into a 16-byte-aligned node
                        local a = start + q - 1 - 16
                        if a % 16 == 0 then hits[#hits + 1] = a end
                        at = q + 1
                    end
                end
                if reads % 8 == 0 then Sleep(0.001) end
            end
            if #hits > 0 then
                local found = useController(hits, string.format("near search (%d MB read)", reads), needEquipped)
                if found then return found end
            end
        end
        DCUI.Log.event("near search: nothing in " .. #seeds .. " areas (" .. reads .. " MB read)")
        return nil
    end

    local function wantValue(name, base)
        if name == "AimInSpeed" or name == "AimOutSpeed" then return 0.03 end
        if name == "FireModeIndex" then return 99 end
        if name == "RecoilPatternRecoverySpeed" then return 0 end
        if name == "FireRate" then
            local m = frMult.value
            -- seconds between shots: shorter is faster; anything over 1 would be rounds per minute
            return base < 1 and base / m or base * m
        end
        return 0
    end

    -- Gun Position: the controller's weaponOffSet is the CFrame the view model rests at while not
    -- aiming (Modules.FPS updateClient: targetPoseOffsetCFrame = weaponOffSet * lean); aiming
    -- lines up on the sight instead, so the sights stay true. The node holds a userdata (type
    -- tag 8) with 48 bytes of data from +16: 9 rotation floats, then X Y Z at +52 (read live:
    -- identity rotation and 0.05 -1.6 0.25, and the game's pose followed a test write).
    -- The userdata is the weapon settings' own, so it outlives the controller: the game's
    -- values are kept per userdata and the sliders are added to those, never to our own write.
    local VIEW_POS, viewBase = 52, {} -- [userdata] = { orig = { x, y, z }, wrote = { x, y, z } }
    local function viewRead(ud)
        local okH, head = pcall(memory_read, "buffer", ud, 16)
        -- the type tag (8, userdata) is the header's second byte up to version-70bb79661b974de9
        -- and its first on version-dd5930ab197f4590; the size and the data offsets did not move
        if not okH or not head or #head < 16 or (head:byte(1) ~= 8 and head:byte(2) ~= 8)
            or string.unpack("<I4", head, 5) ~= 48 then return nil end
        local okP, p = pcall(memory_read, "buffer", ud + VIEW_POS, 12)
        if not okP or not p or #p < 12 then return nil end
        local x, y, z = string.unpack("<fff", p)
        if x ~= x or y ~= y or z ~= z or math.abs(x) > 50 or math.abs(y) > 50 or math.abs(z) > 50 then return nil end
        return { x, y, z }
    end
    local function viewSame(a, b)
        for i = 1, 3 do if math.abs(a[i] - b[i]) > 1e-4 then return false end end
        return true
    end
    local function viewWrite(ud, v)
        for i = 1, 3 do pcall(memory_write, "float", ud + VIEW_POS + (i - 1) * 4, v[i]) end
    end
    -- false when the field is gone, like guard
    local function guardView(f)
        if not slotIs(f.a, "weaponOffSet") then return false end
        local okN, node = pcall(memory_read, "buffer", f.a, 16)
        if not okN or not node or #node < 16 then return true end
        local ud, _, tag = string.unpack("<I8I4I4", node)
        local cur = tag == 8 and viewRead(ud)
        if not cur then return true end
        local e = viewBase[ud]
        -- values we didn't write are the game's
        if not e or not viewSame(cur, e.wrote) then
            e = { orig = cur }
            viewBase[ud] = e
        end
        local g = DCUI.GunPos
        local want = { e.orig[1] + g.x.value, e.orig[2] + g.y.value, e.orig[3] + g.z.value }
        if not viewSame(cur, want) then viewWrite(ud, want) end
        e.wrote = want
        return true
    end
    -- works without a controller: a gun put away keeps its moved offset until this runs
    local function restoreView()
        for ud, e in pairs(viewBase) do
            local cur = viewRead(ud)
            if cur and viewSame(cur, e.wrote) then viewWrite(ud, e.orig) end
            viewBase[ud] = nil
        end
    end
    -- Every frame: a weapon switch puts that weapon's own offset userdata in the field, and one
    -- not moved yet sat in the game's pose until the next 0.5 s pass. Two reads a frame (the
    -- field, the position) while nothing changed; guardView only when the userdata is new or
    -- no longer holds what was written. A field found dead wakes the mods pass at once.
    local wake = false
    DCUI:AddHud(function()
        local f, g = ctrl and ctrl.weaponOffSet, DCUI.GunPos
        if not (f and g and g.z and g.on.value) or DCUI.Boot then return end
        local okN, node = pcall(memory_read, "buffer", f.a, 16)
        if not okN or not node or #node < 16 then return end
        local ud, _, tag = string.unpack("<I8I4I4", node)
        local e = tag == 8 and viewBase[ud]
        if e and e.wrote then
            local okP, p = pcall(memory_read, "buffer", ud + VIEW_POS, 12)
            if okP and p and #p >= 12 then
                local x, y, z = string.unpack("<fff", p)
                local w = e.wrote
                if math.abs(x - w[1]) <= 1e-4 and math.abs(y - w[2]) <= 1e-4 and math.abs(z - w[3]) <= 1e-4
                    and math.abs(w[1] - e.orig[1] - g.x.value) <= 1e-4 and math.abs(w[2] - e.orig[2] - g.y.value) <= 1e-4
                    and math.abs(w[3] - e.orig[3] - g.z.value) <= 1e-4 then return end
            end
        end
        if guardView(f) == false then wake = true end
    end)
    -- the sliders call this so the gun moves as they're dragged, not on the next 0.5 s pass
    DCUI.GunPosApply = function()
        local f, g = ctrl and ctrl.weaponOffSet, DCUI.GunPos
        -- g.z: a callback can fire while the rows are still being made
        if f and g and g.z and g.on.value then guardView(f) end
    end

    -- false when the field is gone (controller replaced or rehashed)
    local function guard(name)
        local f = ctrl and ctrl[name]
        if not f then return true end
        if name == "weaponOffSet" then return guardView(f) end
        if name == "Bullets" then return slotIs(f.a, name) end -- never written
        if not slotIs(f.a, name) then return false end
        local okR, cur = pcall(memory_read, "double", f.a)
        if not okR then return true end
        -- a value we didn't write is the game's (an equip): remember it as the one to restore
        if f.wrote == nil or math.abs(cur - f.wrote) > 1e-6 then f.base = cur end
        local want = wantValue(name, f.base)
        if math.abs(cur - want) > 1e-6 then
            pcall(memory_write, "double", f.a, want)
        end
        f.wrote = want
        return true
    end
    -- keep: fields another switched-on mod still uses (Unlock Firemodes and Instant Bolt share
    -- FireModeIndex, so a weapon switch between them must not put the game's value back)
    local function restore(kind, keep)
        if kind == "view" then restoreView() return end
        if applied[kind] then releaseSprings(frozen[kind]); applied[kind] = nil end
        if not ctrl then return end
        for _, name in ipairs(FIELDS[kind]) do
            local f = not (keep and keep[name]) and ctrl[name]
            if f and f.base and f.wrote and keyAt(f.a) == name then
                local okR, cur = pcall(memory_read, "double", f.a)
                if okR and math.abs(cur - f.wrote) <= 1e-6 then pcall(memory_write, "double", f.a, f.base) end
            end
            if f then f.base, f.wrote = nil, nil end
        end
    end
    DCUI.OnUnload[#DCUI.OnUnload + 1] = function()
        if not DCUI.serverLeft then restore("ads"); restore("bob"); restore("rate"); restore("mode"); restore("rec"); restore("wall"); restore("recoil"); restore("sway"); restore("bolt"); restore("view") end
    end

    -- what's in your hands: the game keeps it in RS.Players.<you>.Status.GameplayVariables
    -- .EquippedTool (an ObjectValue pointing at the inventory item; weapons aren't Tools in the
    -- character). Its FireMode attribute says what it is: Auto / Semi / Bolt Action / Double for
    -- guns, Melee for knives, none for everything else. Read at most every 0.5 s; the attribute
    -- only when the item changes.
    -- The EquippedTool value object lives in your player folder, so it's found once and each pass
    -- reads only its Value. It's found again whenever your character changes (a respawn is when
    -- the game would rebuild the folder, and a removed object must never be read) and every 30 s.
    local heldAddr, heldMode = 0, nil
    local eqObj, eqAt, eqChar = nil, 0, nil
    local function held(ch)
        local okT, item = pcall(function()
            local now = os.clock()
            -- (a failed lookup waits 5 s before the next try instead of repeating every pass)
            if ch ~= eqChar or now - eqAt > 30 or (not eqObj and now - eqAt > 5) then
                eqAt, eqChar = now, ch
                lpRef = lpRef or Svc("Players").LocalPlayer
                eqObj = Svc("ReplicatedStorage").Players[lpRef.Name].Status.GameplayVariables.EquippedTool
            end
            return eqObj.Value
        end)
        if not okT then eqObj = nil end
        -- (a gun the game has just removed can fail here too, so this read is protected as well)
        local okI, a = pcall(function() return okT and item and item.Address or 0 end)
        a = okI and a or 0
        if a ~= heldAddr then
            heldAddr = a
            local okA, m = pcall(function() return item and Attr(item, "FireMode") end)
            heldMode = okA and m or nil
            DCUI.Log.event("held " .. tostring(heldMode))
        end
        return heldAddr, heldMode
    end
    local ctrlChar = nil -- the character the controller was found for
    local bootScanned = false
    local rescanAt = nil -- after a respawn: when to scan for the new character's controller
    -- The controller only gets its AimInSpeed field (what every search looks for) the first time
    -- something is equipped after spawning (FPS.equip, line 3405), so nothing can find it before.
    -- false, or the item held when a full scan last missed (0 = nothing held): the full scan then
    -- runs once a different item is in your hands.
    local fullScanOnEquip = false
    local rescanTries = 0

    local on = { ads = false, bob = false, rate = false, mode = false, rec = false, wall = false, recoil = false, bolt = false, kick = false }
    local noBolt = DCUI.Flags["Combat.Weapon Mods.Instant Bolt"]
    local noAnim = DCUI.Flags["Combat.Weapon Mods.No Kick"]
    -- No Kick: every shot plays the gun's "Use" track on the first-person view model,
    -- which swings the gun (and its AimPart, which bullets leave along) for ~0.4 s, so shots
    -- faster than that go off-centre, and it's the Mosin's pre-shot jolt with Instant Bolt. The
    -- gun fire code only touches clientAnimationTracks.Use behind an "if Use" check, so the Use
    -- entry is made nil (type tag 0). Knives call Use:Stop() unchecked, so a table with knife
    -- tracks (Stab / UseAlt) is never touched. Each equip builds a new table, so nothing is put
    -- back: switching off takes effect on the next weapon switch. The table is only written once
    -- its address and node array are the same on two checks 0.5 s apart (fully built).
    local GUN = { Auto = true, Semi = true, ["Bolt Action"] = true, Double = true }
    local animSeen, animDone = {}, nil -- last table seen; the table already handled
    -- Bolt-action guns: the game's bolt cycle reads Use.IsPlaying unchecked, so with Use gone a
    -- bolt cycle errors and leaves the rifle stuck busy (no reload, no fire). Instant Bolt
    -- (FireModeIndex 99) skips the bolt cycle, so a rifle's Use is only cleared while Instant
    -- Bolt is applied, and Instant Bolt then stays applied on that rifle until the next weapon
    -- switch (a new track table), even if switched off.
    local animBolt = false -- the cleared table belongs to a bolt-action rifle
    local function boltKept()
        if not (animBolt and animDone and ctrlTracks) then return false end
        local okP, t = pcall(memory_read, "uintptr", ctrlTracks)
        return okP and t == animDone
    end
    local function stopFireAnim(mode)
        if not (ctrlTracks and GUN[mode]) then animSeen = {} return end
        if mode == "Bolt Action" and not on.bolt then return end
        -- already done for the table in place (no equip since): one read
        if animDone then
            local okD, cur = pcall(memory_read, "uintptr", ctrlTracks)
            if okD and cur == animDone then return end
        end
        if keyAt(ctrlTracks) ~= "clientAnimationTracks" then return end
        local okT, tt = pcall(memory_read, "int", ctrlTracks + 12)
        local okP, t = pcall(memory_read, "uintptr", ctrlTracks)
        if not (okT and tt == 6 and okP and t and t > 0x10000) then return end
        local n = tableSize(t)
        local arr = n and nodeArray(t, n)
        if not arr then return end
        local stable = animSeen.t == t and animSeen.arr == arr and animSeen.n == n
        animSeen = { t = t, arr = arr, n = n }
        if not stable or animDone == t then return end
        local use
        for j = 0, n - 1 do
            local a = arr + j * 32
            local k = keyAt(a)
            if k == "Stab" or k == "UseAlt" then return end
            if k == "Use" then use = a end
        end
        if not use then return end
        local okV, vt = pcall(memory_read, "int", use + 12)
        if okV and vt == 8 and keyAt(use) == "Use" then
            pcall(memory_write, "int", use + 12, 0)
            DCUI.Log.event("fire anim off")
        else
            DCUI.Log.event("fire anim: Use type " .. tostring(vt))
        end
        animDone, animBolt = t, mode == "Bolt Action"
    end
    -- for checking No Kick from the Matcha console: the tracks table in place now and the type of
    -- each entry (8 = an animation track, 0 = cleared)
    DCUI.KickDebug = function()
        local out = {}
        if not ctrlTracks then return out end
        local okP, t = pcall(memory_read, "uintptr", ctrlTracks)
        out.key, out.t, out.done = keyAt(ctrlTracks), okP and t or nil, animDone
        local n = okP and t and tableSize(t)
        local arr = n and nodeArray(t, n)
        for j = 0, (arr and n or 0) - 1 do
            local k = keyAt(arr + j * 32)
            if k then
                local okV, vt = pcall(memory_read, "int", arr + j * 32 + 12)
                out[#out + 1] = k .. "=" .. tostring(okV and vt)
            end
        end
        return out
    end
    DCUI.Loop("weapon mods", function()
        while not DCUI.dead do
          -- one error must not stop every weapon mod for the rest of the session: each pass runs
          -- protected and an error goes to the crash log
          if DCUI.WmLog then DCUI.Log.step("wm pass") end
          local okPass, errPass = pcall(function()
            -- the item in your hands, read once per pass and only when a mod needs it
            -- your character, read at most once per pass and only when something needs it
            local ch = nil
            local function curChar() ch = ch or charAddr() return ch end
            local ha, hm = 0, nil
            if fauto.value or noBolt.value or noAnim.value or animBolt or rescanAt or fullScanOnEquip then
                ha, hm = held(curChar())
            end
            local bolt = hm == "Bolt Action"
            local want = { ads = iads.value, bob = noBob.value, rate = fr.value,
                mode = fauto.value and not bolt, bolt = (noBolt.value or boltKept()) and bolt,
                rec = irec.value, wall = noWall.value, sway = noSway.value,
                recoil = SPRING_MODS.recoil.on(), kick = noAnim.value,
                view = DCUI.GunPos ~= nil and DCUI.GunPos.on.value,
                shots = DCUI.ShotTracers ~= nil and DCUI.ShotTracers.on ~= nil and DCUI.ShotTracers.on.value }
            local any, inUse = false, {}
            for kind, v in pairs(want) do
                if v then any = true; for _, name in ipairs(FIELDS[kind]) do inUse[name] = true end end
            end
            -- checked before anything is applied, so nothing is written into an old character's
            -- controller; with every mod off nothing here reads the game
            -- (a mod switching off still checks first, so its restore never writes into an old controller)
            local wasOn = false
            for _, v in pairs(on) do wasOn = wasOn or v end
            if ctrl and not DCUI.Boot and (any or wasOn) then
                -- a respawn leaves the old character's controller in memory, still readable (so
                -- the key checks pass) but no longer used. The new character's controller is
                -- looked for 0.5 s after it spawns, if a controller mod is still on then: near the
                -- old one first (~0.1 s), the full getgc scan only if that fails. Toggling never scans.
                local alive = curChar() == ctrlChar
                if alive then
                    for kind, v in pairs(want) do
                        if v then for _, name in ipairs(FIELDS[kind]) do
                            if not guard(name) then alive = false end
                        end end
                    end
                end
                if not alive then
                    ctrl, frozen, applied, appliedPct = nil, {}, {}, nil
                    animSeen, animDone, animBolt = {}, nil, false
                    -- same character: the game replaced the controller's table (seen after fast
                    -- weapon switching), the new one is there already, so it is looked for now;
                    -- a respawn's is not built yet and gets the half second
                    rescanAt, rescanTries, fullScanOnEquip = os.clock() + (curChar() == ctrlChar and 0 or 0.5), 0, false
                    DCUI.Log.event("controller lost")
                end
            end
            local triedNear = false
            for kind, v in pairs(want) do
                if on[kind] and not v then restore(kind, inUse) end
                -- a spring mod switched on: hold its cached springs
                if v and not on[kind] and SPRING_MODS[kind] and ctrl and frozen[kind] then applySprings(kind) end
                -- switched on with no controller (you respawned with every mod off): the quick
                -- search only (~0.1 s); the full scan never runs from a toggle
                if v and not on[kind] and not ctrl and not DCUI.Boot and not rescanAt and not fullScanOnEquip and not triedNear then
                    triedNear = true
                    ctrl = findNear()
                    if ctrl then
                        ctrlChar = charAddr()
                    else
                        DCUI:Notify("Weapon Mods", "No weapon controller: reload with a gun out", 4, "warning")
                    end
                end
                -- the Recoil Reduction slider moved while on: put the springs back, apply anew
                if v and kind == "recoil" and frozen.recoil and appliedPct ~= recoilPct.value then
                    releaseSprings(frozen.recoil); applySprings("recoil")
                end
                on[kind] = v
            end
            if ctrl and noAnim.value and not DCUI.Boot then stopFireAnim(hm) end
            -- the respawn scan: once the new character exists, and only if a controller mod is on
            -- (otherwise it's skipped, and switching one on later asks for a reload)
            if rescanAt and not ctrl and not DCUI.Boot and os.clock() >= rescanAt then
                local anyCtrl = noAnim.value or want.ads or want.bob or want.rate or want.mode
                    or want.bolt or want.rec or want.wall or want.recoil or want.view or want.shots or noBolt.value
                if not anyCtrl then
                    rescanAt = nil
                elseif curChar() == 0 or ha == 0 then
                    rescanAt = os.clock() + 0.25 -- still respawning, or nothing equipped yet
                else
                    -- the quick search near the last controller first (~0.1 s); the game may not
                    -- have built the new one yet, so it's tried once a second for 15 s before the
                    -- full scan (Matcha pauses ~10 s) is used. Right after a respawn the held item
                    -- can still read as the old one before anything is equipped; 3 tries gave up
                    -- too early (seen live: two full scans, then the controller turned
                    -- up 8 MB from the last one once the gun was drawn)
                    rescanAt = nil
                    rescanTries = rescanTries + 1
                    ctrl = findNear(true) -- ha ~= 0 here: something is in your hands
                    if not ctrl and rescanTries < 15 then
                        rescanAt = os.clock() + 1
                    elseif not ctrl then
                        fullScanOnEquip = 0 -- the full scan, now (any item in hands counts)
                    end
                    -- (spring mods already on are applied as the controller is found; the field
                    -- mods are written by the next pass's check)
                    ctrlChar = charAddr()
                end
            end
            -- the full scan: behind the loading screen if something is in your hands, else on your
            -- first equip (mods on or not, so switching one on later never needs it); after a
            -- miss it runs again only when a different item is in your hands
            if DCUI.Boot and not bootScanned and not ctrl and curChar() ~= 0 then
                bootScanned = true
                local a = held(curChar())
                if a ~= 0 then ctrl = findController(); ctrlChar = curChar() end
                if not ctrl then fullScanOnEquip = a end
            elseif fullScanOnEquip and not ctrl and not DCUI.Boot and ha ~= 0 and ha ~= fullScanOnEquip then
                DCUI:Notify("Weapon Mods", "Finding your weapon (menu pauses ~10 s)", 3)
                Sleep(0.05) -- real time for the notice to draw before the scan blocks
                ctrl = findController()
                ctrlChar = charAddr()
                if ctrl then
                    fullScanOnEquip = false
                else
                    fullScanOnEquip = ha
                    DCUI:Notify("Weapon Mods", "Weapon not found: trying again on your next weapon switch", 5, "warning")
                end
            elseif fullScanOnEquip and ctrl then
                fullScanOnEquip = false
            end
          end)
          if DCUI.WmLog then DCUI.Log.step("wm done") end
          if not okPass then DCUI.Log.event("weapon mods error: " .. tostring(errPass):sub(1, 150)) end
            -- half a second, cut short when the per-frame Gun Position check found the field dead
            for _ = 1, 10 do
                if wake then break end
                Sleep(0.05)
            end
            wake = false
        end
    end)
end)()

local hitFeed = DCUI:CreateFeed({ max = 8, duration = 4, visible = false, name = "Hit Log" })
local hl = combat:Section("Hit Log", "Right")
local hlOn = hl:Toggle("Enabled", false, function(v) hitFeed:SetVisible(v); DCUI.HitLogOn = v end, "Shows hits as notifications in the top right")
hl:Slider("Max Lines", 8, 1, 3, 15, nil, function(v) hitFeed:SetMax(v) end):DependsOn(hlOn)
hl:Slider("Duration", 4, 0.5, 1, 10, "s", function(v) hitFeed:SetDuration(v) end):DependsOn(hlOn)
local logKills = hl:Toggle("Log Kills", true):DependsOn(hlOn)
local hsCol = hl:Colorpicker("Headshot Color", RGB(220, 80, 80)):DependsOn(hlOn)
local bsCol = hl:Colorpicker("Bodyshot Color", RGB(230, 175, 60)):DependsOn(hlOn)
local kCol = hl:Colorpicker("Kill Color", RGB(235, 235, 235)):DependsOn(hlOn)
hl:Button("Preview", function()
    hitFeed:Push("Headshot  Player123  82 dmg", hsCol.value)
    hitFeed:Push("Bodyshot  Player123  34 dmg", bsCol.value)
    if logKills.value then hitFeed:Push("Killed  Player123", kCol.value) end
end, "Fires sample hits so you can see the layout"):DependsOn(hlOn)

-- Hits come from the game's own counters (ReplicatedStorage.Players.<me>.Status.GameplayVariables
-- .Combat attributes Headshots / Bodyshots, as V4 read them), polled about 7 times a second. The
-- victim is the player at the crosshair (the Target HUD's pick, which it keeps updated while the
-- Hit Log is on); damage is that player's health drop, and a kill is their health reaching 0
-- within 3s of one of our hits. Health is read only for that player and anyone hit in the last 3s.
local HL = { at = 0, base = nil, watch = {}, pend = {} }
local function hlCount(old, new)
    if new == nil or new == old then return 0 end
    if type(new) == "number" then
        -- from empty, a big number is a counter that was already running (we couldn't read it
        -- before), not a burst of hits this instant
        if old == nil then return new <= 3 and new or 0 end
        return math.max(new - (tonumber(old) or 0), 0)
    end
    return 1
end
local function hlPush(kind, n, name, dmg)
    DCUI.Log.event("hit " .. kind .. " " .. tostring(name))
    local txt = kind .. (n > 1 and (" x" .. n) or "") .. (name and ("  " .. name) or "")
        .. (dmg and ("  " .. math.floor(dmg + 0.5) .. " dmg") or "")
    hitFeed:Push(txt, kind == "Headshot" and hsCol.value or bsCol.value)
end
DCUI:AddHud(function(now)
    if not hlOn.value or DCUI.Boot or now - HL.at < 0.15 then return end
    HL.at = now
    DCUI.Log.trace("hl counts")
    local ok, hs, bs = pcall(function()
        local c = HL.node
        if not c then
            local me = Svc("Players").LocalPlayer.Name
            c = Svc("ReplicatedStorage").Players[me].Status.GameplayVariables.Combat
            HL.node = c
        end
        return Attr(c, "Headshots"), Attr(c, "Bodyshots")
    end)
    if not ok then HL.node, HL.base = nil, nil return end
    local base = HL.base
    HL.base = { hs, bs }
    local nH = base and hlCount(base[1], hs) or 0
    local nB = base and hlCount(base[2], bs) or 0

    local th = DCUI.TargetHud
    local cur = th and th.cur
    -- not a player out of render: there is no humanoid of theirs to watch for a hit
    if cur and not cur.ghost then
        local w = HL.watch[cur.uid] or { t = cur }
        w.t, w.untilT = cur, math.max(w.untilT or 0, now + 1)
        HL.watch[cur.uid] = w
        HL.aim, HL.aimAt = w, now
    end
    -- health drops since the last poll; a drop is only claimed by a hit within 0.6s of it
    -- (skipped for this poll if someone just left; hits are still counted)
    DCUI.Log.trace("hl watch")
    local stale = DCUI.TargetsStale()
    local died = {}
    -- only read players still in the Target HUD's list (rebuilt from live players every 0.3s);
    -- reading a character after its player left can read freed memory and crash Matcha
    local live = {}
    if th then for _, e in ipairs(th.list) do live[e] = true end end
    for uid, w in pairs(stale and {} or HL.watch) do
        if now > w.untilT or not live[w.t] then
            HL.watch[uid] = nil
        else
            local okH, h = pcall(function()
                if w.t.dead then return 0 end
                local hp, _, dead = DCUI.HumRead(w.t.haddr)
                if hp == nil then return w.t.hum.Health end
                return dead and 0 or hp
            end)
            if okH and type(h) == "number" and h <= 0 then w.t.dead = true end
            if okH and type(h) == "number" then
                if w.hp and h < w.hp then w.drop, w.dropAt = (w.drop or 0) + (w.hp - h), now end
                if w.hp and w.hp > 0 and h <= 0 then died[#died + 1] = w end
                w.hp = h
            end
        end
    end
    if nH + nB > 0 then
        local w = HL.aim and now - HL.aimAt < 1 and HL.aim or nil
        if w then
            if w.dropAt and now - w.dropAt > 0.6 then w.drop = nil end
            w.hitAt, w.untilT = now, now + 3
        end
        if nH > 0 then HL.pend[#HL.pend + 1] = { kind = "Headshot", n = nH, w = w, at = now } end
        if nB > 0 then HL.pend[#HL.pend + 1] = { kind = "Bodyshot", n = nB, w = w, at = now } end
    end
    -- show a hit once its damage shows up, or after 0.6s without it
    local keep = {}
    for _, p in ipairs(HL.pend) do
        local w = p.w
        if w and w.drop and w.drop > 0 then
            hlPush(p.kind, p.n, w.t.name, w.drop)
            w.drop = nil
        elseif not w or now - p.at > 0.6 then
            hlPush(p.kind, p.n, w and w.t.name)
        else
            keep[#keep + 1] = p
        end
    end
    HL.pend = keep
    if logKills.value then
        for _, w in ipairs(died) do
            if w.hitAt and now - w.hitAt < 3 then
                hitFeed:Push("Killed  " .. w.t.name, kCol.value)
                w.hitAt = nil
            end
        end
    end
end)
end)()

;(function()
-- Target HUD: stat card for the player nearest the crosshair, drawn above hotbar slots 4-6.
-- A 3 Hz collector does the expensive character lookups; the per-frame drawer only projects
-- the cached heads and reads cheap properties. Stats come from ReplicatedStorage.Players.<name>
-- (the same sources V4's Player Info used) and are re-read twice a second for the current target.
local TargetHud = { on = false, list = {}, cur = nil, lostAt = 0, cache = {}, avatars = {}, noFile = {} }
DCUI.TargetHud = TargetHud
-- Someone left (or joined) since the last player scan: a leaver's parts may already be gone, and
-- reading a removed part can close Matcha. Until the next scan, which then runs at once, nothing
-- reads any player's parts. The player list is compared from memory every call (see
-- DCUI.PlayerSig); without offsets, the watchdog's count is compared with the scan's.
function DCUI.TargetsStale()
    local sig = DCUI.PlayerSig and DCUI.PlayerSig()
    if sig ~= nil then
        if sig == false or (TargetHud.scanSig and sig ~= TargetHud.scanSig) then
            TargetHud.rescan = true
            return true
        end
        return false
    end
    local n, seen = DCUI.PlayerCount, TargetHud.scanCount
    if n and seen and n < seen then TargetHud.rescan = true return true end
    return false
end
local TH_FIELDS = { "Avatar", "User", "KD", "Play Time", "Dist", "Reports", "Tool", "Health" }
local TH_KEYS = { User = "user", KD = "kd", ["Play Time"] = "play time", Dist = "dist", Reports = "reports", Tool = "tool" }
-- show: field -> true; rows: the text fields in display order, rebuilt only when Show changes
local function thSetShow(list)
    local show, rows = {}, {}
    for _, f in ipairs(list) do show[f] = true end
    for _, f in ipairs(TH_FIELDS) do if TH_KEYS[f] and show[f] then rows[#rows + 1] = f end end
    TargetHud.show, TargetHud.rows = show, rows
end
thSetShow(TH_FIELDS)

-- A target is marked dead the first time its health reads 0 (here, in the Hit Log or by the
-- aimbot) and its character is never read again: the game removes a dead character, and reading
-- a removed one can close Matcha (the 27 Nov crash; Matcha closed again on 9 Dec straight after a
-- headshot, with the HUD's held-item read, the Hit Log's health read and this still reading it).
local function thHealth(t)
    -- a player out of render has no humanoid on this side: no health to show
    if t.ghost then return nil, nil end
    if t.dead then return 0, t.mhp or 100 end
    local hp, mhp, dead = DCUI.HumRead(t.haddr)
    if hp == nil then hp, mhp = t.hum.Health, t.hum.MaxHealth end
    if dead or (type(hp) == "number" and hp <= 0) then t.dead = true end
    t.mhp = mhp
    return hp, mhp
end
local function thDistance(t, cam)
    if t.ghost then return (t.hpos - cam.Position).Magnitude end
    if t.dead then return t.lastDist or 0 end
    local pos = DCUI.Mem.partPos(t.root)
    if pos then t.lastDist = (pos - cam.Position).Magnitude end
    return t.lastDist or 0
end
local HP_GOOD, HP_MID, HP_LOW = RGB(100, 220, 120), RGB(230, 200, 80), RGB(230, 80, 80)

-- Matcha's HttpGet blocks every script (drawing included) until it returns, so pictures are
-- never fetched from the draw code: a background worker fetches one at a time, current target
-- first, and keeps them on disk so each player's picture is downloaded only once.
local AV_DIR = "DeltaCore/avatars"
pcall(makefolder, AV_DIR)

local function thAvatar(uid) return TargetHud.avatars[uid] end

-- Matcha refuses to write .png; .dat keeps the bytes intact
local function thAvatarFile(uid) return AV_DIR .. "/" .. uid .. ".dat" end
-- a real picture starts with the PNG signature; Roblox's image server sometimes answers with an
-- error text instead ("Hash is not found"), which Drawing.Image can't load ("failed to load
-- image data"), so such replies are neither shown nor saved, and a saved one is downloaded again
function TargetHud.isPng(d) return type(d) == "string" and d:sub(1, 4) == "\137PNG" end

-- Behind the loading screen: load every saved picture for the players in the server and download
-- the rest (one request for the links, then one download each). Each download freezes scripts
-- for ~0.4 s, which is why it happens here and not while playing; later joiners are left to the
-- worker below. Runs only when the Target HUD is on with pictures shown.
function DCUI.PrefetchAvatars()
    local th = TargetHud
    if not (th.on and th.show and th.show.Avatar) then return end
    local Players = Svc("Players")
    local myId = Players.LocalPlayer.UserId
    local missing = {}
    for _, plr in ipairs(Players:GetPlayers()) do
        local id = plr.UserId
        if id ~= myId and not th.avatars[id] then
            local okR, data = pcall(readfile, thAvatarFile(id))
            if okR and th.isPng(data) then
                th.avatars[id] = { state = "ok", data = data }
            else
                missing[#missing + 1] = id
            end
        end
    end
    if #missing == 0 then return end
    local okJ, js = pcall(function()
        return DCUI.Http("https://thumbnails.roblox.com/v1/users/avatar-headshot?userIds="
            .. table.concat(missing, ",") .. "&size=60x60&format=Png&isCircular=false")
    end)
    if not (okJ and type(js) == "string") then return end
    -- raw text: Matcha's JSONDecode cuts user ids above 2^32 down to 32 bits
    for id, _, url in js:gmatch('"targetId":(%d+),"state":"(%a+)","imageUrl":"([^"]*)"') do
        id = tonumber(id)
        if url ~= "" then
            local okI, img = pcall(function() return DCUI.Http(url) end)
            if okI and th.isPng(img) then
                th.avatars[id] = { state = "ok", data = img }
                pcall(writefile, thAvatarFile(id), img)
            end
        end
    end
end

DCUI.Loop("avatars", function()
    local urls = {}
    -- A download freezes Matcha (HttpGet blocks every script: 0.3-0.45 s each, and 971 ms seen
    -- live when the links request and the picture ran back to back as a player came
    -- near the crosshair). So nothing is downloaded while you're aiming or firing (DCUI.Idle:
    -- 1.5 s with both mouse buttons up and no aimbot lock), and while you are idle every player
    -- in the server is fetched, nearest the crosshair first, one request per pass: the picture
    -- is then already there when someone comes into view, instead of being wanted mid-fight.
    while not DCUI.dead do
        local th = TargetHud
        -- features start only once the loading screen is gone
        if not DCUI.Boot and th.on and th.show and th.show.Avatar then
            -- a network failure is tried again after 2 minutes; a player with no picture is not
            local clock = os.clock()
            local function needs(id)
                local a = th.avatars[id]
                return not a or (a.retry and clock >= a.retry)
            end
            -- saved pictures load for everyone (a file read is cheap)
            for _, t in ipairs(th.list) do
                if not th.avatars[t.uid] and not th.noFile[t.uid] then
                    local okR, data = pcall(readfile, thAvatarFile(t.uid))
                    if okR and th.isPng(data) then
                        th.avatars[t.uid] = { state = "ok", data = data }
                    else
                        th.noFile[t.uid] = true
                    end
                end
            end
            local want, seen = {}, {}
            if th.cur then want[1] = th.cur.uid; seen[th.cur.uid] = true end
            for pass = 1, 2 do -- near the FOV circle first, then everyone else
                for _, t in ipairs(th.list) do
                    if not seen[t.uid] and (pass == 2 or t.near) then
                        want[#want + 1] = t.uid
                        seen[t.uid] = true
                    end
                end
            end
            local uid
            if DCUI.Idle(1.5) then
                for _, id in ipairs(want) do if needs(id) then uid = id break end end
            end
            if uid then
                do
                    local gotLinks = false
                    if urls[uid] == nil then
                        gotLinks = true
                        -- one request for the links of every player still missing a picture
                        local missing = {}
                        for _, id in ipairs(want) do
                            if needs(id) and urls[id] == nil and #missing < 30 then missing[#missing + 1] = id end
                        end
                        local okJ, js = pcall(function()
                            return DCUI.Http("https://thumbnails.roblox.com/v1/users/avatar-headshot?userIds="
                                .. table.concat(missing, ",") .. "&size=60x60&format=Png&isCircular=false")
                        end)
                        if okJ and type(js) == "string" and js:find('"data"', 1, true) then
                            -- read the raw text: Matcha's JSONDecode cuts user ids above 2^32 down to 32 bits
                            -- "Pending" = Roblox hasn't made the picture yet; anything else without a link has none
                            for id, state, url in js:gmatch('"targetId":(%d+),"state":"(%a+)","imageUrl":"([^"]*)"') do
                                urls[tonumber(id)] = url ~= "" and url or (state == "Pending" and "pending" or false)
                            end
                            -- players the reply left out (or blocked) have no picture; don't ask again
                            for _, id in ipairs(missing) do if urls[id] == nil then urls[id] = false end end
                        end
                    end
                    local url = urls[uid]
                    local hasLink = url and url ~= "pending"
                    -- a link fetched this pass is used on the next one, so the idle check runs
                    -- again between the two requests
                    if not (gotLinks and hasLink) then
                        local okI, img = false, nil
                        if hasLink then okI, img = pcall(function() return DCUI.Http(url) end) end
                        if okI and th.isPng(img) then
                            th.avatars[uid] = { state = "ok", data = img }
                            pcall(writefile, thAvatarFile(uid), img)
                        elseif url == "pending" then
                            urls[uid] = nil
                            th.avatars[uid] = { state = "fail", retry = os.clock() + 15 }
                        else
                            th.avatars[uid] = { state = "fail", retry = url ~= false and os.clock() + 120 or nil }
                        end
                    end
                    Sleep(0.75)
                end
            end
        end
        Sleep(0.1)
    end
end)

-- Per-player stats, each refreshed only as often as it can change: play time and reports
-- every 10 minutes, KD every minute (kills), the held tool every second. Kept per player,
-- so looking back at someone reloads nothing.
local TH_SLOW, TH_KD, TH_TOOL = 600, 60, 1

local function thStatus(name)
    local r = DCUI.PD.get(name)
    return r and r.status
end

local function thInfo(t, now)
    local c = TargetHud.cache[t.uid]
    if not c then
        c = { info = {}, statusAt = -1e9, slowAt = -1e9, kdAt = -1e9, toolAt = -1e9 }
        TargetHud.cache[t.uid] = c
    end
    -- every read below is marked: Matcha froze inside this function on a target's first card
    -- (trace ended at "th info <name>", before the held-item mark), so the next freeze names the read
    -- The Status folder is looked up by name for every stats read and never kept: this cache is
    -- per user id and outlives a leave, and a kept folder from a player's earlier stay is freed
    -- memory once they rejoin. Matcha's GetAttribute never returned on it (two freezes on
    -- 2026-12-14 ended at "th kd <name>" for players who had joined 6 s and 30 s before, with no
    -- "th status" mark first, so the folder came from before the join).
    local info = c.info
    local slowDue, kdDue = now - c.slowAt > TH_SLOW, now - c.kdAt > TH_KD
    local status
    -- not replicated yet: look again in 2 seconds
    if (slowDue or kdDue) and now - c.statusAt > 2 then
        c.statusAt = now
        DCUI.Log.step("th status " .. tostring(t.name))
        local ok, st = pcall(thStatus, t.name)
        DCUI.Log.step("th status done")
        status = ok and st or nil
        c.seen = status ~= nil
    end
    if not c.seen then return info end
    if status and slowDue then
        c.slowAt = now
        DCUI.Log.step("th played " .. tostring(t.name))
        pcall(function()
            local stats = status.Journey.Statistics
            local tp = Attr(stats, "TimePlayed")
            if type(tp) == "number" then info.play = string.format("%.1fh", tp / 3600) end
        end)
        DCUI.Log.step("th reports " .. tostring(t.name))
        pcall(function()
            -- the attribute is absent when a player has never been reported
            info.reports = DCUI.AttrsOk and tostring(Attr(status.UAC.Reports, "1") or 0) or nil
        end)
        DCUI.Log.step("th reports done")
    end
    if status and kdDue then
        c.kdAt = now
        DCUI.Log.step("th kd " .. tostring(t.name))
        pcall(function()
            local stats = status.Journey.Statistics
            local k, d = Attr(stats, "Kills"), Attr(stats, "Deaths")
            if type(k) == "number" and type(d) == "number" then
                info.kd = string.format("%.2f (%d / %d)", d > 0 and k / d or k, k, d)
            end
        end)
        DCUI.Log.step("th kd done")
    end
    if now - c.toolAt > TH_TOOL then
        c.toolAt = now
        -- the held item is the character's model with an ItemRoot part (guns and melee alike;
        -- worn gear has none). EquippedTool isn't used: on version-70bb79661b974de9 it holds a
        -- null pointer for every player but you, which Matcha reads as "Unreadable_name".
        -- a player out of render has no character here: nothing to read, and no mark written
        local alive = not t.dead and not t.ghost
        if t.ghost then info.tool = nil end
        if alive then info.tool = "none" end
        if alive then DCUI.Log.step("th tool " .. tostring(t.name)) end
        pcall(function()
            if not alive then return end
            local pl = Svc("Players"):FindFirstChild(t.name)
            local ch = pl and pl.Character
            for _, m in ipairs(ch and ch:GetChildren() or {}) do
                if m.ClassName == "Model" and m:FindFirstChild("ItemRoot") then info.tool = m.Name break end
            end
        end)
        if alive then DCUI.Log.step("th tool done") end
    end
    return info
end

local thParts = {} -- uid -> { addr = character address, entry = list entry or nil }

DCUI.Loop("target scan", function()
    while not DCUI.dead do
        local list = {}
        if not DCUI.Boot and (TargetHud.on or DCUI.HitLogOn or DCUI.InvViewOn or DCUI.AimWanted or DCUI.TracersOn) and ctx.cam then
            -- Looking up every player's parts took ~16 ms in one go. Parts are kept per player and
            -- looked up again only when that player's character changes (respawn), and the scan
            -- pauses every few players so it never stalls a frame for long.
            local plist, sig = DCUI.PlayerList()
            local ok = sig ~= false
            -- the first scan after someone joined or left is the one that can meet a player
            -- who is half gone
            local changed = sig ~= TargetHud.scanSig
            if changed then DCUI.Log.step("th scan, list changed, " .. #plist .. " players") end
            local okMe, myId = pcall(function() return Svc("Players").LocalPlayer.UserId end)
            if ok and okMe then
                local found, here = {}, {}
                for i, plr in ipairs(plist) do
                    pcall(function()
                        local uid = plr.UserId
                        if uid == myId then return end
                        here[uid] = true
                        local char = plr.Character
                        local addr = char and char.Address
                        local c = thParts[uid]
                        -- look again on respawn, when the HUD found the head unreadable, or every 2 s
                        -- while a character had no head/root/humanoid yet (caught mid-build on spawn
                        -- or join; without this the player was skipped until their next respawn)
                        local now = os.clock()
                        -- a dead player's character is taken out of workspace but stays their
                        -- Character with its old health (seen live: Parent nil, hp 100)
                        local okP, par = pcall(function()
                            if not addr then return nil end
                            local W = DCUI.World
                            if W and W.Inst and W.Inst.Parent then return DCUI.Mem.parented(addr) end
                            return char.Parent
                        end)
                        if not (okP and par) then
                            if c and c.entry then c.entry.dead = true end
                            thParts[uid] = { addr = addr, at = now }
                            return
                        end
                        if not c or c.addr ~= addr or not addr or (c.entry and c.entry.hpos == false)
                            or (not c.entry and now - (c.at or 0) >= 2) then
                            if not c or c.entry then DCUI.Log.step("th parts " .. uid) end -- a new player or a respawn
                            local head = char and char:FindFirstChild("Head")
                            local hrp = char and char:FindFirstChild("HumanoidRootPart")
                            local hum = char and char:FindFirstChildOfClass("Humanoid")
                            c = { addr = addr, at = now, entry = (head and hrp and hum)
                                and { name = plr.Name, uid = uid, head = head, root = hrp, hum = hum,
                                    haddr = hum.Address } or nil }
                            thParts[uid] = c
                        end
                        if c.entry then found[#found + 1] = c.entry end
                    end)
                    if i % 5 == 0 then Sleep() end
                end
                -- players who left: forget their parts and their stats card. Neither was ever
                -- emptied, so both grew all session and a rejoiner met their old entry (the stats
                -- one is what froze Matcha on 2026-12-14, see thInfo)
                for uid in pairs(thParts) do if not here[uid] then thParts[uid] = nil end end
                for uid in pairs(TargetHud.cache) do if not here[uid] then TargetHud.cache[uid] = nil end end
                list = found
                TargetHud.scanCount = #plist
                TargetHud.scanSig = sig
                if changed then DCUI.Log.step("th scan done") end
            end
        end
        -- keep each player's last head position so the rebuilt list can be used straight away
        local last = {}
        for _, t in ipairs(TargetHud.list) do last[t.uid] = t end
        for _, t in ipairs(list) do
            local o = last[t.uid]
            if o and o.hpos then t.hpos, t.near = o.hpos, o.near end
        end
        if #list ~= #TargetHud.list then
            DCUI.Log.event("th list " .. #list)
            DCUI.Log.traceOpen("th list " .. #TargetHud.list .. " -> " .. #list)
        end
        TargetHud.list = list
        -- every 0.3 s, or straight away once someone has left (see DCUI.TargetsStale)
        TargetHud.rescan = false
        for _ = 1, 6 do
            if TargetHud.rescan or DCUI.dead then break end
            Sleep(0.05)
        end
    end
end)

-- Where a tracer's line ends this frame when head positions are only read 30 times a second
-- (more than 10 players on screen): between reads the point is carried on at the player's speed
-- (measured live: a plain 30-a-second position was 0.49 studs off a moving player on average,
-- the carried one 0.32), and what's left over at each read is eased out over 50 ms.
-- (a DCUI field, not a new local: this chunk is at Luau's 200-local limit)
function DCUI.TracerPoint(t, now)
    local p = t.hpos
    if not t.hvel then return p end
    local age = math.min(now - t.hposAt, 0.1)
    p = p + t.hvel * age
    if t.hslip and age < 0.05 then p = p + t.hslip * (1 - age / 0.05) end
    return p
end

DCUI:AddHud(function(now)
    local th = TargetHud
    local cam, vp = ctx.cam, ctx.vp
    -- also runs with only the Hit Log, Inventory View, aimbot or Tracers on: they need the
    -- target or the players' head positions, not the card
    if not (th.on or DCUI.HitLogOn or DCUI.InvViewOn or DCUI.AimWanted or DCUI.TracersOn) or not cam or not vp then return end
    DCUI.Log.trace("th stale?")
    if DCUI.TargetsStale() then return end
    local cx, cy = vp.X / 2, vp.Y / 2

    -- same radius as the aimbot's FOV, so the card shows whoever the aimbot could lock onto
    local fovRow = DCUI.Flags["Aimbot.Aimbot.FOV"]
    local radius = fovRow and fovRow.value or 150
    -- Reading a part's position costs ~90us; projecting a saved one costs almost nothing. So
    -- every frame each player's last known head position is projected with the current camera
    -- (turning still picks a new target instantly), and positions are re-read 30 times a
    -- second only for players near the FOV circle; everyone else every 0.3 seconds.
    local fresh = now - (th.readAt or 0) >= 1 / 30
    local all = now - (th.allAt or 0) >= 0.3
    -- Tracers: a line to an old position visibly lags, so the players who have a line (everyone
    -- on screen, or just the target) are re-read every frame, ~19 us each. With more than 10 on
    -- screen that drops to 30 times a second and DCUI.TracerPoint fills in between. Players off
    -- screen have no line and stay at 0.3 s.
    local tr = DCUI.Tracers
    local trOn = tr ~= nil and tr.on.value
    local trAll = trOn and tr.who.value[1] == "All"
    local trNow = fresh or (th.onScreen or 0) <= 10
    local onScreen = 0
    if fresh then th.readAt = now end
    if all then th.allAt = now end
    local near2 = 4 * radius * radius
    local best, bestD = nil, radius * radius
    DCUI.Log.trace("th heads")
    for _, t in ipairs(th.list) do
        -- hpos false = the head couldn't be read; leave it until the list is rebuilt
        local lined = trOn and trNow and ((trAll and t.sp) or t == th.cur)
        if t.hpos == nil or (t.hpos and (all or lined or (fresh and t.near))) then
            local ok, pos = pcall(DCUI.Mem.partPos, t.head)
            pos = ok and pos or false
            -- for the tracer: the player's speed from the last two reads, and how far the line's
            -- end was from this new position, so it can glide there instead of jumping
            if trOn and pos and t.hpos and t.hposAt then
                local dt = now - t.hposAt
                local shown = DCUI.TracerPoint(t, now)
                -- under 20 ms apart = read every frame: nothing to fill in
                local vel = dt >= 0.02 and dt < 0.1 and (pos - t.hpos) / dt or nil
                t.hvel = vel and vel.Magnitude < 120 and vel or nil
                local slip = shown - pos
                t.hslip = t.hvel and slip.Magnitude < 3 and slip or nil
            else
                t.hvel, t.hslip = nil, nil
            end
            t.hpos, t.hposAt = pos, now
        end
        local p, vis
        if t.hpos then p, vis = WorldToScreen(trOn and DCUI.TracerPoint(t, now) or t.hpos) end
        t.near = false
        t.sp = vis and p or nil
        if vis then
            onScreen = onScreen + 1
            local dx, dy = p.X - cx, p.Y - cy
            local d = dx * dx + dy * dy
            t.near = d < near2
            if d < bestD then best, bestD = t, d end
        end
    end
    -- Players out of render have no character here, so no entry in the list. With the card on, the
    -- one nearest the crosshair can still be the target, at the server's position for them
    -- (DCUI.ServerPos). Such a target is marked ghost: it has a name, user id and position but no
    -- head, root or humanoid, so the card shows no health and nothing reads its parts.
    -- Who is out of render is worked out when the list or the server's answer changes (a few times
    -- a second), not every frame; a frame only turns each one's position into a screen point.
    local far = nil
    if (th.on or trAll) and DCUI.FarOn then
        local by = DCUI.ServerPos.get()
        if by ~= th.farBy or th.list ~= th.farList then
            th.farBy, th.farList = by, th.list
            local have = {}
            for _, e in ipairs(th.list) do have[e.name] = true end
            far = {}
            for name, sp in pairs(by) do
                if not have[name] and not sp.out then
                    far[#far + 1] = { name = name, uid = sp.uid, wp = Vector3.new(sp.x, sp.y, sp.z) }
                end
            end
            th.far = far
            -- forget the ghost records of players no longer in the answer
            for name in pairs(th.ghosts or {}) do if not by[name] then th.ghosts[name] = nil end end
        end
        far = th.far
        for _, f in ipairs(far) do
            local p, vis = WorldToScreen(f.wp)
            f.sp = vis and p or nil
        end
    end
    if th.on and far then
        th.ghosts = th.ghosts or {}
        for _, f in ipairs(far) do
            if f.sp and f.uid then
                local dx, dy = f.sp.X - cx, f.sp.Y - cy
                local d = dx * dx + dy * dy
                if d < bestD then
                    local g = th.ghosts[f.name]
                    if not g then
                        g = { name = f.name, ghost = true }
                        th.ghosts[f.name] = g
                    end
                    g.uid, g.hpos, g.sp = f.uid, f.wp, f.sp
                    best, bestD = g, d
                end
            end
        end
    end
    th.onScreen = onScreen
    -- keep the card briefly when the crosshair slips off, so it doesn't flicker
    if best then
        th.cur, th.lostAt = best, now
    elseif th.cur and now - th.lostAt > 0.4 then
        th.cur = nil
    end
    local t = th.cur
    -- Tracers: a line from the top, middle or bottom of the screen to each player's head, or
    -- only to the current target (the same player the card shows and the aimbot would take)
    if tr and tr.on.value then
        local from = tr.from.value[1]
        local oy = from == "Top" and 0 or from == "Middle" and cy or vp.Y
        -- the outline is a 3px line drawn underneath
        local edge = tr.outline.value and tr.outlineColor.value
        -- "All" also reaches the players the game has not sent a character for (out of render),
        -- at the server's position for them (DCUI.ServerPos, a second old at most); the ones in
        -- the list above keep their per-frame head position
        if trAll and far then
            for _, f in ipairs(far) do
                if f.sp then
                    if edge then Line(cx, oy, f.sp.X, f.sp.Y, edge, Z.box - 1, 1, 3) end
                    Line(cx, oy, f.sp.X, f.sp.Y, tr.color.value, Z.box)
                end
            end
        end
        for _, e in ipairs(trAll and th.list or { t }) do
            if e.sp then
                if edge then Line(cx, oy, e.sp.X, e.sp.Y, edge, Z.box - 1, 1, 3) end
                Line(cx, oy, e.sp.X, e.sp.Y, tr.color.value, Z.box)
            end
        end
    end
    if not th.on then return end
    if not t then
        -- with the menu open, show where the card sits so it can be moved
        if DCUI.Open then
            local w, h = 360, 40
            local x, y = DCUI.HudPlace("targethud", floor(cx - w / 2), floor(vp.Y - 92 - h), w, h)
            Box3(x, y, w, h, T.Border, T.Bg, Z.note, 0.6)
            Txt("Target HUD (drag to move)", x + w / 2, y + floor((h - FS) / 2), T.Sub, Z.note + 4, true, 0.6)
        end
        return
    end
    if DCUI.TraceLog then DCUI.Log.trace("th info " .. tostring(t.name)) end
    local okI, info = pcall(thInfo, t, now)
    if not okI then info = {} end
    if fresh or th.readUid ~= t.uid then
        th.readUid = t.uid
        DCUI.Log.trace("th health")
        local okH, hp, mhp = pcall(thHealth, t)
        th.hp, th.mhp = okH and hp or nil, okH and mhp or nil
        DCUI.Log.trace("th dist")
        local okD, dist = pcall(thDistance, t, cam)
        -- rebuild the distance text only when the whole number changes
        dist = okD and floor(dist) or nil
        if dist ~= th.distN then th.distN, th.distS = dist, dist and (dist .. "m") or "?" end
    end
    local hp, mhp = th.hp, th.mhp

    local show, rows = th.show, th.rows
    local useAv, useHp = show.Avatar, show.Health
    if #rows == 0 and not useAv and not useHp then return end

    local rowH = FS + 4
    local perCol = (#rows > 1) and math.ceil(#rows / 2) or #rows
    local textH = perCol * rowH
    local avS = useAv and max(rowH * 2, textH) or 0
    local topH = max(textH, avS)
    local w = 360
    local h = 8 + topH + (useHp and ((topH > 0 and 6 or 0) + 12) or 0) + 8
    local x, y = DCUI.HudPlace("targethud", floor(cx - w / 2), floor(vp.Y - 92 - h), w, h)
    local z = Z.note
    Box3(x, y, w, h, T.Border, T.Bg, z)
    Rect(x, y, w, 1, T.Accent, z + 3)

    local ax, ay = x + 8, y + 8
    if useAv then
        local av = thAvatar(t.uid)
        Rect(ax - 1, ay - 1, avS + 2, avS + 2, T.Outer, z + 3)
        if av and av.state == "ok" then Img(av.data, ax, ay, avS, avS, z + 4) else Rect(ax, ay, avS, avS, T.Row, z + 4) end
    end

    if #rows > 0 then
        local left = useAv and (ax + avS + 10) or ax
        local cols = (#rows > 1) and 2 or 1
        local colW = floor((x + w - 8 - left - (cols - 1) * 12) / cols)
        -- values start at one x per column (just past that column's widest label), so they line
        -- up under each other
        local keyW = { [0] = 0, [1] = 0 }
        for i, f in ipairs(rows) do
            local col = (i <= perCol) and 0 or 1
            keyW[col] = max(keyW[col], TW(TH_KEYS[f]))
        end
        for i, f in ipairs(rows) do
            local col = (i <= perCol) and 0 or 1
            local row = (col == 0) and i or (i - perCol)
            local colX = left + col * (colW + 12)
            local yy = ay + (row - 1) * rowH
            local key = TH_KEYS[f]
            Txt(key, colX, yy, T.Dim, z + 5)
            local val
            if f == "User" then val = t.name
            elseif f == "Dist" then val = th.distS
            elseif f == "KD" then val = info.kd or "?"
            elseif f == "Play Time" then val = info.play or "?"
            elseif f == "Reports" then val = info.reports or "?"
            else val = info.tool or "?" end
            local v = fit(val, colW - keyW[col] - 8)
            Txt(v, colX + keyW[col] + 8, yy, T.Text, z + 5)
        end
    end

    if useHp then
        local bx, bw = x + 8, w - 16
        local by = ay + topH + (topH > 0 and 6 or 0)
        Box3(bx, by, bw, 12, T.Border, T.Row, z + 3)
        if type(hp) == "number" and type(mhp) == "number" and mhp > 0 then
            local pct = clamp(hp / mhp, 0, 1)
            Rect(bx + 1, by + 1, (bw - 2) * pct, 10, pct > 0.6 and HP_GOOD or (pct > 0.3 and HP_MID or HP_LOW), z + 6)
            local hi, mi = floor(hp), floor(mhp)
            if hi ~= th.hpN or mi ~= th.mhpN then th.hpN, th.mhpN, th.hpS = hi, mi, hi .. "/" .. mi end
            Txt(th.hpS, bx + bw - 6 - TW(th.hpS), by + floor((12 - FS) / 2), T.Text, z + 7)
        end
    end
end)

local aim = win:Tab("Aimbot")
local am = aim:Section("Aimbot", "Left")
-- rows kept in one table: this block is close to Luau's 200-local limit
local A = {}
A.on = am:Toggle("Enable", false, nil, "Hold the key to lock onto the target nearest your crosshair"):AddKeybind("MB2", "Hold")
A.pred = am:Toggle("Prediction", true, nil, "Leads moving targets and allows for bullet drop")
A.strafe = am:Toggle("Strafe Aware", true, nil, "Leads strafing targets the way they're moving now, not where they were heading"):DependsOn(A.pred)
A.target = am:Dropdown("Target Mode", { "Players" }, { "Players", "NPCs", "Both" }, false, nil, "Who the aimbot targets")
A.mode = am:Dropdown("Aim Mode", { "Head Only" }, { "Head Only", "Body Only", "Adaptive" }, false)
A.fov = am:Slider("FOV", 120, 1, 10, 600, "px")
A.smooth = am:Slider("Smoothness", 4, 0.5, 0, 20, nil, nil, "0 = snaps straight on")
local circle = am:Toggle("Show FOV Circle", true)
local circleColor = am:Colorpicker("Circle Color", T.Accent):DependsOn(circle)
local circleThick = am:Slider("Circle Thickness", 1, 1, 1, 3, "px"):DependsOn(circle)
-- (kept in DCUI, not as new locals: this chunk is at Luau's 200-local limit)
DCUI.Tracers = { on = am:Toggle("Tracers", false, function(v) DCUI.TracersOn = v end, "Draws a line from your screen to players") }
DCUI.Tracers.who = am:Dropdown("Tracer Targets", { "All" }, { "Targets Only", "All" }, false, nil,
    "Targets Only = the player nearest your crosshair inside the FOV"):DependsOn(DCUI.Tracers.on)
DCUI.Tracers.from = am:Dropdown("Tracer From", { "Bottom" }, { "Top", "Middle", "Bottom" }, false):DependsOn(DCUI.Tracers.on)
DCUI.Tracers.color = am:Colorpicker("Tracer Color", RGB(255, 255, 255)):DependsOn(DCUI.Tracers.on)
DCUI.Tracers.outline = am:Toggle("Tracer Outline", true):DependsOn(DCUI.Tracers.on)
DCUI.Tracers.outlineColor = am:Colorpicker("Tracer Outline Color", RGB(0, 0, 0)):DependsOn(DCUI.Tracers.outline)

-- Bullet Tracers: a line along each shot you fire, fading out. A shot is the gun's round count
-- dropping (DCUI.GunBullets). The line is straight along the aim part's look direction (the
-- game's bullet also falls at 70 studs/s^2, under 1 stud over the line's length at rifle speeds;
-- the user chose no curve). Where the bullet stopped isn't known (Matcha's Raycast hit nothing in
-- any direction tried, players and map parts included), so the line runs 400 studs (fixed, the
-- user's choice), or to a player whose head it passes within 3 studs of.
-- Drawn with its own projection, because WorldToScreen gives no position for a point off screen
-- and a line needs both ends. It uses the renderer's view matrix (VisualEngine.ViewMatrix, 16
-- floats, row-major, row 4 = depth; matched WorldToScreen to 0.1 px on 3 points), not
-- Camera.CFrame: while leaning the game writes the camera unrolled and then rolled 14 degrees
-- every frame, and ~5% of reads from outside caught the unrolled one (measured: 965 of 18,187),
-- which made the lines jump. The matrix read the same 55,265 times out of 55,265 while leaned.
-- (kept in DCUI, not as new locals: this chunk is at Luau's 200-local limit)
-- its rows (on, color, time, thick, glow, glowColor) are built in Visuals under Skin Changer;
-- on a Roblox build the offsets don't match, Visuals isn't built and they stay nil (tracers off)
DCUI.ShotTracers = { list = {}, reach = 400 }
-- the gun's muzzle-side position and firing direction from the aim part's memory (its look
-- direction is minus the third column of the rotation; matched the part's LookVector live)
function DCUI.ShotTracers.aim()
    local W = DCUI.World
    local part = DCUI.GunAimPart and DCUI.GunAimPart()
    if not (part and W.ok and W.Part.Primitive and W.Prim.CFrame and W.Prim.Position) then return nil end
    local prim = memory_read("uintptr", part + W.Part.Primitive)
    if not prim or prim == 0 then return nil end
    local rot, pos = memory_read("buffer", prim + W.Prim.CFrame, 36), memory_read("buffer", prim + W.Prim.Position, 12)
    if not (rot and pos and #rot == 36 and #pos == 12) then return nil end
    local m = { string.unpack("<fffffffff", rot) }
    local look = Vector3.new(-m[3], -m[6], -m[9])
    local len = look.Magnitude
    if len ~= len or math.abs(len - 1) > 0.05 then return nil end
    return Vector3.new(string.unpack("<fff", pos)), look
end
function DCUI.ShotTracers.add(now)
    local T = DCUI.ShotTracers
    local origin, look = T.aim()
    if not origin then return end
    local reach = T.reach
    for _, e in ipairs(DCUI.TargetHud.list) do
        if e.hpos then
            local along = (e.hpos - origin):Dot(look)
            if along > 2 and along < reach and (origin + look * along - e.hpos).Magnitude < 3 then reach = along end
        end
    end
    if #T.list >= 60 then table.remove(T.list, 1) end
    T.list[#T.list + 1] = { pts = { origin, origin + look * reach }, at = now }
end
-- the 16 floats that turn a world point into screen x, y (rows 1, 2) and depth (row 4): the
-- renderer's own, or the same thing built from Camera.CFrame where the offsets don't give it
function DCUI.ShotTracers.view(vp)
    local V = DCUI.World and DCUI.World.VE
    if V and V.Pointer and V.ViewMatrix and getbase then
        local ve = memory_read("uintptr", getbase() + V.Pointer)
        local buf = ve and ve ~= 0 and memory_read("buffer", ve + V.ViewMatrix, 64)
        if buf and #buf == 64 then
            local m = { string.unpack("<ffffffffffffffff", buf) }
            local len = math.sqrt(m[13] ^ 2 + m[14] ^ 2 + m[15] ^ 2)
            if len == len and math.abs(len - 1) < 0.05 then return m end
        end
    end
    local cam = ctx.cam
    if not cam then return nil end
    local okC, cf, fov = pcall(function() return cam.CFrame, cam.FieldOfView end)
    if not okC or not cf or type(fov) ~= "number" then return nil end
    local e, l = cf.Position, cf.LookVector
    local ky = 1 / math.tan(math.rad(fov) / 2)
    local r, u = cf.RightVector * (ky * vp.Y / vp.X), cf.UpVector * ky
    return { r.X, r.Y, r.Z, -e:Dot(r), u.X, u.Y, u.Z, -e:Dot(u), 0, 0, 0, 0, l.X, l.Y, l.Z, -e:Dot(l) }
end
DCUI:AddHud(function(now)
    local T = DCUI.ShotTracers
    if not (T.on and T.on.value) then
        if #T.list > 0 then T.list = {} end
        T.left, T.node = nil, nil
        return
    end
    local left, node = DCUI.GunBullets()
    if left and node == T.node and T.left and left < T.left and T.left - left <= 2 then T.add(now) end
    T.left, T.node = left, node
    if #T.list == 0 then return end
    local vp = ctx.vp
    if not vp then return end
    local m = T.view(vp)
    if not m then return end
    local life = T.time.value
    local glow, glowCol, thick = T.glow.value, T.glowColor.value, T.thick.value
    for i = #T.list, 1, -1 do
        local tr = T.list[i]
        local age = now - tr.at
        if age >= life then
            table.remove(T.list, i)
        else
            local a = 1 - age / life
            for j = 1, #tr.pts - 1 do
                local p, q = tr.pts[j], tr.pts[j + 1]
                local pz = m[13] * p.X + m[14] * p.Y + m[15] * p.Z + m[16]
                local qz = m[13] * q.X + m[14] * q.Y + m[15] * q.Z + m[16]
                -- behind the camera: cut the piece off where it crosses just in front of it
                if pz >= 0.2 or qz >= 0.2 then
                    if pz < 0.2 then p = p + (q - p) * ((0.2 - pz) / (qz - pz)); pz = 0.2
                    elseif qz < 0.2 then q = q + (p - q) * ((0.2 - qz) / (pz - qz)); qz = 0.2 end
                    local x1 = (0.5 + (m[1] * p.X + m[2] * p.Y + m[3] * p.Z + m[4]) / pz * 0.5) * vp.X
                    local y1 = (0.5 - (m[5] * p.X + m[6] * p.Y + m[7] * p.Z + m[8]) / pz * 0.5) * vp.Y
                    local x2 = (0.5 + (m[1] * q.X + m[2] * q.Y + m[3] * q.Z + m[4]) / qz * 0.5) * vp.X
                    local y2 = (0.5 - (m[5] * q.X + m[6] * q.Y + m[7] * q.Z + m[8]) / qz * 0.5) * vp.Y
                    -- glow: two wider, fainter passes one layer under the line
                    if glow then
                        Line(x1, y1, x2, y2, glowCol, Z.box - 1, a * 0.2, thick + 6)
                        Line(x1, y1, x2, y2, glowCol, Z.box - 1, a * 0.4, thick + 3)
                    end
                    Line(x1, y1, x2, y2, T.color.value, Z.box, a, thick)
                end
            end
        end
    end
end)

-- the aimbot's FOV circle, centred on the screen with the FOV slider as its radius
DCUI:AddHud(function()
    local vp = ctx.vp
    if not circle.value or not vp then return end
    Circ(vp.X / 2, vp.Y / 2, A.fov.value, circleColor.value, Z.box, 1, circleThick.value)
end)

local adapt = aim:Section("Adaptive H/B", "Right")
adapt:Label("For Aim Mode: Adaptive")
A.hsLimit = adapt:Slider("Headshot Limit", 3, 1, 1, 10, nil, nil, "Headshots in a row before it aims at the body")
A.bodyRec = adapt:Slider("Body Recover", 2.5, 0.5, 0, 10, "s", nil, "How long it aims at the body before going back to the head")

-- Aimbot, V4's way: while the key is held it locks onto the target nearest the crosshair (inside
-- the FOV), aiming at the head (the body for Body Only and Adaptive's body phase), and turns the
-- camera to it; the lock stays until the key is released, and a kill moves it to the next target.
-- Prediction follows the game's own bullet (_bullet.txt): it starts at your character (see
-- bulletOrigin) at the ammo's
-- MuzzleVelocity attribute (so Fast Bullet counts) and every step gains 70 studs/s of downward
-- speed after moving, so after t seconds at step dt it has dropped 35 * t * (t - dt). The aim
-- point is where the target will be when the bullet gets there (its velocity, smoothed, plus
-- Roblox gravity while it's in the air), raised by that drop; the flight time is solved from that
-- raised point. No ping lead: hits are decided on your screen (the client reports the part it
-- hit), so leading by ping would aim ahead of what you see.
;(function()
    local sqrt, abs = math.sqrt, math.abs
    local V3 = Vector3.new
    local BULLET_G, TARGET_G, MAX_V = 70, 196.2, 120
    local S = { lock = nil, acqAt = 0, last = 0, npcs = {}, live = {}, liveOf = nil,
        speed = nil, speedAt = 0, hsRun = 0, bodyUntil = 0, hsBase = nil, hsAt = 0, deadNpc = {} }
    DCUI.Aim = S

    local function has(dd, name)
        local v = dd.value and dd.value[1]
        return v == name or v == "Both"
    end

    -- bullet speed of the next round in the held gun. The game adds and removes the magazine's
    -- LoadedAmmo entries as you shoot and reload, so they're only read when you switch weapon or
    -- every 5 s while not locked on, and never while holding fire (see the frame code below)
    local function heldItem()
        local me = Svc("Players").LocalPlayer.Name
        return Svc("ReplicatedStorage").Players[me].Status.GameplayVariables.EquippedTool.Value
    end
    local function readSpeed(item)
        local RS = Svc("ReplicatedStorage")
        if not item then return nil end
        -- the game fires the LoadedAmmo entry with the highest number first (_fps.txt v_u_150),
        -- from the magazine attachment, or from the gun itself for internal magazines
        local src
        local atts = item:FindFirstChild("Attachments")
        for _, a in ipairs(atts and atts:GetChildren() or {}) do
            if Attr(a, "Slot") == "Magazine" then src = a break end
        end
        src = src or item
        local la = src:FindFirstChild("LoadedAmmo")
        local ammo, top = nil, -1
        for _, n in ipairs(la and la:GetChildren() or {}) do
            local i = tonumber(n.Name) or 0
            if i > top and (Attr(n, "Amount") or 1) > 0 then top, ammo = i, Attr(n, "AmmoType") end
        end
        if not ammo then
            local rw = RS.RangedWeapons:FindFirstChild(item.Name)
            ammo = rw and Attr(rw, "DefaultAmmo")
        end
        local node = ammo and RS.AmmoTypes:FindFirstChild(ammo)
        local mv = node and Attr(node, "MuzzleVelocity")
        return type(mv) == "number" and mv > 0 and mv or nil
    end

    -- NPCs: models with a Humanoid under workspace.AiZones (up to 4 levels down), rebuilt every
    -- 2 s while the aimbot can target NPCs. Vehicles (the heli) have no head or root; their
    -- pilot hitbox Pilots.CollisionPilot, with its own Health attribute, is the target instead.
    DCUI.Loop("npc list", function()
        while not DCUI.dead do
            if not DCUI.Boot and DCUI.AimWanted and has(A.target, "NPCs") then
                local out, n = {}, 0
                local function walk(inst, depth)
                    if depth > 4 then return end
                    local ok, kids = pcall(inst.GetChildren, inst)
                    for _, c in ipairs(ok and kids or {}) do
                        local hum = c:FindFirstChildOfClass("Humanoid")
                        if hum then
                            local okA, addr = pcall(function() return c.Address end)
                            local e = { npc = true, model = c, hum = hum, addr = okA and addr or nil,
                                head = c:FindFirstChild("Head"), root = c:FindFirstChild("HumanoidRootPart") }
                            if not e.head and not e.root then
                                local pilots = c:FindFirstChild("Pilots")
                                e.pilot = pilots and pilots:FindFirstChild("CollisionPilot")
                            end
                            e.dead = e.addr and S.deadNpc[e.addr] or nil
                            if e.head or e.root or e.pilot then out[#out + 1] = e end
                        else
                            walk(c, depth + 1)
                        end
                        n = n + 1
                        if n % 25 == 0 then Sleep() end
                    end
                end
                pcall(function() walk(workspace:FindFirstChild("AiZones"), 0) end)
                S.npcs = out
                local keep = {}
                for _, e in ipairs(out) do if e.addr and S.deadNpc[e.addr] then keep[e.addr] = true end end
                S.deadNpc = keep
                if S.lock and S.lock.npc then
                    local still = false
                    for _, e in ipairs(out) do if e.model == S.lock.model then still = true break end end
                    if not still then S.lock = nil end
                end
            else
                S.npcs = {}
            end
            Sleep(2)
        end
    end)

    -- A target seen dead is never read again: its character is about to be removed, and reading
    -- a removed part can close Matcha. Player entries are per character (a respawn makes a new
    -- one); NPC entries are rebuilt every 2 s, so dead NPC models are remembered by address.
    local function alive(e)
        if e.dead then return false end
        local ok
        if e.pilot and not e.head and not e.root then
            local hp = Attr(e.pilot, "Health")
            ok = type(hp) == "number" and hp > 0
        else
            if not e.haddr then
                local okA, a = pcall(function() return e.hum.Address end)
                e.haddr = okA and a or false
            end
            local hp, _, dead = DCUI.HumRead(e.haddr or nil)
            if hp == nil then ok = e.hum.Health > 0 else ok = not dead end
        end
        if not ok then
            e.dead = true
            if e.npc and e.addr then S.deadNpc[e.addr] = true end
        end
        return ok
    end

    -- players only while they're in the Target HUD's live list (reading a part after its player
    -- left can close Matcha); NPCs only while in the latest NPC list
    local function listed(e)
        if e.npc then
            for _, x in ipairs(S.npcs) do if x.model == e.model then return true end end
            return false
        end
        local list = TargetHud.list
        if S.liveOf ~= list then
            S.live, S.liveOf = {}, list
            for _, x in ipairs(list) do S.live[x] = true end
        end
        return S.live[e] == true
    end

    -- (a config saved with the old "Default" mode counts as Head Only)
    local function modeName()
        local m = A.mode.value and A.mode.value[1]
        if m == "Body Only" or m == "Adaptive" then return m end
        return "Head Only"
    end

    -- the part to aim at on a locked target, by Aim Mode
    local function partOf(e, now)
        if e.pilot and not e.head and not e.root then return e.pilot end
        local m = modeName()
        local body = m == "Body Only" or (m == "Adaptive" and now < S.bodyUntil)
        if body then return e.root or e.head end
        return e.head or e.root
    end

    -- Best target: the part closest to the crosshair inside the FOV, with a small pull toward
    -- nearer targets (V4's score). Only targets whose last known head position is within twice the FOV of the crosshair are
    -- read (~90 us a read); the rest are skipped. Players' head positions are kept up to date by
    -- the Target HUD's frame code (30 times a second near the FOV, every 0.3 s otherwise); an NPC's
    -- is the last one read here, trusted for 0.3 s.
    local function pick(cx, cy, ox, oy, oz, now)
        local fov = A.fov.value
        local fov2 = fov * fov
        local function far(e)
            local p = e.hpos
            if p == false then return true end
            if not p or (e.npc and now - (e.hposAt or 0) > 0.3) then return false end
            local sp, vis = WorldToScreen(p)
            if not vis then return true end
            local dx, dy = sp.X - cx, sp.Y - cy
            return dx * dx + dy * dy > 4 * fov2
        end
        local best, bestScore = nil, math.huge
        local m = modeName()
        local function try(e, part)
            if not part then return end
            local ok, pos = pcall(DCUI.Mem.partPos, part)
            if not ok or not pos then return end
            if e.npc and part == (e.head or e.root or e.pilot) then e.hpos, e.hposAt = pos, now end
            local dx, dy, dz = pos.X - ox, pos.Y - oy, pos.Z - oz
            local wd = dx * dx + dy * dy + dz * dz
            if wd < 4 or wd > 16e6 then return end
            local sp, vis = WorldToScreen(pos)
            if not vis then return end
            local px, py = sp.X - cx, sp.Y - cy
            local d = px * px + py * py
            if d >= fov2 then return end
            local score = d + wd * 0.0002
            if score < bestScore then best, bestScore = e, score end
        end
        local function consider(e)
            if far(e) then return end
            local okA, isAlive = pcall(alive, e)
            if not okA or not isAlive then return end
            if e.pilot and not e.head and not e.root then try(e, e.pilot) return end
            if m == "Body Only" then try(e, e.root or e.head) else try(e, e.head or e.root) end
        end
        if has(A.target, "Players") then
            for _, e in ipairs(TargetHud.list) do consider(e) end
        end
        if has(A.target, "NPCs") then
            for _, e in ipairs(S.npcs) do consider(e) end
        end
        return best
    end

    -- Adaptive: count headshots in a row from the game's Combat counters (as the Hit Log reads
    -- them); a bodyshot breaks the run, and reaching the limit aims at the body for Body Recover
    local function adaptTick(now)
        if modeName() ~= "Adaptive" or now - S.hsAt < 0.15 then return end
        S.hsAt = now
        local ok, hs, bs = pcall(function()
            local me = Svc("Players").LocalPlayer.Name
            local c = Svc("ReplicatedStorage").Players[me].Status.GameplayVariables.Combat
            return tonumber(Attr(c, "Headshots")) or 0, tonumber(Attr(c, "Bodyshots")) or 0
        end)
        if not ok then S.hsBase = nil return end
        local base = S.hsBase
        S.hsBase = { hs, bs }
        if not base then return end
        if bs > base[2] then S.hsRun = 0 end
        if hs > base[1] then
            S.hsRun = S.hsRun + (hs - base[1])
            if S.hsRun >= A.hsLimit.value then
                S.hsRun = 0
                S.bodyUntil = now + A.bodyRec.value
            end
        end
    end

    -- fall: 0..1, how sure it is the target is in the air (from its vertical acceleration, see
    -- the frame code); the drop from Roblox gravity is scaled by it
    local function predict(px, py, pz, vx, vy, vz, ox, oy, oz, speed, step, fall)
        fall = fall or 0
        local t, ax, ay, az = 0, px, py, pz
        for _ = 1, 8 do
            local ty = py + vy * t
            if fall > 0 then ty = math.max(ty - 0.5 * TARGET_G * t * t * fall, py - 30) end
            ax, az = px + vx * t, pz + vz * t
            ay = ty + 0.5 * BULLET_G * t * math.max(t - step, 0)
            local dx, dy, dz = ax - ox, ay - oy, az - oz
            local nt = sqrt(dx * dx + dy * dy + dz * dz) / speed
            if abs(nt - t) < 1e-4 then break end
            t = nt
        end
        return ax, ay, az
    end
    S.predict, S.readSpeed = predict, readSpeed

    -- The game fires along the view model's AimPart (_bullet.txt: p69.CFrame.LookVector), not the
    -- camera. Standing still they match closely on most guns, but the gun's sway lags behind
    -- the camera when it turns (three times as much from the hip as aimed), so when the aimbot
    -- turns the camera the shots go where the gun points. This finds the turn from the camera's
    -- look to the gun's and undoes it on the aim direction, so the gun ends up on the target.
    -- looked up fresh every frame: the game destroys and rebuilds the view model on every weapon
    -- switch and death, and a kept part could be read after it was removed
    -- The part the gun fires along is the one the game's weapon controller holds (see
    -- DCUI.GunAimPart): with a scope on it's the scope's AimPart, which on the R700 pointed about
    -- 0.27 degrees higher than the iron sight's (Item.Offsets.AimPart), so aiming with the iron
    -- sight's direction sent scoped shots over the head at range (about 1.3 studs at 290).
    -- The aim parts in the view model are listed again on a new view model and every 2 s; without
    -- a controller the scope's part is used if there is one, else the iron sight's.
    local function gunLook(cam, now)
        local vm = cam:FindFirstChild("ViewModel")
        local vmAddr = vm and vm.Address
        if vmAddr ~= S.vmAddr then S.vmAddr, S.gFilt, S.gPrev, S.apList = vmAddr, nil, nil, nil end
        if not vm then return nil end
        if not S.apList or now - (S.apListAt or 0) > 2 then
            local list = {}
            for _, d in ipairs(vm:GetDescendants()) do
                local n = d.Name
                if n == "AimPart" or n == "AimPartLong" or n == "AimPartCanted" then
                    list[#list + 1] = { part = d, addr = d.Address, name = n, parent = d.Parent and d.Parent.Name }
                end
            end
            S.apList, S.apListAt = list, now
        end
        local want = DCUI.GunAimPart and DCUI.GunAimPart()
        local pick
        for _, c in ipairs(S.apList) do
            if want then
                if c.addr == want then pick = c break end
            elseif c.parent == "Sight" and (c.name == "AimPartLong" or (c.name == "AimPart" and not pick)) then
                pick = c
            end
        end
        if not pick and not want then
            for _, c in ipairs(S.apList) do if c.parent == "Offsets" and c.name == "AimPart" then pick = c break end end
        end
        if want and not pick then S.apList = nil return nil end -- the controller moved to a part not listed yet
        if S.apPick ~= (pick and pick.addr) then S.apPick, S.gFilt, S.gPrev = pick and pick.addr, nil, nil end
        return pick and pick.part.CFrame.LookVector
    end
    local function unturn(cx, cy, cz, gx, gy, gz, dx, dy, dz)
        local dot = math.clamp(cx * gx + cy * gy + cz * gz, -1, 1)
        local ang = math.acos(dot)
        if ang < 1e-4 then return dx, dy, dz end
        -- axis k = c x g (unit); rotate d by -ang about k (Rodrigues)
        local kx, ky, kz = cy * gz - cz * gy, cz * gx - cx * gz, cx * gy - cy * gx
        local kl = sqrt(kx * kx + ky * ky + kz * kz)
        kx, ky, kz = kx / kl, ky / kl, kz / kl
        local co, si = math.cos(ang), -math.sin(ang)
        local kd = kx * dx + ky * dy + kz * dz
        local xx, xy, xz = ky * dz - kz * dy, kz * dx - kx * dz, kx * dy - ky * dx
        return dx * co + xx * si + kx * kd * (1 - co),
            dy * co + xy * si + ky * kd * (1 - co),
            dz * co + xz * si + kz * kd * (1 - co)
    end

    -- Where the game starts the bullet (FunctionLibraryExtension.GetEstimatedCameraPosition): your
    -- HumanoidRootPart + 1.6 studs up (0.6 crouched), moved 1.18 studs sideways per unit of lean.
    -- That isn't the camera (about half a stud off standing, more crouched or leaning), so the aim
    -- direction and flight time are worked out from here. Your root part is looked up again when
    -- your character changes; crouch and lean are read 4 times a second.
    local function bulletOrigin(now)
        local lp = Svc("Players").LocalPlayer
        local ch = lp.Character
        local addr = ch and ch.Address
        if not addr then S.meRoot = nil return nil end
        if addr ~= S.meChar then
            S.meChar, S.meRoot, S.meAt = addr, ch:FindFirstChild("HumanoidRootPart"), 0
        end
        local root = S.meRoot
        if not root then return nil end
        if now - (S.meAt or 0) > 0.25 then
            S.meAt = now
            local hum = ch:FindFirstChildOfClass("Humanoid")
            S.meUp = (hum and Attr(hum, "Crouch")) and 0.6 or 1.6
            S.meLean = tonumber(Attr(ch, "Leaning")) or 0
        end
        local p = root.Position
        local bx, by, bz = p.X, p.Y + (S.meUp or 1.6), p.Z
        if S.meLean and S.meLean ~= 0 then
            local rv = root.CFrame.RightVector
            local k = S.meLean * 1.18
            bx, by, bz = bx - rv.X * k, by - rv.Y * k, bz - rv.Z * k
        end
        return bx, by, bz
    end

    -- yaw = atan2(-x, -z) and pitch = asin(y) of a direction, in degrees (used to aim with the
    -- mouse while leaning)
    local function yp(x, y, z)
        local l = sqrt(x * x + y * y + z * z)
        return math.deg(math.atan2(-x, -z)), math.deg(math.asin(math.clamp(y / l, -1, 1)))
    end
    local function wrap(d) if d > 180 then return d - 360 elseif d < -180 then return d + 360 end return d end

    DCUI:AddHud(function(now)
        local dt = math.min(math.max(now - S.last, 1 / 240), 0.1)
        S.last = now
        DCUI.AimWanted = A.on.value or (A.on.bind ~= nil and A.on.bind.key ~= "None")
        -- held weapon checked twice a second
        if DCUI.AimWanted and A.pred.value and not DCUI.Boot and now - S.speedAt > 0.5 then
            S.speedAt = now
            local okI, item = pcall(heldItem)
            local okA, addr = pcall(function() return item and item.Address end)
            addr = okI and okA and addr or nil
            local okF, firing = pcall(iskeypressed, 0x01)
            local firingNow = okF and firing
            -- a weapon switch is read straight away (even while locked on), the 5 s refresh only
            -- when not locked on; never while firing
            if not firingNow and (addr ~= S.speedItem or (now - (S.speedRead or 0) > 5 and not S.lock)) then
                S.speedItem, S.speedRead = addr, now
                if addr then
                    DCUI.Log.event("aim ammo read", true)
                    DCUI.Log.step("aim ammo")
                    local okS, sp = pcall(readSpeed, item)
                    DCUI.Log.step("aim ammo done")
                    local was = S.speed
                    S.speed = okS and sp or nil
                    if S.speed ~= was then DCUI.Log.event("aim ammo " .. tostring(S.speed)) end
                else
                    S.speed = nil
                end
            end
        end
        if not A.on.value or DCUI.Open or DCUI.Boot then
            S.lock, S.vx = nil, nil
            return
        end
        DCUI.Log.trace("aim stale?")
        if DCUI.TargetsStale() then S.lock = nil return end
        local cam, vp = ctx.cam, ctx.vp
        if not cam or not vp then return end
        DCUI.Log.trace("aim cam")
        local okC, cf = pcall(function() return cam.CFrame end)
        if not okC or not cf then return end
        local o, look = cf.Position, cf.LookVector
        local ox, oy, oz = o.X, o.Y, o.Z
        adaptTick(now)

        DCUI.Log.trace("aim alive/pick")
        local e = S.lock
        if e then
            local okA, isAlive = pcall(alive, e)
            if not listed(e) or not okA or not isAlive then
                -- the target died or left: move to the next one, or keep looking while the key is held
                e = pick(vp.X / 2, vp.Y / 2, ox, oy, oz, now)
                S.lock, S.vx, S.acqAt = e, nil, now
                DCUI.Log.event("aim next " .. tostring(e and (e.name or "npc")))
                DCUI.Log.traceOpen("aim next " .. tostring(e and (e.name or "npc")))
                if not e then return end
            end
        else
            if now - S.acqAt < 1 / 30 then return end
            S.acqAt = now
            e = pick(vp.X / 2, vp.Y / 2, ox, oy, oz, now)
            S.lock, S.vx = e, nil
            if not e then return end
            DCUI.Log.event("aim lock " .. tostring(e.name or "npc"))
            DCUI.Log.traceOpen("aim lock " .. tostring(e.name or "npc"))
        end

        DCUI.Log.trace("aim origin")
        local okB, bx, by, bz = pcall(bulletOrigin, now)
        if not okB or not bx then bx, by, bz = ox, oy, oz end
        local part = partOf(e, now)
        if DCUI.TraceLog then DCUI.Log.trace("aim pos " .. tostring(e.name or "npc")) end
        local okP, pos = pcall(DCUI.Mem.partPos, part)
        if not okP or not pos then S.lock = nil return end
        -- a target that got behind you is let go rather than whipping the camera round to it
        local _, onScreen = WorldToScreen(pos)
        if not onScreen then S.lock = nil return end
        local ax, ay, az = pos.X, pos.Y, pos.Z
        if A.pred.value then
            DCUI.Log.trace("aim velocity")
            local okV, v = pcall(DCUI.Mem.partVel, e.root or part)
            if okV and v then
                local vx, vy, vz = v.X, v.Y, v.Z
                local m2 = vx * vx + vy * vy + vz * vz
                if m2 > MAX_V * MAX_V then
                    local k = MAX_V / sqrt(m2)
                    vx, vy, vz = vx * k, vy * k, vz * k
                end
                -- Smoothed so a jittery reading doesn't shake the aim: sideways with a half-life
                -- of 50 ms, up/down 120 ms (running over bumps, steps and slopes makes the
                -- vertical speed flick up and down).
                -- In the air is told apart from running up or down a slope by the vertical
                -- acceleration: falling or jumping it's Roblox gravity (-196 studs/s^2), on the
                -- ground it averages ~0. It was a fixed |vertical speed| > 3 before, which
                -- switched the whole gravity drop on and off as runners crossed bumps and slopes,
                -- so the aim snapped down and back up. Now the drop eases in between -60 and -160.
                -- Strafing: the replicated velocity trails a change of direction by the Humanoid's
                -- speed-up time, while its MoveDirection (the player's movement input, Humanoid
                -- 0x134; replicated for other players, matched their velocity's direction live)
                -- turns at once. So the sideways velocity keeps its speed but takes
                -- the input's direction; with no input held the target is stopping, and the lead
                -- is dropped faster. Never read for a target seen dead.
                local stopping = false
                local mdOff = DCUI.World and DCUI.World.Hum and DCUI.World.Hum.MoveDirection
                if A.strafe.value and mdOff and e.hum and not e.dead then
                    DCUI.Log.trace("aim movedir")
                    local okM, mx, mz = pcall(function()
                        local a = (e.haddr or e.hum.Address) + mdOff
                        return memory_read("float", a), memory_read("float", a + 8)
                    end)
                    if okM and type(mx) == "number" and type(mz) == "number" then
                        local mm = sqrt(mx * mx + mz * mz)
                        local h = sqrt(vx * vx + vz * vz)
                        if mm > 0.5 and mm < 1.5 then
                            vx, vz = mx / mm * h, mz / mm * h
                        elseif mm < 0.05 then
                            stopping = true
                        end
                    end
                end
                local rawVy = vy
                if S.vx then
                    local k = 1 - 0.5 ^ (dt / (stopping and 0.02 or 0.05))
                    local ky = 1 - 0.5 ^ (dt / 0.12)
                    vx, vy, vz = S.vx + (vx - S.vx) * k, S.vy + (vy - S.vy) * ky, S.vz + (vz - S.vz) * k
                    local acc = (rawVy - (S.rawVy or rawVy)) / dt
                    S.acc = (S.acc or 0) + (acc - (S.acc or 0)) * (1 - 0.5 ^ (dt / 0.1))
                else
                    S.acc = 0
                end
                S.rawVy = rawVy
                S.vx, S.vy, S.vz = vx, vy, vz
            end
            if S.speed and S.vx then
                local fall = math.clamp((-(S.acc or 0) - 60) / 100, 0, 1)
                ax, ay, az = predict(ax, ay, az, S.vx, S.vy, S.vz, bx, by, bz, S.speed, dt, fall)
            end
        end
        if ax ~= ax or ay ~= ay or az ~= az then return end

        -- the direction the bullet must leave in (from where it starts), then the camera turns so
        -- the gun points that way
        local dx, dy, dz = ax - bx, ay - by, az - bz
        local dist = sqrt(dx * dx + dy * dy + dz * dz)
        if dist < 1e-3 then return end
        dx, dy, dz = dx / dist, dy / dist, dz / dist
        DCUI.Log.trace("aim gun")
        local okG, g = pcall(gunLook, cam, now)
        if okG and g then
            -- The gun's direction in camera space (right, up, forward). Only a settled gun is used:
            -- within 6 degrees of the camera and moving under 0.3 degrees a frame. From the hip the
            -- game lets the gun drift in a free-aim zone of 0.05 rad (2.9 degrees) each way, up to
            -- 4.1 degrees in a corner (_fps.txt swayDeadzone), and it stays there until you aim
            -- down sights (which re-centres it); a 4 degree limit missed the corners. Each shot's
            -- kick and the sprint/reload animations swing it 10-40 degrees for a moment after the
            -- bullet has already left; chasing those swung the camera back and forth. The kept
            -- direction is smoothed (half-life 0.15 s) so the camera's own turning can't feed back.
            local r, u = cf.RightVector, cf.UpVector
            local gx = g.X * r.X + g.Y * r.Y + g.Z * r.Z
            local gy = g.X * u.X + g.Y * u.Y + g.Z * u.Z
            local gz = g.X * look.X + g.Y * look.Y + g.Z * look.Z
            -- while reloading the gun swings through the reload animation, slowly enough to pass
            -- as settled, and the camera chased it (jitter); the kept direction is frozen then
            DCUI.Log.trace("aim reloading")
            local okR, reloading = pcall(function() return DCUI.GunReloading and DCUI.GunReloading() end)
            local settled = gz > math.cos(math.rad(6)) and S.gPrev and not (okR and reloading)
                and (gx - S.gPrev[1]) ^ 2 + (gy - S.gPrev[2]) ^ 2 < math.rad(0.3) ^ 2
            S.gPrev = { gx, gy }
            if settled then
                local f = S.gFilt
                -- a settled gun more than 1 degree from the kept direction has really moved (aiming
                -- in re-centres the free-aim zone, aiming out lets it drift): take it straight away
                -- instead of easing over ~0.3 s with the old offset still applied
                if not f or (gx - f[1]) ^ 2 + (gy - f[2]) ^ 2 > math.rad(1) ^ 2 then
                    S.gFilt = { gx, gy, gz }
                else
                    local k = 1 - 0.5 ^ (dt / 0.15)
                    f[1], f[2], f[3] = f[1] + (gx - f[1]) * k, f[2] + (gy - f[2]) * k, f[3] + (gz - f[3]) * k
                end
            end
            local f = S.gFilt
            if f then
                local wx = r.X * f[1] + u.X * f[2] + look.X * f[3]
                local wy = r.Y * f[1] + u.Y * f[2] + look.Y * f[3]
                local wz = r.Z * f[1] + u.Z * f[2] + look.Z * f[3]
                local wl = sqrt(wx * wx + wy * wy + wz * wz)
                dx, dy, dz = unturn(look.X, look.Y, look.Z, wx / wl, wy / wl, wz / wl, dx, dy, dz)
            end
        else
            S.gFilt, S.gPrev = nil, nil
        end
        ax, ay, az = ox + dx * dist, oy + dy * dist, oz + dz * dist
        -- V4's smoothing (each 60 fps frame moves 1 / (1 + Smoothness) of the way), scaled to the
        -- real frame time so it turns at the same speed at any frame rate
        local alpha = 1 - (1 - 1 / (1 + A.smooth.value)) ^ (dt * 60)
        local cx, cy, cz = ox + look.X * dist, oy + look.Y * dist, oz + look.Z * dist
        local tx, ty, tz = cx + (ax - cx) * alpha, cy + (ay - cy) * alpha, cz + (az - cz) * alpha
        -- Camera.lookAt always levels the camera (no roll). Leaning rolls it (up to ~15 degrees)
        -- and the game puts the roll back only every few frames, so turning with lookAt while
        -- leaning flickered between tilted and level (and writing the roll back ourselves made the
        -- game stack its tilt on top). So while leaning the aim moves the mouse instead and the
        -- game's own camera turns, tilt and all.
        local roll = math.atan2(cf.RightVector.Y, cf.UpVector.Y)
        local leaning = (S.meLean and S.meLean ~= 0) or abs(roll) > math.rad(1)
        if not leaning then
            S.mSent = nil
            DCUI.Log.trace("aim lookAt")
            pcall(cam.lookAt, o, V3(tx, ty, tz))
            return
        end
        -- Moving the mouse right / down lowers both yaw and pitch (see yp). Degrees per pixel (k)
        -- depend on your sensitivity and zoom (measured 0.18 from the hip, ~0.02 aimed in), so k
        -- is learned from how far the camera turned for the last move.
        local curY, curP = yp(look.X, look.Y, look.Z)
        -- learned separately for each field of view (hip, aimed in, each scope), so switching
        -- between them never uses another zoom's k; an unseen zoom starts at the hip value scaled
        -- by its field of view, which can only be too high (moves too small), never too low
        DCUI.Log.trace("aim fov")
        local okF, fov = pcall(function() return cam.FieldOfView end)
        fov = okF and type(fov) == "number" and fov or 70
        local fk = math.floor(fov + 0.5)
        S.mkBy = S.mkBy or {}
        local mk = S.mkBy[fk] or 0.18 * fov / 70
        -- only the move sent on the frame just before counts: after a pause (lock lost, menu open)
        -- the camera has also turned by your own hand, which would teach k the wrong value
        if S.mSent and now - (S.mAt or 0) > 0.1 then S.mSent = nil end
        if S.mSent and S.mFov == fk and abs(S.mSent) >= 3 then
            local ratio = -wrap(curY - S.mYaw0) / S.mSent
            if ratio > 0.005 and ratio < 1 then
                mk = mk + (ratio - mk) * 0.3
            elseif ratio < mk * 0.3 and (S.mWait or 0) < 3 then
                -- the last move hasn't reached the camera yet (Roblox hasn't drawn a frame since):
                -- sending again now would double it, so wait (at most 3 frames)
                S.mWait = (S.mWait or 0) + 1
                return
            end
        end
        S.mWait = 0
        local wantY, wantP = yp(tx - ox, ty - oy, tz - oz)
        S.mkBy[fk], S.mFov = mk, fk
        -- whole pixels only, and nothing under 0.6 px: carrying the leftover fraction made it
        -- step back and forth one pixel (0.18 degrees from the hip) around the target
        local mx = math.clamp(-wrap(wantY - curY) / mk * 0.8, -300, 300)
        local my = math.clamp(-(wantP - curP) / mk * 0.8, -300, 300)
        local ix = abs(mx) < 0.6 and 0 or (mx > 0 and math.floor(mx + 0.5) or -math.floor(-mx + 0.5))
        local iy = abs(my) < 0.6 and 0 or (my > 0 and math.floor(my + 0.5) or -math.floor(-my + 0.5))
        DCUI.Log.trace("aim mouse")
        if ix ~= 0 or iy ~= 0 then pcall(mousemoverel, ix, iy) end
        DCUI.Log.trace("aim end")
        S.mSent, S.mYaw0, S.mAt = ix, curY, now
    end)
end)()

local thSec = aim:Section("Target HUD", "Right")
local thOn = thSec:Toggle("Enabled", false, function(v)
    TargetHud.on = v
    if not v then TargetHud.cur = nil end
end, "Stat card for the player at your crosshair, above the hotbar")
thSec:Dropdown("Show", TH_FIELDS, TH_FIELDS, true, thSetShow, "Pick what the card shows"):DependsOn(thOn)
end)()

local vis = win:Tab("Visuals")
;(function()
-- World overrides. Matcha can't set Lighting properties, so values are written straight into
-- memory at the offsets from getvexor.fyi/offsets.hpp (Theo's offsets.imtheo.lol until it shut
-- down in Dec 2026). If that file was made for a different Roblox version than the one running,
-- nothing is written (a wrong offset corrupts the client).
-- A 20 Hz loop re-applies the overrides because the game keeps changing its own lighting;
-- each original value is saved on first write and put back when the override turns off.
local World = { ok = false, saved = {}, warned = false }

-- Offsets come from the offsets file for the running Roblox version (downloaded once per update, then
-- read from disk). While the running Roblox differs from that file, the check fails and this retries
-- every 10 minutes.
local function wLoadOffsets()
    local okV, running = pcall(getrbxversion)
    -- the last download is kept on disk; it's used as long as it was made for the running Roblox,
    -- so the blocking download only happens once per Roblox update
    local CACHE = "DeltaCore/offsets.txt"
    local okC, raw = pcall(readfile, CACHE)
    if not (okC and type(raw) == "string" and okV and raw:match('ClientVersion%s*=%s*"([^"]+)"') == running) then
        local okF, got = pcall(function() return DCUI.Http("https://getvexor.fyi/offsets.hpp") end)
        if not okF or type(got) ~= "string" or #got < 500 then return false, "couldn't download offsets" end
        raw = got
        if okV and raw:match('ClientVersion%s*=%s*"([^"]+)"') == running then pcall(writefile, CACHE, raw) end
    end
    local dumpVer = raw:match('ClientVersion%s*=%s*"([^"]+)"')
    if not dumpVer or not okV or dumpVer ~= running then
        return false, "offsets are for " .. tostring(dumpVer) .. ", Roblox is " .. tostring(okV and running or "unknown")
    end
    local parsed, ns = {}, nil
    for line in raw:gmatch("[^\n]+") do
        local n = line:match("namespace%s+(%w+)%s*{")
        if n then ns = n; parsed[n] = parsed[n] or {} end
        if ns then
            local k, v = line:match("uintptr_t%s+(%w+)%s*=%s*(0x%x+)")
            -- an offset of 0 is the object's start (its vtable), never a property: Theo's file
            -- lists Humanoid.HipHeight = 0x0 on version-a6be0dc9d0dd480e, and writing a float
            -- there crashed Roblox, so such entries are left out (the feature then stays off)
            local n = tonumber(v)
            if k and n and n > 0 then parsed[ns][k] = n end
        end
        if line:match("^%s*}") then ns = nil end
    end
    if not (parsed.Lighting and parsed.Atmosphere and parsed.ColorCorrectionEffect) then
        return false, "offsets file has no Lighting data"
    end
    World.L, World.A, World.C, World.T, World.B, World.R, World.U, World.M = parsed.Lighting, parsed.Atmosphere, parsed.ColorCorrectionEffect, parsed.Terrain or {}, parsed.BloomEffect or {}, parsed.SunRaysEffect or {}, parsed.BlurEffect or {}, parsed.Misc or {}
    World.S, World.Cam, World.DOF = parsed.Sky or {}, parsed.Camera or {}, parsed.DepthOfFieldEffect or {}
    World.Hum = parsed.Humanoid or {}
    World.PE = parsed.ParticleEmitter or {}
    World.Inst = parsed.Instance or {}
    World.Part, World.Prim, World.Plr = parsed.BasePart or {}, parsed.Primitive or {}, parsed.Player or {}
    World.VE = parsed.VisualEngine or {}
    return true
end

DCUI.World = World

-- Memory versions of instance-tree reads, faster than Matcha's own calls. memory_read("buffer",
-- addr, n) returns n bytes as a string in one call, costing the same as one uintptr read (tested
-- live: 100 reads of 4 KB in 0.42 ms; unmapped memory reads back as zeros), so an
-- instance's whole child array comes back in one read. Offsets: the offsets file's Instance
-- namespace (children container at +0x70 holding start/end; 16-byte entries, the instance pointer
-- first; class descriptor at +0x18). Results are addresses only: Matcha can't make an Instance
-- from an address.
DCUI.Mem = {}
-- A GUI object's own Visible flag, one byte. Not in the offsets file: found by comparing an
-- equipped face shield with it unequipped (Theo's 0x72d doesn't match); still 0 or 1 on all 600
-- objects sampled on version-dd5930ab197f4590. Only ever read. Used by No Visor FX and the map.
DCUI.Mem.GUI_VISIBLE = 0x345

-- A part's position and velocity from memory: BasePart.Primitive, then the primitive's Position
-- and AssemblyLinearVelocity (three floats each). Checked live against the properties for the
-- head and root of 15 players: identical, at 4 us a read against 40 us. A memory read of a part
-- the game has removed returns nil here instead of going through Matcha's property read, which
-- can close Matcha. Each read first checks the part still has a parent and the same primitive.
-- Falls back to the property when the offsets aren't loaded.
DCUI.Mem.prims = setmetatable({}, { __mode = "k" }) -- part -> { address, primitive }
function DCUI.Mem.partVec(part, field)
    local B, Pr, I = World.Part, World.Prim, World.Inst
    local off = Pr and Pr[field]
    if not (off and B.Primitive and I.Parent and B.Primitive > I.Parent) then
        return field == "Position" and part.Position or part.AssemblyLinearVelocity
    end
    local c = DCUI.Mem.prims[part]
    if not c then
        local a = part.Address
        c = { a = a, prim = memory_read("uintptr", a + B.Primitive) }
        DCUI.Mem.prims[part] = c
    end
    local span = B.Primitive - I.Parent
    local head = memory_read("buffer", c.a + I.Parent, span + 8)
    if not head or #head < span + 8 then return nil end
    if c.prim == 0 or string.unpack("<I8", head, 1) == 0 or string.unpack("<I8", head, span + 1) ~= c.prim then
        return nil
    end
    local vec = memory_read("buffer", c.prim + off, 12)
    if not vec or #vec < 12 then return nil end
    local x, y, z = string.unpack("<fff", vec)
    if x ~= x or y ~= y or z ~= z or math.abs(x) > 1e6 or math.abs(y) > 1e6 or math.abs(z) > 1e6 then return nil end
    return Vector3.new(x, y, z)
end
function DCUI.Mem.partPos(part) return DCUI.Mem.partVec(part, "Position") end
function DCUI.Mem.partVel(part) return DCUI.Mem.partVec(part, "AssemblyLinearVelocity") end

-- A player's character address from memory (Player.ModelInstance), and whether an instance is
-- still parented. 0 / false when unknown.
function DCUI.Mem.character(playerAddr)
    local off = World.Plr and World.Plr.ModelInstance
    return off and memory_read("uintptr", playerAddr + off) or 0
end
function DCUI.Mem.parented(addr)
    local off = World.Inst and World.Inst.Parent
    return off ~= nil and addr ~= 0 and memory_read("uintptr", addr + off) ~= 0
end
-- true while the instance at addr still hangs under parentAddr. An item taken out of an inventory
-- between GetChildren and the reads of its name and amount is freed memory, and Matcha itself
-- ends on such a read (crash dump 2026-12-16 14:21:44: an uncaught C++ exception in app.exe
-- during Server Inventory View's read of one player). Without the Parent offset it can't tell
-- and answers true, as before.
function DCUI.Mem.childOf(addr, parentAddr)
    local off = World.Inst and World.Inst.Parent
    if not off or not addr or not parentAddr then return true end
    return memory_read("uintptr", addr + off) == parentAddr
end

-- The player list from memory. Matcha has no PlayerAdded/PlayerRemoving, and GetPlayers costs
-- ~0.33 ms a call (measured live with 20 players), while the Players service's child
-- array (start/end pointers, then the entries) is two reads, ~3 us. DCUI.PlayerSig() returns that
-- array's bytes as a string: any join or leave changes it, so a leave is seen within a frame
-- rather than at the next 0.3 s scan (reading a player who has left can close Matcha), and
-- DCUI.PlayerList() calls GetPlayers only when it changed. nil when the offsets aren't loaded.
DCUI.Pl = { at = -1 }
function DCUI.PlayerSig()
    local P = DCUI.Pl
    local now = os.clock()
    if P.sig and now - P.at < 0.004 then return P.sig, P.n end
    local I = World.Inst
    if not (I and I.ChildrenStart and I.ChildrenEnd and I.ChildrenStride) then return nil end
    if not P.addr then
        local okA, a = pcall(function() return Svc("Players").Address end)
        if not okA or not a then return nil end
        P.addr = a
    end
    local c = memory_read("uintptr", P.addr + I.ChildrenStart)
    local se = memory_read("buffer", c, I.ChildrenEnd + 8)
    -- no bytes back: the game is closing or leaving the server (seen as a burst of HUD errors)
    if not se or #se < I.ChildrenEnd + 8 then P.sig, P.n, P.at = nil, nil, now return false, -1 end
    local st, en = string.unpack("<I8", se, 1), string.unpack("<I8", se, I.ChildrenEnd + 1)
    local n = (en - st) // I.ChildrenStride
    -- outside any real server's size: the service is being torn down (leaving) or the read is off
    if n < 0 or n > 400 then P.sig, P.n, P.at = nil, nil, now return false, -1 end
    P.sig, P.n, P.at = n > 0 and memory_read("buffer", st, n * I.ChildrenStride) or "", n, now
    return P.sig, n
end
-- A humanoid's health, max health and whether it's dead, by memory from its address (Humanoid
-- Health 0x184 / MaxHealth 0x1a0 floats, matching the properties for all 20 players tested live;
-- HumanoidState 0x8a8 -> state id at +0x20, 15 = Dead, 8 Running, 5 Freefall seen
-- live). A memory read of a removed humanoid returns stale numbers instead of closing Matcha, as a
-- property read can, and costs ~2 us against ~25 us. nil when the offsets aren't loaded.
DCUI.HUM_DEAD = 15
function DCUI.HumRead(addr)
    local H = World.Hum
    if not (addr and H and H.Health and H.MaxHealth) then return nil end
    local hp, mhp = memory_read("float", addr + H.Health), memory_read("float", addr + H.MaxHealth)
    local dead = hp <= 0
    if not dead and H.HumanoidState and H.HumanoidStateID then
        local sp = memory_read("uintptr", addr + H.HumanoidState)
        dead = sp ~= 0 and memory_read("int", sp + H.HumanoidStateID) == DCUI.HUM_DEAD
    end
    return hp, mhp, dead
end
function DCUI.PlayerList()
    local P = DCUI.Pl
    local sig = DCUI.PlayerSig()
    if not sig or sig ~= P.listSig or not P.list then
        local ok, l = pcall(function() return Svc("Players"):GetPlayers() end)
        P.list, P.listSig = ok and l or {}, sig or nil
    end
    return P.list, sig
end

-- addresses of an instance's children; {} if anything looks wrong
function DCUI.Mem.children(addr)
    local I = World.Inst
    local cOff, eOff, stride = I.ChildrenStart, I.ChildrenEnd, I.ChildrenStride
    if not (cOff and eOff and stride) then return {} end
    local out = {}
    local okC, c = pcall(memory_read, "uintptr", addr + cOff)
    if not okC or c == 0 then return out end
    local okS, se = pcall(memory_read, "buffer", c, eOff + 8)
    if not okS or #se < eOff + 8 then return out end
    local s, e = string.unpack("<I8", se, 1), string.unpack("<I8", se, eOff + 1)
    local n = (e - s) // stride
    if n <= 0 or n > 100000 then return out end
    local okR, raw = pcall(memory_read, "buffer", s, n * stride)
    if not okR or #raw < n * stride then return out end
    for i = 0, n - 1 do
        local ch = string.unpack("<I8", raw, i * stride + 1)
        if ch ~= 0 then out[#out + 1] = ch end
    end
    return out
end

-- Calls fn(addr, classDescriptor) for root and everything under it, depth-first; stop()
-- returning true ends the walk. One read per instance takes its class descriptor and children
-- container together (they sit 0x58 apart in one header), then one for the container's start/end
-- and one for the child array. Yields once `budget` seconds of work have built up (default 4 ms),
-- so a big tree never holds a frame long: workspace (~9,000-15,000 instances) took 83-115 ms of
-- work this way, against ~440 ms for GetDescendants plus a ClassName read each (tested live;
-- yielding every 2,000 instances instead held frames up to 20 ms). Buffer reads of bad
-- addresses come back as zeros rather than erroring, and a zero descriptor ends that branch.
-- Capped at 300,000 instances in case a freed array reads back garbage.
function DCUI.Mem.walk(root, fn, stop, budget)
    local I = World.Inst
    local cd, co, ce, st = I.ClassDescriptor, I.ChildrenStart, I.ChildrenEnd, I.ChildrenStride
    if not (cd and co and ce and st) or co <= cd then return false end
    budget = budget or 0.004
    local span = co - cd + 8
    local unpack, read, clock = string.unpack, memory_read, os.clock
    local stack, top, count = { root }, 1, 0
    local t = clock()
    while top > 0 and count < 300000 do
        local a = stack[top]
        stack[top] = nil
        top = top - 1
        count = count + 1
        local h = read("buffer", a + cd, span)
        local desc, c = unpack("<I8", h, 1), unpack("<I8", h, span - 7)
        if desc ~= 0 then
            fn(a, desc)
            if c ~= 0 then
                local se = read("buffer", c, ce + 8)
                local s, e = unpack("<I8", se, 1), unpack("<I8", se, ce + 1)
                local n = (e - s) // st
                if n > 0 and n <= 100000 then
                    local raw = read("buffer", s, n * st)
                    for i = 0, n - 1 do
                        local ch = unpack("<I8", raw, i * st + 1)
                        if ch ~= 0 then
                            top = top + 1
                            stack[top] = ch
                        end
                    end
                end
            end
        end
        if clock() - t > budget then
            Sleep(0.001)
            if stop and stop() then return false end
            t = clock()
        end
    end
    return true
end

-- first try now, during the loading screen, because whether Visuals load at all depends on it
local ok, msg = wLoadOffsets()
World.ok, World.msg = ok, not ok and msg or nil
-- offsets made for another Roblox build (an old client, or the file not updated yet for a new one):
-- every Visuals feature writes at build-specific offsets, so none of them is built this session
if not ok and msg:find("^offsets are for") then DCUI.VisualsOff = msg end
if DCUI.Boot and not DCUI.Boot.ready then DCUI.Boot.ready, DCUI.Boot.readyAt, DCUI.Boot.failed = true, tick(), not ok or nil end
if not ok then
    DCUI.Loop("offset retry", function()
        while not DCUI.dead do
            -- each retry is a blocking download, so every 10 minutes
            for _ = 1, 6000 do
                if DCUI.dead then return end
                Sleep(0.1)
            end
            local ok2, msg2 = wLoadOffsets()
            if ok2 then
                if DCUI.VisualsOff then
                    DCUI:Notify("Visuals", "Offsets for this Roblox version are out, reload DeltaCore to turn Visuals on", 6, "success")
                else
                    if World.warned then DCUI:Notify("World", "Offsets updated, overrides are on again", 4, "success") end
                    World.ok, World.msg, World.warned = true, nil, false
                end
                return
            end
            World.msg = msg2
        end
    end, true)
end
end)()

if not DCUI.VisualsOff then (function()
local World = DCUI.World
local world, atmo = vis:MultiSection({ "World", "Atmosphere" }, "Left")
local noFog = world:Toggle("No Fog", false, nil, "Clears the fog and atmosphere haze")
local noGrass = world:Toggle("No Grass", false, nil, "Turns off terrain grass")
local noBloom = world:Toggle("No Bloom", false, nil, "Turns off Lighting bloom")
local noRays = world:Toggle("No Sun Rays", false, nil, "Turns off Lighting sun rays")
local noInvBlur, noUnderwater, noAdsBlur -- these toggles live in the Camera section further down
local noWeather = world:Toggle("No Rain / Snow", false, nil, "Zeroes the game's rain and snow amounts")
-- Neon Water and Clear Water can't both be on: turning one on turns the other off
local neon = world:Toggle("Neon Water", false, function(v)
    if v and World.clearWater and World.clearWater.value then World.clearWater:Set(false) end
end, "Recolours the water")
local waterColor = world:Colorpicker("Water Color", RGB(70, 200, 255)):DependsOn(neon)
local skyRot = world:Slider("Sky Rotation", 0, 1, 0, 360, nil, nil, "Turns the skybox; 0 leaves the game's sky")

local noShadows = world:Toggle("No Shadows", false, nil, "Turns off shadows")
World.fullbright = world:Toggle("Fullbright", false, nil, "Lights everything evenly, even at night")
-- kept on World, not a new local: this chunk is at Luau's 200-local limit
World.clearWater = world:Toggle("Clear Water", false, function(v)
    if v and neon.value then neon:Set(false) end
end, "Flat, see-through water with no waves")
-- No Particles: every ParticleEmitter's Lifetime (a NumberRange, two floats; ParticleEmitter.Lifetime
-- from the offsets file, 0x50c on version-70bb79661b974de9, read sensibly on 200 of 200) is set to
-- 0, so no particle lives long enough to show. The game's effect templates in ReplicatedStorage
-- (muzzle flash, impacts, casings) are done once when switched on; the game copies them for each
-- shot, so the copies come out at 0 too. The map's own emitters (fires, candles, smoke) are found
-- every 5 s, a slice at a time. Tested live: 468 emitters, flash, smoke and fires gone.
-- Switching off or unloading puts each one back, only for emitters seen in the latest scan and
-- only where memory still holds its 0, so an emitter the game removed is never written.
;(function()
    local noPart = world:Toggle("No Particles", false, nil, "Removes muzzle flash, smoke, sparks, fire and other particle effects")
    local held = {} -- address of Lifetime -> { lo, hi }
    local pDesc -- ParticleEmitter's class descriptor, from the first emitter the full scan finds
    local function hold(a, seen)
        seen[a] = true
        if held[a] then return end
        local lo, hi = memory_read("float", a), memory_read("float", a + 4)
        if lo >= 0 and hi >= lo and hi < 100 and hi > 0 then
            held[a] = { lo, hi }
            memory_write("float", a, 0)
            memory_write("float", a + 4, 0)
        end
    end
    local function scan(root, seen)
        local off = World.PE and World.PE.Lifetime
        if not off then return end
        local okD, all = pcall(function() return root:GetDescendants() end)
        if not okD then return end
        for i, d in ipairs(all) do
            if not noPart.value or DCUI.dead then return end
            pcall(function()
                if d.ClassName == "ParticleEmitter" then
                    if not pDesc and World.Inst.ClassDescriptor then
                        pDesc = memory_read("uintptr", d.Address + World.Inst.ClassDescriptor)
                    end
                    hold(d.Address + off, seen)
                end
            end)
            if i % 1500 == 0 then Sleep() end
        end
    end
    -- the workspace rescan by memory (see DCUI.Mem.walk): about 4-5x faster than scan()
    local function memScan(seen)
        local off = World.PE and World.PE.Lifetime
        if not off then return end
        local okA, root = pcall(function() return workspace.Address end)
        if not okA then return end
        pcall(DCUI.Mem.walk, root, function(a, desc)
            if desc == pDesc then pcall(hold, a + off, seen) end
        end, function() return not noPart.value or DCUI.dead end)
    end
    local function restore()
        for a, v in pairs(held) do
            local okL, lo = pcall(memory_read, "float", a)
            local okH, hi = pcall(memory_read, "float", a + 4)
            if okL and okH and lo == 0 and hi == 0 then
                pcall(memory_write, "float", a, v[1])
                pcall(memory_write, "float", a + 4, v[2])
            end
        end
        held = {}
    end
    DCUI.Loop("no particles", function()
        local on, rsSeen = false, {}
        while not DCUI.dead do
            if noPart.value and not DCUI.Boot then
                if not on then
                    on, rsSeen = true, {}
                    scan(Svc("ReplicatedStorage"), rsSeen)
                end
                local seen = {}
                if pDesc and pDesc ~= 0 then memScan(seen) else scan(workspace, seen) end
                -- forget map emitters that have gone (never read again); templates stay held
                for a in pairs(held) do if not seen[a] and not rsSeen[a] then held[a] = nil end end
                -- the walk over the whole workspace was 101 ms of every second at a 5 s rescan (41% of
                -- all DeltaCore work, 30 s profile on 2026-12-16), so it is done every 20 s: a new
                -- effect can show for up to that long
                for _ = 1, 200 do if not noPart.value or DCUI.dead then break end Sleep(0.1) end
            else
                if on then on = false restore() end
                Sleep(0.25)
            end
        end
        if not DCUI.serverLeft then restore() end
    end)
end)()

local fogCol = atmo:Toggle("Custom Fog Color", false, nil, "Recolours the fog")
local fogColor = atmo:Colorpicker("Fog Color", RGB(190, 200, 210)):DependsOn(fogCol)
local customAtmo = atmo:Toggle("Custom Atmosphere", false, nil, "Sets the sky's density, haze and glare")
local density = atmo:Slider("Density", 0.3, 0.05, 0, 1):DependsOn(customAtmo)
local haze = atmo:Slider("Haze", 1, 0.1, 0, 10):DependsOn(customAtmo)
local glare = atmo:Slider("Glare", 0, 0.1, 0, 10):DependsOn(customAtmo)
local tint = atmo:Toggle("Color Tint", false, nil, "Tints the screen and sets contrast")
local tintColor = atmo:Colorpicker("Tint Color", RGB(255, 235, 215)):DependsOn(tint)
local contrast = atmo:Slider("Contrast", 0, 0.05, -1, 1):DependsOn(tint)

local function wReadField(base, off, kind)
    if kind == "color" then
        return { memory_read("float", base + off), memory_read("float", base + off + 4), memory_read("float", base + off + 8) }
    end
    return memory_read(kind, base + off)
end

local function wWriteField(base, off, kind, v)
    if kind == "color" then
        local r, g, b
        if type(v) == "table" then r, g, b = v[1], v[2], v[3] else r, g, b = v.R, v.G, v.B end
        memory_write("float", base + off, r)
        memory_write("float", base + off + 4, g)
        memory_write("float", base + off + 8, b)
    else
        memory_write(kind, base + off, v)
    end
end

local WEATHER = { "LightRain", "HeavyRain", "LightSnow", "HeavySnow" }

-- Finding these objects costs ~7.6ms for the full set (FindFirstChild / OfClass are slow on
-- Matcha), so each object's address is looked up only when a toggle needs it and then kept
-- for 2 seconds. Groups: L Lighting, A Atmosphere, P PostEffects, T Terrain, B bloom,
-- R sun rays, U inventory blur, S sky, W water blur, D water depth of field, Q aiming depth of
-- field, plus the weather
-- NumberValues by name.
local Lighting = game:GetService("Lighting")
local BASE_FIND = {
    L = function() return Lighting end,
    A = function() return Lighting:FindFirstChild("Atmosphere") end,
    P = function() return Lighting:FindFirstChild("PostEffects") end,
    T = function() return workspace:FindFirstChildOfClass("Terrain") end,
    B = function() return Lighting:FindFirstChildOfClass("BloomEffect") end,
    R = function() return Lighting:FindFirstChildOfClass("SunRaysEffect") end,
    U = function() return Lighting:FindFirstChild("InventoryBlur") end,
    W = function() return Lighting:FindFirstChild("WaterBlur") end,
    D = function() return Lighting:FindFirstChild("DDOF") end,
    Q = function() return Lighting:FindFirstChild("ADS_DOF") end,
    S = function() return Lighting:FindFirstChildOfClass("Sky") end,
}
for _, n in ipairs(WEATHER) do
    -- the weather script reads its rain/snow amounts from these NumberValues
    BASE_FIND[n] = function()
        local ws = Lighting:FindFirstChild("WeatherStatus")
        local fx = ws and ws:FindFirstChild("WeatherEffects")
        local f = fx and fx:FindFirstChild(n)
        return f and f:FindFirstChild("Rate")
    end
end

local baseCache = {}
local wBases = setmetatable({}, { __index = function(_, g)
    local now = tick()
    local c = baseCache[g]
    if not c or now >= c.until_ then
        local ok, inst = pcall(BASE_FIND[g])
        -- spread the refreshes so the groups don't all look up in the same pass
        c = { addr = ok and inst and inst.Address or nil, until_ = now + 2 + math.random() * 0.5 }
        baseCache[g] = c
    end
    return c.addr
end })

-- key -> { group, offset, kind, value, mode, check gap, keep first value, yield to the game,
-- tell the renderer };
-- one key per field so overlapping toggles can't fight.
-- mode: nil = write every pass, true = write when switched on or the value changes,
-- "guard" = read every pass (or every w[6] seconds) and rewrite only when the game changed it;
-- w[7] = on switch-off, restore the value from before switching on instead of the game's latest
local function wDesired()
    local L, A, C, T, B, R, U = World.L, World.A, World.C, World.T, World.B, World.R, World.U
    local d = {}
    if noWeather.value and World.M.Value then
        -- guarded: the server sets these when rain or snow starts; one write puts them back to 0
        -- checked once a second: rain starting a moment late doesn't matter
        for _, n in ipairs(WEATHER) do d[n] = { n, World.M.Value, "double", 0, "guard", 1 } end
    end
    if neon.value and T.WaterColor then d.Water = { "T", T.WaterColor, "color", waterColor.value, true } end
    if skyRot.value ~= 0 and World.S.SkyboxOrientation then
        d.SkyRot = { "S", World.S.SkyboxOrientation, "float", skyRot.value, true }
    end
    if noBloom.value then d.Bloom = { "B", B.Enabled, "byte", 0, true } end
    if noRays.value then d.Rays = { "R", R.Enabled, "byte", 0, true } end
    -- Clear Water: Terrain WaterWaveSize to 0 and WaterTransparency to 5 (the offsets file's
    -- Terrain fields; the game has 0.1 and 0.7). Past 1 is outside Roblox's range but memory
    -- takes it: 5 looked the most gone of 11 settings tested live (1 still showed).
    -- Reflectance is left alone: at 0 the surface shows
    -- its own colour flat (tested live: a solid white sheet with Neon Water's white),
    -- which is what made it look solid. Transparency shares No Underwater FX's key.
    if World.clearWater and World.clearWater.value and T.WaterWaveSize then
        d.WaterWave = { "T", T.WaterWaveSize, "float", 0, true }
        d.WaterClear = { "T", T.WaterTransparency, "float", 5, "guard" }
    end
    if noUnderwater and noUnderwater.value then
        -- the game raises these when you go underwater; guarded so they're put back each time
        d.WaterBlur = { "W", U.Size, "float", 0, "guard" }
        d.WaterFar = { "D", World.DOF.FarIntensity, "float", 0, "guard" }
        d.WaterNear = { "D", World.DOF.NearIntensity, "float", 0, "guard" }
        -- the game turns the water nearly opaque underwater, which is the haze past a short distance
        d.WaterClear = { "T", T.WaterTransparency, "float", (World.clearWater and World.clearWater.value) and 5 or 1, "guard" }
    end
    if noAdsBlur and noAdsBlur.value then
        -- the game switches this on when you aim; switching No ADS Blur off puts back "off"
        -- (w[7]), not the on the game last set, so the blur doesn't stick until the next aim
        d.AdsBlur = { "Q", World.DOF.Enabled, "byte", 0, "guard", nil, true }
    end
    if noInvBlur and noInvBlur.value then
        d.BlurOn = { "U", U.Enabled, "byte", 0, true }
        d.BlurSize = { "U", U.Size, "float", 0, true }
    end
    -- Terrain.Decoration isn't in the dump; it is the byte right after WaterWaveSpeed (found by testing)
    if noGrass.value and T.WaterWaveSpeed then d.Grass = { "T", T.WaterWaveSpeed + 4, "byte", 0, true } end
    if noShadows.value then d.Shadows = { "L", L.GlobalShadows, "byte", 0, true } end
    if World.fullbright and World.fullbright.value and L.Ambient then
        -- Lighting.Ambient to white (the game has 25; 255 was picked live over 128,
        -- 178 and added exposure). In a raid the game's day/night script sets OutdoorAmbient
        -- every frame (a write was back to the game's value within 0.1 s), so the picked look
        -- came from Ambient, which the game leaves alone. Guarded anyway.
        d.Ambient = { "L", L.Ambient, "color", { 1, 1, 1 }, "guard", nil, nil, nil, true }
        -- The lobby has no such script (read live: OutdoorAmbient 0.275, untouched for 3 s after
        -- a write) and is lit by OutdoorAmbient, so Ambient alone changes nothing there. w[8]:
        -- written once, and left to the game for good the first time the game changes it back.
        if L.OutdoorAmbient then d.OutdoorAmbient = { "L", L.OutdoorAmbient, "color", { 1, 1, 1 }, "guard", nil, nil, true, true } end
    end
    if fogCol.value then d.Fog = { "L", L.FogColor, "color", fogColor.value } end
    if customAtmo.value then
        d.Density = { "A", A.Density, "float", density.value }
        d.Haze = { "A", A.Haze, "float", haze.value }
        d.Glare = { "A", A.Glare, "float", glare.value }
    end
    -- after Custom Atmosphere, so No Fog wins Density / Haze when both are on
    if noFog.value then
        -- "guard": this pass takes the fields over and gives them back; World.fogGroup does
        -- the fast rewriting while the game is changing them
        d.FogEnd = { "L", L.FogEnd, "float", 1e8, "guard" }
        d.FogStart = { "L", L.FogStart, "float", 1e8, "guard" }
        d.Density = { "A", A.Density, "float", 0, "guard" }
        d.Haze = { "A", A.Haze, "float", 0, "guard" }
        d.AtmoOffset = { "A", A.Offset, "float", 0, "guard" }
    end
    if tint.value then
        d.Tint = { "P", C.TintColor, "color", tintColor.value }
        d.Contrast = { "P", C.Contrast, "float", contrast.value }
        d.TintOn = { "P", C.Enabled, "byte", 1 }
    end
    return d
end

local function wAnyOn()
    return skyRot.value ~= 0 or noFog.value or noShadows.value or noGrass.value or neon.value or noBloom.value or noRays.value or noWeather.value or (noInvBlur and noInvBlur.value)
        or (noUnderwater and noUnderwater.value) or (noAdsBlur and noAdsBlur.value)
        or fogCol.value or customAtmo.value or tint.value or (World.clearWater and World.clearWater.value)
        or (World.fullbright and World.fullbright.value)
end

local function wSame(a, b)
    if type(a) == "number" and type(b) == "number" then return math.abs(a - b) < 1e-4 end
    local ar = type(a) == "table" and a or { a.R, a.G, a.B }
    local br = type(b) == "table" and b or { b.R, b.G, b.B }
    for i = 1, 3 do if math.abs(ar[i] - br[i]) > 1e-4 then return false end end
    return true
end

-- Give the original value back. A write-once field the game has since changed itself (new
-- weather, say) is left alone, so switching off never undoes the game's newer value.
-- The object addresses are cached for ~2s, and the game can replace an object (weather, effects)
-- in that time. Writing to a replaced object's address writes into freed memory, so every write
-- first checks the address is still that object's (a fresh lookup; writes are rare).
-- A check stays good for 0.5s: when the game fights a field every frame (fog density during
-- weather changes) that's 2 lookups a second instead of 20.
-- (kept in World, not as new locals: this chunk is at Luau's 200-local limit)
World.checked = {}
function World.live(group, base)
    local wChecked = World.checked
    local now = os.clock()
    local c = wChecked[group]
    if c and c.base == base and now < c.until_ then return true end
    local ok, inst = pcall(BASE_FIND[group])
    local live = ok and inst and inst.Address == base
    if live then wChecked[group] = { base = base, until_ = now + 0.5 } else baseCache[group], wChecked[group] = nil, nil end
    return live
end

-- No Fog fast path. The game leaves the fog alone until the weather starts changing, then
-- rewrites it every frame, and the 20-a-second pass below lets fog through between checks
-- (it flashes). So: one small read of the Atmosphere per screen frame while calm, and once the
-- game is seen changing a fog value, every RenderStepped call and a 1ms loop check and rewrite
-- until 2s pass with no change. Only fields the World pass has already taken over are touched, and the value
-- the game last set is kept as the one to give back when No Fog is switched off.
World.fog = {
    next = 0, burstUntil = 0, span = {},
    want = { A = 0, L = 1e8 },
    -- saved key -> offset name, per object
    A = { Density = "Density", Haze = "Haze", AtmoOffset = "Offset" },
    L = { FogEnd = "FogEnd", FogStart = "FogStart" },
}
function World.fogGroup(group, now)
    local F, offs = World.fog, World[group]
    local base = wBases[group]
    if not base then return end
    local span = F.span[group]
    if not span then
        local lo, hi
        for _, name in pairs(F[group]) do
            local o = offs[name]
            if not o then return end
            lo, hi = math.min(lo or o, o), math.max(hi or o, o)
        end
        span = { lo = lo, size = hi - lo + 4 }
        F.span[group] = span
    end
    local buf = memory_read("buffer", base + span.lo, span.size)
    if not buf or #buf < span.size then return end
    local want, live = F.want[group], nil
    for key, name in pairs(F[group]) do
        local sv = World.saved[key]
        local cur = string.unpack("<f", buf, offs[name] - span.lo + 1)
        if sv and sv.base == base and sv.wrote == want and cur == cur and math.abs(cur - want) > 1e-4 then
            if live == nil then live = World.live(group, base) end
            if not live then return end
            sv.orig = cur
            memory_write("float", base + offs[name], want)
            F.burstUntil = now + 2
        end
    end
end
-- One check of the Atmosphere, plus Lighting's fog distances while the game is fighting.
-- Starts the 1ms loop when a fight begins: RenderStepped alone leaves gaps of up to ~30ms
-- (measured), and both together cleared a rewritten value in under half a millisecond on average.
function World.fogPass(now)
    local F = World.fog
    local ok, err = pcall(World.fogGroup, "A", now)
    if ok and now < F.burstUntil then ok, err = pcall(World.fogGroup, "L", now) end
    if not ok and not F.failed then
        F.failed = true
        DCUI.Log.event("no fog fast path: " .. tostring(err))
    end
    if now < F.burstUntil and not F.loop then
        F.loop = true
        DCUI.Log.step("fog burst")
        task.spawn(function()
            while not DCUI.dead and noFog.value and os.clock() < F.burstUntil do
                World.fogPass(os.clock())
                Sleep(0.001)
            end
            F.loop = false
        end)
    end
end
World.fog.conn = RunService.RenderStepped:Connect(function()
    local F = World.fog
    if DCUI.dead then
        if F.conn then pcall(function() F.conn:Disconnect() end); F.conn = nil end
        return
    end
    if not noFog.value or DCUI.Boot or not World.ok then return end
    local now = os.clock()
    if now >= F.burstUntil and now < F.next then return end
    F.next = now + 1 / 144
    World.fogPass(now)
end)

-- Ambient and OutdoorAmbient written from outside only reach the picture once the renderer
-- recalculates its lighting. In a raid the game's day/night script causes that every frame; the
-- lobby has nothing that does, so Fullbright changed the values and nothing on screen (Matcha's
-- own Ambience did light it, with the same two values). The renderer keeps a set of
-- "recalculate" bits, and writing 16 there makes the game redo its ambient terms from Lighting
-- and clear the bit within a frame (watched live: its ambient term went 0.0435 -> 1.0435, as
-- with Matcha's Ambience, and the lobby lit up; written again after putting the lights back, it
-- went dark again).
-- These four offsets are not in the offsets file: found live on version-70bb79661b974de9 by
-- watching what Matcha's Ambience changes. So the chain is checked on every use and nothing is
-- written unless it holds: VisualEngine+lighting must be the Lighting instance, the scene
-- block must have 1.0 in its two alpha slots, and the bits must be a small flag value.
-- version-dd5930ab197f4590 (2026-12-16): lighting and scene unchanged; the alpha slots and the
-- second block moved down by 8 (were 0x378, 0x388 and 0x710). Checked live: the bit set through
-- +0x708 clears itself and the ambient terms at scene+0x364..0x36c go 0.0435 <-> 1.0435 with
-- Fullbright; through +0x710 the bit stays set and nothing changes.
-- The slots checked for 1.0 are the fourth floats of the colours at +0x364 and +0x384. The one
-- between them (+0x380) is 1.0 in the lobby but read 0.9561 in a raid, which failed the check
-- there, so it is not used.
World.RELIGHT = { lighting = 0xc68, scene = 0xbe8, alpha = { 0x370, 0x390 }, second = 0x708, bits = 0x8, bit = 16 }
function World.relight()
    local V, R = World.VE, World.RELIGHT
    if not (V and V.Pointer and getbase) then return false end
    local ve = memory_read("uintptr", getbase() + V.Pointer)
    if not ve or ve == 0 or memory_read("uintptr", ve + R.lighting) ~= Lighting.Address then return false end
    local scene = memory_read("uintptr", ve + R.scene)
    if not scene or scene == 0 then return false end
    for _, off in ipairs(R.alpha) do
        if memory_read("float", scene + off) ~= 1 then return false end
    end
    local second = memory_read("uintptr", scene + R.second)
    if not second or second == 0 then return false end
    local bits = memory_read("int", second + R.bits)
    if not bits or bits < 0 or bits > 63 then return false end
    memory_write("int", second + R.bits, bit32.bor(bits, R.bit))
    return true
end

function World.relightNow()
    World.needRelight = nil
    local ok, sent = pcall(World.relight)
    if not (ok and sent) and not World.relightFailed then
        World.relightFailed = true
        DCUI.Log.event("relight not sent: " .. tostring(ok and "renderer check failed" or sent))
    end
end

local function wRestore(sv)
    if not World.live(sv.group, sv.base) then DCUI.Log.event("world restore skipped " .. sv.group) return end
    DCUI.Log.event("world restore " .. sv.group)
    if sv.once then
        local okR, cur = pcall(wReadField, sv.base, sv.off, sv.kind)
        if okR and not wSame(cur, sv.wrote) then return end
    end
    pcall(wWriteField, sv.base, sv.off, sv.kind, sv.orig)
    if sv.relight then World.needRelight = true end
end

local function wRestoreAll(bases)
    for key, sv in pairs(World.saved) do
        if not bases or bases[sv.group] == sv.base then wRestore(sv) end
        World.saved[key] = nil
    end
end

DCUI.Loop("world", function()
    while not DCUI.dead do
        -- nothing switched on and nothing to give back: skip the instance lookups
        if not DCUI.Boot and World.ok and (next(World.saved) or wAnyOn()) then
            local bases = wBases
            do
                local want = wDesired()
                for key, sv in pairs(World.saved) do
                    local w = want[key]
                    if not w or bases[w[1]] ~= sv.base then
                        if bases[sv.group] == sv.base then wRestore(sv) end
                        World.saved[key] = nil
                    end
                end
                for key, w in pairs(want) do
                    local base = bases[w[1]]
                    if base and w[2] then
                        if not World.saved[key] then
                            local okR, orig = pcall(wReadField, base, w[2], w[3])
                            -- Water: if the water already has Neon Water's colour (left behind when
                            -- Matcha crashed with it on), the real game colour is 50,74,72 (read live
                            -- after a fresh join), not what's in memory
                            if okR and key == "Water" and wSame(orig, w[4]) then
                                orig = { 50 / 255, 74 / 255, 72 / 255 }
                            end
                            if okR then World.saved[key] = { group = w[1], base = base, off = w[2], kind = w[3], orig = orig } end
                        end
                        -- w[5] = write only when switched on or the value changes, not every pass
                        local sv = World.saved[key]
                        local write = sv and (not w[5] or sv.wrote == nil or not wSame(sv.wrote, w[4]))
                        -- w[6] = seconds between guard checks (default: every pass)
                        local nowT = tick()
                        if sv and not write and w[5] == "guard" and not sv.yielded and nowT >= (sv.checkAt or 0) then
                            sv.checkAt = nowT + (w[6] or 0)
                            local okC, cur = pcall(wReadField, base, w[2], w[3])
                            write = okC and not wSame(cur, w[4])
                            -- w[8]: the game sets this field itself here; stop fighting it
                            if write and w[8] then sv.orig, sv.yielded, write = cur, true, false end
                            -- remember what the game set, so switching off gives back its latest value
                            -- (unless w[7] says to keep the value from before switching on)
                            if write and not w[7] then sv.orig = cur end
                        end
                        if write and World.live(w[1], base) then
                            DCUI.Log.event("world write " .. key)
                            DCUI.Log.step("world write " .. key)
                            pcall(wWriteField, base, w[2], w[3], w[4])
                            DCUI.Log.step("world write done")
                            -- a guarded field is always ours, so switching off always restores it
                            sv.wrote, sv.once = w[4], w[5] == true
                            -- w[9]: the renderer has to be told (see World.relight)
                            if w[9] then sv.relight, World.needRelight = true, true end
                        end
                    end
                end
            end
        elseif not World.ok and not World.warned and World.msg ~= "offsets still loading" and wAnyOn() then
            World.warned = true
            DCUI:Notify("World", "Overrides are off: " .. World.msg, 6, "warning")
        end
        if World.needRelight then World.relightNow() end
        Sleep(0.05)
    end
    -- unloaded: give the game its own values back, unless we left the server (those addresses are gone)
    if DCUI.serverLeft then
        World.saved = {}
    else
        wRestoreAll(nil)
        if World.needRelight then World.relightNow() end
    end
end)

local camSec = vis:Section("Camera", "Right")
local noVisor = camSec:Toggle("No Visor FX", false, nil, "Removes helmet visor, face shield and gas mask overlays")

-- No Visor FX makes the helmet visor, face shield and gas mask overlays fully transparent:
-- ImageTransparency (0x7d4) = 1 on their images, BackgroundTransparency (0x2fc) = 1 on their
-- frames (both found by test with the user watching; Theo's dump has no ImageLabel and lists 0x2e4
-- for BackgroundTransparency, which is BorderColor3 on this build). Roblox redraws these every
-- frame, unlike Visible, which only takes effect when the GUI is laid out again.
-- Nothing is moved. The old way (V4's) pointed each overlay's parent elsewhere, but Matcha only
-- rewrites the pointer, so the overlay stayed listed in its folder while pointing at a parent
-- that didn't list it; when the game destroyed it (leaving a server) Roblox crashed, every time.
-- The original values are kept per address and put back when switched off, only for overlays
-- that still exist. Checked once a second, which also covers overlays the game rebuilds (respawn).
-- Overlays an older copy of the UI left pointed elsewhere are put back in their folder.
-- (A function, not a do-block: the main chunk is at Luau's 200-local limit.)
;(function()
    -- Mask = gas masks (GP5, GP7); hidden too, but not counted for the Visor: Down/Up indicator
    local FOLDERS = { "Visor", "HelmetMask", "Mask" }
    -- read only, to tell whether the game has a visor or face shield down while No Visor FX
    -- hides it
    local VISIBLE = DCUI.Mem.GUI_VISIBLE
    local OFFSET = { ImageLabel = 0x7d4, Frame = 0x2fc }
    local visorDown = false
    -- the visor/face-shield frames' addresses from the last check; the indicator reads their
    -- Visible byte 20 times a second (one plain byte read each), the hiding check once a second
    local visorAddrs, nextLook = {}, 0
    local nextSync = 0
    local saved = {} -- [address of a transparency value] = the game's value before we set it
    local tidy = false -- set once nothing is hidden and nothing is left moved
    local function effects()
        local n = Svc("Players").LocalPlayer:FindFirstChild("PlayerGui")
        for _, name in ipairs({ "NoInsetGui", "MainFrame", "ScreenEffects" }) do n = n and n:FindFirstChild(name) end
        return n
    end
    -- calls fn(valueAddress) for every image and frame in every overlay (overlays included), and
    -- puts back any overlay a previous copy of the UI left pointed away from its folder
    -- The walk through every overlay's descendants (a Parent, a GetDescendants and a ClassName
    -- per part) was done on every check: 7.6 ms/s, 20.6 ms in one frame at worst (measured
    -- 2026-12-16). The value addresses it finds are now kept and the walk is done again only when
    -- the folders or the overlays in them are other objects (their addresses, read each check:
    -- an overlay the game rebuilt is a new address, so a kept address is never used once its
    -- overlay is gone), and every 15 s.
    -- shortcut: a part added inside an overlay that stays the same object is found up to 15 s
    -- late, shorten the 15 if an overlay is ever seen flashing back
    local partsSig, parts, walkedAt = nil, {}, -100
    local function eachPart(se, fn)
        local found, sig = {}, { se.Address }
        for _, fname in ipairs(FOLDERS) do
            local folder = se:FindFirstChild(fname)
            if folder then
                local kids = folder:GetChildren()
                found[#found + 1] = { fname, folder, kids }
                sig[#sig + 1] = folder.Address
                for _, c in ipairs(kids) do sig[#sig + 1] = c.Address end
            end
        end
        sig = table.concat(sig, ",")
        local now = os.clock()
        if sig ~= partsSig or now - walkedAt >= 15 then
            local addrs, list = {}, {}
            for _, f in ipairs(found) do
                local fname, folder = f[1], f[2]
                local folderAddr = folder.Address
                for _, c in ipairs(f[3]) do
                    if fname ~= "Mask" then addrs[#addrs + 1] = c.Address end
                    local okP, p = pcall(function() return c.Parent end)
                    if okP and (not p or p.Address ~= folderAddr) then pcall(function() c.Parent = folder end) end
                    local all = { c }
                    local okD, desc = pcall(function() return c:GetDescendants() end)
                    if okD then for _, d in ipairs(desc) do all[#all + 1] = d end end
                    for _, x in ipairs(all) do
                        local okC, cls = pcall(function() return x.ClassName end)
                        local off = okC and OFFSET[cls]
                        if off then list[#list + 1] = x.Address + off end
                    end
                end
            end
            partsSig, parts, walkedAt, visorAddrs = sig, list, now, addrs
        end
        for _, a in ipairs(parts) do fn(a) end
    end
    local function hide(se)
        local n = 0
        eachPart(se, function(a)
            local okR, v = pcall(memory_read, "float", a)
            if okR and v ~= 1 then
                if saved[a] == nil then saved[a] = v end
                pcall(memory_write, "float", a, 1)
                n = n + 1
            end
        end)
        if n > 0 then DCUI.Log.event("visor hide " .. n) end
    end
    local function show(se)
        -- only addresses found again now: an overlay the game rebuilt is new memory, and the old
        -- address is never written
        local n = 0
        eachPart(se, function(a)
            local v = saved[a]
            if v ~= nil then pcall(memory_write, "float", a, v); n = n + 1 end
        end)
        saved = {}
        if n > 0 then DCUI.Log.event("visor show " .. n) end
    end
    DCUI.OnUnload[#DCUI.OnUnload + 1] = function()
        -- after a server hop these objects belong to the old server; leave them alone
        if DCUI.serverLeft then return end
        local okE, se = pcall(effects)
        if okE and se then show(se) end
    end

    DCUI:AddHud(function(now)
        -- small "Visor: Down / Up" panel top left, under Roblox's top bar buttons, while the
        -- overlays are hidden
        local vp = ctx.vp
        if noVisor.value and vp then
            if now >= nextLook then
                nextLook = now + 0.05
                local down = false
                for _, a in ipairs(visorAddrs) do
                    local okV, v = pcall(memory_read, "byte", a + VISIBLE)
                    if okV and v == 1 then down = true break end
                end
                visorDown = down
            end
            local txt = visorDown and "Visor: Down" or "Visor: Up"
            local w = TW(txt) + 16
            local x, y = DCUI.HudPlace("visor", 12, 64, w, 20)
            Box3(x, y, w, 20, T.Border, T.Bg, Z.box)
            Txt(txt, x + w / 2, y + 3, visorDown and T.Accent or T.Sub, Z.boxT, true)
        end
        if now < nextSync then return end
        nextSync = now + 1
        if not noVisor.value and tidy then return end
        local okE, se = pcall(effects)
        if not okE or not se then return end
        if noVisor.value then
            tidy = false
            pcall(hide, se)
        else
            pcall(show, se)
            tidy = true
        end
    end)
end)()
noInvBlur = camSec:Toggle("No Inventory Blur", false, nil, "Turns off the blur behind the inventory")
local noInvBg = camSec:Toggle("No Inventory Background", false, nil, "Removes the gray backing and pattern behind the inventory panels")
-- No Inventory Background: the inventory panels (Gear/Appearance, Inventory, Vicinity and the two
-- trade panels) are Frames with BackgroundTransparency 0.05 (the gray) and a "Decor" ImageLabel at
-- ImageTransparency 0.90 (the zigzag pattern). Both are set to 1, the same transparency offsets as
-- No Visor FX (0x2fc frame background, 0x7d4 image, found by test). The panels' value addresses
-- are found once per BackpackFrame (the game rebuilds it on respawn) and checked once a second;
-- the game's own values are put back when switched off, only while it's still the same frame.
;(function()
    local PANELS = { "CharacterFrame", "InventoryFrame", "Loot", "TradeInfo", "Trading" }
    local bpAddr, targets, saved, nextSync = nil, {}, {}, 0
    local function backpack()
        local pg = Svc("Players").LocalPlayer:FindFirstChild("PlayerGui")
        local n = pg
        for _, name in ipairs({ "MainGui", "MainFrame", "BackpackFrame" }) do n = n and n:FindFirstChild(name) end
        return n
    end
    -- the transparency values to hide, looked up again only when the BackpackFrame is new
    local function find(bp)
        local addr = bp.Address
        if addr == bpAddr then return end
        bpAddr, targets, saved = addr, {}, {}
        for _, name in ipairs(PANELS) do
            local f = bp:FindFirstChild(name)
            if f then
                targets[#targets + 1] = f.Address + 0x2fc
                local d = f:FindFirstChild("Decor")
                if d and d.ClassName == "ImageLabel" then targets[#targets + 1] = d.Address + 0x7d4 end
            end
        end
    end
    local function hide()
        for _, a in ipairs(targets) do
            local okR, v = pcall(memory_read, "float", a)
            if okR and v ~= 1 then
                if saved[a] == nil then saved[a] = v end
                pcall(memory_write, "float", a, 1)
            end
        end
    end
    local function show()
        for a, v in pairs(saved) do pcall(memory_write, "float", a, v) end
        saved = {}
    end
    local function sync(on)
        local okB, bp = pcall(backpack)
        if not okB or not bp then return end
        local okF, errF = pcall(find, bp) -- (a new frame clears saved: the old values belong to freed memory)
        if not okF then DCUI.Log.event("inv bg find failed: " .. tostring(errF)) return end
        if on then hide() else show() end
    end
    DCUI.OnUnload[#DCUI.OnUnload + 1] = function()
        if not DCUI.serverLeft and next(saved) then pcall(sync, false) end
    end
    DCUI:AddHud(function(now)
        if now < nextSync then return end
        nextSync = now + 1
        if noInvBg.value or next(saved) then sync(noInvBg.value) end
    end)
end)()
noAdsBlur = camSec:Toggle("No ADS Blur", false, nil, "Removes the blur when aiming down sights")
noUnderwater = camSec:Toggle("No Underwater FX", false, nil, "Removes the blur, focus effect and haze underwater")
local zoom = camSec:Toggle("Zoom", false, nil, "Hold the key to zoom"):AddKeybind("C", "Hold")
local zoomFov = camSec:Slider("Zoom FOV", 30, 1, 10, 70)
-- (kept in DCUI, not as new locals: this chunk is at Luau's 200-local limit)
DCUI.GunPos = { on = camSec:Toggle("Gun Position", false, DCUI.GunPosApply, "Moves where the gun sits on screen while not aiming") }
DCUI.GunPos.x = camSec:Slider("Gun Side", 0, 0.05, -4, 4, "st", DCUI.GunPosApply):DependsOn(DCUI.GunPos.on)
DCUI.GunPos.y = camSec:Slider("Gun Height", 0, 0.05, -4, 4, "st", DCUI.GunPosApply):DependsOn(DCUI.GunPos.on)
DCUI.GunPos.z = camSec:Slider("Gun Depth", 0, 0.05, -4, 4, "st", DCUI.GunPosApply):DependsOn(DCUI.GunPos.on)

-- Zoom. Matcha's own FOV setting puts the camera back now and then (every 30-135 ms). While
-- zooming, each Matcha tick keeps watching the field of view for 0.7 ms and rewrites
-- it the moment it changes; the UI frame also checks at its start, middle and end, so a slow frame
-- can't leave Matcha's value on screen. Reads only, plus a write after something changed it,
-- and only while the key is held. Letting go puts back the field of view from before the zoom.
do
    local active, pre, addr, addrAt = false, nil, nil, 0
    -- watch hard only for 2 s after something reset the camera (Matcha's FOV option on);
    -- otherwise one read per tick, so with Matcha's FOV off zooming costs almost nothing
    local WATCH, FIGHT_HOLD, fightUntil = 0.0007, 2, 0

    local function zoomStep(watch)
        local off = World.ok and World.Cam.FieldOfView
        local want = zoom.value and not DCUI.Boot and off
        if not want and not active then return end
        local now = tick()
        if not active then addrAt = 0 end
        if now >= addrAt then
            addrAt = now + 0.5
            local ok, cam = pcall(function() return workspace.CurrentCamera end)
            addr = ok and cam and cam.Address or nil
        end
        if not addr then return end
        local a = addr + off
        if want then
            local target = zoomFov.value * math.pi / 180
            if not active then
                active = true
                DCUI.Log.event("zoom on")
                local ok, v = pcall(memory_read, "float", a)
                pre = ok and v or nil
            end
            local clock = os.clock()
            local stop = clock + ((watch and clock < fightUntil) and WATCH or 0)
            repeat
                local ok, cur = pcall(memory_read, "float", a)
                if ok and math.abs(cur - target) > 1e-4 then
                    pcall(memory_write, "float", a, target)
                    -- the first write of a zoom is ours; any later one means something fought back
                    if active == "set" then fightUntil = os.clock() + FIGHT_HOLD end
                    active = "set"
                end
            until os.clock() >= stop
        else
            active = false
            DCUI.Log.event("zoom off")
            if pre then pcall(memory_write, "float", a, pre) end
            pre = nil
        end
    end
    DCUI.ZoomCheck = function() zoomStep(false) end
    -- unloading (or reloading) while the key is held: put the field of view back, or the zoom
    -- stays on with nothing left to undo it (skipped when the server is being left)
    DCUI.OnUnload[#DCUI.OnUnload + 1] = function()
        if active and pre and addr and World.ok and not DCUI.serverLeft then
            pcall(memory_write, "float", addr + World.Cam.FieldOfView, pre)
        end
        active, pre = false, nil
    end

    local conn
    conn = RunService.RenderStepped:Connect(function()
        if DCUI.dead then
            if conn then pcall(function() conn:Disconnect() end); conn = nil end
            return
        end
        zoomStep(true)
    end)
end

-- FOV Changer. Writing Camera.FieldOfView from here flickers: the game tweens it on every aim,
-- sprint and scope change and a script can't time its write between the game's and the frame.
-- So the number the game tweens TO is changed instead. Its CameraSystem module (decompiled
-- 2026-12-17) keeps BaseFov = GameplaySettings:GetAttribute("DefaultFOV") in a script global
-- and every tween goes to BaseFov / zoom (a scope uses a fixed 65 / zoom), so with BaseFov set
-- the game itself holds the new field of view and aiming still zooms. Measured live: BaseFov 90
-- written to 110, the game's next tween ran 90 -> 110 and stayed; aiming then zoomed in from it.
-- Setting the attribute alone does nothing (Matcha's SetAttribute raises no changed signal:
-- camera stayed 90), but it is set too, for the game's CameraFunctions.Zoom, which reads it.
-- BaseFov is found once with getgc (5.9 s, everything paused): behind the loading screen at
-- startup, on or not, so switching the changer on later never pauses; only if that missed, the
-- first time it is on. (One getgc for this and the weapon's key is no saving: asked for both
-- keys it took 12.3 s, measured 2026-12-17.)
-- getgc returns every "BaseFov" in script memory (3 on 2026-12-17: 90, another script's 65, a
-- string); the game's is the number equal to your DefaultFOV setting.
-- (kept in DCUI and a function: this chunk is at Luau's 200-local limit)
DCUI.Fov = { on = camSec:Toggle("FOV Changer", false, nil,
    "Sets your field of view through the game's own FOV value: no flicker, aiming still zooms. First use pauses about 6 s") }
DCUI.Fov.deg = camSec:Slider("FOV", 100, 1, 30, 120):DependsOn(DCUI.Fov.on)
-- list = { { addr, value } } of the number slots named BaseFov; returns the one address whose
-- value is the game's own FOV, or nil and how many matched (0, or 2+: no way to tell them apart)
function DCUI.Fov.pick(list, gameFov)
    local found, n = nil, 0
    for _, e in ipairs(list) do
        if e.value == gameFov then found, n = e.addr, n + 1 end
    end
    if n == 1 then return found end
    return nil, n
end
;(function()
    local F = DCUI.Fov
    -- node = BaseFov's slot; orig = the game's value in it; wrote = ours; origAttr = the game's attribute
    local node, orig, wrote, origAttr, retryAt = nil, nil, nil, nil, 0
    local function settings()
        return Svc("ReplicatedStorage").Players[Svc("Players").LocalPlayer.Name].Settings.GameplaySettings
    end
    -- the slot still carries the BaseFov key (key pointer at +16, its text at +24): nothing is
    -- written into memory the game has freed or reused
    local function valid()
        if not node then return false end
        local ok, key = pcall(function() return memory_read("string", memory_read("uintptr", node + 16) + 24) end)
        return ok and key == "BaseFov"
    end
    -- The camera is moved only when it sits at the old hip value; aimed in, the game's next
    -- tween brings it to the new one. While it is somewhere else (aimed in, or Zoom held: Zoom
    -- puts back the value from before it on release) the move stays owed and is tried again
    -- each pass, until the camera is seen at the old value or already at the new one. Seen
    -- live 2026-12-17: the slider moved while Zoom was held left the camera at the old 120.
    local owed = nil -- { from, to }
    local function settle()
        if not owed then return end
        pcall(function()
            local off = World.ok and World.Cam.FieldOfView
            if not off then return end
            local a = workspace.CurrentCamera.Address + off
            local cur = memory_read("float", a) * 180 / math.pi
            if math.abs(cur - owed[2]) < 0.5 then
                owed = nil
            elseif math.abs(cur - owed[1]) < 0.5 then
                memory_write("float", a, owed[2] * math.pi / 180)
                owed = nil
            end
        end)
    end
    -- from: where the hip view was first left, so several changes in a row still end at the last
    local function setCam(from, to)
        owed = { owed and owed[1] or from, to }
        settle()
    end
    local function restore()
        if orig and valid() then
            pcall(memory_write, "double", node, orig)
            if wrote then setCam(wrote, orig) end
        end
        if origAttr then pcall(function() settings():SetAttribute("DefaultFOV", origAttr) end) end
        orig, wrote, origAttr = nil, nil, nil
    end
    -- returns why it failed, or nil with node set; quiet = at startup, no notice
    local function find(quiet)
        local okG, gameFov = pcall(function() return Attr(settings(), "DefaultFOV") end)
        if not okG or type(gameFov) ~= "number" then return "the game's FOV setting can't be read yet" end
        if not quiet then
            DCUI:Notify("FOV Changer", "Finding the game's FOV value (pauses ~6 s)", 3)
            Sleep(0.05) -- real time for the notice to draw before the scan blocks
        end
        DCUI.Log.event("gc scan BaseFov")
        DCUI.Log.flush(true)
        local ok, nodes = pcall(getgc, { "BaseFov" })
        if not ok or type(nodes) ~= "table" then return "the scan failed" end
        local list = {}
        for _, n in ipairs(nodes) do
            if n.key == "BaseFov" and n.type == "number" and n.addr then
                local okV, v = pcall(memory_read, "double", n.addr)
                if okV then list[#list + 1] = { addr = n.addr, value = v } end
            end
        end
        local a, count = F.pick(list, gameFov)
        -- our own value is still in the attribute (the slot was lost while the changer was on)
        if not a and origAttr then a, count = F.pick(list, origAttr) end
        DCUI.Log.event(string.format("BaseFov: %d number slots, %s", #list, a and string.format("found at %x", a) or (count .. " match " .. tostring(gameFov))))
        if not a then
            return count == 0 and "the game's FOV value was not found"
                or "two values match your FOV: change the game's own FOV setting by 1 and switch this on again"
        end
        node = a
    end
    DCUI.Loop("fov", function()
        -- the startup scan: after one wait, so the rest of DeltaCore has loaded and the loading
        -- screen is what holds still. A miss is only logged; switching on tries again, 30 s later
        -- at the earliest.
        Sleep(0.25)
        if DCUI.Boot and not DCUI.dead then
            local why = find(true)
            if why then
                retryAt = os.clock() + 30
                DCUI.Log.event("BaseFov not found at startup: " .. why)
            end
        end
        while not DCUI.dead do
            local want = F.on.value and F.deg.value or nil
            if want then
                if not valid() then
                    node = nil
                    if os.clock() >= retryAt then
                        local why = find()
                        if why then
                            -- not again for 30 s: every try is a 6 s pause
                            retryAt = os.clock() + 30
                            DCUI:Notify("FOV Changer", "Not applied: " .. why, 6, "warning")
                        end
                    end
                end
                local okR, cur = pcall(memory_read, "double", node or 0)
                if node and okR and cur ~= want then
                    -- a value that isn't ours is the game's own: the first time, or its setting changed
                    if cur ~= wrote then orig, origAttr = cur, nil end
                    if pcall(memory_write, "double", node, want) then
                        setCam(cur, want)
                        wrote = want
                        pcall(function()
                            local s = settings()
                            if origAttr == nil then origAttr = Attr(s, "DefaultFOV") end
                            s:SetAttribute("DefaultFOV", want)
                        end)
                    end
                end
            elseif orig then
                restore()
            end
            settle()
            Sleep(0.25)
        end
    end)
    -- unloading with the changer on: the game's own value goes back (skipped when the server is
    -- being left: that memory is going away)
    DCUI.OnUnload[#DCUI.OnUnload + 1] = function()
        if not DCUI.serverLeft then restore() end
    end
end)()

end)() else
    local off = vis:Section("Visuals", "Left")
    local dumpV, runV = DCUI.VisualsOff:match("offsets are for (%S+), Roblox is (%S+)")
    off:Label("Off on this Roblox version")
    off:Label("Roblox: " .. tostring(runV))
    off:Label("Offsets: " .. tostring(dumpV))
end

;(function()
local mv, veh = combat:MultiSection({ "Movement", "Vehicle" }, "Left")
local omni = mv:Toggle("Omni Sprint", false, nil, "Holds your walk speed at Sprint Speed")
local sprintSpd = mv:Slider("Sprint Speed", 16, 1, 8, 21, ""):DependsOn(omni)
local autoSpd = mv:Toggle("Auto Sprint Speed", false, nil,
    "Uses the speed on your character screen + 2.7 (8-21), and moves the slider to it"):DependsOn(omni)
local hov = mv:Toggle("Hover", false, nil, "Holds you higher off the ground"):AddKeybind("V", "Toggle")
local hoverH = mv:Slider("Hover Height", 4, 0.1, 0.5, 6.4, "st"):DependsOn(hov)
local qp = mv:Toggle("Quick Peek", false, nil, "Hold the key to stand taller and see over cover"):AddKeybind("Q", "Hold")
-- Quick Peek sets the height to V4's fixed 6.4 (the user's choice: no slider)
local PEEK_HEIGHT = 6.4
local vb = veh:Toggle("Vehicle Boost", false)
veh:Slider("Boost Power", 1.5, 0.1, 1, 5, "x"):DependsOn(vb)

-- Omni Sprint, Hover and Quick Peek, V4's way, all through Humanoid floats in memory (Humanoid
-- offsets from the offsets file; these aren't properties Matcha can set), in one loop:
--  - Omni Sprint: Walkspeed and WalkspeedCheck held at Sprint Speed. Auto Sprint Speed takes the
--    number on your character screen (MainGui...VitalSigns.Speed.Number, read every 0.25 s)
--    + 2.7, kept within 8-21, and moves the slider to it.
--  - Height (HipHeight): Quick Peek while its key is held (6.4, V4's peek height, to see over
--    cover), else Hover's height while Hover is on.
-- Each is rewritten every 0.08 s while on, as the game can put it back; switching off puts your
-- own value back once. Letting go of Quick Peek also stops the upward drift (Y velocity 0 if
-- still rising). Needs the offsets for this Roblox build; nothing is written while all are off.
;(function()
    local lpRef, hum, humChar = nil, nil, nil
    local origH, origS = nil, nil -- your own HipHeight / walk speed, read once per character
    local heightOn, peeking, speedOn = false, false, false
    local speedLabel, autoAt, autoVal = nil, 0, nil
    local function humAddr()
        lpRef = lpRef or Svc("Players").LocalPlayer
        local char = lpRef.Character
        local ca = char and char.Address
        if ca ~= humChar then
            humChar, origH, origS = ca, nil, nil
            local h = char and char:FindFirstChildOfClass("Humanoid")
            hum = h and h.Address
        end
        return hum
    end
    local function offs() local w = DCUI.World; return w and w.ok and w.Hum end
    local function readOrig(a, o, lo, hi, default)
        local okR, cur = pcall(memory_read, "float", a + o)
        return (okR and type(cur) == "number" and cur > lo and cur < hi) and cur or default
    end
    local function settle()
        pcall(function()
            local hrp = lpRef.Character:FindFirstChild("HumanoidRootPart")
            local v = hrp.AssemblyLinearVelocity
            if v.Y > 1 then hrp.AssemblyLinearVelocity = Vector3.new(v.X, 0, v.Z) end
        end)
    end
    local function autoSpeed()
        local now = os.clock()
        if now - autoAt < 0.25 then return end
        autoAt = now
        local ok, text = pcall(function()
            if not speedLabel then
                speedLabel = lpRef.PlayerGui.MainGui.MainFrame.BackpackFrame.CharacterFrame.VitalSigns.Speed.Number
            end
            return speedLabel.Text
        end)
        local n = ok and type(text) == "string" and tonumber(text:match("^([%d%.]+)"))
        if not n then speedLabel = nil return end
        local v = math.clamp(n + 2.7, 8, 21)
        if v ~= autoVal then autoVal = v; pcall(function() sprintSpd:Set(v) end) end
    end
    -- HipHeight's offset: the offsets file's, or when it has none for this build (Theo's 0x0 on
    -- version-a6be0dc9d0dd480e) the 0x188 it had on every build before, used only if the float
    -- there looks like a hip height (0.1 to 20 studs; it read 2.0 on that build). Checked once
    -- per character.
    local KNOWN_HIP = 0x188
    local hipSeen, hipOk = nil, false
    local function hipOff(H, a)
        if H.HipHeight then return H.HipHeight end
        if not a then return nil end
        if a ~= hipSeen then
            hipSeen = a
            local okR, v = pcall(memory_read, "float", a + KNOWN_HIP)
            hipOk = okR and type(v) == "number" and v > 0.1 and v < 20
            DCUI.Log.event("hip height offset " .. (hipOk and "0x188 (fallback)" or "not found"))
        end
        return hipOk and KNOWN_HIP or nil
    end
    local function stopHeight(H)
        local a = humAddr()
        local hip = hipOff(H, a)
        if a and hip and origH then pcall(memory_write, "float", a + hip, origH) end
        if peeking then settle() end
        heightOn, peeking = false, false
    end
    local function stopSpeed(H)
        local a = humAddr()
        if a and origS then
            if H.Walkspeed then pcall(memory_write, "float", a + H.Walkspeed, origS) end
            if H.WalkspeedCheck then pcall(memory_write, "float", a + H.WalkspeedCheck, origS) end
        end
        speedOn, autoVal = false, nil
    end
    DCUI.OnUnload[#DCUI.OnUnload + 1] = function()
        if DCUI.serverLeft then return end
        local H = offs()
        if not H then return end
        if heightOn then pcall(stopHeight, H) end
        if speedOn then pcall(stopSpeed, H) end
    end
    DCUI.Loop("movement", function()
        while not DCUI.dead do
            local H = not DCUI.Boot and offs()
            local peek = H and qp.value
            local hover = H and hov.value
            local sprint = H and H.Walkspeed and omni.value
            pcall(function()
                local a = (peek or hover or sprint or heightOn or speedOn) and humAddr()
                local hip = (peek or hover) and hipOff(H, a)
                if (peek or hover) and hip then
                    if a then
                        origH = origH or readOrig(a, hip, 0, 50, 2)
                        memory_write("float", a + hip, peek and PEEK_HEIGHT or math.min(hoverH.value, 6.4))
                        if peeking and not peek then settle() end
                        heightOn, peeking = true, peek and true or false
                    end
                elseif heightOn then
                    stopHeight(H)
                end
                if sprint then
                    if autoSpd.value then autoSpeed() end
                    if a then
                        origS = origS or readOrig(a, H.Walkspeed, 0, 100, 16)
                        memory_write("float", a + H.Walkspeed, sprintSpd.value)
                        if H.WalkspeedCheck then memory_write("float", a + H.WalkspeedCheck, sprintSpd.value) end
                        speedOn = true
                    end
                elseif speedOn then
                    stopSpeed(H)
                end
            end)
            Sleep((heightOn or speedOn) and 0.08 or 0.05)
        end
    end)
end)()

-- Your reports, like V4: RS.Players.<you>.Status.UAC.Reports keeps the count in its "1"
-- attribute (absent until you're first reported; the Target HUD reads others' the same way).
-- Read every 5 s in the background (one attribute read on a cached folder), so the notification
-- works with the menu closed; the label shows the last read.
local rep = combat:Section("Reports", "Left")
;(function()
    local text, col = "Current Reports: -", T.Dim
    rep:Label(function() return text, col end)
    local notify = rep:Toggle("Notify on New Report", false, nil, "Sends a notification when your report count goes up")
    DCUI.Loop("reports", function()
        local folder, last = nil, nil
        while not DCUI.dead do
            if not DCUI.Boot then
                local ok, n = pcall(function()
                    if not folder then
                        local lp = Svc("Players").LocalPlayer
                        folder = Svc("ReplicatedStorage").Players[lp.Name].Status.UAC.Reports
                    end
                    return Attr(folder, "1")
                end)
                if ok then
                    n = tonumber(n) or 0
                    text, col = "Current Reports: " .. n, n > 0 and T.Warn or T.Ok
                    if last and n > last and notify.value then
                        DCUI:Notify("Reports", "You were reported: now " .. n .. " report" .. (n == 1 and "" or "s"), 6, "warning")
                    end
                    last = n
                else
                    folder, text, col = nil, "Current Reports: unavailable", T.Dim
                end
            end
            Sleep(5)
        end
    end)
end)()

local alerts = combat:Section("Alerts", "Right")
local modOn = alerts:Toggle("Mod Alert", true, nil, "Flags moderators and the V5 owner")
local cd = alerts:Toggle("Cheat Detector", false, nil, "Flags players with a high PVP KDR (15+ kills) or 3+ reports")
local kdrLimit = alerts:Slider("KDR Limit", 3, 0.1, 1, 10):DependsOn(cd)

-- Same checks as V4. Mods: the V5 owner (matched by user id, so a name change doesn't lose
-- them), a staff chat tag, or premium level 4+. Tags: V4's check (the Player's SpecialChatTag
-- attribute: Early Access, Moderator, Mod, Admin, Developer, Dev, Staff), and the Owner tag from
-- RS.Players.<name>.Status.ChatTags.players attribute "1". The Early Access badge in ChatTags is
-- deliberately not checked. The Tester tag is not stored there: chat works it out from the
-- player's rank in the game's group (Vikings Studio, 3765739), so the group's staff are listed
-- from Roblox's groups API every 3 days (see `staff` below). Cheat Detector: PVP KDR at or over the limit with 15+ PVP kills, or 3+ reports.
-- A background pass every 5 s, one player per frame, notices joins and leaves; a player's mod
-- status is read once per join and Cheat Detector stats every 30 s. Each player's stat folders
-- are looked up once and kept until they leave (or rejoin with a new folder).
do
local OWNER_ID = 11706483940 -- Super_Lion738375
local V4_TAGS = { ["Early Access"] = true, Moderator = true, Mod = true, Admin = true,
    Developer = true, Dev = true, Staff = true }
local GROUP_ID = 3765739
-- group ranks that count as staff: Tester (3) and everything above it except Content creator (4)
local function staffRank(r) return r == 3 or r >= 5 end
local GROUP_TTL = 86400
-- Staff by user id, from the group's own role lists: one request for the roles and one per 100
-- members of each staff role (about 10 requests for ~160 people), once a day.
-- Asking Roblox for each player's groups as they joined froze Matcha 0.2-0.4 s per new player
-- mid-game (3 freezes in 11 s seen live). With no list yet it is fetched straight away, behind
-- the loading screen; a list over a day old is refreshed in-game, one request a second while
-- you're idle, and stays in use until the new one is complete. A failed fetch is tried again
-- after 10 minutes.
local staff = { by = nil, at = 0, retry = 0 }
local function groupFile() return DCUI.Folder .. "\\stafflist.txt" end
pcall(function()
    local txt = readfile(groupFile())
    local at = tonumber(txt:match("^(%d+)\n"))
    if not at then return end
    local by = {}
    for uid, rank, role in txt:gmatch("\n(%d+)\t(%d+)\t([^\n]*)") do
        by[tonumber(uid)] = { rank = tonumber(rank), role = role }
    end
    staff.by, staff.at = by, at
end)
local function fetchStaff()
    local function get(url)
        while not DCUI.dead and not DCUI.Boot and not DCUI.Idle(1.5) do Sleep(0.25) end
        if DCUI.dead then return nil end
        local ok, js = pcall(DCUI.Http, url)
        Sleep(DCUI.Boot and 0.01 or 1)
        return ok and type(js) == "string" and js or nil
    end
    local base = "https://groups.roblox.com/v1/groups/" .. GROUP_ID .. "/roles"
    local js = get(base)
    if not (js and js:find('"roles"', 1, true)) then return false end
    local by, lines = {}, { tostring(os.time()) }
    for id, role, rank, count in js:gmatch('{"id":(%d+),"name":"([^"]*)","rank":(%d+),"memberCount":(%d+)') do
        rank = tonumber(rank)
        if staffRank(rank) and tonumber(count) > 0 then
            local cursor, pages = nil, 0
            repeat
                local page = get(base .. "/" .. id .. "/users?limit=100&sortOrder=Asc"
                    .. (cursor and ("&cursor=" .. cursor:gsub("[^%w]", function(c)
                        return string.format("%%%02X", c:byte())
                    end)) or ""))
                if not (page and page:find('"data"', 1, true)) then return false end
                -- the raw text, not JSONDecode: Matcha's cuts user ids above 2^32 down to 32 bits
                for uid in page:gmatch('"userId":(%d+)') do
                    by[tonumber(uid)] = { rank = rank, role = role }
                    lines[#lines + 1] = uid .. "\t" .. rank .. "\t" .. role
                end
                cursor = page:match('"nextPageCursor":"([^"]+)"')
                pages = pages + 1
            until not cursor or pages >= 20
        end
    end
    staff.by, staff.at = by, os.time()
    pcall(writefile, groupFile(), table.concat(lines, "\n"))
    DCUI.Log.event("staff list " .. (#lines - 1))
    return true
end
DCUI.Loop("staff list", function()
    while not DCUI.dead do
        local due = not staff.by or (not DCUI.Boot and os.time() - staff.at >= GROUP_TTL)
        if modOn.value and due and os.clock() >= staff.retry then
            local ok, done = pcall(fetchStaff)
            if not (ok and done) then
                staff.retry = os.clock() + 600
                DCUI.Log.event("staff list fetch failed")
            end
        end
        Sleep(5)
    end
end)
-- a player's mod check waits until there is a staff list to check against
local function groupReady() return staff.by ~= nil end
local function groupOf(uid) return staff.by and staff.by[uid] or nil end
local MIN_KILLS, REPORT_LIMIT = 15, 3
local C_OWNER, C_TAG, C_PREM = RGB(255, 80, 80), RGB(255, 230, 60), RGB(255, 170, 60)
local C_KDR, C_REP = RGB(255, 80, 80), RGB(255, 170, 60)
local mods, cheats, nodes = {}, {}, {}
local settleUntil = os.clock() + 13 -- loading screen (~3 s) + 10 s for a new server to settle
-- panel lines, sorted, rebuilt by the scan only when its list changes (not every frame)
local modLines, cheatLines = {}, {}
local function sorted(list)
    local out = {}
    for _, e in pairs(list) do out[#out + 1] = e end
    table.sort(out, function(a, b) return a.text < b.text end)
    return out
end

-- The folders come from DCUI.PD on every call. What is kept here per player is only this
-- feature's own progress (mod status read, next cheat-stats time), and it starts over when the
-- player's folder is a new object (they left and rejoined). nil when the stats aren't there
-- yet: the caller skips the player for this pass. (It used to raise for that. Matcha prints
-- every error to its console, caught or not, so each new player wrote a line there per pass.)
local function statNodes(name)
    local r = DCUI.PD.get(name)
    if not (r and r.stats) then return nil end
    local n = nodes[name]
    if not n or n.addr ~= r.addr then
        n = { addr = r.addr }
        nodes[name] = n
    end
    n.stats, n.reports, n.gv, n.tags = r.stats, r.reports, r.gv, r.tags
    return n
end

local function modReason(p, name, n)
    if p.UserId == OWNER_ID then return "V5 Owner", C_OWNER end
    local tag = Attr(p, "SpecialChatTag")
    if type(tag) == "string" and V4_TAGS[tag] then return "tag: " .. tag, C_TAG end
    local owner = n.tags and n.tags:FindFirstChild("players")
    if owner and Attr(owner, "1") == true then return "tag: Owner", C_TAG end
    local g = groupOf(p.UserId)
    if g and staffRank(g.rank) then return "tag: " .. g.role, C_TAG end
    local prem = n.gv and Attr(n.gv, "PremiumLevel")
    if type(prem) == "number" and prem >= 4 then return "premium level " .. prem, C_PREM end
end

local function cheatInfo(n, name)
    local kp = tonumber(Attr(n.stats, "K_PVP")) or 0
    local dp = tonumber(Attr(n.stats, "D_PVP")) or 0
    local reports = n.reports and tonumber(Attr(n.reports, "1")) or 0
    local kdr = dp > 0 and kp / dp or kp
    local kdrHit = kp >= MIN_KILLS and kdr >= kdrLimit.value
    if not kdrHit and reports < REPORT_LIMIT then return nil end
    return { kdr = kdr, reports = reports, color = kdrHit and C_KDR or C_REP }
end

DCUI.Loop("alerts", function()
    while not DCUI.dead do
        if not DCUI.Boot and (modOn.value or cd.value) then
            local plist, sig = DCUI.PlayerList()
            local okP = sig ~= false
            -- right after joining, and while leaving (the player list empties before the server
            -- changes), player data is being created or torn down: wait 10 s after the UI loads,
            -- and skip any pass that finds nobody but you
            if okP and (os.clock() < settleUntil or #plist <= 1) then okP = false end
            local okMe, me = pcall(function() return Svc("Players").LocalPlayer.Name end)
            if okP and okMe then
                local here = {}
                -- names are taken before the first pause; after each pause the player is looked
                -- up fresh, since reading a player (or their folders) after they left reads freed
                -- memory and can crash Matcha
                local names = {}
                for _, p in ipairs(plist) do
                    local okN, name = pcall(function() return p.Name end)
                    if okN and name and name ~= me then names[#names + 1] = name end
                end
                DCUI.Log.event("alerts pass " .. #names)
                for _, name in ipairs(names) do
                    local okL, p = pcall(function() return Svc("Players"):FindFirstChild(name) end)
                    if okL and p then
                        here[name] = true
                        local okS, n = pcall(statNodes, name)
                        okS = okS and n ~= nil
                        -- Attribute reads are the fragile part of Matcha's API and Matcha closed with
                        -- these scans running; a player's mod status can't change while they're in
                        -- the server, so it's read once per player (once per join), and Cheat
                        -- Detector stats every 30s instead of every 5s.
                        local nowC = os.clock()
                        local okU, uid = pcall(function() return p.UserId end)
                        local doMod = modOn.value and okS and not n.modDone and okU and groupReady(uid)
                        local doCd = cd.value and okS and nowC >= (n.cdAt or 0)
                        if doMod or doCd then
                            DCUI.Log.event("alerts read " .. name)
                            DCUI.Log.flush(true)
                            DCUI.Log.step("alerts " .. name)
                        end
                        if okS then
                            if doMod then
                                n.modDone = true
                                local okM, why, col = pcall(modReason, p, name, n)
                                if okM and why and not mods[name] then
                                    DCUI.Log.event("mod " .. name)
                                    mods[name] = { text = name .. " - " .. why, color = col }
                                    DCUI:Notify("Mod Alert", name .. " - " .. why, 6, "warning")
                                end
                            end
                            if doCd then
                                n.cdAt = nowC + 30
                                local okC, info = pcall(cheatInfo, n, name)
                                if okC then
                                    if info and not cheats[name] then
                                        DCUI:Notify("Cheat Detector", string.format("%s - KDR %.1f, reports %d",
                                            name, info.kdr, info.reports), 6, "warning")
                                    end
                                    if info then info.text = string.format("%s  KDR %.1f  R:%d", name, info.kdr, info.reports) end
                                    cheats[name] = info
                                end
                            end
                            if doMod or doCd then DCUI.Log.step("alerts done") end
                        end
                        Sleep()
                    end
                end
                for name in pairs(nodes) do if not here[name] then nodes[name] = nil end end
                for name in pairs(mods) do
                    if not here[name] then
                        mods[name] = nil
                        DCUI:Notify("Mod Alert", name .. " has left the server", 4, "info")
                    end
                end
                for name in pairs(cheats) do if not here[name] then cheats[name] = nil end end
            end
        end
        -- switched off: forget, so switching back on checks everyone again
        if not modOn.value then mods = {}; for _, n in pairs(nodes) do n.modDone = nil end end
        if not cd.value then cheats = {}; for _, n in pairs(nodes) do n.cdAt = nil end end
        modLines, cheatLines = sorted(mods), sorted(cheats)
        Sleep(5)
    end
end)

-- one small list panel per alert, top left under the Visor indicator
local function panel(id, title, lines, empty, x, y)
    local w = TW(title) + 16
    for _, e in ipairs(lines) do w = max(w, TW(e.text) + 16) end
    if #lines == 0 then w = max(w, TW(empty) + 16) end
    w = max(w, 150)
    local rowH = FS + 4
    local h = 22 + max(#lines, 1) * rowH
    local nextY = y + h + 8
    x, y = DCUI.HudPlace(id, x, y, w, h)
    Box3(x, y, w, h, T.Border, T.Bg, Z.box)
    Txt(title, x + 8, y + 4, T.Accent, Z.boxT)
    if #lines == 0 then Txt(empty, x + 8, y + 20, T.Sub, Z.boxT) end
    for i, e in ipairs(lines) do Txt(e.text, x + 8, y + 20 + (i - 1) * rowH, e.color, Z.boxT) end
    return nextY
end

DCUI:AddHud(function()
    local vp = ctx.vp
    if DCUI.Boot or not vp then return end
    local y = floor(vp.Y * 0.35)
    if modOn.value then y = panel("modalert", "Mod Alert", modLines, "No mods detected", 12, y) end
    if cd.value then panel("cheatdet", "Cheat Detector", cheatLines, "No suspects", 12, y) end
end)
end
local tracker = combat:Section("Trackers", "Right")
tracker:Toggle("Boss Tracker", false):SetVisible(not DCUI.GunGame)
-- Quest Tracker: a panel beside the menu, under the Server Browser, reaching down to the bottom of
-- the menu; shown while the menu is open. It lists your active quests' unfinished objectives from
-- ReplicatedStorage.Players.<you>.Status.Journey.Quests: one folder per quest (State = Active /
-- Complete), one per objective (Type, Amount, Progress, Complete, Optional). The game builds the
-- full wording ("Eliminate 9 Bandits") from a random seed in Modules.Quests and only writes it into
-- the Journey screen for the quest you select there. That text is read when the toggle is switched
-- on, then only if the selected quest's name changes (one Text read per refresh), and cached in
-- questtext.txt by quest + seed, so each Daily/Weekly is read once. Uncached objectives read as
-- their type ("Eliminate 7/9"). Refresh every 2 s while the menu is open, one quest per frame
-- (GetAttribute is ~1.2 ms each); nothing while it's closed.
;(function()
    local qOn = tracker:Toggle("Quest Tracker", false, nil, "Shows your active quests next to the menu")
    qOn:SetVisible(not DCUI.GunGame)
    local VERB = { Elimination = "Eliminate", HandOver = "Hand over", Explore = "Explore",
        OpenContainer = "Open containers" }
    local Q = { rows = {}, at = -99, busy = false }
    -- "BloodMoon" -> "Blood Moon"
    local function title(name) return (name:gsub("(%l)(%u)", "%1 %2")) end

    -- Journey screen text, cached as "Quest|seed|objective=text" lines
    local CACHE = "DeltaCore/questtext.txt"
    local words, ui = {}, {}
    pcall(function()
        for line in readfile(CACHE):gmatch("[^\n]+") do
            local k, v = line:match("^(.-)=(.*)$")
            if k then words[k] = v end
        end
    end)
    local function key(quest, seed, obj) return quest .. "|" .. tostring(seed or "story") .. "|" .. obj end
    local function findUi()
        local j = Svc("Players").LocalPlayer.PlayerGui.MainGui.MainFrame:FindFirstChild("Journey")
        if not j then return end
        for _, o in ipairs(j:GetDescendants()) do
            local n = o.Name
            if n == "Description" and o.Parent and o.Parent.Name == "Quests" then ui.desc = o.ListFrame
            elseif n == "InProgress" and o.Parent and o.Parent.Parent and o.Parent.Parent.Name == "Menu"
                and o.Parent.Parent.Parent and o.Parent.Parent.Parent.Name == "Quests" then
                ui.list = o.Frame -- Statistics has an InProgress list too
            end
        end
    end
    -- seeds: quest folder name -> Seed attribute (filled by refresh); done: finished quests, skipped
    local seeds, done = {}, {}
    local function readJourney()
        if not (ui.desc and ui.list) then
            -- GetDescendants of the Journey screen is the costly part: at most every 30 s
            if os.clock() < (ui.retryAt or 0) then return end
            ui.retryAt = os.clock() + 30
            findUi()
        end
        if not (ui.desc and ui.list) then return end
        local okN, shown = pcall(function() return ui.desc.QuestName.Text end)
        if not okN then ui.desc, ui.list = nil, nil return end -- the GUI was rebuilt (respawn)
        if shown == ui.lastShown then return end
        ui.lastShown = shown
        -- InProgress buttons are named after the quest folder; their label is "[Giver] Quest Name"
        local folder
        for _, b in ipairs(ui.list:GetChildren()) do
            local lbl = b:FindFirstChild("TextLabel")
            if lbl and b.Name ~= "Template" and lbl.Text:gsub("^%[.-%]%s*", "") == shown then folder = b.Name break end
        end
        if not folder then return end
        local changed = false
        for _, l in ipairs(ui.desc.Objectives:GetChildren()) do
            if l.Name ~= "Template" and l.ClassName == "TextLabel" then
                -- "* (Optional) Collect gear [0/1]" -> "Collect gear"; the tracker adds its own "(optional)"
                local t = l.Text:match("^%*%s*(.-)%s*%[[^%]]*%]%s*$")
                t = t and t:gsub("^%([Oo]ptional%)%s*", "")
                local k = key(folder, seeds[folder], l.Name)
                if t and t ~= "" and words[k] ~= t then words[k], changed = t, true end
            end
        end
        if changed then
            -- old Daily/Weekly rolls are dropped; story quests ("story") are kept
            local lines = {}
            for k, v in pairs(words) do
                local q, sd = k:match("^(.-)|(.-)|")
                if sd == "story" or tostring(seeds[q]) == sd then lines[#lines + 1] = k .. "=" .. v
                else words[k] = nil end
            end
            pcall(writefile, CACHE, table.concat(lines, "\n"))
        end
        return changed
    end

    local function refresh()
        Q.busy = true
        task.spawn(function()
            local rows = {}
            pcall(function()
                local quests = Svc("ReplicatedStorage").Players[Svc("Players").LocalPlayer.Name]
                    .Status.Journey.Quests
                for _, quest in ipairs(quests:GetChildren()) do
                    local skip = done[quest.Name]
                    if not skip then pcall(function()
                        local state = Attr(quest, "State")
                        if state == "Complete" then done[quest.Name] = true end -- never read again
                        if state ~= "Active" then return end
                        local seed = Attr(quest, "Seed")
                        seeds[quest.Name] = seed
                        local objs = {}
                        for _, o in ipairs(quest:GetChildren()) do
                            if not Attr(o, "Complete") then
                                local typ = Attr(o, "Type")
                                local amt = tonumber(Attr(o, "Amount"))
                                local prog = tonumber(Attr(o, "Progress")) or 0
                                objs[#objs + 1] = {
                                    -- the Journey label is named after the objective folder or its Type
                                    -- (folder "Elimination2" shows as "Elimination")
                                    text = (words[key(quest.Name, seed, o.Name)] or words[key(quest.Name, seed, tostring(typ))]
                                        or VERB[typ] or tostring(typ or o.Name))
                                        .. (Attr(o, "Optional") and " (optional)" or ""),
                                    prog = prog, amt = amt,
                                }
                            end
                        end
                        if #objs > 0 then rows[#rows + 1] = { head = title(quest.Name) }; for _, ob in ipairs(objs) do rows[#rows + 1] = ob end end
                    end) end
                    if not skip then Sleep() end -- spread the reads, one quest a frame
                end
            end)
            -- the Journey text, after seeds are known; re-read only when the selected quest changes
            local ok, changed = pcall(readJourney)
            -- new wording found: rebuild the rows on the next frame instead of in 2 s
            Q.rows, Q.at, Q.busy = rows, (ok and changed) and -99 or os.clock(), false
        end)
    end

    DCUI:AddHud(function(now)
        if not (DCUI.Open and qOn.value) or DCUI.Boot or DCUI.GunGame then return end
        if not Q.busy and now - Q.at > 2 then refresh() end
        local vp = ctx.vp
        local W = 330
        local sp = DCUI.ServerBrowserOn and DCUI.InLobby and DCUI.SidePanel
        local x = sp and sp.x or DCUI.X + DCUI.W + 8
        if not sp and vp and x + W > vp.X then x = DCUI.X - W - 8 end
        local y = sp and sp.bottom + 8 or DCUI.Y
        local h = max(DCUI.Y + DCUI.H - y, 60)
        Box3(x, y, W, h, T.Border, T.Bg, Z.win)
        Rect(x, y, W, 2, T.Accent, Z.panel)
        Txt("Quest Tracker", x + 8, y + 8, T.Text, Z.txt)
        local rowH = FS + 7
        local ry, last = y + 30, y + h - rowH - 4
        if #Q.rows == 0 then Txt(Q.at < 0 and "loading..." or "No active quests", x + 10, ry, T.Dim, Z.txt) end
        for _, r in ipairs(Q.rows) do
            if ry > last then Txt("...", x + 10, ry, T.Dim, Z.txt) break end
            if r.head then
                Txt(fit(r.head, W - 20), x + 10, ry, T.Accent, Z.txt)
            else
                local count = r.amt and (r.prog .. "/" .. r.amt) or ""
                Txt(fit("- " .. r.text, W - 40 - TW(count)), x + 18, ry, T.Text, Z.txt)
                Txt(count, x + W - 10 - TW(count), ry, T.Sub, Z.txt)
                if r.amt and r.amt > 0 then
                    -- thin progress bar under the objective
                    Rect(x + 18, ry + FS + 2, W - 28, 2, T.Row, Z.row)
                    Rect(x + 18, ry + FS + 2, floor((W - 28) * clamp(r.prog / r.amt, 0, 1)), 2, T.Accent, Z.row + 1)
                end
            end
            ry = ry + rowH
        end
    end)
end)()
if DCUI.GunGame then tracker:Label("Off in Gun Game") end

local invSec = combat:Section("Inventory View", "Right")
do
-- Inventory View: the inventory of the player at your crosshair (the Target HUD's pick), read
-- from ReplicatedStorage.Players.<name>.Inventory as V4's Inv Aim did. Items are ObjectValues;
-- clothing and backpacks hold their own Inventory folder, listed indented under them. Each read
-- is done in one go with no pauses: items are destroyed when dropped, and reading one after a
-- pause could touch freed memory and crash Matcha. The panel sits on the right under the hunger icon until moved.
local INV_CATEGORY = { -- item name -> category, from V4
    ["ADAR15"]="Weapons",["AKM"]="Weapons",["AKMN"]="Weapons",["AsVal"]="Weapons",
    ["DV2"]="Weapons",["FAL"]="Weapons",["FlareGun"]="Weapons",["GoldenMakarov"]="Weapons",
    ["GoldenDV2"]="Weapons",["RealGoldenDV2"]="Weapons",["IZh12"]="Weapons",
    ["IZh81"]="Weapons",["M4"]="Weapons",["M9XR7"]="Weapons",["MK23"]="Weapons",
    ["MP443"]="Weapons",["MP5SD"]="Weapons",["Makarov"]="Weapons",["Mosin"]="Weapons",
    ["PKM"]="Weapons",["PPSH41"]="Weapons",["R700"]="Weapons",["RPG7"]="Weapons",
    ["SKS"]="Weapons",["SPSh44"]="Weapons",["SVD"]="Weapons",["Saiga12"]="Weapons",
    ["TFZ0"]="Weapons",["TFZ98S"]="Weapons",["TOZ106"]="Weapons",["TT33"]="Weapons",
    ["VZ61"]="Weapons",
    ["12gaAP"]="Ammo",["12gaBuckshot"]="Ammo",["12gaFlechette"]="Ammo",["12gaSlug"]="Ammo",
    ["20Rnd556"]="Ammo",["20rndFAL"]="Ammo",["30rndFAL"]="Ammo",
    ["338AP"]="Ammo",["338T"]="Ammo",["45AP"]="Ammo",["45Tracer"]="Ammo",
    ["556x45AP"]="Ammo",["556x45Tracer"]="Ammo",
    ["762x25AP"]="Ammo",["762x25MAG"]="Ammo",["762x25Rnd71Mag"]="Ammo",
    ["762x25TTMAG"]="Ammo",["762x25Tracer"]="Ammo",
    ["762x39AP"]="Ammo",["762x39ImprMAG"]="Ammo",["762x39MAG"]="Ammo",
    ["762x39Rnd75Mag"]="Ammo",["762x39Tracer"]="Ammo",
    ["762x51AP"]="Ammo",["762x51Tracer"]="Ammo",
    ["762x54AP"]="Ammo",["762x54Rnd10Mag"]="Ammo",["762x54Rnd20Mag"]="Ammo",["762x54Tracer"]="Ammo",
    ["9x18AP"]="Ammo",["9x18MakarovDrumMag"]="Ammo",["9x18MakarovMAG"]="Ammo",
    ["9x18Tracer"]="Ammo",["9x18Z"]="Ammo",["9x18vzDrumMag"]="Ammo",["9x18vzMag"]="Ammo",
    ["9x19AP"]="Ammo",["9x19MP443MAG"]="Ammo",["9x19MP5DrumMAG"]="Ammo",
    ["9x19MP5MAG"]="Ammo",["9x19Tracer"]="Ammo",
    ["9x39AP"]="Ammo",["9x39Mag"]="Ammo",["9x39Rnd30Mag"]="Ammo",["9x39Z"]="Ammo",
    ["AmmoBoxPKM100rnd"]="Ammo",["Bolts"]="Ammo",["Fuze"]="Ammo",
    ["Mag556"]="Ammo",["Mag556Rnd100"]="Ammo",["MagR700"]="Ammo",
    ["MagTFZ98"]="Ammo",["MagTOZ106"]="Ammo",["MK23ExtMag"]="Ammo",
    ["PG7"]="Ammo",["PMAG10rnd"]="Ammo",["SaigaMag20rnd"]="Ammo",["SaigaMag5rnd"]="Ammo",
    ["AA2"]="Medical",["AI2"]="Medical",["AI4"]="Medical",["Bandage"]="Medical",
    ["Defib"]="Medical",["IFAK"]="Medical",["Rags"]="Medical",["WoundDressing"]="Medical",
    ["6B2"]="Armour",["6B23"]="Armour",["6B27"]="Armour",["6B43"]="Armour",
    ["6B47"]="Armour",["6B5"]="Armour",["Altyn"]="Armour",["AltynVisor"]="Armour",
    ["AramidFabric"]="Armour",["Balaclava"]="Armour",["CombatGloves"]="Armour",
    ["ConcealedVest"]="Armour",["DozerArmor"]="Armour",["FastMT"]="Armour",
    ["FastVisor"]="Armour",["GhillieHood"]="Armour",["GhillieLegs"]="Armour",
    ["GhillieTorso"]="Armour",["GP5"]="Armour",["HandWraps"]="Armour",
    ["HeadMount"]="Armour",["HSPV"]="Armour",["IOTV4"]="Armour",["JPC"]="Armour",
    ["KneePads"]="Armour",["Kulon"]="Armour",["LegArmor"]="Armour",
    ["LowCutVisor"]="Armour",["Lvl4Plate"]="Armour",["MaskaVisor"]="Armour",
    ["MotorcycleHelmet"]="Armour",["MotorcycleHelmetVisor"]="Armour",
    ["ScavKingHelmet"]="Armour",["ScavKingVest"]="Armour",["SewnMask"]="Armour",
    ["SSH68"]="Armour",["TankCap"]="Armour",["TitanShield"]="Armour",["TORS"]="Armour",
    ["UNOHelmet"]="Armour",["UNOVest"]="Armour",["ZSh"]="Armour",["ZShVisor"]="Armour",
    ["ACOG"]="Attachments",["DefaultFrontMosin"]="Attachments",["DefaultStockMosin"]="Attachments",
    ["ELCAN"]="Attachments",["FlashHiderAKM"]="Attachments",["FlashHiderFAL"]="Attachments",
    ["FlashHiderKAC"]="Attachments",["FlashHiderM4"]="Attachments",["FlashHiderSVD"]="Attachments",
    ["Flashlight"]="Attachments",["FrontADAR"]="Attachments",["FrontAKMN"]="Attachments",
    ["FrontAsVal"]="Attachments",["FrontFAL"]="Attachments",["FrontIZh12"]="Attachments",
    ["FrontIZh81"]="Attachments",["FrontM4"]="Attachments",["FrontMK12"]="Attachments",
    ["FrontPKM"]="Attachments",["FrontRomanianAKMN"]="Attachments",["FrontSKS"]="Attachments",
    ["FrontSVD"]="Attachments",["FrontSaiga"]="Attachments",["FrontTimberwolf"]="Attachments",
    ["GP5Filter"]="Attachments",["HandleAKMN"]="Attachments",["HandleAsVal"]="Attachments",
    ["HandleFAL"]="Attachments",["HandleM4"]="Attachments",["HandleRK3AKMN"]="Attachments",
    ["HoloSight"]="Attachments",["ImprFrontAKM"]="Attachments",["ImprHandleAKM"]="Attachments",
    ["ImprStockAKM"]="Attachments",["KACSuppressor"]="Attachments",["LaserPointer"]="Attachments",
    ["LPVO"]="Attachments",["MuzzleBrakeAKM"]="Attachments",["OKP7"]="Attachments",
    ["OilCanSuppressor"]="Attachments",["ONV9"]="Attachments",["PBS1"]="Attachments",
    ["PEQ15"]="Attachments",["PistolMuzzleBrake"]="Attachments",["PN6K5"]="Attachments",
    ["PolymerStockAKMN"]="Attachments",["PolymerStockFAL"]="Attachments",
    ["PSO1"]="Attachments",["PuScope"]="Attachments",["QuadNVG"]="Attachments",
    ["Reapir"]="Attachments",["Scope6X"]="Attachments",["SniperScope"]="Attachments",
    ["SOCOM556"]="Attachments",["SRO"]="Attachments",
    ["StockA5"]="Attachments",["StockADAR"]="Attachments",["StockAKMN"]="Attachments",
    ["StockAsVal"]="Attachments",["StockFAL"]="Attachments",["StockIZh12"]="Attachments",
    ["StockIZh81"]="Attachments",["StockM4"]="Attachments",["StockMK12"]="Attachments",
    ["StockMP5"]="Attachments",["StockPKM"]="Attachments",["StockPPSH41"]="Attachments",
    ["StockPT1AKMN"]="Attachments",["StockSKS"]="Attachments",["StockSVD"]="Attachments",
    ["T1Sight"]="Attachments",["T12W"]="Attachments",["TacticalFrontAKMN"]="Attachments",
    ["TacticalFrontFAL"]="Attachments",["TacticalFrontHarpoonSVD"]="Attachments",
    ["TacticalFrontSKS"]="Attachments",["TacticalFrontSVD"]="Attachments",
    ["TacticalStockHarpoonSVD"]="Attachments",["TacticalStockSKS"]="Attachments",
    ["TacticalStockSVD"]="Attachments",["TimberWolfSuppressor"]="Attachments",
    ["Beans"]="Food",["BloxyCola"]="Food",["CatfrogSoda"]="Food",["ChocolateBar"]="Food",
    ["CondensedMilk"]="Food",["Immunster"]="Food",["ImmunsterReactor"]="Food",
    ["ImmunsterWinter"]="Food",["KevCola"]="Food",["MaxEnergy"]="Food",
    ["ResKola"]="Food",["Tortilla"]="Food",["WaterBottle"]="Food",
    ["F1"]="Grenades",["GrenadeTrap"]="Grenades",["M84"]="Grenades",
    ["MON50"]="Grenades",["PMN2"]="Grenades",["RGD5"]="Grenades",["RGO"]="Grenades",
    ["Snowball"]="Grenades",
    ["Attak5"]="Backpacks",["Bandoiler"]="Backpacks",["Lynx"]="Backpacks",
    ["Smersh"]="Backpacks",["SpecopsBackpack"]="Backpacks",["WastelandBackpack"]="Backpacks",
    ["ATCKey"]="Keys",["AirfieldTunnelsKey"]="Keys",["Apartment13Key"]="Keys",
    ["Apartment21Key"]="Keys",["B05Key"]="Keys",["BlueCard"]="Keys",
    ["CitySubstationtKey"]="Keys",["CraneKey"]="Keys",["DormA211Key"]="Keys",
    ["DormB203Key"]="Keys",["EstonianBorderMap"]="Keys",["EVACKey"]="Keys",
    ["FactoryGarageKey"]="Keys",["FrigateKey"]="Keys",["FuelingStationKey"]="Keys",
    ["GoldenTicket"]="Keys",["HydroBasementKey"]="Keys",["KeyChain"]="Keys",
    ["LighthouseKey"]="Keys",["Map"]="Keys",["OrangeCard"]="Keys",["PoolKey"]="Keys",
    ["RedCard"]="Keys",["Villa1Key"]="Keys",["VillageKey"]="Keys",
    ["AABattery"]="Valuables",["CFan"]="Valuables",["CPU"]="Valuables",
    ["DAGR"]="Valuables",["Gold50g"]="Valuables",["GoldWatch"]="Valuables",
    ["GPU"]="Valuables",["OilCan"]="Valuables",["PDA"]="Valuables",
    ["Pathfinder"]="Valuables",["PortableConsole"]="Valuables",["PSU"]="Valuables",
    ["RAM"]="Valuables",["Rubles"]="Valuables",["SSD"]="Valuables",
    ["SerumGreen"]="Valuables",["SerumPurple"]="Valuables",
    ["SerumRed"]="Valuables",["SerumYellow"]="Valuables",
    ["Smartphone"]="Valuables",["SolterStatue"]="Valuables",
    ["AntonPlush"]="Valuables",["DozerPlush"]="Valuables",["WhisperPlush"]="Valuables",
    ["CopperCoil"]="Crafting",["CottonFabric"]="Crafting",["DuctTape"]="Crafting",
    ["FlatScrewdriver"]="Crafting",["Gunpowder"]="Crafting",["Hammer"]="Crafting",
    ["LinenFabric"]="Crafting",["MetalChunks"]="Crafting",["Nails"]="Crafting",
    ["Nuts"]="Crafting",["PH2Screwdriver"]="Crafting",["Planks"]="Crafting",
    ["RepairKit"]="Crafting",["RipstopFabric"]="Crafting",["SteelPipe"]="Crafting",
    ["SuperGlue"]="Crafting",["WeaponParts"]="Crafting",["Wrench"]="Crafting",
    ["CamoPants"]="Clothing",["CamoShirt"]="Clothing",["CivilianPants"]="Clothing",
    ["CivilianShirt"]="Clothing",["GorkaPants"]="Clothing",["GorkaShirt"]="Clothing",
    ["SantaHat"]="Clothing",["SummerPants"]="Clothing",["SummerShirt"]="Clothing",
    ["WastelandPants"]="Clothing",["WastelandShirt"]="Clothing",
    ["AnarchyTomahawk"]="Melee",["ButterflyKnife"]="Melee",["Cutlass"]="Melee",
    ["FlipKnifeShark"]="Melee",["Greatsword"]="Melee",["IceAxe"]="Melee",
    ["IceDagger"]="Melee",["Karambit"]="Melee",["Kukri"]="Melee",
    ["Longsword"]="Melee",["M9Fade"]="Melee",["PlasmaNinjato"]="Melee",["Scythe"]="Melee",
    ["Barricade"]="Misc",["Football"]="Misc",["GiftTier1"]="Misc",
    ["GiftTier2"]="Misc",["GiftTier3"]="Misc",["Radio"]="Misc",["Sandbag"]="Misc",
}
local INV_STACK = { Ammo = true, Food = true, Medical = true, Grenades = true, Valuables = true, Misc = true }
-- always hidden: tools everyone carries, and crafting materials
local INV_EXCLUDE = { Lighter = true, Pathfinder = true, EstonianBorderMap = true, DAGR = true, Radio = true }
local INV_CATS = { "Weapons", "Melee", "Ammo", "Medical", "Food", "Grenades", "Armour", "Clothing",
    "Backpacks", "Attachments", "Keys", "Valuables", "Misc" }
local invShow = {}
local function setShow(list) invShow = {}; for _, c in ipairs(list) do invShow[c] = true end end
setShow(INV_CATS)

local inv = invSec:Toggle("Inventory View", false, function(v) DCUI.InvViewOn = v and not DCUI.GunGame end,
    "Shows the inventory of the player at your crosshair"):SetVisible(not DCUI.GunGame)
invSec:Dropdown("Categories", INV_CATS, INV_CATS, true, setShow, "Pick which item types are listed"):DependsOn(inv)
    :SetVisible(not DCUI.GunGame)
if DCUI.GunGame then invSec:Label("Off in Gun Game") end

-- Matcha's GetAttribute costs about 1 ms a call (measured live: 652 items, 1.05 ms
-- each, against 0.02-0.04 ms for Name, Address, GetChildren or FindFirstChild). A stack's Amount
-- is kept per item address (with its name, so a reused address isn't trusted) and asked again
-- only after 30 s; Inventory View and Server Inventory View share the cache.
DCUI.Amounts = { ttl = 30, by = {}, swept = 0 }
function DCUI.StackAmount(item, name, now)
    local A = DCUI.Amounts
    local okA, addr = pcall(function() return item.Address end)
    local c = okA and A.by[addr]
    if c and c.name == name and now - c.at < A.ttl then return c.v end
    local okG, amt = pcall(function() return Attr(item, "Amount") end)
    local v = (okG and type(amt) == "number" and amt >= 1 and amt <= 10000) and amt or 1
    if okA then A.by[addr] = { name = name, v = v, at = now } end
    -- forget amounts not refreshed for a while (items used up, players gone), once a minute
    if now - A.swept > 60 then
        A.swept = now
        for k, e in pairs(A.by) do if now - e.at > A.ttl * 4 then A.by[k] = nil end end
    end
    return v
end

local IV = { rows = nil, name = nil, hy = nil, hAt = -99, recent = {} }
-- Matcha reads the game's memory from outside, with nothing stopping the game changing an
-- inventory mid-read, and a read that catches an item being moved or dropped could take it down.
-- So an inventory is read once when you aim at someone new, and not again until the target
-- changes.

-- returns how many rows it added; budget caps the items read per inventory
local function walk(folder, depth, out, budget)
    if depth > 4 or budget.left <= 0 then return 0 end
    local okK, kids = pcall(function() return folder:GetChildren() end)
    if not okK then return 0 end
    local folderAddr = select(2, pcall(function() return folder.Address end))
    local added = 0
    for _, item in ipairs(kids) do
        if budget.left <= 0 then break end
        budget.left = budget.left - 1
        -- an item no longer under this folder is not read at all (DCUI.Mem.childOf)
        local okN, name = pcall(function() return DCUI.Mem.childOf(item.Address, folderAddr) and item.Name or nil end)
        okN = okN and type(name) == "string"
        local cat = okN and (INV_CATEGORY[name] or "Misc")
        if okN and name ~= "" and not INV_EXCLUDE[name] and cat ~= "Crafting" then
            local okS, sub = pcall(function() return item:FindFirstChild("Inventory") end)
            if okS and sub then
                local at = #out + 1
                out[at] = { text = name, depth = depth, head = true }
                local got = walk(sub, depth + 1, out, budget)
                -- drop a container whose own type and contents are all filtered out
                if got == 0 and not invShow[cat] then out[at] = nil else added = added + 1 + got end
            elseif invShow[cat] then
                local suffix = ""
                if INV_STACK[cat] then
                    local amt = DCUI.StackAmount(item, name, budget.now)
                    if amt > 1 then suffix = " x" .. amt end
                end
                out[#out + 1] = { text = (depth > 0 and "- " or "") .. name .. suffix, depth = depth }
                added = added + 1
            end
        end
    end
    return added
end

DCUI.Loop("inventory view", function()
    while not DCUI.dead do
        if not DCUI.Boot and inv.value and not DCUI.GunGame then
            local th = DCUI.TargetHud
            local t = th and th.cur
            local now = os.clock()
            if t and t.name ~= IV.name then
                -- the crosshair can flick between two players several times a second; an
                -- inventory read in the last 3 s is shown again instead of read again
                local r = IV.recent[t.name]
                if r and now - r.at < 3 then
                    IV.name, IV.rows = t.name, r.rows
                elseif DCUI.TargetsStale() then
                    -- someone just left: wait for the next player scan before reading anyone
                else
                    local ok, node = pcall(DCUI.PD.inventory, t.name)
                    if ok and node then
                        DCUI.Log.event("inv read " .. t.name)
                        DCUI.Log.flush(true)
                        DCUI.Log.step("inv " .. t.name)
                        local rows = {}
                        walk(node, 0, rows, { left = 80, now = now })
                        DCUI.Log.step("inv done")
                        IV.name, IV.rows = t.name, rows
                        IV.recent[t.name] = { rows = rows, at = now }
                        for n, e in pairs(IV.recent) do if now - e.at > 3 then IV.recent[n] = nil end end
                    end
                end
            elseif not t then
                IV.name, IV.rows = nil, nil
            end
            -- the hunger icon's spot, for the panel's default position (looked up every 5s)
            if now - IV.hAt > 5 then
                IV.hAt = now
                pcall(function()
                    local h = Svc("Players").LocalPlayer.PlayerGui.MainGui.MainFrame
                        .Notifications.StatusEffects.Hunger
                    IV.hy = floor(h.AbsolutePosition.Y) + 40
                end)
            end
        else
            IV.name, IV.rows = nil, nil
        end
        -- quick turnaround so a new target's inventory shows almost as soon as the HUD card does;
        -- the loop only reads when the target changes, so checking often costs nothing
        Sleep(0.05)
    end
end)

DCUI:AddHud(function()
    local vp = ctx.vp
    if DCUI.Boot or not vp or not inv.value or DCUI.GunGame then return end
    -- shown and hidden with the Target HUD card: only while the HUD's current target is the
    -- player whose inventory was read
    local th = DCUI.TargetHud
    local cur = th and th.cur
    local rows, name = IV.rows, IV.name
    if not cur or cur.name ~= name then rows = nil end
    local y0 = IV.hy or 240
    if not rows then
        if DCUI.Open then
            local w, h = 200, 22
            local x, y = DCUI.HudPlace("invview", vp.X - w - 12, y0, w, h)
            Box3(x, y, w, h, T.Border, T.Bg, Z.box, 0.6)
            Txt("Inventory View (drag to move)", x + 8, y + 4, T.Sub, Z.boxT, false, 0.6)
        end
        return
    end
    local rowH = FS + 3
    local w = max(160, TW(name) + 16)
    for _, r in ipairs(rows) do w = max(w, TW(r.text) + 16 + r.depth * 14) end
    local h = 26 + max(#rows, 1) * rowH + 4
    local x, y = DCUI.HudPlace("invview", vp.X - w - 12, y0, w, h)
    Box3(x, y, w, h, T.Border, T.Bg, Z.box)
    Rect(x, y, w, 1, T.Accent, Z.boxC)
    Txt(name, x + 8, y + 4, T.Text, Z.boxT)
    Line(x + 1, y + 21, x + w - 1, y + 21, T.Border, Z.boxC)
    if #rows == 0 then Txt("(empty)", x + 8, y + 26, T.Sub, Z.boxT) end
    -- all text white; a clothing or backpack row gets a shaded bar and its contents are indented
    -- under it, so it's clear which items are inside what
    for i, r in ipairs(rows) do
        local ry = y + 26 + (i - 1) * rowH
        if r.head then
            Rect(x + 4 + r.depth * 14, ry - 1, w - 8 - r.depth * 14, rowH, T.Row, Z.boxC)
            Rect(x + 4 + r.depth * 14, ry - 1, 2, rowH, T.Accent, Z.boxC + 1)
        end
        Txt(r.text, x + 8 + r.depth * 14 + (r.head and 2 or 0), ry, T.Text, Z.boxT)
    end
end)

-- Server Inventory View: every other player's gear in one panel, read from the same
-- ReplicatedStorage.Players.<name>.Inventory folders. One player is read per tick, each read in
-- one go like above, so a 14-player server (398 items, 27.6 ms for all) refreshes in
-- about 4 s with no long pause. Contents of clothing and backpacks are counted in with the rest.
local svOn = invSec:Toggle("Server Inventory View", false, nil, "Lists the gear of every player on the server")
    :SetVisible(not DCUI.GunGame)
-- Server Items: every known item, grouped by category (Weapons first), picked one by one.
-- Starts on all Weapons, Armour and Backpacks. Items the game added that aren't in the list
-- yet are added to the end of it the first time someone is seen carrying one.
local CAT_ORDER = {}
for i, c in ipairs(INV_CATS) do CAT_ORDER[c] = i end
local SV_ITEMS = {}
for name, cat in pairs(INV_CATEGORY) do
    if cat ~= "Crafting" and not INV_EXCLUDE[name] then SV_ITEMS[#SV_ITEMS + 1] = name end
end
table.sort(SV_ITEMS, function(a, b)
    local ca, cb = CAT_ORDER[INV_CATEGORY[a]] or 99, CAT_ORDER[INV_CATEGORY[b]] or 99
    if ca ~= cb then return ca < cb end
    return a:lower() < b:lower()
end)
-- items found on players that aren't in V4's list, kept in <Folder>/items_seen.txt (one name a
-- line) and added before any config loads, so a ticked one stays ticked across reloads
local seenFile = DCUI.Folder .. "\\items_seen.txt"
local SV_KNOWN = {}
for _, n in ipairs(SV_ITEMS) do SV_KNOWN[n] = true end
pcall(function()
    for n in readfile(seenFile):gmatch("[^\r\n]+") do
        if not SV_KNOWN[n] and not INV_EXCLUDE[n] then SV_KNOWN[n] = true; SV_ITEMS[#SV_ITEMS + 1] = n end
    end
end)
local seenExtra = {}
for i = #SV_ITEMS, 1, -1 do if INV_CATEGORY[SV_ITEMS[i]] then break end seenExtra[#seenExtra + 1] = SV_ITEMS[i] end

local svShow = {}
local function setSv(list) svShow = {}; for _, n in ipairs(list) do svShow[n] = true end end
-- nothing ticked until you pick items or load a config that has some
local svList = invSec:Dropdown("Server Items", {}, SV_ITEMS, true, setSv,
    "Pick which items the server list shows"):DependsOn(svOn):SetVisible(not DCUI.GunGame)
svList.ddMax = 20
svList.allChoices = SV_ITEMS
local function addSeen(name)
    if SV_KNOWN[name] then return end
    SV_KNOWN[name] = true
    SV_ITEMS[#SV_ITEMS + 1] = name
    seenExtra[#seenExtra + 1] = name
    pcall(writefile, seenFile, table.concat(seenExtra, "\n"))
    svList.lastQ = nil -- rebuild the shown list so a search can find it
end
-- Find Item filters the list as you type (case-insensitive, anywhere in the name). Not saved
-- with configs, so a config never opens with a filtered list.
local find = invSec:Textbox("Find Item", "", nil, "Type to filter the Server Items list")
    :DependsOn(svOn):SetVisible(not DCUI.GunGame)
find.noSave = true
DCUI:AddHud(function()
    if not svOn.value then return end
    local q = (DCUI.focus == find and find.buf or find.value) or ""
    q = q:lower()
    if q == svList.lastQ then return end
    svList.lastQ = q
    if q == "" then svList:UpdateChoices(SV_ITEMS) return end
    local out = {}
    for _, n in ipairs(SV_ITEMS) do
        if n:lower():find(q, 1, true) then out[#out + 1] = n end
    end
    svList:UpdateChoices(out)
end)
-- Clear Items acts on what the list shows: the whole list, or only the search's matches
invSec:Button("Clear Items", function()
    local out = {}
    for _, n in ipairs(svList.value) do if not listHas(svList.choices, n) then out[#out + 1] = n end end
    svList:Set(out)
end):DependsOn(svOn):SetVisible(not DCUI.GunGame)

local SV = { names = {}, idx = 0 } -- names: player -> { items = {{name, cat, n}}, at }
local function collect(folder, depth, counts, budget)
    if depth > 4 or budget.left <= 0 then return end
    local okK, kids = pcall(function() return folder:GetChildren() end)
    if not okK then return end
    local folderAddr = select(2, pcall(function() return folder.Address end))
    for _, item in ipairs(kids) do
        if budget.left <= 0 then return end
        budget.left = budget.left - 1
        -- an item no longer under this folder is not read at all (DCUI.Mem.childOf)
        local okN, name = pcall(function() return DCUI.Mem.childOf(item.Address, folderAddr) and item.Name or nil end)
        if okN and type(name) == "string" and name ~= "" and not INV_EXCLUDE[name] then
            local n = 1
            if INV_STACK[INV_CATEGORY[name] or "Misc"] then n = DCUI.StackAmount(item, name, budget.now) end
            counts[name] = (counts[name] or 0) + n
            local okS, sub = pcall(function() return item:FindFirstChild("Inventory") end)
            if okS and sub then collect(sub, depth + 1, counts, budget) end
        end
    end
end

DCUI.Loop("server inventory", function()
    while not DCUI.dead do
        if not DCUI.Boot and svOn.value and not DCUI.GunGame then
            local okP, list = pcall(function()
                -- by name: Matcha hands out a new wrapper per read, so pl ~= LocalPlayer was always
                -- true and you were listed too
                local me, out = Svc("Players").LocalPlayer.Name, {}
                for _, pl in ipairs((DCUI.PlayerList())) do
                    local n = pl.Name
                    if n ~= me then out[#out + 1] = n end
                end
                return out
            end)
            if okP then
                local live = {}
                for _, n in ipairs(list) do live[n] = true end
                for n in pairs(SV.names) do if not live[n] then SV.names[n] = nil end end
                table.sort(list, function(a, b) return a:lower() < b:lower() end)
                SV.order = list
                -- someone left since the list was taken: skip this pass rather than read a player
                -- whose data may already be gone (DCUI.TargetsStale compares the list by memory)
                if #list > 0 and not DCUI.TargetsStale() then
                    SV.idx = SV.idx % #list + 1
                    local who = list[SV.idx]
                    DCUI.Log.step("svinv " .. who)
                    local ok, node = pcall(DCUI.PD.inventory, who)
                    if ok and node then
                        DCUI.Log.event("svinv read", true)
                        local counts = {}
                        local now = os.clock()
                        -- one player's read stays inside one frame: pausing mid-read would let the game
                        -- remove an item between reads (a build that paused every 4 ms closed Matcha once
                        -- with it, cause not confirmed, so the pause was taken back out)
                        collect(node, 0, counts, { left = 150, now = now })
                        local items = {}
                        for name, n in pairs(counts) do
                            local cat = INV_CATEGORY[name] or "Misc"
                            if cat ~= "Crafting" then
                                items[#items + 1] = { name = name, cat = cat, n = n }
                                if not INV_CATEGORY[name] then addSeen(name) end
                            end
                        end
                        DCUI.Log.step("svinv done")
                        table.sort(items, function(a, b)
                            local ca, cb = CAT_ORDER[a.cat] or 99, CAT_ORDER[b.cat] or 99
                            if ca ~= cb then return ca < cb end
                            return a.name < b.name
                        end)
                        SV.names[who] = { items = items }
                    end
                end
            end
            Sleep(0.3)
        else
            SV.names, SV.order, SV.idx = {}, nil, 0
            Sleep(0.25)
        end
    end
end)

DCUI:AddHud(function()
    local vp = ctx.vp
    if DCUI.Boot or not vp or not svOn.value or DCUI.GunGame then return end
    local order = SV.order or {}
    -- Inventory View's look: each player carrying a picked item gets a shaded name bar with the
    -- items listed under it; players with none of them are left out to keep the panel small
    local rows, shown = {}, 0
    for _, who in ipairs(order) do
        local e = SV.names[who]
        if e then
            local first = true
            for _, it in ipairs(e.items) do
                if svShow[it.name] then
                    if first then rows[#rows + 1] = { text = who, head = true }; first = false; shown = shown + 1 end
                    rows[#rows + 1] = { text = "- " .. it.name .. (it.n > 1 and (" x" .. it.n) or "") }
                end
            end
        end
    end
    local title = "Server Inventory (" .. shown .. "/" .. #order .. ")"
    local rowH = FS + 3
    local w = max(160, TW(title) + 16)
    for _, r in ipairs(rows) do w = max(w, TW(r.text) + 16 + (r.head and 0 or 14)) end
    local h = 26 + max(#rows, 1) * rowH + 4
    local x, y = DCUI.HudPlace("svinv", 12, 220, w, h)
    Box3(x, y, w, h, T.Border, T.Bg, Z.box)
    Rect(x, y, w, 1, T.Accent, Z.boxC)
    Txt(title, x + 8, y + 4, T.Text, Z.boxT)
    Line(x + 1, y + 21, x + w - 1, y + 21, T.Border, Z.boxC)
    if #rows == 0 then
        local msg = #order == 0 and "(no other players)"
            or (next(svShow) == nil and "(tick items in Server Items)" or "(nobody has the picked items)")
        Txt(msg, x + 8, y + 26, T.Sub, Z.boxT)
    end
    for i, r in ipairs(rows) do
        local ry = y + 26 + (i - 1) * rowH
        if r.head then
            Rect(x + 4, ry - 1, w - 8, rowH, T.Row, Z.boxC)
            Rect(x + 4, ry - 1, 2, rowH, T.Accent, Z.boxC + 1)
            Txt(r.text, x + 10, ry, T.Text, Z.boxT)
        else
            Txt(r.text, x + 8 + 14, ry, T.Text, Z.boxT)
        end
    end
end)
end

-- Players On Map: dots for you and the players DeltaCore can see, drawn over the game's own map
-- while it is open (the game marks only you, and only with a GPS item).
-- The place of a dot is the game's own formula, from its MapGPS script (decompiled 2026-12-16,
-- DeltaCore/_new/_MapGPS_live.lua): a marker sits at 0.5 + (X - 208) / SizeReal across and
-- 0.5 + (Z + 203) / SizeReal down the map frame; SizeReal is an attribute of the map shown (8050 on
-- Estonian Border). Panning and zooming move and resize that frame, so its place is read every frame.
-- Where the others are comes from DCUI.ServerPos (the server's own value, so players out of
-- render are drawn too). A player who is dead or not spawned is drawn faint.
function DCUI.MapPoint(wx, wz, fx, fy, fw, fh, sizeReal)
    return fx + fw * (0.5 + (wx - 208) / sizeReal), fy + fh * (0.5 + (wz + 203) / sizeReal)
end
if not DCUI.VisualsOff then (function()
    local sec = vis:Section("Map", "Left")
    local on = sec:Toggle("Players On Map", false, nil,
        "Shows you and every player in the server on the game's map while it is open"):SetVisible(not DCUI.GunGame)
    local names = sec:Toggle("Show Names", true, nil, "Names beside the dots"):DependsOn(on):SetVisible(not DCUI.GunGame)
    sec:Toggle("Render Players", true, function(v) DCUI.FarOn = v end,
        "Also shows players the game has not rendered: map dots, All tracers and the Target HUD")
        :SetVisible(not DCUI.GunGame)
    local dotCol = sec:Colorpicker("Dot Color", Color3.fromRGB(255, 70, 70), nil, "Other players' dots")
        :DependsOn(on):SetVisible(not DCUI.GunGame)
    local VISIBLE = DCUI.Mem.GUI_VISIBLE
    local BLACK, WHITE = Color3.new(0, 0, 0), Color3.new(1, 1, 1)
    local frame, sizeReal, nextLook = nil, nil, 0
    local me, nextRead = nil, 0
    -- The game opens its map only with a map item or a PDA in your inventory (its MapGPS script:
    -- an item whose ItemProperties has SlotType "EquipmentMap", or "EquipmentGPS" and the name
    -- PDA). Without one the toggle is greyed. An item type's slot never changes, so it is asked
    -- once per item name; after that a check is the item names only (0.39 ms for 13 items).
    local slotOf, nextOwn = {}, 0
    local function ownsMap()
        local inv = DCUI.PD.inventory(Svc("Players").LocalPlayer.Name)
        for _, it in ipairs(inv:GetChildren()) do
            local name = it.Name
            local slot = slotOf[name]
            if slot == nil then
                -- an item that can't be read this time (mid-move, no ItemProperties) is not a map
                -- for now and is asked again next check; it must not stop the other items
                local okS, v = pcall(function() return Attr(it.Value.ItemProperties, "SlotType") end)
                if okS then slot = v or false; slotOf[name] = slot end
            end
            if slot == "EquipmentMap" or (slot == "EquipmentGPS" and name == "PDA") then return true end
        end
        return false
    end
    DCUI:AddHud(function(now)
        if DCUI.GunGame then return end
        if now >= nextOwn then
            nextOwn = now + 2
            local okO, has = pcall(ownsMap)
            -- an inventory that can't be read (loading, leaving) leaves the toggle as it was
            if okO then on:SetDisabled(not has, "Needs a map or a PDA in your inventory") end
        end
        if not on.value or on.disabled then return end
        -- is the map open: looked up fresh 5 times a second (the GUI is rebuilt on respawn, so no
        -- object is kept across looks)
        if now >= nextLook then
            nextLook = now + 0.2
            local wasOpen = frame ~= nil
            frame = nil
            pcall(function()
                local mf = Svc("Players").LocalPlayer.PlayerGui.MainGui.MainFrame.MapFrame
                if memory_read("byte", mf.Address + VISIBLE) ~= 1 then return end
                local f = mf.MainFrame
                if not wasOpen or not sizeReal then
                    sizeReal = nil
                    for _, m in ipairs(f.Maps:GetChildren()) do
                        if memory_read("byte", m.Address + VISIBLE) == 1 then
                            local v = Attr(m, "SizeReal")
                            if type(v) == "number" and v > 0 then sizeReal = v end
                        end
                    end
                end
                frame = f
            end)
        end
        if not frame or not sizeReal then return end
        if now >= nextRead then
            nextRead = now + 0.2
            me = nil
            pcall(function()
                local p = Svc("Players").LocalPlayer.Character.HumanoidRootPart.Position
                me = { x = p.X, z = p.Z }
            end)
        end
        local okF, fp, fs = pcall(function() return frame.AbsolutePosition, frame.AbsoluteSize end)
        if not okF or not fp or not fs or fs.X <= 0 then return end
        local col = dotCol.value
        local function dot(wx, wz, c, text, a)
            local x, y = DCUI.MapPoint(wx, wz, fp.X, fp.Y, fs.X, fs.Y, sizeReal)
            if x < fp.X or x > fp.X + fs.X or y < fp.Y or y > fp.Y + fs.Y then return end
            x, y = floor(x), floor(y)
            Rect(x - 4, y - 4, 8, 8, BLACK, Z.box, a)
            Rect(x - 3, y - 3, 6, 6, c, Z.boxC, a)
            if text then Txt(text, x + 7, y - 7, c, Z.boxT, false, a) end
        end
        -- a dead player's dot stays, faint, for 15 s from when the death was seen (their state
        -- is read every 5 s, so up to 5 s after it happened); dead longer, or never seen alive: no dot
        local farOn, clock = DCUI.FarOn, os.clock()
        for name, p in pairs(DCUI.ServerPos.get()) do
            if (farOn or not p.far) and not (p.out and clock - (p.outSince or -math.huge) >= 15) then
                dot(p.x, p.z, col, names.value and name or nil, p.out and 0.4 or nil)
            end
        end
        if me then dot(me.x, me.z, WHITE, "You") end
    end)
end)() end

-- Crosshair: drawn at the centre of the screen, the same point the FOV circle is centred on.
-- Arms and the dot are filled rectangles (sharper than 1px lines at any thickness); the
-- outline is the same shape one pixel bigger, drawn underneath. With a spin speed the arms
-- turn about the centre, which rectangles can't do, so they're drawn as thick lines instead.
-- (A function, not a do-block: the main chunk is at Luau's 200-local limit.)
if not DCUI.VisualsOff then (function()
    local ch = vis:Section("Crosshair", "Left")
    local on = ch:Toggle("Crosshair", false, nil, "Draws your own crosshair in the middle of the screen")
    local style = ch:Dropdown("Style", { "Cross" }, { "Cross", "Dot", "Circle", "Cross + Dot", "Circle + Dot", "T Shape" }, false):DependsOn(on)
    local size = ch:Slider("Size", 6, 1, 1, 40, "px", nil, "Arm length, or the circle's radius"):DependsOn(on)
    local gap = ch:Slider("Gap", 4, 1, 0, 30, "px", nil, "Space between the centre and the arms"):DependsOn(on)
    local thick = ch:Slider("Thickness", 2, 1, 1, 6, "px"):DependsOn(on)
    local spin = ch:Slider("Spin Speed", 0, 10, 0, 720, "deg/s", nil, "Turns the arms; 0 = still"):DependsOn(on)
    local color = ch:Colorpicker("Color", RGB(255, 255, 255)):DependsOn(on)
    local outline = ch:Toggle("Outline", true):DependsOn(on)
    local outlineColor = ch:Colorpicker("Outline Color", RGB(0, 0, 0)):DependsOn(outline)
    local function bar(x, y, w, h)
        if outline.value then Rect(x - 1, y - 1, w + 2, h + 2, outlineColor.value, Z.box - 1) end
        Rect(x, y, w, h, color.value, Z.box)
    end
    DCUI:AddHud(function()
        local vp = ctx.vp
        if not (on.value and vp) or DCUI.Boot then return end
        local cx, cy = floor(vp.X / 2), floor(vp.Y / 2)
        local s, g, t = size.value, gap.value, thick.value
        local half = floor(t / 2)
        local kind = style.value[1] or "Cross"
        if kind == "Circle" or kind == "Circle + Dot" then
            if outline.value then Circ(cx, cy, s, outlineColor.value, Z.box - 1, 1, t + 2) end
            Circ(cx, cy, s, color.value, Z.box, 1, t)
        end
        if kind == "Cross" or kind == "Cross + Dot" or kind == "T Shape" then
            if spin.value > 0 then
                -- arms as lines from the gap outwards, a quarter turn apart (the T has no top arm)
                local turn = math.rad((os.clock() * spin.value) % 360)
                local r0 = g + half
                for k = 0, 3 do
                    if not (kind == "T Shape" and k == 3) then
                        local c, sn = math.cos(turn + k * math.pi / 2), math.sin(turn + k * math.pi / 2)
                        local x1, y1, x2, y2 = cx + c * r0, cy + sn * r0, cx + c * (r0 + s), cy + sn * (r0 + s)
                        if outline.value then Line(x1 - c, y1 - sn, x2 + c, y2 + sn, outlineColor.value, Z.box - 1, 1, t + 2) end
                        Line(x1, y1, x2, y2, color.value, Z.box, 1, t)
                    end
                end
            else
                bar(cx - half - g - s, cy - half, s, t)
                bar(cx + g + t - half, cy - half, s, t)
                bar(cx - half, cy + g + t - half, t, s)
                if kind ~= "T Shape" then bar(cx - half, cy - half - g - s, t, s) end
            end
        end
        if kind == "Dot" or kind == "Cross + Dot" or kind == "Circle + Dot" then
            bar(cx - half, cy - half, t, t)
        end
    end)
end)() end

-- Skin Changer. Every inventory item is an ObjectValue in ReplicatedStorage.Players.<you>
-- .Inventory, and the game takes its look from that item's "Skin" attribute: Modules.FPS reads it
-- when the view model is built and listens for it changing, and FunctionLibrary UpdateSkin
-- applies ReplicatedStorage.Skins.<item>.<skin>. Matcha's SetAttribute changes an attribute that
-- exists (tested live: a shirt's EDF -> VOLK changed the sleeves) but cannot add one (an M4
-- with no Skin attribute stayed without it), so an item without one is listed as locked until
-- the game has given it one (see unlock). The server keeps its own value: only you see the change.
-- The choices are kept in skins.txt (item name, tab, skin), reapplied every 3 s because items
-- are new objects after a respawn, and the game's own skins are put back when switched off.
-- (A function, not a do-block: the main chunk is at Luau's 200-local limit.)
if not DCUI.VisualsOff then (function()
    local sk = vis:Section("Skin Changer", "Right")
    local soon = false -- something changed: don't wait out the 3 s
    local skOn = sk:Toggle("Enabled", false, function() soon = true end, "Changes the skin of your items. Only you see it")
    local showWin = sk:Toggle("Skin Window", false, function() soon = true end, "Opens a window with your items and their skins")
    local FILE = DCUI.Folder .. "\\skins.txt"
    local choice, orig = {}, {} -- item name -> skin picked / the game's own skin before the first change
    local origPart = {} -- "item/attachment" -> that attachment's own skin before the first change
    pcall(function()
        for line in readfile(FILE):gmatch("[^\r\n]+") do
            local name, skin = line:match("^(.-)\t(.+)$")
            if name then choice[name] = skin end
        end
    end)
    local function save()
        local lines = {}
        for n, sv in pairs(choice) do lines[#lines + 1] = n .. "\t" .. sv end
        pcall(writefile, FILE, table.concat(lines, "\n"))
    end
    local function folders()
        local RS = Svc("ReplicatedStorage")
        local players = RS:FindFirstChild("Players")
        local node = players and players:FindFirstChild(Svc("Players").LocalPlayer.Name)
        return node and node:FindFirstChild("Inventory"), RS:FindFirstChild("Skins")
    end
    local skinLists = {} -- item name -> its skins, sorted (the game's list doesn't change)
    local function skinsOf(name)
        if not skinLists[name] then
            local _, skins = folders()
            local folder = skins and skins:FindFirstChild(name)
            if not folder then return {} end
            local list = {}
            for _, c in ipairs(folder:GetChildren()) do list[#list + 1] = c.Name end
            table.sort(list)
            skinLists[name] = list
        end
        return skinLists[name]
    end
    -- Matcha's attribute reader runs past the end of an item's attributes into its neighbour's
    -- (seen live: a Lighter with no Skin attribute read "EDF", a shirt's skin), and a write
    -- would land there too. So an item only counts as having a skin when its own attribute
    -- names list Skin and the value is one of that item's skins. Remembered by address
    -- (Matcha hands out a new wrapper for the same instance on every lookup).
    local tagged, taggedCount = {}, 0
    local function listsSkin(item)
        local addr = item.Address
        if tagged[addr] then return true end
        -- only a yes is remembered: an item can gain the attribute later (an unlock, or the
        -- game's own Change Skin box), so a no is looked up again each pass
        local okA, list = pcall(function() return item:GetAttributes() end)
        if okA and type(list) == "table" then
            for _, attr in pairs(list) do
                if attr == "Skin" then
                    if taggedCount >= 300 then tagged, taggedCount = {}, 0 end -- items are new objects each respawn
                    tagged[addr], taggedCount = true, taggedCount + 1
                    return true
                end
            end
        end
        return false
    end
    -- sets every item to its picked skin (or back to the game's own when switched off or
    -- reset) and returns the window's list: { name, cur = its skin now } for items that can be
    -- changed, { name, locked = true } for items with skins but no Skin attribute yet
    -- spread (the background pass only): waits a moment after each item that has skins, so a
    -- pass costs a few ms in several frames in place of one long frame (31.3 ms worst, measured
    -- 2026-12-16). No item is held across a wait: the folders and the item list are taken again
    -- after it, and a pass that finds the inventory changed, or DeltaCore unloading, gives up and
    -- returns nil (the loop sees the change and runs a new pass). Unload calls it without spread:
    -- nothing may wait there.
    local function sync(spread)
        local inv, skins = folders()
        local list, seen = {}, {}
        if not (inv and skins) then return list end
        local kids = inv:GetChildren()
        for i = 1, #kids do
            local item = kids[i]
            local name = item.Name
            local folder = skins:FindFirstChild(name)
            if folder then
                local cur = Attr(item, "Skin")
                local entry
                if type(cur) == "string" and listsSkin(item) and folder:FindFirstChild(cur) then
                    local want = orig[name]
                    if skOn.value and choice[name] then want = choice[name] end
                    if want and cur ~= want and folder:FindFirstChild(want) then
                        if orig[name] == nil then orig[name] = cur end
                        item:SetAttribute("Skin", want)
                        cur = want
                    end
                    entry = { name = name, cur = cur }
                    -- Part skins, always with the item's: a weapon's attachments are items of their
                    -- own in its Attachments folder, each with its own Skin attribute and skin list
                    -- (the game's Change Skin box sets them too when its part-skins switch is on).
                    -- Each one that has the picked skin gets it; one that doesn't keeps its own.
                    local att = (next(origPart) or skOn.value) and item:FindFirstChild("Attachments")
                    for _, part in ipairs(att and att:GetChildren() or {}) do
                        local pf = skins:FindFirstChild(part.Name)
                        local pcur = pf and Attr(part, "Skin")
                        if type(pcur) == "string" and listsSkin(part) and pf:FindFirstChild(pcur) then
                            local key = name .. "/" .. part.Name
                            local pwant = origPart[key]
                            local picked = skOn.value and choice[name]
                            if picked and pf:FindFirstChild(picked) then pwant = picked end
                            if pwant and pcur ~= pwant then
                                if origPart[key] == nil then origPart[key] = pcur end
                                part:SetAttribute("Skin", pwant)
                            end
                        end
                    end
                elseif folder:FindFirstChild("Default") and not listsSkin(item) then
                    entry = { name = name, locked = true }
                end
                if entry and not seen[name] then
                    seen[name] = true
                    list[#list + 1] = entry
                end
                if spread and i < #kids then
                    Sleep(0.001)
                    if DCUI.dead or DCUI.serverLeft then return nil end
                    inv, skins = folders()
                    local again = inv and skins and inv:GetChildren()
                    if not again or #again ~= #kids then return nil end
                    kids = again
                end
            end
        end
        table.sort(list, function(p, q)
            if (p.locked or false) ~= (q.locked or false) then return not p.locked end
            return p.name < q.name
        end)
        return list
    end
    local panel = { items = {}, sel = nil, ipage = 0, spage = 0 }
    local function refresh()
        DCUI.Log.step("skins")
        local ok, list = pcall(sync, true)
        DCUI.Log.step("skins done")
        -- list is nil for a pass that gave up, and after an error past a wait (Matcha's pcall
        -- answers true, nil for those): the window keeps the list it has
        if ok and list then panel.items = list end
    end
    -- skin = nil puts the item back on the game's own skin
    local function pick(name, skin)
        choice[name] = skin
        save()
        if skin and not skOn.value then skOn:Set(true) end
        soon = true
    end
    -- An item with no Skin attribute gets one when the game's own Change Skin box applies a
    -- skin: its Default button calls Remotes.ChangeSkin:InvokeServer(item, "Default", <its
    -- "include attachments" toggle>) (InventoryFunctions MakeSkinBox). The same call from here
    -- returned true and a VZ61 with no attribute read "Default" a second later. Needs Hybrid Mode.
    -- With true as the last argument the game gives the attachments the attribute too (a PKM's
    -- four parts went from none to "Default"); magazines are left out by the game.
    -- An item that already has a skin is only asked again, for its parts' sake, when the skin
    -- the server holds is Default: the request sets the item's skin, so asking for Default on an
    -- item with a real skin would take that skin off it.
    local function needsUnlock(item, skins)
        local folder = skins:FindFirstChild(item.Name)
        if not (folder and folder:FindFirstChild("Default")) then return false end
        if not listsSkin(item) then return true end
        if (orig[item.Name] or Attr(item, "Skin")) ~= "Default" then return false end
        local att = item:FindFirstChild("Attachments")
        for _, part in ipairs(att and att:GetChildren() or {}) do
            local pf = skins:FindFirstChild(part.Name)
            if pf and pf:FindFirstChild("Default") and not listsSkin(part) then
                local okS, slot = pcall(function() return Attr(part.Value.ItemProperties, "SlotType") end)
                if not (okS and slot == "Magazine") then return true end
            end
        end
        return false
    end
    -- only = one item's name, or nil for every item that needs it
    local function unlock(only)
        local inv, skins = folders()
        local remotes = Svc("ReplicatedStorage"):FindFirstChild("Remotes")
        local remote = remotes and remotes:FindFirstChild("ChangeSkin")
        if not DCUI.HybridOn() then
            DCUI:Notify("Skin Changer", "Unlocking needs Matcha's Hybrid Mode", 4, "warning")
            return
        end
        if not (inv and skins and remote) then DCUI:Notify("Skin Changer", "Inventory not found", 3, "warning") return end
        task.spawn(function()
            local done, failed = 0, 0
            for _, item in ipairs(inv:GetChildren()) do
                if (only == nil or item.Name == only) and needsUnlock(item, skins) then
                    DCUI.Log.step("skin unlock " .. item.Name)
                    local okI, res = pcall(function() return remote:InvokeServer(item, "Default", true) end)
                    DCUI.Log.step("skin unlock done")
                    if okI and res then done = done + 1 else failed = failed + 1 end
                    Sleep(0.25)
                end
            end
            Sleep(1) -- the attribute arrives from the server a moment after the call returns
            soon = true
            DCUI:Notify("Skin Changer", done .. " unlocked" .. (failed > 0 and (", " .. failed .. " refused") or ""), 4)
        end)
    end

    -- The window: your items on the left, the picked item's skins on the right. One click on a
    -- skin sets it (and switches the changer on); a locked item is unlocked by clicking it.
    -- Shown under the menu while it's open; dragged by its title bar.
    local function button(label, x, y, w, h)
        local hv = hover(x, y, w, h)
        Box3(x, y, w, h, T.Border, hv and T.Hover or T.Row, Z.row)
        Txt(label, x + w / 2, y + floor((h - FS) / 2), T.Text, Z.txt, true)
        return hv and takeClick()
    end
    -- "-" / "+" page buttons under a column; returns the page to show
    local function pager(page, count, rows, x, y)
        local pages = math.max(1, math.ceil(count / rows))
        page = clamp(page, 0, pages - 1)
        if pages > 1 then
            if button("-", x, y, 22, 18) then page = math.max(0, page - 1) end
            Txt((page + 1) .. "/" .. pages, x + 44, y + 2, T.Sub, Z.txt, true)
            if button("+", x + 66, y, 22, 18) then page = math.min(pages - 1, page + 1) end
        end
        return page
    end
    DCUI:AddHud(function()
        if not (DCUI.Open and showWin.value) or DCUI.Boot then return end
        local ROWS, rowH = 10, FS + 7
        local W, LW = DCUI.W, 200
        local H = 54 + ROWS * rowH + 26 + 30
        -- under the menu, the same width (the Server Browser and Quest Tracker take the sides);
        -- above it when there's no room below
        local vp = ctx.vp
        local y0 = DCUI.Y + DCUI.H + 8
        if vp and y0 + H > vp.Y and DCUI.Y - H - 8 >= 0 then y0 = DCUI.Y - H - 8 end
        local x, y = DCUI.HudPlace("skins", DCUI.X, y0, W, 26)
        Box3(x, y, W, H, T.Border, T.Bg, Z.panel)
        Rect(x, y, W, 2, T.Accent, Z.panel)
        Txt("Skin Changer", x + 8, y + 8, T.Text, Z.txt)
        local state = skOn.value and "on" or "off: click a skin to switch on"
        Txt(state, x + W - 8 - TW(state), y + 8, skOn.value and T.Ok or T.Dim, Z.txt)

        local top = y + 30
        Txt("Your items", x + 8, top, T.Sub, Z.txt)
        local ry = top + 20
        panel.ipage = clamp(panel.ipage, 0, math.max(0, math.ceil(#panel.items / ROWS) - 1))
        local selEntry
        for _, e in ipairs(panel.items) do if e.name == panel.sel and not e.locked then selEntry = e end end
        for i = 1, ROWS do
            local e = panel.items[panel.ipage * ROWS + i]
            if not e then break end
            local yy = ry + (i - 1) * rowH
            local hv = hover(x + 4, yy, LW, rowH)
            if e == selEntry then Rect(x + 4, yy, LW, rowH, T.Accent, Z.row, 0.35)
            elseif hv then Rect(x + 4, yy, LW, rowH, T.Hover, Z.row) end
            local right = e.locked and "locked" or e.cur
            local rwid = math.min(TW(right), 84)
            Txt(fit(e.name, LW - rwid - 22), x + 10, yy + 3, e.locked and T.Dim or T.Text, Z.txt)
            Txt(fit(right, 84), x + LW - rwid, yy + 3, e.locked and T.Dim or T.Sub, Z.txt)
            if hv and takeClick() then
                if e.locked then unlock(e.name) else panel.sel, panel.spage = e.name, 0 end
            end
        end
        if #panel.items == 0 then Txt("No items with skins found", x + 10, ry + 3, T.Dim, Z.txt) end
        local py = ry + ROWS * rowH + 4
        panel.ipage = pager(panel.ipage, #panel.items, ROWS, x + 8, py)

        local rx, RW = x + LW + 14, W - LW - 22
        Txt(selEntry and ("Skins for " .. fit(selEntry.name, RW - TW("Skins for ") - 4)) or "Pick an item", rx, top, T.Sub, Z.txt)
        if selEntry then
            -- first row puts the game's own skin back; then every skin the game has for the item
            local skins = skinsOf(selEntry.name)
            local total = #skins + 1
            panel.spage = clamp(panel.spage, 0, math.max(0, math.ceil(total / ROWS) - 1))
            for i = 1, ROWS do
                local n = panel.spage * ROWS + i
                if n > total then break end
                local skin = n > 1 and skins[n - 1] or nil
                local yy = ry + (i - 1) * rowH
                local hv = hover(rx - 4, yy, RW, rowH)
                local picked = skin ~= nil and choice[selEntry.name] == skin and skOn.value
                if picked then Rect(rx - 4, yy, RW, rowH, T.Accent, Z.row, 0.35)
                elseif hv then Rect(rx - 4, yy, RW, rowH, T.Hover, Z.row) end
                local label = skin or ("Game's own" .. (orig[selEntry.name] and (" (" .. orig[selEntry.name] .. ")") or ""))
                Txt(fit(label, RW - 12), rx + 2, yy + 3, skin and T.Text or T.Sub, Z.txt)
                if hv and takeClick() then pick(selEntry.name, skin) end
            end
            panel.spage = pager(panel.spage, total, ROWS, rx, py)
        end

        local by = py + 26
        local uw = TW("Unlock All (Hybrid Needed)") + 14
        if button("Unlock All (Hybrid Needed)", x + 8, by, uw, 20) then unlock(nil) end
        local rw = TW("Reset All") + 14
        if button("Reset All", x + W - 8 - rw, by, rw, 20) then
            choice = {}
            save()
            soon = true
        end
    end)

    DCUI.OnUnload[#DCUI.OnUnload + 1] = function()
        if DCUI.serverLeft then return end
        skOn.value = false
        pcall(sync)
    end
    -- which item and attachment objects the inventory holds (their addresses, no attribute reads)
    local function signature()
        local inv = folders()
        local t = {}
        for _, item in ipairs(inv and inv:GetChildren() or {}) do
            t[#t + 1] = item.Address
            local att = item:FindFirstChild("Attachments")
            for _, part in ipairs(att and att:GetChildren() or {}) do t[#t + 1] = part.Address end
        end
        return table.concat(t, ",")
    end
    DCUI.Loop("skin changer", function()
        local sig, fullAt = nil, 0
        while not DCUI.dead do
            -- off, nothing changed and the window shut: no inventory reads at all
            if not DCUI.Boot and (skOn.value or next(orig) or next(origPart) or (showWin.value and DCUI.Open)) then
                -- The full pass reads an attribute or two per item and attachment (18.6 ms on
                -- average, 102 ms worst, measured 2026-12-14) and ran every 3 s. It now runs when
                -- the objects changed (pick-up, drop, respawn, attachment swap), when something
                -- here changed (soon), every 3 s while the skin window is open, and otherwise
                -- every 15 s to catch a skin the game changed on an item you still hold.
                local now = os.clock()
                local okS, s = pcall(signature)
                local every = (showWin.value and DCUI.Open) and 3 or 15
                if soon or not okS or s ~= sig or now - fullAt >= every then
                    sig, fullAt = okS and s or nil, now
                    refresh()
                end
            end
            soon = false
            for _ = 1, 12 do
                if soon or DCUI.dead then break end
                Sleep(0.25)
            end
        end
    end)
end)() end

-- Bullet Tracers rows (the feature itself is with the aimbot, see DCUI.ShotTracers)
if not DCUI.VisualsOff then (function()
    local bt = vis:Section("Bullet Tracers", "Right")
    local T = DCUI.ShotTracers
    T.on = bt:Toggle("Enabled", false, nil, "Draws the path of each shot you fire")
    T.color = bt:Colorpicker("Color", RGB(255, 200, 60)):DependsOn(T.on)
    T.time = bt:Slider("Time", 1.5, 0.1, 0.3, 5, "s", nil, "How long each line stays"):DependsOn(T.on)
    T.thick = bt:Slider("Thickness", 1, 1, 1, 3, "px"):DependsOn(T.on)
    T.glow = bt:Toggle("Glow", false, nil, "Soft wider line under each tracer"):DependsOn(T.on)
    T.glowColor = bt:Colorpicker("Glow Color", RGB(255, 140, 0)):DependsOn(T.glow)
end)() end

-- Suicide, V4's way: your Humanoid's Health (Humanoid.Health from the offsets file; 0x184 on
-- version-a6be0dc9d0dd480e and version-70bb79661b974de9, read 100 at full health) written to 0. With Require Confirm on,
-- the first press only arms it for 3 s and a second press within that does it.
local sks = combat:Section("Suicide", "Right")
local conf = sks:Toggle("Require Confirm", true)
local armedUntil = 0
local function suicide()
    if conf.value and os.clock() > armedUntil then
        armedUntil = os.clock() + 3
        DCUI:Notify("Suicide", "Press again within 3 s to confirm", 3, "warning")
        return
    end
    armedUntil = 0
    local W = DCUI.World
    local off = W and W.ok and W.Hum and W.Hum.Health
    if not off then DCUI:Notify("Suicide", "No Health offset for this Roblox version", 4, "error") return end
    local ok = pcall(function()
        local hum = Svc("Players").LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
        memory_write("float", hum.Address + off, 0)
    end)
    DCUI.Log.event("suicide " .. tostring(ok))
    if not ok then DCUI:Notify("Suicide", "No character to kill", 3, "error") end
end
sks:Button("Suicide", suicide)
sks:Keybind("Suicide Key", "None", nil, "Press to kill your character (confirm applies)", "Toggle").onPress = suicide
end)()

;(function()
local settings = win:AddSettingsTab()
local util = settings:Section("Utilities", "Left")
local antiAfk = util:Toggle("Anti AFK", true, nil, "Nudges the mouse by 1 pixel every 8 minutes so Roblox doesn't kick you for being idle")

-- Anti AFK: Roblox kicks after 20 minutes without input. Every 8 minutes the mouse is moved 1
-- pixel right and, a frame later, 1 pixel back: real input to Roblox, but no jump and no visible
-- camera turn, so it's safe to do whether or not you're playing (the old version tapped Space and
-- tried to spot idleness from the camera turning, which the game's own camera movement defeated,
-- so it never tapped). Matcha's mouse input goes to the focused window, so a nudge waits until
-- Roblox is focused; if it stays unfocused for 20 minutes nothing here can stop the kick.
do
    local EVERY = 480
    local lastNudge, nextCheck, back = tick(), 0, false
    DCUI:AddHud(function(now)
        if back then back = false; pcall(mousemoverel, -1, 0) end
        if now < nextCheck then return end
        nextCheck = now + 10 -- checked every 10 s
        if not antiAfk.value or now - lastNudge < EVERY then return end
        local okA, active = pcall(isrbxactive)
        if okA and active and pcall(mousemoverel, 1, 0) then
            back, lastNudge = true, now
            DCUI.Log.event("anti afk nudge")
        end
    end)
end
local hideInfo = util:Toggle("Hide Server Info", false, nil, "Replaces the server line top right with your own text")
local infoText = util:Textbox("Server Info Text", "DeltaCore V5 | discord.gg/U7WTFS6492", nil, "Shown in place of the server line"):DependsOn(hideInfo)

-- Hide Server Info, the V4 way: the label keeps several copies of its text, and Roblox draws
-- the first one (lowest offset); setting only that copy's length to 0 hides the line. Writing
-- the characters themselves crashed Matcha, so the custom text is drawn over the spot by the UI
-- instead. The copy is found by scanning the label once for a pointer to its own text.
do
    local PATH = { "ServerInfo", "Frame", "serverInfo" }
    local lenAddr, savedLen, labelAddr, pos, nextCheck = nil, nil, nil, nil, 0
    -- a hidden line reads as empty text, so a reloaded UI couldn't find it again: the state is
    -- kept in _G and taken over (or given back) by the next copy of the UI
    local carried = _G.__DCUI_HSI

    local function findLabel()
        local node = Svc("Players").LocalPlayer:FindFirstChild("PlayerGui")
        for _, n in ipairs(PATH) do node = node and node:FindFirstChild(n) end
        return node
    end

    local function findLength(lbl)
        local base, text = lbl.Address, lbl.Text
        if type(text) ~= "string" or #text < 6 then return nil end
        local needle = text:sub(1, 10)
        for off = 0x40, 0x3400, 0x8 do
            local okP, ptr = pcall(memory_read, "uintptr", base + off)
            if okP and ptr and ptr > 0x10000 and ptr < 0x7FFFFFFFFFFF then
                local okS, s = pcall(memory_read, "string", ptr)
                if okS and type(s) == "string" and s:sub(1, #needle) == needle then return base + off + 0x10 end
            end
        end
    end

    -- give the length back only if that label still exists: once the game replaces the label its
    -- old address is freed memory, and writing there corrupts whatever uses it next
    local function restore()
        local okL, lbl = pcall(findLabel)
        if lenAddr and savedLen and okL and lbl and lbl.Address == labelAddr then
            DCUI.Log.event("hsi restore")
            local ok, cur = pcall(memory_read, "int", lenAddr)
            if ok and cur == 0 then pcall(memory_write, "int", lenAddr, savedLen) end
        end
        -- forget the label too, so switching back on looks the length up again
        lenAddr, savedLen, labelAddr = nil, nil, nil
        _G.__DCUI_HSI = nil
    end

    DCUI:AddHud(function(now)
        if carried then
            -- take over what the previous copy hid, or give it back if this copy has it off;
            -- after a server hop those addresses belong to the old server, so drop them unwritten
            local okJ, job = pcall(function() return game.JobId end)
            if okJ and job == carried.job then
                lenAddr, savedLen, labelAddr = carried.lenAddr, carried.savedLen, carried.labelAddr
            else
                _G.__DCUI_HSI = nil
            end
            carried = nil
        end
        if not hideInfo.value then
            if lenAddr then restore() end
            return
        end
        -- once a second: find the label (it can be rebuilt), hide it, re-hide if the game reset it
        if now >= nextCheck then
            nextCheck = now + 1
            local ok, lbl = pcall(findLabel)
            local addr = ok and lbl and lbl.Address
            if addr ~= labelAddr then
                if labelAddr then DCUI.Log.event("hsi label changed") end
                restore()
                labelAddr = addr
                if lbl then
                    local okF, la = pcall(findLength, lbl)
                    lenAddr = okF and la or nil
                end
            end
            if lenAddr then
                local okR, cur = pcall(memory_read, "int", lenAddr)
                if okR and cur ~= 0 then
                    savedLen = cur
                    DCUI.Log.event("hsi hide")
                    pcall(memory_write, "int", lenAddr, 0)
                end
                _G.__DCUI_HSI = { lenAddr = lenAddr, savedLen = savedLen, labelAddr = labelAddr, job = game.JobId }
                local okP, p = pcall(function() return lbl.AbsolutePosition end)
                pos = okP and p or pos
            end
        end
        -- the custom text, right-aligned like the game's lines, where the hidden line was
        local vp = ctx.vp
        if lenAddr and pos and vp then
            local txt = tostring(infoText.value or "")
            if txt ~= "" then Txt(txt, floor(vp.X - 4 - TW(txt)), floor(pos.Y), T.Text, Z.box) end
        end
    end)
end
-- Panic: the same full unload as Settings > Unload UI (every feature switched off and the game's
-- values put back, all drawings removed); the key works with the menu closed
util:Keybind("Panic Key", "End", nil, "Unloads everything", "Toggle").onPress = function() DCUI:Destroy() end
util:Button("Panic", function() DCUI:Destroy() end, "Unloads everything")
end)()

do
    local auto = DCUI:GetAutoLoad()
    if auto then DCUI:LoadConfig(auto) end
end

