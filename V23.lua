-- DeltaCore V5 + Rage tab — self-contained (Project Delta, Matcha only)
-- Sklej vse 14 chastey podryad v odin fayl delta_rage.lua

local RunService  = game:GetService("RunService")
local HttpService = game:GetService("HttpService")

-- service cache (0.19-1.6 ms per call -> 0.0004 ms)
local svcSeen, svcGame = {}, nil
local function Svc(name)
    local g = game.Address
    if g ~= svcGame then svcSeen, svcGame = {}, g end
    local s = svcSeen[name]
    if not s then s = game:GetService(name); svcSeen[name] = s end
    return s
end

-- loop timer bookkeeping
local loopOf = setmetatable({}, { __mode = "k" })
local function Sleep(t)
    local rec = loopOf[coroutine.running()]
    if rec then
        local d = os.clock() - rec.t0
        rec.n, rec.sum = rec.n + 1, rec.sum + d
        if d > rec.worst then rec.worst = d end
    end
    local r = t and task.wait(t) or task.wait()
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

local Z = { box = 2, boxC = 5, boxT = 8, win = 10, inner = 13, panel = 16, row = 19, ctl = 22, knob = 25, txt = 28,
            ov = 40, ovC = 43, ovH = 46, ovT = 49, note = 60, noteC = 63, noteT = 64, tip = 70, tipT = 73 }

local HUE_N = 24
local HUE = {}
for i = 1, HUE_N do HUE[i] = HSV((i - 1) / (HUE_N - 1) * 0.999, 1, 1) end

---------------------------------------------------------------------------------------------
-- Drawing pool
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

local function Box3(x, y, w, h, border, fill, z, a)
    Rect(x - 1, y - 1, w + 2, h + 2, T.Outer, z, a)
    Rect(x, y, w, h, border, z + 1, a)
    Rect(x + 1, y + 1, w - 2, h - 2, fill, z + 2, a)
end

local function Img(data, x, y, w, h, z, a)
    local e = acquire("Image", z); if not e then return end
    P(e, "Data", data); PV(e, "Position", x, y); PV(e, "Size", w, h); P(e, "Transparency", alpha(a))
end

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
    if center then y = y + FS / 2 end
    P(e, "Text", s); PV(e, "Position", x, y)
    P(e, "Color", col); P(e, "Size", FS); P(e, "Font", font or FONT)
    P(e, "Center", center and true or false); P(e, "Outline", TEXT_OUTLINE)
    P(e, "Transparency", alpha(a))
end

local FONT_FACTOR = { [0] = 7 / 13, [1] = 0.50, [2] = 0.53, [4] = 0.60, [5] = 0.60, [7] = 0.55, [8] = 0.48 }
local PROPORTIONAL = { [1] = true, [2] = true, [4] = true, [8] = true }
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

local fitCache = {}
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

function Row:Get() if self.kind == "Keybind" then return self.value, self.mode end return self.value end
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
function Row:SetDisabled(b, why)
    b = b and true or false
    if b == (self.disabled or false) then return self end
    self.disabled = b
    if b then self.tipWas, self.tip = self.tip, why or self.tip
    else self.tip, self.tipWas = self.tipWas, nil end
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
    if group and group.list[1] then s.path = tab.name .. "." .. group.list[1].name .. "/" .. s.name
    else s.path = tab.name .. "." .. s.name end
    return s
end

function Tab:Section(name, side)
    local col = (side == "Right" or side == "right") and 2 or 1
    local s = newSection(self, name, nil)
    self.cols[col][#self.cols[col] + 1] = { list = { s }, active = 1 }
    return s
end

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
    r.value = default and true or false; r.default = r.value; return r
end

function Section:Slider(name, default, step, mn, mx, suffix, cb, tip)
    local r = newRow(self, "Slider", name, { cb = cb, tip = tip, suffix = suffix or "" })
    r.step, r.min, r.max = (step and step > 0) and step or 1, mn or 0, mx or 100
    if r.max <= r.min then r.max = r.min + r.step end
    r.fmt = stepFmt(r.step); r.value = roundStep(r, default or r.min); r.default = r.value; return r
end

function Section:Dropdown(name, default, choices, multi, cb, tip)
    local r = newRow(self, "Dropdown", name, { cb = cb, tip = tip, multi = multi and true or false })
    r:UpdateChoices(choices or {}); r.value = normalize(r, default) or {}; r.default = r.value; return r
end

function Section:Colorpicker(name, default, cb, tip)
    local r = newRow(self, "Colorpicker", name, { cb = cb, tip = tip })
    r.value = toColor(default) or T.Knob; r.h, r.s, r.v = toHSV(r.value); r.default = r.value; return r
end
Section.ColorPicker = Section.Colorpicker

function Section:Keybind(name, default, cb, tip, mode)
    local r = newRow(self, "Keybind", name, { cb = cb, tip = tip, mode = mode or "Hold", active = false })
    r.value = normalize(r, default) or "None"; r.default = r.value
    DCUI.Binds[#DCUI.Binds + 1] = r; return r
end

function Section:Textbox(name, default, cb, tip)
    local r = newRow(self, "Textbox", name, { cb = cb, tip = tip })
    r.value = default ~= nil and tostring(default) or ""; r.default = r.value; return r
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
function DCUI:SetAccent(c1) T.Accent = toColor(c1) or T.Accent return self end
function DCUI:SetMenuKey(k)
    if KEYS[k] then self.MenuKey = k; if self.menuKeyRow then self.menuKeyRow:Set(k, true) end end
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
    self:Notify("Config", "Saved " .. name, 3, "success"); return true
end

function DCUI:LoadConfig(name)
    name = cleanName(name)
    local okR, raw = pcall(readfile, cfgPath(name))
    if not okR or type(raw) ~= "string" then self:Notify("Config", "Not found: " .. name, 3, "error") return false end
    local okD, data = pcall(function() return HttpService:JSONDecode(raw) end)
    if not okD or type(data) ~= "table" then self:Notify("Config", "Corrupt: " .. name, 3, "error") return false end
    local binds = type(data.keybinds) == "table" and data.keybinds or {}
    local flags = type(data.flags) == "table" and data.flags or {}
    for pass = 1, 2 do
        for path, v in pairs(flags) do
            local r = self.Flags[path]
            if r and not r.noSave and (pass == 1) == (r.loadFirst == true) then
                if r.kind == "Keybind" and type(binds[path]) == "table" and binds[path].mode then r.mode = binds[path].mode end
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
    self:Notify("Config", "Loaded " .. name, 3, "success"); return true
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
    table.sort(out); return out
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
-- Feeds
---------------------------------------------------------------------------------------------
local Feed = {}
Feed.__index = Feed

function DCUI:CreateFeed(o)
    o = o or {}
    local f = setmetatable({
        margin = o.margin or 14, y = o.y or 64, name = o.name or "Feed",
        max = o.max or 8, dur = o.duration or 4, visible = o.visible ~= false, items = {},
    }, Feed)
    self.Feeds[#self.Feeds + 1] = f
    return f
end
function Feed:Push(text, color)
    table.insert(self.items, 1, { text = tostring(text), c = color, t = tick() })
    while #self.items > self.max do table.remove(self.items) end
    return self
end
function Feed:Clear() self.items = {}; return self end
function DCUI:AddHud(fn) self.Huds[#self.Huds + 1] = fn; return fn end
function Feed:SetMax(n)
    self.max = max(1, floor(tonumber(n) or self.max))
    while #self.items > self.max do table.remove(self.items) end; return self
end
function Feed:SetDuration(s) self.dur = max(0.5, tonumber(s) or self.dur); return self end
function Feed:SetVisible(b) self.visible = b and true or false; return self end

---------------------------------------------------------------------------------------------
-- Row drawing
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
    Txt(r.vs, tx + tw / 2, ty + floor((bh - FS + 1) / 2), T.Text, Z.txt, true)
    if hov and takeClick() then DCUI.drag = { kind = "slider", row = r } end
end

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
        s = (r.buf or "") .. ((tick() % 1 < 0.5) and "_" or ""); col = T.Text
    elseif r.value ~= "" then s, col = r.value, T.Text
    else s, col = r.name, T.Dim end
    Txt(fit(s, bw - 10), bx + 5, by + 2, col, Z.txt)
    r.bx, r.by, r.bw = bx, by, bw
    if hov and takeClick() then DCUI.focus = r; r.buf = r.value end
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
    local s = r.name; local c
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
    local n = #g.list
    local each = floor((w - 2) / n)
    local tx = x + 1
    for i, s in ipairs(g.list) do
        local tw = (i == n) and (x + w - 1 - tx) or (each - 1)
        local act = i == g.active
        local hov = hover(tx, y + 1, tw, HEADER - 3)
        Rect(tx, y + 1, tw, HEADER - 3, act and T.Panel or (hov and T.Hover or T.Tab), Z.row)
        if act then Rect(tx, y + 1, tw, 1, T.Accent, Z.ctl)
        else Line(tx, y + HEADER - 2, tx + tw, y + HEADER - 2, T.Border, Z.ctl) end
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
-- Overlays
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
    local by = sy + SV_H + 6
    Box3(sx, by, 24, 14, T.Border, r.value, Z.ovC)
    local hxb, hw = sx + 30, 64
    local foc = DCUI.focus and DCUI.focus.hexOf == r
    local hvh = rawHover(hxb, by, hw, 14)
    Box3(hxb, by, hw, 14, (hvh or foc) and T.Accent or T.Border, T.Row, Z.ovC)
    Txt(foc and ("#" .. DCUI.focus.buf .. ((tick() % 1 < 0.5) and "_" or "")) or hex(r.value), hxb + 4, by, foc and T.Text or T.Sub, Z.ovT)
    if hvh and In.ovClick and not foc then
        In.ovClick = false
        DCUI.focus = { hexOf = r, buf = hex(r.value):sub(2), bx = hxb, by = by, bw = hw,
            Set = function(_, v) r:Set("#" .. tostring(v)) end }
    end
    local rgb = string.format("%d, %d, %d", floor(r.value.R * 255 + 0.5), floor(r.value.G * 255 + 0.5), floor(r.value.B * 255 + 0.5))
    Txt(rgb, px + CP_W - 6 - TW(rgb), by, T.Dim, Z.ovT)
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
    local qy = cy2 + 22
    local qw = floor((CP_W - 12 - (#SWATCHES - 1) * 2) / #SWATCHES)
    for i, c in ipairs(SWATCHES) do
        local qx = sx + (i - 1) * (qw + 2)
        local hv = rawHover(qx, qy, qw, 14)
        Box3(qx, qy, qw, 14, hv and T.Knob or T.Border, c, Z.ovC)
        if hv and In.ovClick then In.ovClick = false; r:Set(c) end
    end
end

---------------------------------------------------------------------------------------------
-- Context (JobId-aware)
---------------------------------------------------------------------------------------------
local ctx = { job = nil, mouse = nil, cam = nil, vp = nil, nextCheck = 0 }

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

---------------------------------------------------------------------------------------------
-- Log (4 ring files)
---------------------------------------------------------------------------------------------
DCUI.Log = {}
do
    local function ring(file, keep) return { file = file, keep = keep, n = 0, buf = {} } end
    local function push(r, line) r.n = r.n + 1; r.buf[(r.n - 1) % r.keep + 1] = line end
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

    function DCUI.Log.gun(s)
        if not guns then
            guns = ring("gunlog.txt", 300)
            local okR, old = pcall(readfile, DCUI.Folder .. "\\gunlog.txt")
            if okR and type(old) == "string" then for line in old:gmatch("[^\n]+") do push(guns, line) end end
            push(guns, "---- DeltaCore loaded ----")
        end
        push(guns, string.format("%s %.2f %s", timeOfDay(), os.clock(), s))
        save(guns)
    end
    function DCUI.Log.event(s, quiet)
        local head = s:match("^%a+")
        if head == "controller" or head == "near" or head == "gc" or head == "held" or head == "weapon" then DCUI.Log.gun(s) end
        if s == lastEvent then
            repeats = repeats + 1
            events.buf[(events.n - 1) % events.keep + 1] = string.format("%.2f %s x%d", os.clock(), s, repeats)
        else
            lastEvent, repeats = s, 1
            push(events, string.format("%.2f %s", os.clock(), s))
        end
        if not quiet then dirty = true end
    end
    function DCUI.Log.flush(force)
        local now = os.clock()
        if not force and (now - savedAt < 1 or (not dirty and now - savedAt < 10)) then return end
        savedAt, dirty = now, false
        save(events, string.format("%s  clock %.2f", timeOfDay(), now))
    end
    function DCUI.Log.step(s)
        if DCUI.StepLog == false then return end
        push(steps, string.format("%.2f %s", os.clock(), s))
        if s:sub(-5) == " done" then dirty = true return end
        save(steps)
    end
    function DCUI.Log.traceOpen(why)
        if not DCUI.TraceLog then return end
        local now = os.clock()
        local line = string.format("%.2f == %s\n", now, why)
        if now >= traceUntil then pcall(writefile, DCUI.Folder .. "\\lasttrace.txt", line)
        else pcall(appendfile, DCUI.Folder .. "\\lasttrace.txt", line) end
        traceUntil = now + 2.5
    end
    function DCUI.Log.trace(s)
        if not DCUI.TraceLog then return end
        local now = os.clock()
        if now >= traceUntil then return end
        pcall(appendfile, DCUI.Folder .. "\\lasttrace.txt", string.format("%.2f %s\n", now, s))
    end
end

---------------------------------------------------------------------------------------------
-- Loop wrapper (restart on error)
---------------------------------------------------------------------------------------------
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

---------------------------------------------------------------------------------------------
-- Attr wrapper (serverLeft guard)
---------------------------------------------------------------------------------------------
local function Attr(inst, name)
    if DCUI.serverLeft then return nil end
    local prof = DCUI.AttrProf
    if not prof then return inst:GetAttribute(name) end
    local t = os.clock()
    local v = inst:GetAttribute(name)
    local ms = (os.clock() - t) * 1000
    local p = prof[name]
    if not p then p = { n = 0, ms = 0, worst = 0 }; prof[name] = p end
    p.n, p.ms = p.n + 1, p.ms + ms
    if ms > p.worst then p.worst = ms end
    return v
end
DCUI.Attr = Attr

DCUI.TraceLog = false
DCUI.WmLog = false

---------------------------------------------------------------------------------------------
-- Player data cache (PD)
---------------------------------------------------------------------------------------------
DCUI.PD = { recs = {}, sig = nil, TTL = 8 }
function DCUI.PD.listSig()
    if not DCUI.PlayerSig then return nil end
    local ok, sig = pcall(DCUI.PlayerSig)
    if not ok then return nil end
    return sig
end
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
    PD.recs[name] = (sig and r.stats) and r or nil
    return r
end
function DCUI.PD.inventory(name)
    if DCUI.PD.listSig() == false then return nil end
    local folder = DCUI.PD.folder(name)
    return folder and folder:FindFirstChild("Inventory") or nil
end

---------------------------------------------------------------------------------------------
-- ServerPos (all players via LastVerifiedPos attribute)
---------------------------------------------------------------------------------------------
DCUI.ServerPos = { by = {}, wantAt = -10, nodes = {}, sig = nil, outSince = {} }
DCUI.FarOn = true
function DCUI.ServerPos.get()
    DCUI.ServerPos.wantAt = os.clock()
    return DCUI.ServerPos.by
end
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
    local now = os.clock()
    if not n.outAt or now - n.outAt >= 5 then
        n.outAt = now
        local dead = n.gv and Attr(n.gv, "DeadState")
        local was = n.out
        n.out = (n.gv ~= nil and Attr(n.gv, "Spawned") == false) or (type(dead) == "string" and dead ~= "")
        if not n.out then S.outSince[name] = nil
        elseif was == false then S.outSince[name] = now
        elseif S.outSince[name] == nil then S.outSince[name] = -math.huge end
    end
    return { x = v.x, y = v.y, z = v.z, out = n.out, outSince = S.outSince[name] }
end
DCUI.Loop("server positions", function()
    local S = DCUI.ServerPos
    while not DCUI.dead do
        if DCUI.Boot or os.clock() - S.wantAt > 3 then
            if next(S.by) then S.by = {} end
            Sleep(0.25)
        else
            local plist, sig = DCUI.PlayerList()
            local by = {}
            if sig ~= false then
                if not sig or sig ~= S.sig then
                    S.nodes, S.sig = {}, sig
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
            if age > f.dur then table.remove(f.items, i)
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
        if age > n.dur then table.remove(DCUI.Notes, i)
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
    local b = DCUI.Boot
    if b and DCUI.Outdated then
        if DCUI.BootDraw then pcall(DCUI.BootDraw, now) end
        endFrame()
        return
    end
    if b then
        if not b.ready and now - b.t0 >= 15 then b.ready, b.readyAt, b.failed = true, now, true end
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

---------------------------------------------------------------------------------------------
-- Render loop + Destroy
---------------------------------------------------------------------------------------------
local lastErr = 0
local FRAME_STEP, lastFrame = 1 / 144, 0
local conn, removed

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

DCUI.OnUnload = {}

function DCUI:Destroy()
    if self.dead then return end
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

---------------------------------------------------------------------------------------------
-- Reload watchdog
---------------------------------------------------------------------------------------------
local RELOAD_FILE = "DeltaCore/DCUI.lua"
local RELOAD_URL = nil
function DCUI.QueueReload()
    if type(queue_on_teleport) ~= "function" then return false end
    local src = RELOAD_URL and ("game:HttpGet(%q)"):format(RELOAD_URL) or ("readfile(%q)"):format(RELOAD_FILE)
    local loader = [[
task.spawn(function()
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
    while _G.DCUI or _G.__DCUI_RELOADING or _G.__DCUI_QLOADING do task.wait(1) end
end)
]]
    return pcall(queue_on_teleport, loader)
end
_G.__DCUI_NO_RELOAD = nil
_G.__DCUI_QLOADING = nil
DCUI.reloadQueued = DCUI.QueueReload()

local function reloadSource()
    if RELOAD_URL then return DCUI.Http(RELOAD_URL) end
    return readfile(RELOAD_FILE)
end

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
            local leaving, early, leftAt, prevCount = false, false, 0, nil
            local hist = {}
            while not DCUI.dead do
                local ok, job, plr = pcall(session)
                local okC, count = pcall(function()
                    local _, n = (DCUI.PlayerSig or function() end)()
                    if n then return n end
                    return #Svc("Players"):GetPlayers()
                end)
                if okC and prevCount and prevCount >= 3 and count <= 1 then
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
                DCUI.Log.flush()
                Sleep(0.05)
            end
            if not leaving then return end

            _G.__DCUI_RELOADING = true
            DCUI.Log.event("sleeping through the swap")
            DCUI.Log.flush(true)
            local slept = tick()
            while _G.__DCUI_WATCH == token and tick() - slept < 15 do Sleep(0.5) end
            DCUI.Log.event("awake")
            DCUI.Log.flush(true)
            if _G.DCUI or _G.__DCUI_QLOADING then
                DCUI.Log.event("queued loader took over; watchdog done")
                DCUI.Log.flush(true)
                _G.__DCUI_WATCH, _G.__DCUI_RELOADING = nil, nil
                return
            end
            local readySince
            while _G.__DCUI_WATCH == token do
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
-- Built-in Settings tab (add later via AddSettingsTab)
---------------------------------------------------------------------------------------------
function Win:AddSettingsTab()
    local tab = self:Tab("Settings")
    local ui = tab:Section("Interface", "Left")
    DCUI.menuKeyRow = ui:Keybind("Menu Key", DCUI.MenuKey, function(k)
        if k ~= "None" then DCUI.MenuKey = k
        elseif DCUI.menuKeyRow then DCUI.menuKeyRow:Set(DCUI.MenuKey, true) end
    end, "Opens and closes this menu", "Toggle")
    ui:Toggle("Server Browser", true, function(v) DCUI.ServerBrowserOn = v end, "Shows the server list next to the menu")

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
    local okP, place = pcall(function() return game.PlaceId end)
    DCUI.InLobby = okP and (place == 119877268660093 or place == 7336302630)
    if okP and not DCUI.InLobby then pcall(function() writefile("DeltaCore/lastserver.txt", game.JobId) end) end

    ;(function()
        local SB = { list = {}, at = -99, busy = false, page = 0, sel = nil, map = 1, high = true, status = nil, job = nil }
        local MAPS = { "All", "Estonian Border", "City-13", "Metro Tunnels PVE", "Metro Tunnels PVP", "Gun Game" }
        local ROWS = 14
        local C_PREMIUM, C_VETERAN = RGB(255, 200, 60), RGB(190, 130, 255)
        local fixed = {}
        local function readFixed(k, mine)
            local job = Attr(k, "JobId")
            if type(job) ~= "string" or job == "" then return false end
            local mm = Attr(k, "MatchmakingType")
            if not (mm == mine or (mine == 1 and mm == nil)) then return false end
            local title = Attr(k, "ServerName")
            local f = { title = (type(title) == "string" and title ~= job) and title or nil,
                job = job, place = Attr(k, "PlaceId"), mapId = Attr(k, "MapId"), map = Attr(k, "MapName") or "?" }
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
                            if Attr(k, "NotDisplay") or Attr(k, "Rebooting") then return nil end
                            return setmetatable({ name = name,
                                players = tonumber(Attr(k, "PlayerCount")) or 0,
                                up = Attr(k, "UpTime") or "?" }, { __index = f })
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
        local shownKey, shownList = nil, {}
        local function shown()
            local key = tostring(SB.list) .. SB.map .. tostring(SB.high)
            if key == shownKey then return shownList end
            local out, want = {}, MAPS[SB.map]
            for _, e in ipairs(SB.list) do if want == "All" or e.map == want then out[#out + 1] = e end end
            table.sort(out, function(a, b)
                if a.players ~= b.players then return SB.high and (a.players > b.players) or (a.players < b.players) end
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
            local vp = ctx.vp
            if vp and x + W > vp.X then x = DCUI.X - W - 8 end
            local h = 30 + 26 + ROWS * rowH + 58
            DCUI.SidePanel = { x = x, w = W, bottom = y + h }
            Box3(x, y, W, h, T.Border, T.Bg, Z.win)
            Rect(x, y, W, 2, T.Accent, Z.panel)
            local title = "Server Browser (Hybrid Needed)"
            Txt(title, x + 8, y + 8, T.Text, Z.txt)
            if SB.lastJob == nil then
                local okL, j = pcall(readfile, "DeltaCore/lastserver.txt")
                SB.lastJob = okL and j or false
            end
            local headEnd = x + 8 + TW(title)
            if SB.lastJob and DCUI.HybridOn() then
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
            if x + W - 8 - TW(count) > headEnd + 6 then Txt(count, x + W - 8 - TW(count), y + 8, T.Sub, Z.txt) end
            local fy = y + 28
            local rw, pw = TW("Refresh") + 14, TW("Players: High") + 14
            local mw = W - 16 - rw - pw - 12
            if button(fit("Map: " .. MAPS[SB.map], mw - 8), x + 8, fy, mw, 20) then SB.map = SB.map % #MAPS + 1; SB.page = 0 end
            if button(SB.high and "Players: High" or "Players: Low", x + 14 + mw, fy, pw, 20) then SB.high = not SB.high; SB.page = 0 end
            if button("Refresh", x + W - 8 - rw, fy, rw, 20) then refresh() end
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
                local tx = x + 10
                if e.premium then Txt("P", tx, yy + 3, C_PREMIUM, Z.txt); tx = tx + TW("P") + 4 end
                if e.veteran then Txt("V", tx, yy + 3, C_VETERAN, Z.txt); tx = tx + TW("V") + 4 end
                Txt(fit(e.title or e.map, 120 - (tx - x - 10)), tx, yy + 3, col, Z.txt)
                Txt(e.players .. "/" .. e.max, x + 136, yy + 3, col, Z.txt)
                Txt(e.region, x + 190, yy + 3, T.Sub, Z.txt)
                Txt(fit(tostring(e.up), 80), x + 236, yy + 3, T.Sub, Z.txt)
                if hv and takeClick() then SB.sel = e; SB.status = nil end
            end
            local by = ry + ROWS * rowH + 6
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
        end)
    end)()
    ui:Button("Reset HUD Positions", function() DCUI.HudPos = {}; DCUI.SaveHudPos() end, "Puts every moved HUD panel back where it started")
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
    local function refreshL() list:UpdateChoices(DCUI:ListConfigs()) end
    cfg:Button("Save", function() DCUI:SaveConfig(nameBox.value); refreshL() end)
    cfg:Button("Load", function() DCUI:LoadConfig(nameBox.value) end)
    cfg:Button("Delete", function() DCUI:DeleteConfig(nameBox.value); refreshL() end)
    cfg:Button("Refresh List", refreshL)
    cfg:Divider("auto load")
    cfg:Button("Set Auto Load", function() DCUI:SetAutoLoad(nameBox.value) end)
    cfg:Button("Clear Auto Load", function() DCUI:SetAutoLoad("") end)
    cfg:Label(function() return "current: " .. (DCUI:GetAutoLoad() or "none") end)
    return tab
end

---------------------------------------------------------------------------------------------
-- Boot + CheckVersion + BootDraw
---------------------------------------------------------------------------------------------
local win = DCUI:CreateWindow({ title = "DeltaCore", subtitle = "V5" })
DCUI:SetOpen(false)
DCUI.Boot = { t0 = tick(), ready = false }

function DCUI.BootStage(b, now)
    local e = now - b.t0
    if e < 0.45 then return "Loading...", 0.2 * e / 0.45 end
    if DCUI.Outdated then return DCUI.OutdatedMsg[1], 0.4 end
    local starts = { 0.45, 1.05 }
    starts[3] = b.ready and math.max(1.8, b.readyAt - b.t0) or math.huge
    starts[4] = math.max(starts[3] + 0.75, b.featuresAt and (b.featuresAt - b.t0) or math.huge)
    local names = { "Checking Roblox Version...", "Fetching offsets...", "Loading features...",
        b.failed and "Ready (World overrides unavailable)" or "Ready" }
    local k = 1
    while starts[k + 1] and e >= starts[k + 1] do k = k + 1 end
    return names[k], 0.2 * k + 0.2 * math.min(1, (e - starts[k]) / 0.3), starts[4] + 0.75
end

DCUI.BootDraw = function(now)
    local b, vp = DCUI.Boot, ctx.vp
    if not b or not vp then return end
    local e = now - b.t0
    local _, _, finish = DCUI.BootStage(b, now)
    local out = finish and math.max(0, math.min(1, (finish - e) / 0.4)) or 1
    local fadeIn = math.min(1, e / 0.8)
    local bg = RGB(0, 0, 0)
    Rect(0, 0, vp.X, vp.Y, bg, Z.note - 3, 0.75 * math.min(1, e / 0.3) * out)
    local cx = math.floor(vp.X / 2)
    local cy = math.floor(vp.Y / 2)
    local a = fadeIn * out
    local stage, p = DCUI.BootStage(b, now)
    local bf = FONTS.SystemBold or 2
    Txt("DeltaCore V5", cx, cy - 40, T.Text, Z.noteT, true, 0.95 * a, bf)
    Txt(stage, cx, cy, T.Text, Z.noteT, true, 0.9 * a, bf)
    if DCUI.Outdated and stage ~= "Loading..." then
        Txt(DCUI.OutdatedMsg[2], cx, cy + 18, T.Sub, Z.noteT, true, 0.9 * a, bf)
        return
    end
    local bw = 200
    local bx = cx - bw / 2
    Rect(bx, cy + 24, bw, 3, T.Row, Z.noteC, 0.6 * a)
    Rect(bx, cy + 24, math.max(1, math.floor(bw * p)), 3, T.Accent, Z.noteT + 3, a)
end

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
if DCUI.Outdated then return end

DCUI.GunGame = select(2, pcall(function() return game.PlaceId end)) == 97143334217269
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

---------------------------------------------------------------------------------------------
-- RAGE TAB
---------------------------------------------------------------------------------------------
local rage = win:Tab("Rage")
do
    local RUN = { lastFire = 0, lastClick = 0, lastScan = 0 }
    local rbLastAcq = 0
    local tbSince = 0
    local flActive = false

    local sa = rage:Section("Silent Aim", "Left")
    local saOn = sa:Toggle("Auto Fire", false, nil, "Pulls the trigger when Matcha's Silent Aim has a target"):AddKeybind("MB4", "Hold")
    local saDelay = sa:Slider("Fire Delay", 30, 5, 5, 500, "ms", nil, "Min ms between shots"):DependsOn(saOn)
    local saHold = sa:Slider("Hold Duration", 40, 5, 5, 300, "ms", nil, "Mouse held for this long"):DependsOn(saOn)
    local saFov = sa:Toggle("Show Target", true, nil, "Draw marker on the target"):DependsOn(saOn)
    local saCol = sa:Colorpicker("Marker Color", RGB(255, 80, 80)):DependsOn(saFov)

    local rb = rage:Section("Ragebot", "Left")
    local rbOn = rb:Toggle("Auto Fire", false, nil, "Fires when Matcha's Aimbot is locked on a target"):AddKeybind("MB5", "Hold")
    local rbDelay = rb:Slider("Fire Delay", 60, 5, 5, 500, "ms", nil, "Min ms between shots"):DependsOn(rbOn)
    local rbHold = rb:Slider("Hold Duration", 60, 5, 5, 300, "ms", nil, "Mouse held for this long (semi-auto)"):DependsOn(rbOn)
    local rbInstant = rb:Toggle("Instant Fire", false, nil, "First shot fires the instant a target is acquired"):DependsOn(rbOn)
    local rbFov = rb:Toggle("Show Target", true, nil, "Draw marker on the aimbot target"):DependsOn(rbOn)
    local rbCol = rb:Colorpicker("Marker Color", RGB(80, 200, 255)):DependsOn(rbFov)

    local tb = rage:Section("Triggerbot", "Left")
    local tbOn = tb:Toggle("Auto Click", false, nil, "Clicks when Matcha's Triggerbot is on a target"):AddKeybind("MB3", "Hold")
    local tbDelay = tb:Slider("Click Delay", 0, 5, 0, 500, "ms", nil, "Delay after target appears"):DependsOn(tbOn)

    local fl = rage:Section("Fast Loot", "Right")
    local flOn = fl:Toggle("Enabled", false, nil, "Clicks Take/Loot/QuickLoot buttons automatically"):AddKeybind("LeftShift", "Hold")
    local flDelay = fl:Slider("Click Delay", 120, 10, 20, 500, "ms", nil, "Min ms between clicks"):DependsOn(flOn)
    local flRadius = fl:Slider("Scan Interval", 300, 50, 100, 2000, "ms", nil, "How often to look for loot buttons"):DependsOn(flOn)
    local flActions = fl:Dropdown("Actions", { "Take", "Loot", "QuickLoot" }, { "Take", "Loot", "QuickLoot", "Interaction", "OpenDoor", "PeekDoor", "WorldInteraction", "InteractableObject" }, true, nil, "Which buttons to click"):DependsOn(flOn)

    local function clickButton(btn, holdMs)
        if not btn then return false end
        local okA, active = pcall(isrbxactive)
        if not okA or not active then return false end
        local okP, ap = pcall(function() return btn.AbsolutePosition end)
        local okS, as = pcall(function() return btn.AbsoluteSize end)
        if not (okP and okS and ap and as) then return false end
        local cx, cy = math.floor(ap.X + as.X / 2), math.floor(ap.Y + as.Y / 2)
        if cx < 0 or cy < 0 then return false end
        pcall(mousemoveabs, cx, cy)
        task.wait(0.005)
        pcall(mouse1press)
        task.wait((holdMs or 40) / 1000)
        pcall(mouse1release)
        return true
    end

    local function findLootButtons()
        local out = {}
        local ok, pg = pcall(function()
            return game:GetService("Players").LocalPlayer:FindFirstChild("PlayerGui")
        end)
        if not ok or not pg then return out end
        local main = pg:FindFirstChild("MainGui")
        if not main then return out end
        local mf = main:FindFirstChild("MainFrame")
        if not mf then return out end
        local iframe = mf:FindFirstChild("InteractionFrame")
        if not iframe then return out end
        local list = iframe:FindFirstChild("InteractionList")
        if not list then return out end
        local wanted = {}
        for _, name in ipairs(flActions.value) do wanted[name] = true end
        for _, child in ipairs(list:GetChildren()) do
            if wanted[child.Name] then
                local btn = child:FindFirstChild("TextButton")
                if btn and btn:IsA("TextButton") then
                    local okV, vis = pcall(function() return child.Visible end)
                    if okV and vis then
                        out[#out + 1] = { frame = child, btn = btn, action = child.Name }
                    end
                end
            end
        end
        return out
    end

    task.spawn(function()
        while not DCUI.dead do
            if not DCUI.Boot and flOn.value and flActive and os.clock() >= RUN.lastScan then
                RUN.lastScan = os.clock() + (flRadius.value / 1000)
                local buttons = findLootButtons()
                if #buttons > 0 then
                    local now = os.clock()
                    local delay = flDelay.value / 1000
                    if now - RUN.lastClick >= delay then
                        if clickButton(buttons[1].btn, 40) then RUN.lastClick = now end
                    end
                end
            end
            task.wait(0.05)
        end
    end)

    local function markerAt(target, color)
        if not target then return end
        local part = target
        if target:IsA("Model") then
            part = target:FindFirstChild("HumanoidRootPart") or target:FindFirstChild("Head") or target
        end
        local ok, pos = pcall(function() return part.Position end)
        if not ok or not pos then return end
        local sp, vis = WorldToScreen(pos)
        if not vis then return end
        local vp = ctx.vp
        if not vp then return end
        Circ(sp.X, sp.Y, 8, color, Z.box, 1, 2)
        Line(sp.X - 12, sp.Y, sp.X + 12, sp.Y, color, Z.box, 1, 1)
        Line(sp.X, sp.Y - 12, sp.X, sp.Y + 12, color, Z.box, 1, 1)
    end

    DCUI:AddHud(function(now)
        if DCUI.Boot then return end

        local saActive = saOn.value and saOn.bind and saOn.bind.key ~= "None" and saOn:IsActivated()
        if not saActive and saOn.value and (not saOn.bind or saOn.bind.key == "None") then saActive = true end
        if saActive then
            local ok, target = pcall(get_silent_aim_target)
            if ok and target then
                if saFov.value then markerAt(target, saCol.value) end
                local delay = saDelay.value / 1000
                if now - RUN.lastFire >= delay then
                    local okA, active = pcall(isrbxactive)
                    if okA and active then
                        pcall(mouse1press)
                        task.delay(saHold.value / 1000, function()
                            if not DCUI.dead then pcall(mouse1release) end
                        end)
                        RUN.lastFire = now
                    end
                end
            end
        end

        local rbActive = rbOn.value and rbOn.bind and rbOn.bind.key ~= "None" and rbOn:IsActivated()
        if not rbActive and rbOn.value and (not rbOn.bind or rbOn.bind.key == "None") then rbActive = true end
        if rbActive then
            local ok, target = pcall(get_aimbot_target)
            if ok and target then
                if rbFov.value then markerAt(target, rbCol.value) end
                local delay = rbDelay.value / 1000
                if rbLastAcq == 0 then rbLastAcq = now end
                local doFire = (now - RUN.lastFire >= delay)
                if doFire and rbInstant.value and (now - rbLastAcq) < 0.1 then doFire = true end
                if doFire then
                    local okA, active = pcall(isrbxactive)
                    if okA and active then
                        pcall(mouse1press)
                        task.delay(rbHold.value / 1000, function()
                            if not DCUI.dead then pcall(mouse1release) end
                        end)
                        RUN.lastFire = now
                    end
                end
            else
                rbLastAcq = 0
            end
        end

        local tbActive = tbOn.value and tbOn.bind and tbOn.bind.key ~= "None" and tbOn:IsActivated()
        if not tbActive and tbOn.value and (not tbOn.bind or tbOn.bind.key == "None") then tbActive = true end
        if tbActive then
            local ok, target = pcall(get_triggerbot_target)
            if ok and target then
                if tbSince == 0 then tbSince = now end
                if now - tbSince >= (tbDelay.value / 1000) then
                    local okA, active = pcall(isrbxactive)
                    if okA and active then
                        pcall(mouse1click)
                        tbSince = 0
                    end
                end
            else
                tbSince = 0
            end
        end

        flActive = flOn.value and flOn.bind and flOn.bind.key ~= "None" and flOn:IsActivated()
        if not flActive and flOn.value and (not flOn.bind or flOn.bind.key == "None") then flActive = true end
    end)

    DCUI.OnUnload[#DCUI.OnUnload + 1] = function() pcall(mouse1release) end
end

---------------------------------------------------------------------------------------------
-- COMBAT TAB — Weapon Mods (part 1: toggles + attribute-based mods)
---------------------------------------------------------------------------------------------
local combat = win:Tab("Combat")
do
local wm = combat:Section("Weapon Mods", "Left")
wm:Toggle("No Recoil", false, nil, "Less or no camera and gun kick when firing")
wm:Slider("Recoil Reduction", 100, 1, 0, 100, "%", nil, "100% stops the kick completely")
    :DependsOn(DCUI.Flags["Combat.Weapon Mods.No Recoil"])
wm:Toggle("No Kick", false, nil, "Stops the gun's firing animation")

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
    local saved = nil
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

wm:Toggle("Instant Recovery", false, nil, "The recoil pattern resets as soon as you stop firing")

;(function()
    local saved = nil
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
wm:Toggle("No Sway", false, nil, "The gun stays centred on your crosshair")
local fauto = wm:Toggle("Unlock Firemodes", false, nil, "Semi-auto guns keep firing while you hold the trigger")
wm:Toggle("Instant Bolt", false, nil, "Bolt-action guns skip the bolt between shots")
local fr = wm:Toggle("Fire Rate", false, nil, "Fires faster")
local frMult = wm:Slider("Fire Rate Multiplier", 1.5, 0.1, 1, 3, "x"):DependsOn(fr)

;(function()
    local FIELDS = {
        ads = { "AimInSpeed", "AimOutSpeed", "zoomSpeed" },
        bob = { "swayMult", "WalkSwayModifer", "SprintSwayModifer", "IdleSwayModifier" },
        rate = { "FireRate" },
        mode = { "FireModeIndex" },
        rec = { "RecoilPatternRecoverySpeed" },
        bolt = { "FireModeIndex" },
        wall = {}, recoil = {}, sway = {}, kick = {},
        view = { "weaponOffSet" },
        shots = { "Bullets" },
    }
    local noWall = wm:Toggle("No Tilt", false, nil, "The gun stays put next to walls instead of tilting back")
    local ctrl = nil
    local frozen = {}
    local applied = {}
    local ctrlSprings = nil
    local ctrlTracks = nil
    local ctrlAimPart = nil
    local ctrlReloading = nil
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
    DCUI.GunReloading = function()
        if not ctrl or not ctrlReloading or keyAt(ctrlReloading) ~= "reloading" then return false end
        local okT, tt = pcall(memory_read, "int", ctrlReloading + 12)
        local okB, b = pcall(memory_read, "byte", ctrlReloading)
        return okT and okB and tt == 1 and b ~= 0
    end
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
    local FIELD_NAMES = {}
    for _, list in pairs(FIELDS) do for _, f in ipairs(list) do FIELD_NAMES[f] = true end end
    local function keyIsString(a)
        local ok, t = pcall(memory_read, "int", a + 28)
        return ok and t % 16 == 5
    end
    local tagTrusted = false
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
                local okU, ud = pcall(memory_read, "uintptr", a)
                local okI, inst = pcall(memory_read, "uintptr", (okU and ud or 0) + 16)
                ours = okU and okI and me ~= 0 and inst == me
            elseif key == "isEquipped" then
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
    local nodeOff = nil
    local function nodeArray(t, n)
        local function valid(arr)
            if not arr or arr < 0x10000 or arr > 0x7FFFFFFFFFFF then return false end
            for j = 0, math.min(n, 16) - 1 do
                local okK, kp = pcall(memory_read, "uintptr", arr + j * 32 + 16)
                if okK and kp and kp > 0x10000 and kp < 0x7FFFFFFFFFFF then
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
    local BOB_SPRINGS = { walkCycle = true, sprintCycle = true, gunSway = true, strafeTilt = true,
        jumpTilt = true, jumpCameraTilt = true }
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
            local inner, nInner = nodesOf(outer + i * 32)
            if inner and not names[keyAt(outer + i * 32) or ""] then inner = nil end
            if inner then
                for j = 0, nInner - 1 do
                    local a = inner + j * 32
                    if keyAt(a) == "Damping" then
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
    local aimKey = nil
    local seeds = {}
    local function addSeed(a)
        local bucket = math.floor(a / 0x8000000)
        for i, sd in ipairs(seeds) do
            if math.floor(sd / 0x8000000) == bucket then table.remove(seeds, i) break end
        end
        table.insert(seeds, 1, a)
        if #seeds > 8 then seeds[9] = nil end
    end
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
    local NEAR_CHUNK, NEAR_RANGE = 0x100000, 64 * 1024 * 1024
    local function findNear(needEquipped)
        if not aimKey or #seeds == 0 then return nil end
        local pat = string.pack("<I8", aimKey)
        local reads = 0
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
            return base < 1 and base / m or base * m
        end
        return 0
    end
    local VIEW_POS, viewBase = 52, {}
    local function viewRead(ud)
        local okH, head = pcall(memory_read, "buffer", ud, 16)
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
    local function guardView(f)
        if not slotIs(f.a, "weaponOffSet") then return false end
        local okN, node = pcall(memory_read, "buffer", f.a, 16)
        if not okN or not node or #node < 16 then return true end
        local ud, _, tag = string.unpack("<I8I4I4", node)
        local cur = tag == 8 and viewRead(ud)
        if not cur then return true end
        local e = viewBase[ud]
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
    local function restoreView()
        for ud, e in pairs(viewBase) do
            local cur = viewRead(ud)
            if cur and viewSame(cur, e.wrote) then viewWrite(ud, e.orig) end
            viewBase[ud] = nil
        end
    end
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
    DCUI.GunPosApply = function()
        local f, g = ctrl and ctrl.weaponOffSet, DCUI.GunPos
        if f and g and g.z and g.on.value then guardView(f) end
    end
    local function guard(name)
        local f = ctrl and ctrl[name]
        if not f then return true end
        if name == "weaponOffSet" then return guardView(f) end
        if name == "Bullets" then return slotIs(f.a, name) end
        if not slotIs(f.a, name) then return false end
        local okR, cur = pcall(memory_read, "double", f.a)
        if not okR then return true end
        if f.wrote == nil or math.abs(cur - f.wrote) > 1e-6 then f.base = cur end
        local want = wantValue(name, f.base)
        if math.abs(cur - want) > 1e-6 then pcall(memory_write, "double", f.a, want) end
        f.wrote = want
        return true
    end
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
        if not DCUI.serverLeft then
            restore("ads"); restore("bob"); restore("rate"); restore("mode"); restore("rec")
            restore("wall"); restore("recoil"); restore("sway"); restore("bolt"); restore("view")
        end
    end
    local heldAddr, heldMode = 0, nil
    local eqObj, eqAt, eqChar = nil, 0, nil
    local function held(ch)
        local okT, item = pcall(function()
            local now = os.clock()
            if ch ~= eqChar or now - eqAt > 30 or (not eqObj and now - eqAt > 5) then
                eqAt, eqChar = now, ch
                lpRef = lpRef or Svc("Players").LocalPlayer
                eqObj = Svc("ReplicatedStorage").Players[lpRef.Name].Status.GameplayVariables.EquippedTool
            end
            return eqObj.Value
        end)
        if not okT then eqObj = nil end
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
    local ctrlChar = nil
    local bootScanned = false
    local rescanAt = nil
    local fullScanOnEquip = false
    local rescanTries = 0
    local on = { ads = false, bob = false, rate = false, mode = false, rec = false, wall = false, recoil = false, bolt = false, kick = false }
    local noBolt = DCUI.Flags["Combat.Weapon Mods.Instant Bolt"]
    local noAnim = DCUI.Flags["Combat.Weapon Mods.No Kick"]
    local GUN = { Auto = true, Semi = true, ["Bolt Action"] = true, Double = true }
    local animSeen, animDone = {}, nil
    local animBolt = false
    local function boltKept()
        if not (animBolt and animDone and ctrlTracks) then return false end
        local okP, t = pcall(memory_read, "uintptr", ctrlTracks)
        return okP and t == animDone
    end
    local function stopFireAnim(mode)
        if not (ctrlTracks and GUN[mode]) then animSeen = {} return end
        if mode == "Bolt Action" and not on.bolt then return end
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
        end
        animDone, animBolt = t, mode == "Bolt Action"
    end
    DCUI.Loop("weapon mods", function()
        while not DCUI.dead do
          if DCUI.WmLog then DCUI.Log.step("wm pass") end
          local okPass, errPass = pcall(function()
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
            local wasOn = false
            for _, v in pairs(on) do wasOn = wasOn or v end
            if ctrl and not DCUI.Boot and (any or wasOn) then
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
                    rescanAt, rescanTries, fullScanOnEquip = os.clock() + (curChar() == ctrlChar and 0 or 0.5), 0, false
                    DCUI.Log.event("controller lost")
                end
            end
            local triedNear = false
            for kind, v in pairs(want) do
                if on[kind] and not v then restore(kind, inUse) end
                if v and not on[kind] and SPRING_MODS[kind] and ctrl and frozen[kind] then applySprings(kind) end
                if v and not on[kind] and not ctrl and not DCUI.Boot and not rescanAt and not fullScanOnEquip and not triedNear then
                    triedNear = true
                    ctrl = findNear()
                    if ctrl then ctrlChar = charAddr()
                    else DCUI:Notify("Weapon Mods", "No weapon controller: reload with a gun out", 4, "warning") end
                end
                if v and kind == "recoil" and frozen.recoil and appliedPct ~= recoilPct.value then
                    releaseSprings(frozen.recoil); applySprings("recoil")
                end
                on[kind] = v
            end
            if ctrl and noAnim.value and not DCUI.Boot then stopFireAnim(hm) end
            if rescanAt and not ctrl and not DCUI.Boot and os.clock() >= rescanAt then
                local anyCtrl = noAnim.value or want.ads or want.bob or want.rate or want.mode
                    or want.bolt or want.rec or want.wall or want.recoil or want.view or want.shots or noBolt.value
                if not anyCtrl then rescanAt = nil
                elseif curChar() == 0 or ha == 0 then rescanAt = os.clock() + 0.25
                else
                    rescanAt = nil
                    rescanTries = rescanTries + 1
                    ctrl = findNear(true)
                    if not ctrl and rescanTries < 15 then rescanAt = os.clock() + 1
                    elseif not ctrl then fullScanOnEquip = 0 end
                    ctrlChar = charAddr()
                end
            end
            if DCUI.Boot and not bootScanned and not ctrl and curChar() ~= 0 then
                bootScanned = true
                local a = held(curChar())
                if a ~= 0 then ctrl = findController(); ctrlChar = curChar() end
                if not ctrl then fullScanOnEquip = a end
            elseif fullScanOnEquip and not ctrl and not DCUI.Boot and ha ~= 0 and ha ~= fullScanOnEquip then
                DCUI:Notify("Weapon Mods", "Finding your weapon (menu pauses ~10 s)", 3)
                Sleep(0.05)
                ctrl = findController()
                ctrlChar = charAddr()
                if ctrl then fullScanOnEquip = false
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
            for _ = 1, 10 do
                if wake then break end
                Sleep(0.05)
            end
            wake = false
        end
    end)
end)()

---------------------------------------------------------------------------------------------
-- HIT LOG
---------------------------------------------------------------------------------------------
local hitFeed = DCUI:CreateFeed({ max = 8, duration = 4, visible = false, name = "Hit Log" })
local hl = combat:Section("Hit Log", "Right")
local hlOn = hl:Toggle("Enabled", false, function(v) hitFeed:SetVisible(v); DCUI.HitLogOn = v end, "Shows hits as notifications in the top right")
hl:Slider("Max Lines", 8, 1, 3, 15, nil, function(v) hitFeed:SetMax(v) end):DependsOn(hlOn)
hl:Slider("Duration", 4, 0.5, 1, 10, "s", function(v) hitFeed:SetDuration(v) end):DependsOn(hlOn)
local logKills = hl:Toggle("Log Kills", true):DependsOn(hlOn)
local hsCol = hl:Colorpicker("Headshot Color", RGB(220, 80, 80)):DependsOn(hlOn)
local bsCol = hl:Colorpicker("Bodyshot Color", RGB(230, 175, 60)):DependsOn(hlOn)
local kCol = hl:Colorpicker("Kill Color", RGB(235, 235, 235)):DependsOn(hlOn)

local HL = { at = 0, base = nil, watch = {}, pend = {} }
local function hlCount(old, new)
    if new == nil or new == old then return 0 end
    if type(new) == "number" then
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
    if cur and not cur.ghost then
        local w = HL.watch[cur.uid] or { t = cur }
        w.t, w.untilT = cur, math.max(w.untilT or 0, now + 1)
        HL.watch[cur.uid] = w
        HL.aim, HL.aimAt = w, now
    end
    local stale = DCUI.TargetsStale()
    local died = {}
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

---------------------------------------------------------------------------------------------
-- TARGET HUD
---------------------------------------------------------------------------------------------
local TargetHud = { on = false, list = {}, cur = nil, lostAt = 0, cache = {}, avatars = {}, noFile = {} }
DCUI.TargetHud = TargetHud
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
local function thSetShow(list)
    local show, rows = {}, {}
    for _, f in ipairs(list) do show[f] = true end
    for _, f in ipairs(TH_FIELDS) do if TH_KEYS[f] and show[f] then rows[#rows + 1] = f end end
    TargetHud.show, TargetHud.rows = show, rows
end
thSetShow(TH_FIELDS)

local function thHealth(t)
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

local AV_DIR = "DeltaCore/avatars"
pcall(makefolder, AV_DIR)
local function thAvatar(uid) return TargetHud.avatars[uid] end
local function thAvatarFile(uid) return AV_DIR .. "/" .. uid .. ".dat" end
function TargetHud.isPng(d) return type(d) == "string" and d:sub(1, 4) == "\137PNG" end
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
            if okR and th.isPng(data) then th.avatars[id] = { state = "ok", data = data }
            else missing[#missing + 1] = id end
        end
    end
    if #missing == 0 then return end
    local okJ, js = pcall(function()
        return DCUI.Http("https://thumbnails.roblox.com/v1/users/avatar-headshot?userIds="
            .. table.concat(missing, ",") .. "&size=60x60&format=Png&isCircular=false")
    end)
    if not (okJ and type(js) == "string") then return end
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
    while not DCUI.dead do
        local th = TargetHud
        if not DCUI.Boot and th.on and th.show and th.show.Avatar then
            local clock = os.clock()
            local function needs(id)
                local a = th.avatars[id]
                return not a or (a.retry and clock >= a.retry)
            end
            for _, t in ipairs(th.list) do
                if not th.avatars[t.uid] and not th.noFile[t.uid] then
                    local okR, data = pcall(readfile, thAvatarFile(t.uid))
                    if okR and th.isPng(data) then th.avatars[t.uid] = { state = "ok", data = data }
                    else th.noFile[t.uid] = true end
                end
            end
            local want, seen = {}, {}
            if th.cur then want[1] = th.cur.uid; seen[th.cur.uid] = true end
            for pass = 1, 2 do
                for _, t in ipairs(th.list) do
                    if not seen[t.uid] and (pass == 2 or t.near) then
                        want[#want + 1] = t.uid; seen[t.uid] = true
                    end
                end
            end
            local uid
            if DCUI.Idle(1.5) then
                for _, id in ipairs(want) do if needs(id) then uid = id break end end
            end
            if uid then
                local gotLinks = false
                if urls[uid] == nil then
                    gotLinks = true
                    local missing = {}
                    for _, id in ipairs(want) do
                        if needs(id) and urls[id] == nil and #missing < 30 then missing[#missing + 1] = id end
                    end
                    local okJ, js = pcall(function()
                        return DCUI.Http("https://thumbnails.roblox.com/v1/users/avatar-headshot?userIds="
                            .. table.concat(missing, ",") .. "&size=60x60&format=Png&isCircular=false")
                    end)
                    if okJ and type(js) == "string" and js:find('"data"', 1, true) then
                        for id, state, url in js:gmatch('"targetId":(%d+),"state":"(%a+)","imageUrl":"([^"]*)"') do
                            urls[tonumber(id)] = url ~= "" and url or (state == "Pending" and "pending" or false)
                        end
                        for _, id in ipairs(missing) do if urls[id] == nil then urls[id] = false end end
                    end
                end
                local url = urls[uid]
                local hasLink = url and url ~= "pending"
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
        Sleep(0.1)
    end
end)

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
    local info = c.info
    local slowDue, kdDue = now - c.slowAt > TH_SLOW, now - c.kdAt > TH_KD
    local status
    if (slowDue or kdDue) and now - c.statusAt > 2 then
        c.statusAt = now
        local ok, st = pcall(thStatus, t.name)
        status = ok and st or nil
        c.seen = status ~= nil
    end
    if not c.seen then return info end
    if status and slowDue then
        c.slowAt = now
        pcall(function()
            local stats = status.Journey.Statistics
            local tp = Attr(stats, "TimePlayed")
            if type(tp) == "number" then info.play = string.format("%.1fh", tp / 3600) end
        end)
        pcall(function()
            info.reports = DCUI.AttrsOk and tostring(Attr(status.UAC.Reports, "1") or 0) or nil
        end)
    end
    if status and kdDue then
        c.kdAt = now
        pcall(function()
            local stats = status.Journey.Statistics
            local k, d = Attr(stats, "Kills"), Attr(stats, "Deaths")
            if type(k) == "number" and type(d) == "number" then
                info.kd = string.format("%.2f (%d / %d)", d > 0 and k / d or k, k, d)
            end
        end)
    end
    if now - c.toolAt > TH_TOOL then
        c.toolAt = now
        local alive = not t.dead and not t.ghost
        if t.ghost then info.tool = nil end
        if alive then info.tool = "none" end
        pcall(function()
            if not alive then return end
            local pl = Svc("Players"):FindFirstChild(t.name)
            local ch = pl and pl.Character
            for _, m in ipairs(ch and ch:GetChildren() or {}) do
                if m.ClassName == "Model" and m:FindFirstChild("ItemRoot") then info.tool = m.Name break end
            end
        end)
    end
    return info
end
local thParts = {}
DCUI.Loop("target scan", function()
    while not DCUI.dead do
        local list = {}
        if not DCUI.Boot and (TargetHud.on or DCUI.HitLogOn or DCUI.InvViewOn or DCUI.AimWanted or DCUI.TracersOn) and ctx.cam then
            local plist, sig = DCUI.PlayerList()
            local ok = sig ~= false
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
                        local now = os.clock()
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
                for uid in pairs(thParts) do if not here[uid] then thParts[uid] = nil end end
                for uid in pairs(TargetHud.cache) do if not here[uid] then TargetHud.cache[uid] = nil end end
                list = found
                TargetHud.scanCount = #plist
                TargetHud.scanSig = sig
            end
        end
        local last = {}
        for _, t in ipairs(TargetHud.list) do last[t.uid] = t end
        for _, t in ipairs(list) do
            local o = last[t.uid]
            if o and o.hpos then t.hpos, t.near = o.hpos, o.near end
        end
        TargetHud.list = list
        TargetHud.rescan = false
        for _ = 1, 6 do
            if TargetHud.rescan or DCUI.dead then break end
            Sleep(0.05)
        end
    end
end)

---------------------------------------------------------------------------------------------
-- Target HUD render (ghosts, tracers, HUD card)
---------------------------------------------------------------------------------------------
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
    if not (th.on or DCUI.HitLogOn or DCUI.InvViewOn or DCUI.AimWanted or DCUI.TracersOn) or not cam or not vp then return end
    if DCUI.TargetsStale() then return end
    local cx, cy = vp.X / 2, vp.Y / 2
    local fovRow = DCUI.Flags["Aimbot.Aimbot.FOV"]
    local radius = fovRow and fovRow.value or 150
    local fresh = now - (th.readAt or 0) >= 1 / 30
    local all = now - (th.allAt or 0) >= 0.3
    local tr = DCUI.Tracers
    local trOn = tr ~= nil and tr.on.value
    local trAll = trOn and tr.who.value[1] == "All"
    local trNow = fresh or (th.onScreen or 0) <= 10
    local onScreen = 0
    if fresh then th.readAt = now end
    if all then th.allAt = now end
    local near2 = 4 * radius * radius
    local best, bestD = nil, radius * radius
    for _, t in ipairs(th.list) do
        local lined = trOn and trNow and ((trAll and t.sp) or t == th.cur)
        if t.hpos == nil or (t.hpos and (all or lined or (fresh and t.near))) then
            local ok, pos = pcall(DCUI.Mem.partPos, t.head)
            pos = ok and pos or false
            if trOn and pos and t.hpos and t.hposAt then
                local dt = now - t.hposAt
                local shown = DCUI.TracerPoint(t, now)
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
                    if not g then g = { name = f.name, ghost = true }; th.ghosts[f.name] = g end
                    g.uid, g.hpos, g.sp = f.uid, f.wp, f.sp
                    best, bestD = g, d
                end
            end
        end
    end
    th.onScreen = onScreen
    if best then th.cur, th.lostAt = best, now
    elseif th.cur and now - th.lostAt > 0.4 then th.cur = nil end
    local t = th.cur
    if tr and tr.on.value then
        local from = tr.from.value[1]
        local oy = from == "Top" and 0 or from == "Middle" and cy or vp.Y
        local edge = tr.outline.value and tr.outlineColor.value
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
        if DCUI.Open then
            local w, h = 360, 40
            local x, y = DCUI.HudPlace("targethud", floor(cx - w / 2), floor(vp.Y - 92 - h), w, h)
            Box3(x, y, w, h, T.Border, T.Bg, Z.note, 0.6)
            Txt("Target HUD (drag to move)", x + w / 2, y + floor((h - FS) / 2), T.Sub, Z.note + 4, true, 0.6)
        end
        return
    end
    local okI, info = pcall(thInfo, t, now)
    if not okI then info = {} end
    if fresh or th.readUid ~= t.uid then
        th.readUid = t.uid
        local okH, hp, mhp = pcall(thHealth, t)
        th.hp, th.mhp = okH and hp or nil, okH and mhp or nil
        local okD, dist = pcall(thDistance, t, cam)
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
        if av and av.state == "ok" then Img(av.data, ax, ay, avS, avS, z + 4)
        else Rect(ax, ay, avS, avS, T.Row, z + 4) end
    end
    if #rows > 0 then
        local left = useAv and (ax + avS + 10) or ax
        local cols = (#rows > 1) and 2 or 1
        local colW = floor((x + w - 8 - left - (cols - 1) * 12) / cols)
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

---------------------------------------------------------------------------------------------
-- AIMBOT tab + Tracers rows + Shot Tracers config + Aimbot core
---------------------------------------------------------------------------------------------
local aim = win:Tab("Aimbot")
local am = aim:Section("Aimbot", "Left")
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
DCUI.Tracers = { on = am:Toggle("Tracers", false, function(v) DCUI.TracersOn = v end, "Draws a line from your screen to players") }
DCUI.Tracers.who = am:Dropdown("Tracer Targets", { "All" }, { "Targets Only", "All" }, false, nil,
    "Targets Only = the player nearest your crosshair inside the FOV"):DependsOn(DCUI.Tracers.on)
DCUI.Tracers.from = am:Dropdown("Tracer From", { "Bottom" }, { "Top", "Middle", "Bottom" }, false):DependsOn(DCUI.Tracers.on)
DCUI.Tracers.color = am:Colorpicker("Tracer Color", RGB(255, 255, 255)):DependsOn(DCUI.Tracers.on)
DCUI.Tracers.outline = am:Toggle("Tracer Outline", true):DependsOn(DCUI.Tracers.on)
DCUI.Tracers.outlineColor = am:Colorpicker("Tracer Outline Color", RGB(0, 0, 0)):DependsOn(DCUI.Tracers.outline)

---------------------------------------------------------------------------------------------
-- SHOT TRACERS (aim part via DCUI.GunAimPart; view matrix via VisualEngine)
---------------------------------------------------------------------------------------------
DCUI.ShotTracers = { list = {}, reach = 400 }
function DCUI.ShotTracers.aim()
    local W = DCUI.World
    local part = DCUI.GunAimPart and DCUI.GunAimPart()
    if not (part and W and W.ok and W.Part.Primitive and W.Prim.CFrame and W.Prim.Position) then return nil end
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
        if age >= life then table.remove(T.list, i)
        else
            local a = 1 - age / life
            for j = 1, #tr.pts - 1 do
                local p, q = tr.pts[j], tr.pts[j + 1]
                local pz = m[13] * p.X + m[14] * p.Y + m[15] * p.Z + m[16]
                local qz = m[13] * q.X + m[14] * q.Y + m[15] * q.Z + m[16]
                if pz >= 0.2 or qz >= 0.2 then
                    if pz < 0.2 then p = p + (q - p) * ((0.2 - pz) / (qz - pz)); pz = 0.2
                    elseif qz < 0.2 then q = q + (p - q) * ((0.2 - qz) / (pz - qz)); qz = 0.2 end
                    local x1 = (0.5 + (m[1] * p.X + m[2] * p.Y + m[3] * p.Z + m[4]) / pz * 0.5) * vp.X
                    local y1 = (0.5 - (m[5] * p.X + m[6] * p.Y + m[7] * p.Z + m[8]) / pz * 0.5) * vp.Y
                    local x2 = (0.5 + (m[1] * q.X + m[2] * q.Y + m[3] * q.Z + m[4]) / qz * 0.5) * vp.X
                    local y2 = (0.5 - (m[5] * q.X + m[6] * q.Y + m[7] * q.Z + m[8]) / qz * 0.5) * vp.Y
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

DCUI:AddHud(function()
    local vp = ctx.vp
    if not circle.value or not vp then return end
    Circ(vp.X / 2, vp.Y / 2, A.fov.value, circleColor.value, Z.box, 1, circleThick.value)
end)

local adapt = aim:Section("Adaptive H/B", "Right")
adapt:Label("For Aim Mode: Adaptive")
A.hsLimit = adapt:Slider("Headshot Limit", 3, 1, 1, 10, nil, nil, "Headshots in a row before it aims at the body")
A.bodyRec = adapt:Slider("Body Recover", 2.5, 0.5, 0, 10, "s", nil, "How long it aims at the body before going back to the head")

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
    local function heldItem()
        local me = Svc("Players").LocalPlayer.Name
        return Svc("ReplicatedStorage").Players[me].Status.GameplayVariables.EquippedTool.Value
    end
    local function readSpeed(item)
        local RS = Svc("ReplicatedStorage")
        if not item then return nil end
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
    local function modeName()
        local m = A.mode.value and A.mode.value[1]
        if m == "Body Only" or m == "Adaptive" then return m end
        return "Head Only"
    end
    local function partOf(e, now)
        if e.pilot and not e.head and not e.root then return e.pilot end
        local m = modeName()
        local body = m == "Body Only" or (m == "Adaptive" and now < S.bodyUntil)
        if body then return e.root or e.head end
        return e.head or e.root
    end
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
        if want and not pick then S.apList = nil return nil end
        if S.apPick ~= (pick and pick.addr) then S.apPick, S.gFilt, S.gPrev = pick and pick.addr, nil, nil end
        return pick and pick.part.CFrame.LookVector
    end
    local function unturn(cx, cy, cz, gx, gy, gz, dx, dy, dz)
        local dot = math.clamp(cx * gx + cy * gy + cz * gz, -1, 1)
        local ang = math.acos(dot)
        if ang < 1e-4 then return dx, dy, dz end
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
    local function yp(x, y, z)
        local l = sqrt(x * x + y * y + z * z)
        return math.deg(math.atan2(-x, -z)), math.deg(math.asin(math.clamp(y / l, -1, 1)))
    end
    local function wrap(d) if d > 180 then return d - 360 elseif d < -180 then return d + 360 end return d end
    DCUI:AddHud(function(now)
        local dt = math.min(math.max(now - S.last, 1 / 240), 0.1)
        S.last = now
        DCUI.AimWanted = A.on.value or (A.on.bind ~= nil and A.on.bind.key ~= "None")
        if DCUI.AimWanted and A.pred.value and not DCUI.Boot and now - S.speedAt > 0.5 then
            S.speedAt = now
            local okI, item = pcall(heldItem)
            local okA, addr = pcall(function() return item and item.Address end)
            addr = okI and okA and addr or nil
            local okF, firing = pcall(iskeypressed, 0x01)
            local firingNow = okF and firing
            if not firingNow and (addr ~= S.speedItem or (now - (S.speedRead or 0) > 5 and not S.lock)) then
                S.speedItem, S.speedRead = addr, now
                if addr then
                    DCUI.Log.event("aim ammo read", true)
                    local okS, sp = pcall(readSpeed, item)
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
        if DCUI.TargetsStale() then S.lock = nil return end
        local cam, vp = ctx.cam, ctx.vp
        if not cam or not vp then return end
        local okC, cf = pcall(function() return cam.CFrame end)
        if not okC or not cf then return end
        local o, look = cf.Position, cf.LookVector
        local ox, oy, oz = o.X, o.Y, o.Z
        adaptTick(now)
        local e = S.lock
        if e then
            local okA, isAlive = pcall(alive, e)
            if not listed(e) or not okA or not isAlive then
                e = pick(vp.X / 2, vp.Y / 2, ox, oy, oz, now)
                S.lock, S.vx, S.acqAt = e, nil, now
                if not e then return end
            end
        else
            if now - S.acqAt < 1 / 30 then return end
            S.acqAt = now
            e = pick(vp.X / 2, vp.Y / 2, ox, oy, oz, now)
            S.lock, S.vx = e, nil
            if not e then return end
        end
        local okB, bx, by, bz = pcall(bulletOrigin, now)
        if not okB or not bx then bx, by, bz = ox, oy, oz end
        local part = partOf(e, now)
        local okP, pos = pcall(DCUI.Mem.partPos, part)
        if not okP or not pos then S.lock = nil return end
        local _, onScreen = WorldToScreen(pos)
        if not onScreen then S.lock = nil return end
        local ax, ay, az = pos.X, pos.Y, pos.Z
        if A.pred.value then
            local okV, v = pcall(DCUI.Mem.partVel, e.root or part)
            if okV and v then
                local vx, vy, vz = v.X, v.Y, v.Z
                local m2 = vx * vx + vy * vy + vz * vz
                if m2 > MAX_V * MAX_V then
                    local k = MAX_V / sqrt(m2)
                    vx, vy, vz = vx * k, vy * k, vz * k
                end
                local stopping = false
                local mdOff = DCUI.World and DCUI.World.Hum and DCUI.World.Hum.MoveDirection
                if A.strafe.value and mdOff and e.hum and not e.dead then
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
        local dx, dy, dz = ax - bx, ay - by, az - bz
        local dist = sqrt(dx * dx + dy * dy + dz * dz)
        if dist < 1e-3 then return end
        dx, dy, dz = dx / dist, dy / dist, dz / dist
        local okG, g = pcall(gunLook, cam, now)
        if okG and g then
            local r, u = cf.RightVector, cf.UpVector
            local gx = g.X * r.X + g.Y * r.Y + g.Z * r.Z
            local gy = g.X * u.X + g.Y * u.Y + g.Z * u.Z
            local gz = g.X * look.X + g.Y * look.Y + g.Z * look.Z
            local okR, reloading = pcall(function() return DCUI.GunReloading and DCUI.GunReloading() end)
            local settled = gz > math.cos(math.rad(6)) and S.gPrev and not (okR and reloading)
                and (gx - S.gPrev[1]) ^ 2 + (gy - S.gPrev[2]) ^ 2 < math.rad(0.3) ^ 2
            S.gPrev = { gx, gy }
            if settled then
                local f = S.gFilt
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
        local alpha = 1 - (1 - 1 / (1 + A.smooth.value)) ^ (dt * 60)
        local cx, cy, cz = ox + look.X * dist, oy + look.Y * dist, oz + look.Z * dist
        local tx, ty, tz = cx + (ax - cx) * alpha, cy + (ay - cy) * alpha, cz + (az - cz) * alpha
        local roll = math.atan2(cf.RightVector.Y, cf.UpVector.Y)
        local leaning = (S.meLean and S.meLean ~= 0) or abs(roll) > math.rad(1)
        if not leaning then
            S.mSent = nil
            pcall(cam.lookAt, o, V3(tx, ty, tz))
            return
        end
        local curY, curP = yp(look.X, look.Y, look.Z)
        local okF, fov = pcall(function() return cam.FieldOfView end)
        fov = okF and type(fov) == "number" and fov or 70
        local fk = math.floor(fov + 0.5)
        S.mkBy = S.mkBy or {}
        local mk = S.mkBy[fk] or 0.18 * fov / 70
        if S.mSent and now - (S.mAt or 0) > 0.1 then S.mSent = nil end
        if S.mSent and S.mFov == fk and abs(S.mSent) >= 3 then
            local ratio = -wrap(curY - S.mYaw0) / S.mSent
            if ratio > 0.005 and ratio < 1 then
                mk = mk + (ratio - mk) * 0.3
            elseif ratio < mk * 0.3 and (S.mWait or 0) < 3 then
                S.mWait = (S.mWait or 0) + 1
                return
            end
        end
        S.mWait = 0
        local wantY, wantP = yp(tx - ox, ty - oy, tz - oz)
        S.mkBy[fk], S.mFov = mk, fk
        local mx = math.clamp(-wrap(wantY - curY) / mk * 0.8, -300, 300)
        local my = math.clamp(-(wantP - curP) / mk * 0.8, -300, 300)
        local ix = abs(mx) < 0.6 and 0 or (mx > 0 and math.floor(mx + 0.5) or -math.floor(-mx + 0.5))
        local iy = abs(my) < 0.6 and 0 or (my > 0 and math.floor(my + 0.5) or -math.floor(-my + 0.5))
        if ix ~= 0 or iy ~= 0 then pcall(mousemoverel, ix, iy) end
        S.mSent, S.mYaw0, S.mAt = ix, curY, now
    end)
end)()

local thSec = aim:Section("Target HUD", "Right")
local thOn = thSec:Toggle("Enabled", false, function(v)
    TargetHud.on = v
    if not v then TargetHud.cur = nil end
end, "Stat card for the player at your crosshair, above the hotbar")
thSec:Dropdown("Show", TH_FIELDS, TH_FIELDS, true, thSetShow, "Pick what the card shows"):DependsOn(thOn)

---------------------------------------------------------------------------------------------
-- VISUALS tab
---------------------------------------------------------------------------------------------
local vis = win:Tab("Visuals")
;(function()
-- World overrides. Offsets from getvexor.fyi/offsets.hpp (memory writes at build-specific offsets)
local World = { ok = false, saved = {}, warned = false }

local function wLoadOffsets()
    local okV, running = pcall(getrbxversion)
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
            local n = tonumber(v)
            if k and n and n > 0 then parsed[ns][k] = n end
        end
        if line:match("^%s*}") then ns = nil end
    end
    if not (parsed.Lighting and parsed.Atmosphere and parsed.ColorCorrectionEffect) then
        return false, "offsets file has no Lighting data"
    end
    World.L, World.A, World.C, World.T, World.B, World.R, World.U, World.M =
        parsed.Lighting, parsed.Atmosphere, parsed.ColorCorrectionEffect, parsed.Terrain or {},
        parsed.BloomEffect or {}, parsed.SunRaysEffect or {}, parsed.BlurEffect or {}, parsed.Misc or {}
    World.S, World.Cam, World.DOF = parsed.Sky or {}, parsed.Camera or {}, parsed.DepthOfFieldEffect or {}
    World.Hum = parsed.Humanoid or {}
    World.PE = parsed.ParticleEmitter or {}
    World.Inst = parsed.Instance or {}
    World.Part, World.Prim, World.Plr = parsed.BasePart or {}, parsed.Primitive or {}, parsed.Player or {}
    World.VE = parsed.VisualEngine or {}
    return true
end

DCUI.World = World
DCUI.Mem = {}
DCUI.Mem.GUI_VISIBLE = 0x345

DCUI.Mem.prims = setmetatable({}, { __mode = "k" })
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
    if c.prim == 0 or string.unpack("<I8", head, 1) == 0 or string.unpack("<I8", head, span + 1) ~= c.prim then return nil end
    local vec = memory_read("buffer", c.prim + off, 12)
    if not vec or #vec < 12 then return nil end
    local x, y, z = string.unpack("<fff", vec)
    if x ~= x or y ~= y or z ~= z or math.abs(x) > 1e6 or math.abs(y) > 1e6 or math.abs(z) > 1e6 then return nil end
    return Vector3.new(x, y, z)
end
function DCUI.Mem.partPos(part) return DCUI.Mem.partVec(part, "Position") end
function DCUI.Mem.partVel(part) return DCUI.Mem.partVec(part, "AssemblyLinearVelocity") end

function DCUI.Mem.character(playerAddr)
    local off = World.Plr and World.Plr.ModelInstance
    return off and memory_read("uintptr", playerAddr + off) or 0
end
function DCUI.Mem.parented(addr)
    local off = World.Inst and World.Inst.Parent
    return off ~= nil and addr ~= 0 and memory_read("uintptr", addr + off) ~= 0
end
function DCUI.Mem.childOf(addr, parentAddr)
    local off = World.Inst and World.Inst.Parent
    if not off or not addr or not parentAddr then return true end
    return memory_read("uintptr", addr + off) == parentAddr
end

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
    if not se or #se < I.ChildrenEnd + 8 then P.sig, P.n, P.at = nil, nil, now return false, -1 end
    local st, en = string.unpack("<I8", se, 1), string.unpack("<I8", se, I.ChildrenEnd + 1)
    local n = (en - st) // I.ChildrenStride
    if n < 0 or n > 400 then P.sig, P.n, P.at = nil, nil, now return false, -1 end
    P.sig, P.n, P.at = n > 0 and memory_read("buffer", st, n * I.ChildrenStride) or "", n, now
    return P.sig, n
end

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

local ok, msg = wLoadOffsets()
World.ok, World.msg = ok, not ok and msg or nil
if not ok and msg:find("^offsets are for") then DCUI.VisualsOff = msg end
if DCUI.Boot and not DCUI.Boot.ready then DCUI.Boot.ready, DCUI.Boot.readyAt, DCUI.Boot.failed = true, tick(), not ok or nil end
if not ok then
    DCUI.Loop("offset retry", function()
        while not DCUI.dead do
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
local noInvBlur, noUnderwater, noAdsBlur
local noWeather = world:Toggle("No Rain / Snow", false, nil, "Zeroes the game's rain and snow amounts")
local neon = world:Toggle("Neon Water", false, function(v)
    if v and World.clearWater and World.clearWater.value then World.clearWater:Set(false) end
end, "Recolours the water")
local waterColor = world:Colorpicker("Water Color", RGB(70, 200, 255)):DependsOn(neon)
local skyRot = world:Slider("Sky Rotation", 0, 1, 0, 360, nil, nil, "Turns the skybox; 0 leaves the game's sky")
local noShadows = world:Toggle("No Shadows", false, nil, "Turns off shadows")
World.fullbright = world:Toggle("Fullbright", false, nil, "Lights everything evenly, even at night")
World.clearWater = world:Toggle("Clear Water", false, function(v)
    if v and neon.value then neon:Set(false) end
end, "Flat, see-through water with no waves")

;(function()
    local noPart = world:Toggle("No Particles", false, nil, "Removes muzzle flash, smoke, sparks, fire and other particle effects")
    local held = {}
    local pDesc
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
                for a in pairs(held) do if not seen[a] and not rsSeen[a] then held[a] = nil end end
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
        c = { addr = ok and inst and inst.Address or nil, until_ = now + 2 + math.random() * 0.5 }
        baseCache[g] = c
    end
    return c.addr
end })

local function wDesired()
    local L, A, C, T, B, R, U = World.L, World.A, World.C, World.T, World.B, World.R, World.U
    local d = {}
    if noWeather.value and World.M.Value then
        for _, n in ipairs(WEATHER) do d[n] = { n, World.M.Value, "double", 0, "guard", 1 } end
    end
    if neon.value and T.WaterColor then d.Water = { "T", T.WaterColor, "color", waterColor.value, true } end
    if skyRot.value ~= 0 and World.S.SkyboxOrientation then
        d.SkyRot = { "S", World.S.SkyboxOrientation, "float", skyRot.value, true }
    end
    if noBloom.value then d.Bloom = { "B", B.Enabled, "byte", 0, true } end
    if noRays.value then d.Rays = { "R", R.Enabled, "byte", 0, true } end
    if World.clearWater and World.clearWater.value and T.WaterWaveSize then
        d.WaterWave = { "T", T.WaterWaveSize, "float", 0, true }
        d.WaterClear = { "T", T.WaterTransparency, "float", 5, "guard" }
    end
    if noUnderwater and noUnderwater.value then
        d.WaterBlur = { "W", U.Size, "float", 0, "guard" }
        d.WaterFar = { "D", World.DOF.FarIntensity, "float", 0, "guard" }
        d.WaterNear = { "D", World.DOF.NearIntensity, "float", 0, "guard" }
        d.WaterClear = { "T", T.WaterTransparency, "float", (World.clearWater and World.clearWater.value) and 5 or 1, "guard" }
    end
    if noAdsBlur and noAdsBlur.value then
        d.AdsBlur = { "Q", World.DOF.Enabled, "byte", 0, "guard", nil, true }
    end
    if noInvBlur and noInvBlur.value then
        d.BlurOn = { "U", U.Enabled, "byte", 0, true }
        d.BlurSize = { "U", U.Size, "float", 0, true }
    end
    if noGrass.value and T.WaterWaveSpeed then d.Grass = { "T", T.WaterWaveSpeed + 4, "byte", 0, true } end
    if noShadows.value then d.Shadows = { "L", L.GlobalShadows, "byte", 0, true } end
    if World.fullbright and World.fullbright.value and L.Ambient then
        d.Ambient = { "L", L.Ambient, "color", { 1, 1, 1 }, "guard", nil, nil, nil, true }
        if L.OutdoorAmbient then d.OutdoorAmbient = { "L", L.OutdoorAmbient, "color", { 1, 1, 1 }, "guard", nil, nil, true, true } end
    end
    if fogCol.value then d.Fog = { "L", L.FogColor, "color", fogColor.value } end
    if customAtmo.value then
        d.Density = { "A", A.Density, "float", density.value }
        d.Haze = { "A", A.Haze, "float", haze.value }
        d.Glare = { "A", A.Glare, "float", glare.value }
    end
    if noFog.value then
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
    return skyRot.value ~= 0 or noFog.value or noShadows.value or noGrass.value or neon.value or noBloom.value or noRays.value or noWeather.value
        or (noInvBlur and noInvBlur.value) or (noUnderwater and noUnderwater.value) or (noAdsBlur and noAdsBlur.value)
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

World.checked = {}
function World.live(group, base)
    local wChecked = World.checked
    local now = os.clock()
    local c = wChecked[group]
    if c and c.base == base and now < c.until_ then return true end
    local ok, inst = pcall(BASE_FIND[group])
    local live = ok and inst and inst.Address == base
    if live then wChecked[group] = { base = base, until_ = now + 0.5 }
    else baseCache[group], wChecked[group] = nil, nil end
    return live
end

World.fog = {
    next = 0, burstUntil = 0, span = {},
    want = { A = 0, L = 1e8 },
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
function World.fogPass(now)
    local F = World.fog
    local ok, err = pcall(World.fogGroup, "A", now)
    if ok and now < F.burstUntil then ok, err = pcall(World.fogGroup, "L", now) end
    if not ok and not F.failed then F.failed = true; DCUI.Log.event("no fog fast path: " .. tostring(err)) end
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
                            if okR and key == "Water" and wSame(orig, w[4]) then
                                orig = { 50 / 255, 74 / 255, 72 / 255 }
                            end
                            if okR then World.saved[key] = { group = w[1], base = base, off = w[2], kind = w[3], orig = orig } end
                        end
                        local sv = World.saved[key]
                        local write = sv and (not w[5] or sv.wrote == nil or not wSame(sv.wrote, w[4]))
                        local nowT = tick()
                        if sv and not write and w[5] == "guard" and not sv.yielded and nowT >= (sv.checkAt or 0) then
                            sv.checkAt = nowT + (w[6] or 0)
                            local okC, cur = pcall(wReadField, base, w[2], w[3])
                            write = okC and not wSame(cur, w[4])
                            if write and w[8] then sv.orig, sv.yielded, write = cur, true, false end
                            if write and not w[7] then sv.orig = cur end
                        end
                        if write and World.live(w[1], base) then
                            DCUI.Log.event("world write " .. key)
                            pcall(wWriteField, base, w[2], w[3], w[4])
                            sv.wrote, sv.once = w[4], w[5] == true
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
    if DCUI.serverLeft then World.saved = {}
    else
        wRestoreAll(nil)
        if World.needRelight then World.relightNow() end
    end
end)

local camSec = vis:Section("Camera", "Right")
local noVisor = camSec:Toggle("No Visor FX", false, nil, "Removes helmet visor, face shield and gas mask overlays")

;(function()
    local FOLDERS = { "Visor", "HelmetMask", "Mask" }
    local VISIBLE = DCUI.Mem.GUI_VISIBLE
    local OFFSET = { ImageLabel = 0x7d4, Frame = 0x2fc }
    local visorDown = false
    local visorAddrs, nextLook = {}, 0
    local nextSync = 0
    local saved = {}
    local tidy = false
    local function effects()
        local n = Svc("Players").LocalPlayer:FindFirstChild("PlayerGui")
        for _, name in ipairs({ "NoInsetGui", "MainFrame", "ScreenEffects" }) do n = n and n:FindFirstChild(name) end
        return n
    end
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
        local n = 0
        eachPart(se, function(a)
            local v = saved[a]
            if v ~= nil then pcall(memory_write, "float", a, v); n = n + 1 end
        end)
        saved = {}
        if n > 0 then DCUI.Log.event("visor show " .. n) end
    end
    DCUI.OnUnload[#DCUI.OnUnload + 1] = function()
        if DCUI.serverLeft then return end
        local okE, se = pcall(effects)
        if okE and se then show(se) end
    end
    DCUI:AddHud(function(now)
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
        if noVisor.value then tidy = false; pcall(hide, se)
        else pcall(show, se); tidy = true end
    end)
end)()

noInvBlur = camSec:Toggle("No Inventory Blur", false, nil, "Turns off the blur behind the inventory")
local noInvBg = camSec:Toggle("No Inventory Background", false, nil, "Removes the gray backing and pattern behind the inventory panels")

;(function()
    local PANELS = { "CharacterFrame", "InventoryFrame", "Loot", "TradeInfo", "Trading" }
    local bpAddr, targets, saved, nextSync = nil, {}, {}, 0
    local function backpack()
        local pg = Svc("Players").LocalPlayer:FindFirstChild("PlayerGui")
        local n = pg
        for _, name in ipairs({ "MainGui", "MainFrame", "BackpackFrame" }) do n = n and n:FindFirstChild(name) end
        return n
    end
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
        local okF, errF = pcall(find, bp)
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
DCUI.GunPos = { on = camSec:Toggle("Gun Position", false, DCUI.GunPosApply, "Moves where the gun sits on screen while not aiming") }
DCUI.GunPos.x = camSec:Slider("Gun Side", 0, 0.05, -4, 4, "st", DCUI.GunPosApply):DependsOn(DCUI.GunPos.on)
DCUI.GunPos.y = camSec:Slider("Gun Height", 0, 0.05, -4, 4, "st", DCUI.GunPosApply):DependsOn(DCUI.GunPos.on)
DCUI.GunPos.z = camSec:Slider("Gun Depth", 0, 0.05, -4, 4, "st", DCUI.GunPosApply):DependsOn(DCUI.GunPos.on)

do
    local active, pre, addr, addrAt = false, nil, nil, 0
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
                local ok, v = pcall(memory_read, "float", a)
                pre = ok and v or nil
            end
            local clock = os.clock()
            local stop = clock + ((watch and clock < fightUntil) and WATCH or 0)
            repeat
                local ok, cur = pcall(memory_read, "float", a)
                if ok and math.abs(cur - target) > 1e-4 then
                    pcall(memory_write, "float", a, target)
                    if active == "set" then fightUntil = os.clock() + FIGHT_HOLD end
                    active = "set"
                end
            until os.clock() >= stop
        else
            active = false
            if pre then pcall(memory_write, "float", a, pre) end
            pre = nil
        end
    end
    DCUI.ZoomCheck = function() zoomStep(false) end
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

DCUI.Fov = { on = camSec:Toggle("FOV Changer", false, nil,
    "Sets your field of view through the game's own FOV value: no flicker, aiming still zooms. First use pauses about 6 s") }
DCUI.Fov.deg = camSec:Slider("FOV", 100, 1, 30, 120):DependsOn(DCUI.Fov.on)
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
    local node, orig, wrote, origAttr, retryAt = nil, nil, nil, nil, 0
    local function settings()
        return Svc("ReplicatedStorage").Players[Svc("Players").LocalPlayer.Name].Settings.GameplaySettings
    end
    local function valid()
        if not node then return false end
        local ok, key = pcall(function() return memory_read("string", memory_read("uintptr", node + 16) + 24) end)
        return ok and key == "BaseFov"
    end
    local owed = nil
    local function settle()
        if not owed then return end
        pcall(function()
            local off = World.ok and World.Cam.FieldOfView
            if not off then return end
            local a = workspace.CurrentCamera.Address + off
            local cur = memory_read("float", a) * 180 / math.pi
            if math.abs(cur - owed[2]) < 0.5 then owed = nil
            elseif math.abs(cur - owed[1]) < 0.5 then
                memory_write("float", a, owed[2] * math.pi / 180); owed = nil end
        end)
    end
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
    local function find(quiet)
        local okG, gameFov = pcall(function() return Attr(settings(), "DefaultFOV") end)
        if not okG or type(gameFov) ~= "number" then return "the game's FOV setting can't be read yet" end
        if not quiet then
            DCUI:Notify("FOV Changer", "Finding the game's FOV value (pauses ~6 s)", 3)
            Sleep(0.05)
        end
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
        if not a and origAttr then a, count = F.pick(list, origAttr) end
        if not a then
            return count == 0 and "the game's FOV value was not found"
                or "two values match your FOV: change the game's own FOV setting by 1 and switch this on again"
        end
        node = a
    end
    DCUI.Loop("fov", function()
        Sleep(0.25)
        if DCUI.Boot and not DCUI.dead then
            local why = find(true)
            if why then retryAt = os.clock() + 30 end
        end
        while not DCUI.dead do
            local want = F.on.value and F.deg.value or nil
            if want then
                if not valid() then
                    node = nil
                    if os.clock() >= retryAt then
                        local why = find()
                        if why then retryAt = os.clock() + 30 end
                    end
                end
                local okR, cur = pcall(memory_read, "double", node or 0)
                if node and okR and cur ~= want then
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
            elseif orig then restore() end
            settle()
            Sleep(0.25)
        end
    end)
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

---------------------------------------------------------------------------------------------
-- MOVEMENT + VEHICLE
---------------------------------------------------------------------------------------------
local mv, veh = combat:MultiSection({ "Movement", "Vehicle" }, "Left")
local omni = mv:Toggle("Omni Sprint", false, nil, "Holds your walk speed at Sprint Speed")
local sprintSpd = mv:Slider("Sprint Speed", 16, 1, 8, 21, ""):DependsOn(omni)
local autoSpd = mv:Toggle("Auto Sprint Speed", false, nil,
    "Uses the speed on your character screen + 2.7 (8-21), and moves the slider to it"):DependsOn(omni)
local hov = mv:Toggle("Hover", false, nil, "Holds you higher off the ground"):AddKeybind("V", "Toggle")
local hoverH = mv:Slider("Hover Height", 4, 0.1, 0.5, 6.4, "st"):DependsOn(hov)
local qp = mv:Toggle("Quick Peek", false, nil, "Hold the key to stand taller and see over cover"):AddKeybind("Q", "Hold")
local PEEK_HEIGHT = 6.4
local vb = veh:Toggle("Vehicle Boost", false)
veh:Slider("Boost Power", 1.5, 0.1, 1, 5, "x"):DependsOn(vb)

;(function()
    local lpRef, hum, humChar = nil, nil, nil
    local origH, origS = nil, nil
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
    local KNOWN_HIP = 0x188
    local hipSeen, hipOk = nil, false
    local function hipOff(H, a)
        if H.HipHeight then return H.HipHeight end
        if not a then return nil end
        if a ~= hipSeen then
            hipSeen = a
            local okR, v = pcall(memory_read, "float", a + KNOWN_HIP)
            hipOk = okR and type(v) == "number" and v > 0.1 and v < 20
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
                elseif heightOn then stopHeight(H) end
                if sprint then
                    if autoSpd.value then autoSpeed() end
                    if a then
                        origS = origS or readOrig(a, H.Walkspeed, 0, 100, 16)
                        memory_write("float", a + H.Walkspeed, sprintSpd.value)
                        if H.WalkspeedCheck then memory_write("float", a + H.WalkspeedCheck, sprintSpd.value) end
                        speedOn = true
                    end
                elseif speedOn then stopSpeed(H) end
            end)
            Sleep((heightOn or speedOn) and 0.08 or 0.05)
        end
    end)
end)()

---------------------------------------------------------------------------------------------
-- REPORTS
---------------------------------------------------------------------------------------------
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

---------------------------------------------------------------------------------------------
-- ALERTS (Mod + Cheat Detector)
---------------------------------------------------------------------------------------------
local alerts = combat:Section("Alerts", "Right")
local modOn = alerts:Toggle("Mod Alert", true, nil, "Flags moderators and the V5 owner")
local cd = alerts:Toggle("Cheat Detector", false, nil, "Flags players with a high PVP KDR (15+ kills) or 3+ reports")
local kdrLimit = alerts:Slider("KDR Limit", 3, 0.1, 1, 10):DependsOn(cd)

do
local OWNER_ID = 11706483940
local V4_TAGS = { ["Early Access"] = true, Moderator = true, Mod = true, Admin = true,
    Developer = true, Dev = true, Staff = true }
local GROUP_ID = 3765739
local function staffRank(r) return r == 3 or r >= 5 end
local GROUP_TTL = 86400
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
            if not (ok and done) then staff.retry = os.clock() + 600 end
        end
        Sleep(5)
    end
end)
local function groupReady() return staff.by ~= nil end
local function groupOf(uid) return staff.by and staff.by[uid] or nil end
local MIN_KILLS, REPORT_LIMIT = 15, 3
local C_OWNER, C_TAG, C_PREM = RGB(255, 80, 80), RGB(255, 230, 60), RGB(255, 170, 60)
local C_KDR, C_REP = RGB(255, 80, 80), RGB(255, 170, 60)
local mods, cheats, nodes = {}, {}, {}
local settleUntil = os.clock() + 13
local modLines, cheatLines = {}, {}
local function sorted(list)
    local out = {}
    for _, e in pairs(list) do out[#out + 1] = e end
    table.sort(out, function(a, b) return a.text < b.text end)
    return out
end
local function statNodes(name)
    local r = DCUI.PD.get(name)
    if not (r and r.stats) then return nil end
    local n = nodes[name]
    if not n or n.addr ~= r.addr then n = { addr = r.addr }; nodes[name] = n end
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
            if okP and (os.clock() < settleUntil or #plist <= 1) then okP = false end
            local okMe, me = pcall(function() return Svc("Players").LocalPlayer.Name end)
            if okP and okMe then
                local here = {}
                local names = {}
                for _, p in ipairs(plist) do
                    local okN, name = pcall(function() return p.Name end)
                    if okN and name and name ~= me then names[#names + 1] = name end
                end
                for _, name in ipairs(names) do
                    local okL, p = pcall(function() return Svc("Players"):FindFirstChild(name) end)
                    if okL and p then
                        here[name] = true
                        local okS, n = pcall(statNodes, name)
                        okS = okS and n ~= nil
                        local nowC = os.clock()
                        local okU, uid = pcall(function() return p.UserId end)
                        local doMod = modOn.value and okS and not n.modDone and okU and groupReady(uid)
                        local doCd = cd.value and okS and nowC >= (n.cdAt or 0)
                        if okS then
                            if doMod then
                                n.modDone = true
                                local okM, why, col = pcall(modReason, p, name, n)
                                if okM and why and not mods[name] then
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
        if not modOn.value then mods = {}; for _, n in pairs(nodes) do n.modDone = nil end end
        if not cd.value then cheats = {}; for _, n in pairs(nodes) do n.cdAt = nil end end
        modLines, cheatLines = sorted(mods), sorted(cheats)
        Sleep(5)
    end
end)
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

---------------------------------------------------------------------------------------------
-- TRACKERS (Quest)
---------------------------------------------------------------------------------------------
local tracker = combat:Section("Trackers", "Right")
tracker:Toggle("Boss Tracker", false):SetVisible(not DCUI.GunGame)

;(function()
    local qOn = tracker:Toggle("Quest Tracker", false, nil, "Shows your active quests next to the menu")
    qOn:SetVisible(not DCUI.GunGame)
    local VERB = { Elimination = "Eliminate", HandOver = "Hand over", Explore = "Explore",
        OpenContainer = "Open containers" }
    local Q = { rows = {}, at = -99, busy = false }
    local function title(name) return (name:gsub("(%l)(%u)", "%1 %2")) end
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
                ui.list = o.Frame
            end
        end
    end
    local seeds, done = {}, {}
    local function readJourney()
        if not (ui.desc and ui.list) then
            if os.clock() < (ui.retryAt or 0) then return end
            ui.retryAt = os.clock() + 30
            findUi()
        end
        if not (ui.desc and ui.list) then return end
        local okN, shown = pcall(function() return ui.desc.QuestName.Text end)
        if not okN then ui.desc, ui.list = nil, nil return end
        if shown == ui.lastShown then return end
        ui.lastShown = shown
        local folder
        for _, b in ipairs(ui.list:GetChildren()) do
            local lbl = b:FindFirstChild("TextLabel")
            if lbl and b.Name ~= "Template" and lbl.Text:gsub("^%[.-%]%s*", "") == shown then folder = b.Name break end
        end
        if not folder then return end
        local changed = false
        for _, l in ipairs(ui.desc.Objectives:GetChildren()) do
            if l.Name ~= "Template" and l.ClassName == "TextLabel" then
                local t = l.Text:match("^%*%s*(.-)%s*%[[^%]]*%]%s*$")
                t = t and t:gsub("^%([Oo]ptional%)%s*", "")
                local k = key(folder, seeds[folder], l.Name)
                if t and t ~= "" and words[k] ~= t then words[k], changed = t, true end
            end
        end
        if changed then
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
                        if state == "Complete" then done[quest.Name] = true end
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
                                    text = (words[key(quest.Name, seed, o.Name)] or words[key(quest.Name, seed, tostring(typ))]
                                        or VERB[typ] or tostring(typ or o.Name))
                                        .. (Attr(o, "Optional") and " (optional)" or ""),
                                    prog = prog, amt = amt,
                                }
                            end
                        end
                        if #objs > 0 then rows[#rows + 1] = { head = title(quest.Name) }; for _, ob in ipairs(objs) do rows[#rows + 1] = ob end end
                    end) end
                    if not skip then Sleep() end
                end
            end)
            local ok, changed = pcall(readJourney)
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
                    Rect(x + 18, ry + FS + 2, W - 28, 2, T.Row, Z.row)
                    Rect(x + 18, ry + FS + 2, floor((W - 28) * clamp(r.prog / r.amt, 0, 1)), 2, T.Accent, Z.row + 1)
                end
            end
            ry = ry + rowH
        end
    end)
end)()
if DCUI.GunGame then tracker:Label("Off in Gun Game") end

---------------------------------------------------------------------------------------------
-- INVENTORY VIEW + SERVER INVENTORY VIEW
---------------------------------------------------------------------------------------------
local invSec = combat:Section("Inventory View", "Right")
do
local INV_CATEGORY = {
    ["ADAR15"]="Weapons",["AKM"]="Weapons",["AKMN"]="Weapons",["AsVal"]="Weapons",
    ["DV2"]="Weapons",["FAL"]="Weapons",["FlareGun"]="Weapons",["GoldenMakarov"]="Weapons",
    ["M4"]="Weapons",["M9XR7"]="Weapons",["MK23"]="Weapons",["MP443"]="Weapons",
    ["MP5SD"]="Weapons",["Makarov"]="Weapons",["Mosin"]="Weapons",["PKM"]="Weapons",
    ["PPSH41"]="Weapons",["R700"]="Weapons",["RPG7"]="Weapons",["SKS"]="Weapons",
    ["SVD"]="Weapons",["Saiga12"]="Weapons",["TOZ106"]="Weapons",["TT33"]="Weapons",["VZ61"]="Weapons",
    ["12gaAP"]="Ammo",["12gaBuckshot"]="Ammo",["12gaFlechette"]="Ammo",["12gaSlug"]="Ammo",
    ["338AP"]="Ammo",["338T"]="Ammo",["45AP"]="Ammo",["45Tracer"]="Ammo",
    ["556x45AP"]="Ammo",["556x45Tracer"]="Ammo",["762x25AP"]="Ammo",["762x25Tracer"]="Ammo",
    ["762x39AP"]="Ammo",["762x39Tracer"]="Ammo",["762x51AP"]="Ammo",["762x51Tracer"]="Ammo",
    ["762x54AP"]="Ammo",["762x54Tracer"]="Ammo",["9x18AP"]="Ammo",["9x18Tracer"]="Ammo",["9x18Z"]="Ammo",
    ["9x19AP"]="Ammo",["9x19Tracer"]="Ammo",["9x39AP"]="Ammo",["9x39Z"]="Ammo",["PG7"]="Ammo",
    ["AA2"]="Medical",["AI2"]="Medical",["AI4"]="Medical",["Bandage"]="Medical",
    ["Defib"]="Medical",["IFAK"]="Medical",["Rags"]="Medical",["WoundDressing"]="Medical",
    ["6B2"]="Armour",["6B23"]="Armour",["6B27"]="Armour",["6B43"]="Armour",["6B47"]="Armour",
    ["6B5"]="Armour",["Altyn"]="Armour",["GP5"]="Armour",["IOTV4"]="Armour",["JPC"]="Armour",
    ["SRO"]="Attachments",["HoloSight"]="Attachments",["ACOG"]="Attachments",["LPVO"]="Attachments",
    ["KACSuppressor"]="Attachments",["SOCOM556"]="Attachments",["Flashlight"]="Attachments",
    ["Beans"]="Food",["BloxyCola"]="Food",["ChocolateBar"]="Food",["WaterBottle"]="Food",["Tortilla"]="Food",
    ["F1"]="Grenades",["M84"]="Grenades",["RGD5"]="Grenades",["RGO"]="Grenades",["PMN2"]="Grenades",
    ["Attak5"]="Backpacks",["Smersh"]="Backpacks",["WastelandBackpack"]="Backpacks",
    ["ATCKey"]="Keys",["BlueCard"]="Keys",["RedCard"]="Keys",["OrangeCard"]="Keys",["KeyChain"]="Keys",
    ["AABattery"]="Valuables",["CPU"]="Valuables",["GPU"]="Valuables",["Gold50g"]="Valuables",
    ["GoldWatch"]="Valuables",["Rubles"]="Valuables",["SSD"]="Valuables",["Smartphone"]="Valuables",
    ["CopperCoil"]="Crafting",["DuctTape"]="Crafting",["Gunpowder"]="Crafting",["MetalChunks"]="Crafting",
    ["RepairKit"]="Crafting",["WeaponParts"]="Crafting",["SteelPipe"]="Crafting",
    ["CamoPants"]="Clothing",["CamoShirt"]="Clothing",["GorkaPants"]="Clothing",["GorkaShirt"]="Clothing",
    ["AnarchyTomahawk"]="Melee",["ButterflyKnife"]="Melee",["Karambit"]="Melee",["Kukri"]="Melee",
    ["Barricade"]="Misc",["Radio"]="Misc",["Sandbag"]="Misc",
}
local INV_STACK = { Ammo = true, Food = true, Medical = true, Grenades = true, Valuables = true, Misc = true }
local INV_EXCLUDE = { Lighter = true, Pathfinder = true, EstonianBorderMap = true, DAGR = true, Radio = true }
local INV_CATS = { "Weapons", "Melee", "Ammo", "Medical", "Food", "Grenades", "Armour", "Clothing",
    "Backpacks", "Attachments", "Keys", "Valuables", "Misc" }
local invShow = {}
local function setShow(list) invShow = {}; for _, c in ipairs(list) do invShow[c] = true end end
setShow(INV_CATS)

local inv = invSec:Toggle("Inventory View", false, function(v) DCUI.InvViewOn = v and not DCUI.GunGame end,
    "Shows the inventory of the player at your crosshair"):SetVisible(not DCUI.GunGame)
invSec:Dropdown("Categories", INV_CATS, INV_CATS, true, setShow, "Pick which item types are listed"):DependsOn(inv):SetVisible(not DCUI.GunGame)
if DCUI.GunGame then invSec:Label("Off in Gun Game") end

DCUI.Amounts = { ttl = 30, by = {}, swept = 0 }
function DCUI.StackAmount(item, name, now)
    local A = DCUI.Amounts
    local okA, addr = pcall(function() return item.Address end)
    local c = okA and A.by[addr]
    if c and c.name == name and now - c.at < A.ttl then return c.v end
    local okG, amt = pcall(function() return Attr(item, "Amount") end)
    local v = (okG and type(amt) == "number" and amt >= 1 and amt <= 10000) and amt or 1
    if okA then A.by[addr] = { name = name, v = v, at = now } end
    if now - A.swept > 60 then
        A.swept = now
        for k, e in pairs(A.by) do if now - e.at > A.ttl * 4 then A.by[k] = nil end end
    end
    return v
end

local IV = { rows = nil, name = nil, hy = nil, hAt = -99, recent = {} }
local function walk(folder, depth, out, budget)
    if depth > 4 or budget.left <= 0 then return 0 end
    local okK, kids = pcall(function() return folder:GetChildren() end)
    if not okK then return 0 end
    local folderAddr = select(2, pcall(function() return folder.Address end))
    local added = 0
    for _, item in ipairs(kids) do
        if budget.left <= 0 then break end
        budget.left = budget.left - 1
        local okN, name = pcall(function() return DCUI.Mem.childOf(item.Address, folderAddr) and item.Name or nil end)
        okN = okN and type(name) == "string"
        local cat = okN and (INV_CATEGORY[name] or "Misc")
        if okN and name ~= "" and not INV_EXCLUDE[name] and cat ~= "Crafting" then
            local okS, sub = pcall(function() return item:FindFirstChild("Inventory") end)
            if okS and sub then
                local at = #out + 1
                out[at] = { text = name, depth = depth, head = true }
                local got = walk(sub, depth + 1, out, budget)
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
                local r = IV.recent[t.name]
                if r and now - r.at < 3 then
                    IV.name, IV.rows = t.name, r.rows
                elseif DCUI.TargetsStale() then
                else
                    local ok, node = pcall(DCUI.PD.inventory, t.name)
                    if ok and node then
                        local rows = {}
                        walk(node, 0, rows, { left = 80, now = now })
                        IV.name, IV.rows = t.name, rows
                        IV.recent[t.name] = { rows = rows, at = now }
                        for n, e in pairs(IV.recent) do if now - e.at > 3 then IV.recent[n] = nil end end
                    end
                end
            elseif not t then
                IV.name, IV.rows = nil, nil
            end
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
        Sleep(0.05)
    end
end)

DCUI:AddHud(function()
    local vp = ctx.vp
    if DCUI.Boot or not vp or not inv.value or DCUI.GunGame then return end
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
    for i, r in ipairs(rows) do
        local ry = y + 26 + (i - 1) * rowH
        if r.head then
            Rect(x + 4 + r.depth * 14, ry - 1, w - 8 - r.depth * 14, rowH, T.Row, Z.boxC)
            Rect(x + 4 + r.depth * 14, ry - 1, 2, rowH, T.Accent, Z.boxC + 1)
        end
        Txt(r.text, x + 8 + r.depth * 14 + (r.head and 2 or 0), ry, T.Text, Z.boxT)
    end
end)

-- Server Inventory View
local svOn = invSec:Toggle("Server Inventory View", false, nil, "Lists the gear of every player on the server"):SetVisible(not DCUI.GunGame)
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
local svList = invSec:Dropdown("Server Items", {}, SV_ITEMS, true, setSv, "Pick which items the server list shows"):DependsOn(svOn):SetVisible(not DCUI.GunGame)
svList.ddMax = 20
svList.allChoices = SV_ITEMS
local function addSeen(name)
    if SV_KNOWN[name] then return end
    SV_KNOWN[name] = true
    SV_ITEMS[#SV_ITEMS + 1] = name
    seenExtra[#seenExtra + 1] = name
    pcall(writefile, seenFile, table.concat(seenExtra, "\n"))
    svList.lastQ = nil
end
local find = invSec:Textbox("Find Item", "", nil, "Type to filter the Server Items list"):DependsOn(svOn):SetVisible(not DCUI.GunGame)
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
invSec:Button("Clear Items", function()
    local out = {}
    for _, n in ipairs(svList.value) do if not listHas(svList.choices, n) then out[#out + 1] = n end end
    svList:Set(out)
end):DependsOn(svOn):SetVisible(not DCUI.GunGame)

local SV = { names = {}, idx = 0 }
local function collect(folder, depth, counts, budget)
    if depth > 4 or budget.left <= 0 then return end
    local okK, kids = pcall(function() return folder:GetChildren() end)
    if not okK then return end
    local folderAddr = select(2, pcall(function() return folder.Address end))
    for _, item in ipairs(kids) do
        if budget.left <= 0 then return end
        budget.left = budget.left - 1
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
                if #list > 0 and not DCUI.TargetsStale() then
                    SV.idx = SV.idx % #list + 1
                    local who = list[SV.idx]
                    local ok, node = pcall(DCUI.PD.inventory, who)
                    if ok and node then
                        local counts = {}
                        local now = os.clock()
                        collect(node, 0, counts, { left = 150, now = now })
                        local items = {}
                        for name, n in pairs(counts) do
                            local cat = INV_CATEGORY[name] or "Misc"
                            if cat ~= "Crafting" then
                                items[#items + 1] = { name = name, cat = cat, n = n }
                                if not INV_CATEGORY[name] then addSeen(name) end
                            end
                        end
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

---------------------------------------------------------------------------------------------
-- PLAYERS ON MAP
---------------------------------------------------------------------------------------------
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
    local dotCol = sec:Colorpicker("Dot Color", RGB(255, 70, 70), nil, "Other players' dots"):DependsOn(on):SetVisible(not DCUI.GunGame)
    local VISIBLE = DCUI.Mem.GUI_VISIBLE
    local BLACK, WHITE = Color3.new(0, 0, 0), Color3.new(1, 1, 1)
    local frame, sizeReal, nextLook = nil, nil, 0
    local me, nextRead = nil, 0
    local slotOf, nextOwn = {}, 0
    local function ownsMap()
        local inv = DCUI.PD.inventory(Svc("Players").LocalPlayer.Name)
        if not inv then return false end
        for _, it in ipairs(inv:GetChildren()) do
            local name = it.Name
            local slot = slotOf[name]
            if slot == nil then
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
            if okO then on:SetDisabled(not has, "Needs a map or a PDA in your inventory") end
        end
        if not on.value or on.disabled then return end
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
        local farOn, clock = DCUI.FarOn, os.clock()
        for name, p in pairs(DCUI.ServerPos.get()) do
            if (farOn or not p.far) and not (p.out and clock - (p.outSince or -math.huge) >= 15) then
                dot(p.x, p.z, col, names.value and name or nil, p.out and 0.4 or nil)
            end
        end
        if me then dot(me.x, me.z, WHITE, "You") end
    end)
end)() end

---------------------------------------------------------------------------------------------
-- CROSSHAIR
---------------------------------------------------------------------------------------------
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

---------------------------------------------------------------------------------------------
-- SKIN CHANGER
---------------------------------------------------------------------------------------------
if not DCUI.VisualsOff then (function()
    local sk = vis:Section("Skin Changer", "Right")
    local soon = false
    local skOn = sk:Toggle("Enabled", false, function() soon = true end, "Changes the skin of your items. Only you see it")
    local showWin = sk:Toggle("Skin Window", false, function() soon = true end, "Opens a window with your items and their skins")
    local FILE = DCUI.Folder .. "\\skins.txt"
    local choice, orig = {}, {}
    local origPart = {}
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
    local skinLists = {}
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
    local tagged, taggedCount = {}, 0
    local function listsSkin(item)
        local addr = item.Address
        if tagged[addr] then return true end
        local okA, list = pcall(function() return item:GetAttributes() end)
        if okA and type(list) == "table" then
            for _, attr in pairs(list) do
                if attr == "Skin" then
                    if taggedCount >= 300 then tagged, taggedCount = {}, 0 end
                    tagged[addr], taggedCount = true, taggedCount + 1
                    return true
                end
            end
        end
        return false
    end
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
        local ok, list = pcall(sync, true)
        if ok and list then panel.items = list end
    end
    local function pick(name, skin)
        choice[name] = skin
        save()
        if skin and not skOn.value then skOn:Set(true) end
        soon = true
    end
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
                    local okI, res = pcall(function() return remote:InvokeServer(item, "Default", true) end)
                    if okI and res then done = done + 1 else failed = failed + 1 end
                    Sleep(0.25)
                end
            end
            Sleep(1)
            soon = true
            DCUI:Notify("Skin Changer", done .. " unlocked" .. (failed > 0 and (", " .. failed .. " refused") or ""), 4)
        end)
    end
    local function button(label, x, y, w, h)
        local hv = hover(x, y, w, h)
        Box3(x, y, w, h, T.Border, hv and T.Hover or T.Row, Z.row)
        Txt(label, x + w / 2, y + floor((h - FS) / 2), T.Text, Z.txt, true)
        return hv and takeClick()
    end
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
            if not DCUI.Boot and (skOn.value or next(orig) or next(origPart) or (showWin.value and DCUI.Open)) then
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

---------------------------------------------------------------------------------------------
-- BULLET TRACERS rows
---------------------------------------------------------------------------------------------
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

---------------------------------------------------------------------------------------------
-- SUICIDE
---------------------------------------------------------------------------------------------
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

---------------------------------------------------------------------------------------------
-- SETTINGS + UTILITIES + AUTOLOAD
---------------------------------------------------------------------------------------------
;(function()
    local settings = win:AddSettingsTab()
    local util = settings:Section("Utilities", "Left")
    local antiAfk = util:Toggle("Anti AFK", true, nil, "Nudges the mouse by 1 pixel every 8 minutes so Roblox doesn't kick you for being idle")

    do
        local EVERY = 480
        local lastNudge, nextCheck, back = tick(), 0, false
        DCUI:AddHud(function(now)
            if back then back = false; pcall(mousemoverel, -1, 0) end
            if now < nextCheck then return end
            nextCheck = now + 10
            if not antiAfk.value or now - lastNudge < EVERY then return end
            local okA, active = pcall(isrbxactive)
            if okA and active and pcall(mousemoverel, 1, 0) then
                back, lastNudge = true, now
                DCUI.Log.event("anti afk nudge")
            end
        end)
    end

    local hideInfo = util:Toggle("Hide Server Info", false, nil, "Replaces the server line top right with your own text")
    local infoText = util:Textbox("Server Info Text", "DeltaCore V5 | @unlock_ai_bot", nil, "Shown in place of the server line"):DependsOn(hideInfo)

    do
        local PATH = { "ServerInfo", "Frame", "serverInfo" }
        local lenAddr, savedLen, labelAddr, pos, nextCheck = nil, nil, nil, nil, 0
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
        local function restore()
            local okL, lbl = pcall(findLabel)
            if lenAddr and savedLen and okL and lbl and lbl.Address == labelAddr then
                local ok, cur = pcall(memory_read, "int", lenAddr)
                if ok and cur == 0 then pcall(memory_write, "int", lenAddr, savedLen) end
            end
            lenAddr, savedLen, labelAddr = nil, nil, nil
            _G.__DCUI_HSI = nil
        end
        DCUI:AddHud(function(now)
            if carried then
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
            if now >= nextCheck then
                nextCheck = now + 1
                local ok, lbl = pcall(findLabel)
                local addr = ok and lbl and lbl.Address
                if addr ~= labelAddr then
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
                        pcall(memory_write, "int", lenAddr, 0)
                    end
                    _G.__DCUI_HSI = { lenAddr = lenAddr, savedLen = savedLen, labelAddr = labelAddr, job = game.JobId }
                    local okP, p = pcall(function() return lbl.AbsolutePosition end)
                    pos = okP and p or pos
                end
            end
            local vp = ctx.vp
            if lenAddr and pos and vp then
                local txt = tostring(infoText.value or "")
                if txt ~= "" then Txt(txt, floor(vp.X - 4 - TW(txt)), floor(pos.Y), T.Text, Z.box) end
            end
        end)
    end

    util:Keybind("Panic Key", "End", nil, "Unloads everything", "Toggle").onPress = function() DCUI:Destroy() end
    util:Button("Panic", function() DCUI:Destroy() end, "Unloads everything")
end)()

do
    local auto = DCUI:GetAutoLoad()
    if auto then DCUI:LoadConfig(auto) end
end

-- END OF DELTACORE V5 + RAGE TAB
print("[DeltaCore] loaded — " .. (DCUI.MenuKey or "Insert") .. " toggles the menu")
