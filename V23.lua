--[[
 ╔═══════════════════════════════════════════════════════════════════════╗
 ║  DeltaCore V6 — Project Delta                                               
 ║  Обновлено на основе дампов: ServerTemplate, InspectionBox.ItemInfo,  
 ║  VitalSigns, ProtectionSatus, LastVerifiedPos, 82 remote'ов, слоты    
 ║  Backpack1..36 / ChestRig1..12 / Pants1..6 / Shirt1..6                 
 ║  Matcha-only. Built on DCUI V5 core.                                   
 ╚═══════════════════════════════════════════════════════════════════════╝
]]

local RunService  = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local Players     = game:GetService("Players")
local RS          = game:GetService("ReplicatedStorage")
local WS          = game:GetService("Workspace")
local LP          = Players.LocalPlayer

if _G.__DCUI_CLEANUP then pcall(_G.__DCUI_CLEANUP) end

local V2, V3, RGB, HSV = Vector2.new, Vector3.new, Color3.fromRGB, Color3.fromHSV
local floor, max, min = math.floor, math.max, math.min
local function clamp(v, a, b) if v < a then return a elseif v > b then return b end return v end

local FONTS = Drawing.Fonts or {}
local FONT  = FONTS.UI or 0
local FS    = 13
local OPACITY, TEXT_OUTLINE = 1, true
local function alpha(a) return (a or 1) * OPACITY end

-- ═══════════════════════════════════════════════════════════════════════
-- Тема
-- ═══════════════════════════════════════════════════════════════════════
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

-- ═══════════════════════════════════════════════════════════════════════
-- Пул Drawing-объектов
-- ═══════════════════════════════════════════════════════════════════════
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
    P(e, "Filled", true); PV(e, "Position", x, y); PV(e, "Size", w, h)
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

-- ═══════════════════════════════════════════════════════════════════════
-- Ширина текста (оценка — Matcha.TextBounds заглушка)
-- ═══════════════════════════════════════════════════════════════════════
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

-- ═══════════════════════════════════════════════════════════════════════
-- Ввод
-- ═══════════════════════════════════════════════════════════════════════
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

-- ═══════════════════════════════════════════════════════════════════════
-- DCUI state
-- ═══════════════════════════════════════════════════════════════════════
local DCUI = {
    Title = "DeltaCore", Subtitle = "V6",
    X = 200, Y = 100, W = 480, H = 640, MinW = 420, MinH = 360,
    Open = true, MenuKey = "Insert", Folder = "DeltaCore",
    Flags = {}, Tabs = {}, Binds = {}, Notes = {}, Feeds = {}, Huds = {},
    ActiveTab = nil, overlay = nil, drag = nil, capture = nil, focus = nil,
    hovRow = nil, hovNow = nil, hovT = 0, frame = 0, dead = false,
    -- новые поля
    RemoteLog = {},          -- лог вызовов ремоутов
    WeaponCache = {},        -- кэш баллистики оружия
    ServerTemplate = nil,    -- баллистика с сервера
    Vital = {},              -- VitalSigns
    Protection = {},         -- ProtectionSatus
    Stats = {},              -- InspectionBox statы
    Enemies = {},            -- LastVerifiedPos врагов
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
local function isColor(v) local ok, r = pcall(function() return v.R end); return ok and type(r) == "number" end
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

-- ═══════════════════════════════════════════════════════════════════════
-- Row / Tab / Section (упрощено, но работоспособно)
-- ═══════════════════════════════════════════════════════════════════════
local Row = {}; Row.__index = Row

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
function Row:SetVisible(b) self.visible = b and true or false; return self end
function Row:DependsOn(parent) self.parent = parent; return self end
function Row:IsActivated() if self.kind == "Keybind" then return self.active end return self.value and true or false end
function Row:UpdateChoices(list) if type(list) == "function" then list = list() end self.choices = type(list) == "table" and list or {}; return self end
function Row:AddKeybind(key, mode, cb)
    self.bind = { key = (key and KEYS[key]) and key or "None", mode = mode or "Toggle", cb = cb }
    DCUI.Binds[#DCUI.Binds + 1] = self
    return self
end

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
    self.Title = o.title or self.Title; self.Subtitle = o.subtitle or self.Subtitle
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
    r.fmt = stepFmt(r.step); r.value = roundStep(r, default or r.min); r.default = r.value
    return r
end
function Section:Dropdown(name, default, choices, multi, cb, tip)
    local r = newRow(self, "Dropdown", name, { cb = cb, tip = tip, multi = multi and true or false })
    r:UpdateChoices(choices or {}); r.value = normalize(r, default) or {}; r.default = r.value; return r
end
function Section:Colorpicker(name, default, cb, tip)
    local r = newRow(self, "Colorpicker", name, { cb = cb, tip = tip })
    r.value = toColor(default) or T.Knob; r.h, r.s, r.v = toHSV(r.value); r.default = r.value; return r
end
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

-- ═══════════════════════════════════════════════════════════════════════
-- Публичный API DCUI
-- ═══════════════════════════════════════════════════════════════════════
function DCUI:SetValue(path, v) local r = self.Flags[path]; if r then r:Set(v) return true end return false end
function DCUI:GetValue(path) local r = self.Flags[path]; if r then return r:Get() end return nil end
function DCUI:GetRow(path) return self.Flags[path] end
function DCUI:SetAccent(c1) T.Accent = toColor(c1) or T.Accent; return self end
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
function DCUI:AddHud(fn) self.Huds[#self.Huds + 1] = fn; return fn end

-- ═══════════════════════════════════════════════════════════════════════
-- Crumb-логгер
-- ═══════════════════════════════════════════════════════════════════════
local crumbs, crumbN, crumbAt, crumbLast, crumbRep = {}, 0, 0, nil, 0
function DCUI.Crumb(s, quiet)
    if s == crumbLast then
        crumbRep = crumbRep + 1
        crumbs[(crumbN - 1) % 80 + 1] = string.format("%.2f %s x%d", os.clock(), s, crumbRep)
        if not quiet then DCUI.crumbDirty = true end
        return
    end
    crumbLast, crumbRep = s, 1
    crumbN = crumbN + 1
    crumbs[(crumbN - 1) % 80 + 1] = string.format("%.2f %s", os.clock(), s)
    if not quiet then DCUI.crumbDirty = true end
end

function DCUI.CrumbFlush(force)
    local now = os.clock()
    if not force and (now - crumbAt < 1 or (not DCUI.crumbDirty and now - crumbAt < 10)) then return end
    crumbAt, DCUI.crumbDirty = now, false
    local okD, date = pcall(os.date, "%H:%M:%S")
    local out = { string.format("%s  clock %.2f", okD and date or "?", now) }
    for i = math.max(1, crumbN - 79), crumbN do out[#out + 1] = crumbs[(i - 1) % 80 + 1] end
    pcall(makefolder, DCUI.Folder)
    pcall(writefile, DCUI.Folder .. "\\crashlog.txt", table.concat(out, "\n"))
end

-- ═══════════════════════════════════════════════════════════════════════
-- Служебные: Svc, Sleep, Loop, Attr, Http
-- ═══════════════════════════════════════════════════════════════════════
local svcSeen, svcGame = {}, nil
local function Svc(name)
    local g = game.Address
    if g ~= svcGame then svcSeen, svcGame = {}, g end
    local s = svcSeen[name]
    if not s then s = game:GetService(name); svcSeen[name] = s end
    return s
end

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
            DCUI.Crumb("loop " .. name .. " stopped" .. (ok and "" or ": " .. tostring(err)))
            task.wait(1)
        end
    end)
end

local function Attr(inst, name)
    if DCUI.serverLeft then return nil end
    local prof = DCUI.AttrProf
    if not prof then return inst:GetAttribute(name) end
    local t = os.clock()
    local v = inst:GetAttribute(name)
    local ms = (os.clock() - t) * 1000
    local p = prof[name] or { n = 0, ms = 0, worst = 0 }
    prof[name] = p
    p.n, p.ms = p.n + 1, p.ms + ms
    if ms > p.worst then p.worst = ms end
    return v
end
DCUI.Attr = Attr

function DCUI.Http(url)
    DCUI.Crumb("http " .. tostring(url):sub(1, 90))
    DCUI.CrumbFlush(true)
    local r = __MatchaHttpGet(url)
    DCUI.Crumb("http done " .. (type(r) == "string" and #r or -1))
    return r
end

-- ═══════════════════════════════════════════════════════════════════════
-- World / offsets
-- ═══════════════════════════════════════════════════════════════════════
local World = { ok = false, saved = {}, warned = false }
DCUI.World = World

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
            local n2 = tonumber(v)
            if k and n2 and n2 > 0 then parsed[ns][k] = n2 end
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

-- ═══════════════════════════════════════════════════════════════════════
-- Mem — прямая память
-- ═══════════════════════════════════════════════════════════════════════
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
    return V3(x, y, z)
end
function DCUI.Mem.partPos(part) return DCUI.Mem.partVec(part, "Position") end
function DCUI.Mem.partVel(part) return DCUI.Mem.partVec(part, "AssemblyLinearVelocity") end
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
        local a = stack[top]; stack[top] = nil; top = top - 1; count = count + 1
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
                        if ch ~= 0 then top = top + 1; stack[top] = ch end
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

-- ═══════════════════════════════════════════════════════════════════════
-- Загрузка offsets
-- ═══════════════════════════════════════════════════════════════════════
local ok, msg = wLoadOffsets()
World.ok, World.msg = ok, not ok and msg or nil
if not ok and msg:find("^offsets are for") then
    DCUI.VisualsOff = msg
    DCUI.Outdated = true
    DCUI.OutdatedMsg = { msg }
end
if DCUI.Boot and not DCUI.Boot.ready then DCUI.Boot.ready, DCUI.Boot.readyAt, DCUI.Boot.failed = true, tick(), not ok or nil end
if not ok then
    DCUI.Loop("offset retry", function()
        while not DCUI.dead do
            for _ = 1, 6000 do if DCUI.dead then return end; Sleep(0.1) end
            local ok2, msg2 = wLoadOffsets()
            if ok2 then
                if DCUI.VisualsOff then
                    DCUI.VisualsOff, DCUI.Outdated, DCUI.OutdatedMsg = nil, nil, nil
                    DCUI:Notify("Visuals", "Offsets updated, reload to enable", 6, "success")
                else
                    if World.warned then DCUI:Notify("World", "Offsets updated", 4, "success") end
                    World.ok, World.msg, World.warned = true, nil, false
                end
                return
            end
            World.msg = msg2
        end
    end, true)
end

-- ═══════════════════════════════════════════════════════════════════════
-- PD — кэш игроков
-- ═══════════════════════════════════════════════════════════════════════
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
    if r and sig and r.addr == addr and now - r.at < PD.TTL then r.at = now; return r end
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

-- ═══════════════════════════════════════════════════════════════════════
-- ServerPos — серверные позиции всех игроков (LastVerifiedPos)
-- ═══════════════════════════════════════════════════════════════════════
DCUI.ServerPos = { by = {}, wantAt = -10, nodes = {}, sig = nil, outSince = {} }
DCUI.FarOn = true
function DCUI.ServerPos.get() DCUI.ServerPos.wantAt = os.clock(); return DCUI.ServerPos.by end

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

-- ═══════════════════════════════════════════════════════════════════════
-- ★ НОВЫЙ МОДУЛЬ 1: UIReader — чтение UI значений PD
-- ═══════════════════════════════════════════════════════════════════════
local PG = LP:FindFirstChild("PlayerGui")
local MG = PG and PG:FindFirstChild("MainGui")
local MF = MG and MG:FindFirstChild("MainFrame")

local function safeText(inst, fallback)
    if not inst then return fallback end
    local ok, t = pcall(function() return inst.Text end)
    if ok and type(t) == "string" and t ~= "" and t ~= "failed to fetch text" then return t end
    return fallback
end

local function safeNum(inst)
    local t = safeText(inst, nil)
    if t then return tonumber(t:match("^(%-?[%d%.]+)")) end
    return nil
end

local function path(root, ...)
    local cur = root
    for i = 1, select("#", ...) do
        if not cur then return nil end
        cur = cur:FindFirstChild(select(i, ...))
    end
    return cur
end

-- 1. VitalSigns (Health/Hunger/Hydration/Radiation/Sanity/Speed)
function DCUI.ReadVital()
    if not MF then return {} end
    local vs = path(MF, "BackpackFrame", "CharacterFrame", "VitalSigns")
    if not vs then return {} end
    local out = {}
    for _, k in ipairs({ "Health", "Hunger", "Hydration", "Radiation", "Sanity", "Speed" }) do
        local f = vs:FindFirstChild(k)
        if f then
            local num = f:FindFirstChild("Number") or path(f, "Frame", "Number") or path(f, "Frame", "Value")
            local v = safeNum(num) or safeNum(f)
            local s = safeText(num) or safeText(f)
            if v then out[k] = v elseif s then out[k] = s end
        end
    end
    return out
end

-- 2. ProtectionSatus (6 resistов)
function DCUI.ReadProtection()
    if not MF then return {} end
    local ps = path(MF, "BackpackFrame", "CharacterFrame", "ProtectionSatus")
    if not ps then return {} end
    local out = {}
    for _, k in ipairs({ "Burn", "Electricity", "Explosion", "Melee", "Projectile", "Radiation" }) do
        local f = ps:FindFirstChild(k)
        if f then
            local num = f:FindFirstChild("Number") or path(f, "Frame", "Number")
            local v = safeNum(num) or safeNum(f)
            if v then out[k] = v end
        end
    end
    return out
end

-- 3. InspectionBox.ItemInfo — статы оружия
function DCUI.ReadWeaponStats()
    if not MF then return {} end
    local info = path(MF, "InteractionFrame", "InspectionBox", "BottomFrame", "ItemInfo")
    if not info then return {} end
    local out = {}
    for _, stat in ipairs(info:GetChildren()) do
        if stat.ClassName == "TextLabel" then
            local num = stat:FindFirstChild("Number")
                or path(stat, "Frame", "Number")
                or path(stat, "Frame", "TextLabel")
            local t = safeText(num) or safeText(stat)
            if t and t ~= stat.Name then
                local n = tonumber(t:match("^(%-?[%d%.]+)"))
                out[stat.Name] = n or t
            end
        end
    end
    return out
end

-- 4. EquippedItem / FireMode / ObjectHealth
function DCUI.ReadEquipped()
    if not MF then return {} end
    local ifr = MF:FindFirstChild("InteractionFrame")
    if not ifr then return {} end
    local out = {}
    out.name = safeText(ifr:FindFirstChild("EquipedItem"), safeText(ifr:FindFirstChild("EquippedItem")))
    out.fire_mode = safeText(ifr:FindFirstChild("FireMode"))
    local eq = ifr:FindFirstChild("EquippedItem")
    if eq then
        local frame = eq:FindFirstChild("Frame")
        if frame then
            out.item = safeText(frame:FindFirstChild("Item"))
            out.ammo = safeText(frame:FindFirstChild("Ammo"))
            out.mode = safeText(frame:FindFirstChild("Mode"))
        end
    end
    local topbar = ifr:FindFirstChild("TopBar")
    if topbar then
        local oh = topbar:FindFirstChild("ObjectHealth")
        if oh then
            out.object_health = safeText(oh:FindFirstChild("TextLabel"))
        end
        local gungame = topbar:FindFirstChild("GunGameProgress")
        if gungame then
            local t = gungame:FindFirstChild("Template")
            if t then out.gungame_kills = safeNum(t:FindFirstChild("Kills")) end
        end
        local exit = topbar:FindFirstChild("Exit")
        if exit then
            out.exit_text = safeText(exit:FindFirstChild("ExitTextMain"))
        end
    end
    return out
end

-- 5. Обновление кэшей (Loop)
DCUI.Loop("ui reader", function()
    while not DCUI.dead do
        if not DCUI.Boot then
            pcall(function() DCUI.Vital = DCUI.ReadVital() end)
            pcall(function() DCUI.Protection = DCUI.ReadProtection() end)
            pcall(function() DCUI.Stats = DCUI.ReadWeaponStats() end)
            pcall(function() DCUI.Equipped = DCUI.ReadEquipped() end)
        end
        Sleep(0.5)
    end
end)

-- ═══════════════════════════════════════════════════════════════════════
-- ★ НОВЫЙ МОДУЛЬ 2: ServerTemplate — реальная баллистика
-- ═══════════════════════════════════════════════════════════════════════
DCUI.Loop("server template", function()
    while not DCUI.dead do
        if not DCUI.Boot then
            local servers = RS:FindFirstChild("Servers")
            if servers then
                local st = servers:FindFirstChild("ServerTemplate")
                if st then
                    local data = {}
                    for _, k in ipairs({
                        "MuzzleVelocity", "Damage", "ArmorPen", "Drag",
                        "ProjectileDrop", "ProjectileWidth", "RecoilStrength",
                        "Tracer", "CallSign"
                    }) do
                        local v = Attr(st, k)
                        if v ~= nil then data[k] = v end
                    end
                    DCUI.ServerTemplate = data
                end
            end
        end
        Sleep(5)
    end
end)

-- ═══════════════════════════════════════════════════════════════════════
-- ★ НОВЫЙ МОДУЛЬ 3: RemoteProxy — вызов 82 PD-ремоутов
-- ═══════════════════════════════════════════════════════════════════════
DCUI.RemoteProxy = {}
local REMOTES_ROOT = RS:FindFirstChild("Remotes")

local function getRemote(name)
    if not REMOTES_ROOT then return nil end
    return REMOTES_ROOT:FindFirstChild(name)
end

function DCUI.RemoteProxy.fire(name, ...)
    local r = getRemote(name)
    if not r then return false, "no remote: " .. name end
    if not r:IsA("RemoteEvent") then return false, "not an event: " .. name end
    local args = table.pack(...)
    local ok, err = pcall(function()
        r:FireServer(table.unpack(args, 1, args.n))
    end)
    DCUI.Crumb("remote fire " .. name .. (ok and "" or (": " .. tostring(err))))
    return ok, err
end

function DCUI.RemoteProxy.invoke(name, ...)
    local r = getRemote(name)
    if not r then return false, "no remote: " .. name end
    if not r:IsA("RemoteFunction") then return false, "not a function: " .. name end
    local args = table.pack(...)
    local ok, res = pcall(function()
        return r:InvokeServer(table.unpack(args, 1, args.n))
    end)
    DCUI.Crumb("remote invoke " .. name .. (ok and "" or (": " .. tostring(res))))
    if ok then return true, res end
    return false, res
end

-- удобные обёртки
DCUI.RemoteProxy.changeSkin = function(item, skin, allParts)
    return DCUI.RemoteProxy.invoke("ChangeSkin", item, skin or "Default", allParts == true)
end
DCUI.RemoteProxy.repair = function(item)
    return DCUI.RemoteProxy.invoke("Repair", item)
end
DCUI.RemoteProxy.radio = function(trackId)
    return DCUI.RemoteProxy.invoke("Radio", trackId)
end
DCUI.RemoteProxy.exit = function()
    return DCUI.RemoteProxy.fire("Exit")
end
DCUI.RemoteProxy.consume = function(item)
    return DCUI.RemoteProxy.fire("Consume", item)
end
DCUI.RemoteProxy.dropItem = function(item, amount)
    return DCUI.RemoteProxy.fire("DropItem", item, amount)
end
DCUI.RemoteProxy.trade = function(targetPlayer, ...)
    return DCUI.RemoteProxy.invoke("Trade", targetPlayer, ...)
end
DCUI.RemoteProxy.clanManage = function(action, ...)
    return DCUI.RemoteProxy.invoke("ClanManage", action, ...)
end
DCUI.RemoteProxy.teleport = function(serverData)
    return DCUI.RemoteProxy.invoke("Teleport", {
        ServerName = serverData.ServerName or "",
        MapId = serverData.MapId,
        PlaceId = serverData.PlaceId,
        JobId = serverData.JobId,
    })
end
DCUI.RemoteProxy.fireProjectile = function(...)
    return DCUI.RemoteProxy.invoke("FireProjectile", ...)
end
DCUI.RemoteProxy.spawnCharacter = function(...)
    return DCUI.RemoteProxy.invoke("SpawnCharacter", ...)
end
DCUI.RemoteProxy.loot = function(container)
    return DCUI.RemoteProxy.invoke("Loot", container)
end
DCUI.RemoteProxy.take = function(item, ...)
    return DCUI.RemoteProxy.fire("Take", item, ...)
end
DCUI.RemoteProxy.equip = function(item)
    return DCUI.RemoteProxy.fire("Equip", item)
end

-- ═══════════════════════════════════════════════════════════════════════
-- ★ НОВЫЙ МОДУЛЬ 4: InspectionStats — статы оружия по имени (кэш)
-- ═══════════════════════════════════════════════════════════════════════
DCUI.WeaponCache = {}

function DCUI.GetWeaponStats(weaponName)
    if not weaponName then return nil end
    local cached = DCUI.WeaponCache[weaponName]
    if cached and os.clock() - cached.at < 30 then return cached.data end
    -- читаем текущие статы из InspectionBox (если это то оружие)
    local cur = DCUI.Equipped and DCUI.Equipped.name
    if cur == weaponName and DCUI.Stats then
        DCUI.WeaponCache[weaponName] = { data = DCUI.Stats, at = os.clock() }
        return DCUI.Stats
    end
    return cached and cached.data or nil
end

-- ═══════════════════════════════════════════════════════════════════════
-- ★ НОВЫЙ МОДУЛЬ 5: EnemiesTracker — GodMode/Invisible/Premium/LastVerifiedPos
-- ═══════════════════════════════════════════════════════════════════════
DCUI.Enemies = {}

DCUI.Loop("enemies tracker", function()
    while not DCUI.dead do
        if not DCUI.Boot then
            local playersFolder = DCUI.PD.folder and Svc("ReplicatedStorage"):FindFirstChild("Players")
            if playersFolder then
                local me = LP.Name
                local out = {}
                for _, folder in ipairs(playersFolder:GetChildren()) do
                    local name = folder.Name
                    if name ~= me then
                        local st = folder:FindFirstChild("Status")
                        local gv = st and st:FindFirstChild("GameplayVariables")
                        local uac = st and st:FindFirstChild("UAC")
                        if gv and uac then
                            local e = {
                                name = name,
                                god = Attr(gv, "GodMode") == true,
                                invisible = Attr(gv, "Invisible") == true,
                                premium = tonumber(Attr(gv, "PremiumLevel")) or 0,
                                spawned = Attr(gv, "Spawned"),
                                dead = Attr(gv, "DeadState"),
                                leaning = Attr(gv, "Leaning"),
                                crouch = Attr(gv, "Crouching") or Attr(gv, "Crouch"),
                            }
                            local pos = Attr(uac, "LastVerifiedPos")
                            if type(pos) == "table" and type(pos.x) == "number" then
                                e.pos = { x = pos.x, y = pos.y, z = pos.z }
                            end
                            out[name] = e
                        end
                    end
                end
                DCUI.Enemies = out
            end
        end
        Sleep(2)
    end
end)

-- ═══════════════════════════════════════════════════════════════════════
-- Config save/load (упрощено)
-- ═══════════════════════════════════════════════════════════════════════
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
    if name == "" then self:Notify("Config", "Enter a config name", 3, "warning") return false end
    local okE, json = pcall(function() return HttpService:JSONEncode(self:PackConfig()) end)
    if not okE then self:Notify("Config", "Encode failed", 4, "error") return false end
    pcall(makefolder, self.Folder)
    local okW, err = pcall(writefile, cfgPath(name), json)
    if not okW then self:Notify("Config", "Write failed: " .. tostring(err), 4, "error") return false end
    self:Notify("Config", "Saved " .. name, 3, "success")
    return true
end

function DCUI:LoadConfig(name)
    name = cleanName(name)
    local okR, raw = pcall(readfile, cfgPath(name))
    if not okR or type(raw) ~= "string" then self:Notify("Config", "Not found", 3, "error") return false end
    local okD, data = pcall(function() return HttpService:JSONDecode(raw) end)
    if not okD or type(data) ~= "table" then self:Notify("Config", "Corrupt", 3, "error") return false end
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
    if type(data.settings) == "table" and data.settings.menuKey and KEYS[data.settings.menuKey] then
        self.MenuKey = data.settings.menuKey
    end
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

-- ═══════════════════════════════════════════════════════════════════════
-- Рендер (минимальный, полный — в части 2)
-- ═══════════════════════════════════════════════════════════════════════
local ctx = { job = nil, mouse = nil, cam = nil, vp = nil, nextCheck = 0 }
DCUI.HudPos = {}
local function hudFile() return DCUI.Folder .. "\\hudpos.txt" end
pcall(makefolder, DCUI.Folder)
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

function DCUI.HudPlace(id, x, y, w, h)
    local p = DCUI.HudPos[id]
    local vp = ctx.vp
    if p then
        x, y = p.x, p.y
        if vp then x, y = clamp(x, 0, max(0, vp.X - w)), clamp(y, 0, max(0, vp.Y - h)) end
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

-- HUD-цикл (базовая версия, полный UI — в части 2)
local conn
conn = RunService.RenderStepped:Connect(function()
    if DCUI.dead then
        pcall(function() conn:Disconnect() end)
        return
    end
    local now = tick()
    beginFrame()
    local active = refreshContext(now) and isrbxactive()
    In.active = active
    if active and ctx.mouse then In.x, In.y = ctx.mouse.X, ctx.mouse.Y end
    local d = active and ismouse1pressed() or false
    In.click = d and not In.down; In.down = d
    local rd = active and ismouse2pressed() or false
    In.rclick = rd and not In.rdown; In.rdown = rd
    In.used, In.rused, In.ovClick, In.block = false, false, false, false

    ctx.vp = nil
    if ctx.cam then
        local ok, vp = pcall(function() return ctx.cam.ViewportSize end)
        if ok then ctx.vp = vp end
    end

    for _, fn in ipairs(DCUI.Huds) do
        pcall(fn, now)
    end
    endFrame()
    keyLast, keyNow = keyNow, keyLast
    for k in pairs(keyNow) do keyNow[k] = nil end
end)

-- Cleanup
function DCUI:Destroy()
    if self.dead then return end
    self.dead = true
    pcall(function() conn:Disconnect() end)
    for _, list in pairs(Pool) do
        for _, e in ipairs(list) do pcall(function() e.d:Remove() end) end
    end
    if _G.DCUI == self then _G.DCUI = nil end
end
_G.__DCUI_CLEANUP = function() DCUI:Destroy() end

print("[DeltaCore V6] core loaded. offsets=" .. tostring(World.ok) .. "  remotes=" .. (REMOTES_ROOT and #REMOTES_ROOT:GetChildren() or 0))

-- ═══════════════════════════════════════════════════════════════════════
-- Часть 2/4 — Полный рендер DCUI
-- ═══════════════════════════════════════════════════════════════════════

-- ═══════════════════════════════════════════════════════════════════════
-- Feeds (toast-уведомления в правом верхнем углу)
-- ═══════════════════════════════════════════════════════════════════════
local Feed = {}; Feed.__index = Feed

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

function Feed:Push(text, color)
    table.insert(self.items, 1, { text = tostring(text), c = color, t = tick() })
    while #self.items > self.max do table.remove(self.items) end
    return self
end
function Feed:Clear() self.items = {}; return self end
function Feed:SetMax(n)
    self.max = max(1, floor(tonumber(n) or self.max))
    while #self.items > self.max do table.remove(self.items) end
    return self
end
function Feed:SetDuration(s) self.dur = max(0.5, tonumber(s) or self.dur); return self end
function Feed:SetVisible(b) self.visible = b and true or false; return self end

-- ═══════════════════════════════════════════════════════════════════════
-- Отрисовка виджетов (Draw.*)
-- ═══════════════════════════════════════════════════════════════════════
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
    local s = r.name
    local c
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

-- ═══════════════════════════════════════════════════════════════════════
-- Layout (группы, колонки, окно)
-- ═══════════════════════════════════════════════════════════════════════
local function rowShown(r)
    if not r.visible then return false end
    local p = r.parent
    if p and (not p.value or not rowShown(p)) then return false end
    return true
end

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
    end1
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

-- ═══════════════════════════════════════════════════════════════════════
-- Overlays (dropdown / color / mode)
-- ═══════════════════════════════════════════════════════════════════════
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
        if hv and In.ovClick then
            In.ovClick = false
            r:Set(c)
        end
    end
end

-- ═══════════════════════════════════════════════════════════════════════
-- Хуки для хуков (цвет темы)
-- ═══════════════════════════════════════════════════════════════════════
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
local themeRows = {}

function DCUI:ApplyTheme(name)
    local p = PRESETS[name]
    if not p then return false end
    for k, v in pairs(DEFAULT_T) do T[k] = v end
    for k, v in pairs(p) do T[k] = v end
    for key, row in pairs(themeRows) do row:Set(T[key], true) end
    return true
end
function DCUI:SetColor(key, c) c = toColor(c); if c and T[key] ~= nil then T[key] = c end end
local FONT_IDS = { UI = 0, System = 1, SystemBold = 2, Minecraft = 4, Monospace = 5, Pixel = 7, Fortnite = 8 }
function DCUI:SetFont(name)
    local id = FONTS[name] or FONT_IDS[name]
    if id then setFontRaw(id, nil) end
end
function DCUI:SetFontSize(n) setFontRaw(nil, clamp(floor(tonumber(n) or 13), 10, 13)) end
function DCUI:SetOpacity(a) OPACITY = clamp(tonumber(a) or 1, 0.2, 1) end
function DCUI:SetTextOutline(b) TEXT_OUTLINE = b and true or false end

-- ═══════════════════════════════════════════════════════════════════════
-- ★ ЧАСТЬ 2 — основное окно
-- ═══════════════════════════════════════════════════════════════════════
local win = DCUI:CreateWindow({ title = "DeltaCore", subtitle = "V6" })
DCUI:SetOpen(false)
DCUI.Boot = { t0 = tick(), ready = false }

function DCUI.BootStage(b, now)
    local e = now - b.t0
    if e < 0.45 then return "Loading...", 0.2 * e / 0.45 end
    if DCUI.Outdated then return DCUI.OutdatedMsg[1], 0.4 end
    local starts = { 0.45, 1.05 }
    starts[3] = b.ready and max(1.8, b.readyAt - b.t0) or math.huge
    starts[4] = max(starts[3] + 0.75, b.featuresAt and (b.featuresAt - b.t0) or math.huge)
    local names = { "Checking Roblox Version...", "Fetching offsets...", "Loading features...",
        b.failed and "Ready (World overrides unavailable)" or "Ready" }
    local k = 1
    while starts[k + 1] and e >= starts[k + 1] do k = k + 1 end
    return names[k], 0.2 * k + 0.2 * min(1, (e - starts[k]) / 0.3), starts[4] + 0.75
end

function DCUI.BootDraw(now)
    local vp = ctx.vp
    if not vp then return end
    Rect(0, 0, vp.X, vp.Y, T.Outer, Z.ov, 0.92)
    local name, prog = DCUI.BootStage(DCUI.Boot, now)
    Txt("DeltaCore", floor(vp.X / 2), floor(vp.Y / 2), T.Text, Z.ovT, true)
    local bw, bh = 320, 4
    local bx, by = floor(vp.X / 2 - bw / 2), floor(vp.Y / 2) + 30
    Box3(bx, by, bw, bh, T.Border, T.Row, Z.ovT)
    Rect(bx + 1, by + 1, floor((bw - 2) * (prog or 0)), bh - 2, T.Accent, Z.ovT + 1)
    Txt(name, floor(vp.X / 2), by + 12, T.Sub, Z.ovT + 1, true)
end

-- ═══════════════════════════════════════════════════════════════════════
-- ★ Settings tab
-- ═══════════════════════════════════════════════════════════════════════
function Win:AddSettingsTab()
    local tab = self:Tab("Settings")

    local ui = tab:Section("Interface", "Left")
    ui:Keybind("Menu Key", DCUI.MenuKey, function(k) if k ~= "None" then DCUI.MenuKey = k end end,
        "Opens and closes this menu", "Toggle")
    ui:Toggle("Server Browser", true, function(v) DCUI.ServerBrowserOn = v end, "Shows the server list next to the menu")
    ui:Toggle("Server Browser (Hybrid)", false, function(v) DCUI.HybridRequired = v end, "Server Browser needs hybrid mode")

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
    if okP and not DCUI.InLobby then
        pcall(function() writefile("DeltaCore/lastserver.txt", game.JobId) end)
    end

    ui:Button("Reset HUD Positions", function() DCUI.HudPos = {}; DCUI.SaveHudPos() end, "Puts every moved HUD panel back where it started")
    ui:Button("Unload UI", function() DCUI:Destroy() end, "Removes every drawing and stops the render loop")

    -- ═══════════════════════════════════════════════════════════════════
    -- Server Browser (встроенный)
    -- ═══════════════════════════════════════════════════════════════════
    ;(function()
        local SB = { list = {}, at = -99, busy = false, page = 0, sel = nil, map = 1, high = true, status = nil, job = nil }
        local MAPS = { "All", "Estonian Border", "City-13", "Metro Tunnels PVE", "Metro Tunnels PVP", "Gun Game" }
        local ROWS = 14
        local C_PREMIUM, C_VETERAN = RGB(255, 200, 60), RGB(190, 130, 255)

        local function safeAttr(k, name)
            local ok, v = pcall(function() return k:GetAttribute(name) end)
            return ok and v or nil
        end

        local fixed = {}
        local function readFixed(k, mine)
            local job = safeAttr(k, "JobId")
            if type(job) ~= "string" or job == "" then return false end
            local mm = safeAttr(k, "MatchmakingType")
            if not (mm == mine or (mine == 1 and mm == nil)) then return false end
            local title = safeAttr(k, "ServerName")
            local f = {
                title = (type(title) == "string" and title ~= job) and title or nil,
                job = job, place = safeAttr(k, "PlaceId"), mapId = safeAttr(k, "MapId"),
                map = safeAttr(k, "MapName") or "?",
            }
            task.wait()
            f.premium = safeAttr(k, "Premium") == true
            f.veteran = safeAttr(k, "Veteran") == true
            f.max = tonumber(safeAttr(k, "MaxPlayers")) or 0
            f.region = safeAttr(k, "ServerLocation") or "?"
            return f
        end

        local function refresh()
            if SB.busy then return end
            SB.busy = true
            task.spawn(function()
                local list, seen = {}, {}
                pcall(function()
                    local RSs = Svc("ReplicatedStorage")
                    SB.job = game.JobId
                    local mine = safeAttr(RSs.ServerStatus, "MatchmakingType")
                    for _, k in ipairs(RSs.Servers:GetChildren()) do
                        local okE, e = pcall(function()
                            local name = k.Name
                            seen[name] = true
                            local f = fixed[name]
                            if f == nil then f = readFixed(k, mine); fixed[name] = f end
                            if not f then return nil end
                            if safeAttr(k, "NotDisplay") or safeAttr(k, "Rebooting") then return nil end
                            return setmetatable({
                                name = name,
                                players = tonumber(safeAttr(k, "PlayerCount")) or 0,
                                up = safeAttr(k, "UpTime") or "?",
                            }, { __index = f })
                        end)
                        if okE and e then list[#list + 1] = e end
                        task.wait()
                    end
                end)
                for name in pairs(fixed) do if not seen[name] then fixed[name] = nil end end
                SB.list, SB.at, SB.busy = list, os.clock(), false
                DCUI.Crumb("server list " .. #list)
            end)
        end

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

            local pages = max(1, math.ceil(#list / ROWS))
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
            if button("-", x + 8, by, 24, 20) then SB.page = max(0, SB.page - 1) end
            Txt((SB.page + 1) .. "/" .. pages, x + 52, by + 3, T.Sub, Z.txt, true)
            if button("+", x + 72, by, 24, 20) then SB.page = min(pages - 1, SB.page + 1) end
            local e = SB.sel
            if not DCUI.HybridOn() then
                Txt(fit("Turn on Matcha's Hybrid Mode to join", W - 112), x + 104, by + 3, T.Dim, Z.txt)
            elseif e and e.job ~= SB.job then
                if button("Join " .. fit(e.title or e.map, 120) .. " (" .. e.players .. "/" .. e.max .. ")", x + 104, by, W - 112, 20) then join(e) end
            else
                Txt(e and "You're in this server" or "Pick a server", x + 104, by + 3, T.Dim, Z.txt)
            end
            if SB.status then Txt(fit(SB.status, W - 160), x + 8, by + 26, T.Sub, Z.txt) end
            local lx = x + W - 8 - TW("P Premium   V Veteran")
            Txt("P", lx, by + 26, C_PREMIUM, Z.txt)
            Txt("Premium", lx + TW("P "), by + 26, T.Dim, Z.txt)
            Txt("V", lx + TW("P Premium   "), by + 26, C_VETERAN, Z.txt)
            Txt("Veteran", lx + TW("P Premium   V "), by + 26, T.Dim, Z.txt)
        end)
    end)()

    -- ═══════════════════════════════════════════════════════════════════
    -- Theme
    -- ═══════════════════════════════════════════════════════════════════
    local theme, colors = tab:MultiSection({ "Theme", "Colors" }, "Right")
    local preset = theme:Dropdown("Preset", { "Sierra" }, PRESET_ORDER, false, function(v)
        if v[1] then DCUI:ApplyTheme(v[1]) end
    end, "Overwrites every colour below")
    preset.loadFirst = true
    theme:Dropdown("Font", { "UI" }, { "UI", "ProximaSoftBold", "SystemBold", "Monospace", "Pixel", "Minecraft", "Fortnite" }, false, function(v)
        if v[1] then DCUI:SetFont(v[1]) end
    end)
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

    -- ═══════════════════════════════════════════════════════════════════
    -- Config
    -- ═══════════════════════════════════════════════════════════════════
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
    cfg:Button("Delete", function()
        local ok = pcall(function() delfile(DCUI.Folder .. "\\" .. nameBox.value .. ".json") end)
        refresh()
    end)
    cfg:Button("Refresh List", refresh)
    cfg:Divider("auto load")
    cfg:Button("Set Auto Load", function()
        pcall(makefolder, DCUI.Folder)
        pcall(writefile, DCUI.Folder .. "\\_autoload.txt", nameBox.value)
        DCUI:Notify("Config", "Auto load: " .. nameBox.value, 3, "success")
    end, "Loads this config on inject")
    cfg:Button("Clear Auto Load", function()
        pcall(writefile, DCUI.Folder .. "\\_autoload.txt", "")
        DCUI:Notify("Config", "Auto load cleared", 3, "success")
    end)
    cfg:Label(function()
    return "current: " .. (DCUI:GetAutoLoad() or "none")
end)

    return tab
end

function DCUI:GetAutoLoad()
    if self.autoName == nil then
        local ok, s = pcall(readfile, self.Folder .. "\\_autoload.txt")
        self.autoName = (ok and type(s) == "string" and s ~= "") and s or false
    end
    return self.autoName or nil
end

-- ═══════════════════════════════════════════════════════════════════════
-- ★ Рендер HUD: Boot + открытие окна
-- ═══════════════════════════════════════════════════════════════════════
-- Переподключаем рендер-цикл с полным DCUI
conn = RunService.RenderStepped:Connect(function()
    if DCUI.dead then
        pcall(function() conn:Disconnect() end)
        return
    end
    local now = tick()
    beginFrame()

    -- ввод
    local active = refreshContext(now) and isrbxactive()
    In.active = active
    if active and ctx.mouse then In.x, In.y = ctx.mouse.X, ctx.mouse.Y end
    local d = active and ismouse1pressed() or false
    In.click = d and not In.down; In.down = d
    local rd = active and ismouse2pressed() or false
    In.rclick = rd and not In.rdown; In.rdown = rd
    In.used, In.rused, In.ovClick, In.block = false, false, false, false

    ctx.vp = nil
    if ctx.cam then
        local ok, vp = pcall(function() return ctx.cam.ViewportSize end)
        if ok then ctx.vp = vp end
    end

    -- boot screen
    local b = DCUI.Boot
    if b and DCUI.Outdated then
        if DCUI.BootDraw then pcall(DCUI.BootDraw, now) end
        endFrame()
        keyLast, keyNow = keyNow, keyLast
        for k in pairs(keyNow) do keyNow[k] = nil end
        return
    end
    if b then
        if not b.ready and now - b.t0 >= 15 then b.ready, b.readyAt, b.failed = true, now, true end
        local _, _, finish = DCUI.BootStage(b, now)
        if not (finish and now - b.t0 >= finish) then
            if DCUI.BootDraw then pcall(DCUI.BootDraw, now) end
            endFrame()
            keyLast, keyNow = keyNow, keyLast
            for k in pairs(keyNow) do keyNow[k] = nil end
            return
        end
        DCUI.Boot, DCUI.BootDraw = nil, nil
        DCUI:SetOpen(true)
        DCUI:Notify("DeltaCore", "UI loaded | " .. DCUI.MenuKey .. " toggles", 4, "success")
    end

    -- key handling
    if DCUI.capture then
        local cap = DCUI.capture
        for _, k in ipairs(KEYLIST) do
            if kpress(k.vk) then
                if k.name == "Escape" or k.name == "Backspace" then setBind(cap, "None") else setBind(cap, k.name) end
                DCUI.capture = nil
                break
            end
        end
    elseif DCUI.focus then
        local f = DCUI.focus
        local shift = kdown(0x10)
        for _, k in ipairs(TYPEKEYS) do
            if kpress(k[1]) and #f.buf < 40 then f.buf = f.buf .. (shift and k[3] or k[2]) end
        end
        if kpress(0x0D) then
            local bb = f.buf; DCUI.focus = nil; f:Set(bb or f.value)
        elseif kpress(0x1B) then
            DCUI.focus = nil
        end
    else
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
            end
        end
    end

    -- drag
    local dr = DCUI.drag
    if dr then
        if not In.down then
            DCUI.drag = nil
            if dr.kind == "sv" or dr.kind == "hue" then fire(dr.row) end
            if dr.kind == "hud" then DCUI.SaveHudPos() end
        else
            In.used, In.block = true, true
            if dr.kind == "move" then DCUI.X, DCUI.Y = In.x - dr.ox, In.y - dr.oy
            elseif dr.kind == "resize" then
                DCUI.W = max(DCUI.MinW, In.x + dr.ox - DCUI.X)
                DCUI.H = max(DCUI.MinH, In.y + dr.oy - DCUI.Y)
            elseif dr.kind == "slider" then
                local r = dr.row
                if r.tw and r.tw > 0 then
                    local v = roundStep(r, r.min + clamp((In.x - r.tx) / r.tw, 0, 1) * (r.max - r.min))
                    if v ~= r.value then r:Set(v) end
                end
            elseif dr.kind == "scroll" then
                dr.tab.scroll[dr.col] = clamp((In.y - dr.oy - dr.top) / max(1, dr.viewH - dr.th), 0, 1) * dr.max
            elseif dr.kind == "hud" then
                DCUI.HudPos[dr.id] = { x = In.x - dr.ox, y = In.y - dr.oy }
            elseif dr.kind == "ddscroll" then
                dr.o.off = floor(clamp((In.y - dr.ty - dr.thh / 2) / max(1, dr.th - dr.thh), 0, 1) * dr.max + 0.5)
            elseif dr.kind == "sv" or dr.kind == "hue" then
                local r = dr.row
                if dr.kind == "sv" then
                    r.s = clamp((In.x - dr.x) / dr.w, 0, 1)
                    r.v = 1 - clamp((In.y - dr.y) / dr.h, 0, 1)
                else
                    r.h = clamp((In.y - dr.y) / dr.h, 0, 0.999)
                end
                r.value = HSV(r.h, r.s, r.v)
                local nt = tick()
                if nt - (r.lastFire or 0) > 0.05 then r.lastFire = nt; fire(r) end
            end
        end
    end

    -- overlay pre
    local o = DCUI.overlay
    if o then
        if o.row.drawn and o.row.drawn < DCUI.frame - 1 then DCUI.overlay = nil
        else
            local ox, oy, ow, oh = overlayRect(o)
            if ox then
                if rawHover(ox, oy, ow, oh) then
                    In.block = true
                    if In.click and not In.used then In.used = true; In.ovClick = true end
                elseif In.click and not In.used then
                    In.used = true
                    DCUI.overlay = nil
                end
            end
        end
    end

    DCUI.frame = DCUI.frame + 1

    -- draw window
    DCUI.hovNow = nil
    if DCUI.Open then
        drawWindow()
        local ov = DCUI.overlay
        if ov then
            if ov.kind == "dropdown" then drawDropdown(ov)
            elseif ov.kind == "mode" then drawMode(ov)
            else drawColor(ov) end
        end
    end

    -- hud'ы
    for _, fn in ipairs(DCUI.Huds) do
        local ok, err = pcall(fn, now)
        if not ok then warn("[DCUI] hud error: " .. tostring(err)) end
    end

    endFrame()
    keyLast, keyNow = keyNow, keyLast
    for k in pairs(keyNow) do keyNow[k] = nil end
end)

print("[DeltaCore V6] render + settings + server browser loaded")

-- ═══════════════════════════════════════════════════════════════════════
-- Часть 3/4 — Aimbot (новая баллистика) + Weapon Mods + Target HUD +
--             Adaptive + Tracers + ShotTracers
-- ═══════════════════════════════════════════════════════════════════════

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

-- ═══════════════════════════════════════════════════════════════════════
-- Target HUD (объявление состояния, заполнение ниже)
-- ═══════════════════════════════════════════════════════════════════════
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
    local PlayersS = Svc("Players")
    local myId = PlayersS.LocalPlayer.UserId
    local missing = {}
    for _, plr in ipairs(PlayersS:GetPlayers()) do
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

-- ═══════════════════════════════════════════════════════════════════════
-- Target HUD — scan + info
-- ═══════════════════════════════════════════════════════════════════════
local thParts = {}

DCUI.Loop("target scan", function()
    while not DCUI.dead do
        local list = {}
        if not DCUI.Boot and (TargetHud.on or DCUI.HitLogOn or DCUI.InvViewOn or DCUI.AimWanted or DCUI.TracersOn) and ctx.cam then
            local plist, sig = DCUI.PlayerList()
            local ok = sig ~= false
            local changed = sig ~= TargetHud.scanSig
            if changed then DCUI.Crumb("th scan " .. #plist .. " players") end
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
                            c = { addr = addr, at = now, entry = (head and hrp and hum) and {
                                name = plr.Name, uid = uid, head = head, root = hrp, hum = hum,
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

function DCUI.TracerPoint(t, now)
    local p = t.hpos
    if not t.hvel then return p end
    local age = min(now - t.hposAt, 0.1)
    p = p + t.hvel * age
    if t.hslip and age < 0.05 then p = p + t.hslip * (1 - age / 0.05) end
    return p
end

local TH_SLOW, TH_KD, TH_TOOL = 600, 60, 1
local function thStatus(name) local r = DCUI.PD.get(name); return r and r.status end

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
            info.reports = tostring(Attr(status.UAC.Reports, "1") or 0)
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

-- ═══════════════════════════════════════════════════════════════════════
-- Tracers + Target HUD render
-- ═══════════════════════════════════════════════════════════════════════
DCUI:AddHud(function(now)
    local th = TargetHud
    local cam, vp = ctx.cam, ctx.vp
    if not (th.on or DCUI.HitLogOn or DCUI.InvViewOn or DCUI.AimWanted or DCUI.TracersOn) or not cam or not vp then return end
    if DCUI.TargetsStale() then return end
    local cx, cy = vp.X / 2, vp.Y / 2

    -- GetPlayerByFOV via am fov slider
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

    -- ghost players (out of render)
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
                    far[#far + 1] = { name = name, uid = sp.uid, wp = V3(sp.x, sp.y, sp.z) }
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

    -- Tracers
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
        if av and av.state == "ok" then Img(av.data, ax, ay, avS, avS, z + 4) else Rect(ax, ay, avS, avS, T.Row, z + 4) end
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

-- Target HUD section
local thSec = aim:Section("Target HUD", "Right")
local thOn = thSec:Toggle("Enabled", false, function(v)
    TargetHud.on = v
    if not v then TargetHud.cur = nil end
end, "Stat card for the player at your crosshair, above the hotbar")
thSec:Dropdown("Show", TH_FIELDS, TH_FIELDS, true, thSetShow, "Pick what the card shows"):DependsOn(thOn)

-- ═══════════════════════════════════════════════════════════════════════
-- Adaptive H/B
-- ═══════════════════════════════════════════════════════════════════════
local adapt = aim:Section("Adaptive H/B", "Right")
adapt:Label("For Aim Mode: Adaptive")
A.hsLimit = adapt:Slider("Headshot Limit", 3, 1, 1, 10, nil, nil, "Headshots in a row before it aims at the body")
A.bodyRec = adapt:Slider("Body Recover", 2.5, 0.5, 0, 10, "s", nil, "How long it aims at the body before going back to the head")

-- ═══════════════════════════════════════════════════════════════════════
-- Aimbot core (с новой баллистикой)
-- ═══════════════════════════════════════════════════════════════════════
;(function()
    local sqrt, abs = math.sqrt, math.abs
    local S = { lock = nil, acqAt = 0, last = 0, npcs = {}, live = {}, liveOf = nil,
        speed = nil, speedAt = 0, hsRun = 0, bodyUntil = 0, hsBase = nil, hsAt = 0, deadNpc = {} }
    DCUI.Aim = S

    -- новая баллистика: значения из ServerTemplate (если доступны)
    local BULLET_G_DEFAULT = 70  -- fallback
    local TARGET_G = 196.2
    local MAX_V = 120

    local function getBulletG()
        if DCUI.ServerTemplate and type(DCUI.ServerTemplate.ProjectileDrop) == "number" then
            return DCUI.ServerTemplate.ProjectileDrop
        end
        return BULLET_G_DEFAULT
    end

    local function has(dd, name)
        local v = dd.value and dd.value[1]
        return v == name or v == "Both"
    end

    local function heldItem()
        local me = Svc("Players").LocalPlayer.Name
        return Svc("ReplicatedStorage").Players[me].Status.GameplayVariables.EquippedTool.Value
    end

    local function readSpeed(item)
        local RSs = Svc("ReplicatedStorage")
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
            local rw = RSs.RangedWeapons:FindFirstChild(item.Name)
            ammo = rw and Attr(rw, "DefaultAmmo")
        end
        local node = ammo and RSs.AmmoTypes:FindFirstChild(ammo)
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
        local bg = getBulletG()
        for _ = 1, 8 do
            local ty = py + vy * t
            if fall > 0 then ty = math.max(ty - 0.5 * TARGET_G * t * t * fall, py - 30) end
            ax, az = px + vx * t, pz + vz * t
            ay = ty + 0.5 * bg * t * math.max(t - step, 0)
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

    -- MAIN AIM LOOP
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
                    local okS, sp = pcall(readSpeed, item)
                    S.speed = okS and sp or nil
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
                        elseif mm < 0.05 then stopping = true end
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
        local cx2, cy2, cz2 = ox + look.X * dist, oy + look.Y * dist, oz + look.Z * dist
        local tx, ty, tz = cx2 + (ax - cx2) * alpha, cy2 + (ay - cy2) * alpha, cz2 + (az - cz2) * alpha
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
        local fk = floor(fov + 0.5)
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

-- ═══════════════════════════════════════════════════════════════════════
-- FOV Circle + ShotTracers
-- ═══════════════════════════════════════════════════════════════════════
DCUI:AddHud(function()
    local vp = ctx.vp
    if not circle.value or not vp then return end
    Circ(vp.X / 2, vp.Y / 2, A.fov.value, circleColor.value, Z.box, 1, circleThick.value)
end)

DCUI.ShotTracers = { list = {}, reach = 400 }
function DCUI.ShotTracers.aim()
    local W = DCUI.World
    local part = DCUI.GunAimPart and DCUI.GunAimPart()
    if not (part and W.ok and W.Part.Primitive and W.Prim.CFrame and W.Prim.Position) then return nil end
    local prim = memory_read("uintptr", part + W.Part.Primitive)
    if not prim or prim == 0 then return nil end
    local rot, pos = memory_read("buffer", prim + W.Prim.CFrame, 36), memory_read("buffer", prim + W.Prim.Position, 12)
    if not (rot and pos and #rot == 36 and #pos == 12) then return nil end
    local m = { string.unpack("<fffffffff", rot) }
    local look = V3(-m[3], -m[6], -m[9])
    local len = look.Magnitude
    if len ~= len or math.abs(len - 1) > 0.05 then return nil end
    return V3(string.unpack("<fff", pos)), look
end
function DCUI.ShotTracers.add(now)
    local T2 = DCUI.ShotTracers
    local origin, look = T2.aim()
    if not origin then return end
    local reach = T2.reach
    for _, e in ipairs(DCUI.TargetHud.list) do
        if e.hpos then
            local along = (e.hpos - origin):Dot(look)
            if along > 2 and along < reach and (origin + look * along - e.hpos).Magnitude < 3 then reach = along end
        end
    end
    if #T2.list >= 60 then table.remove(T2.list, 1) end
    T2.list[#T2.list + 1] = { pts = { origin, origin + look * reach }, at = now }
end
function DCUI.ShotTracers.view(vp)
    local V = DCUI.World and DCUI.World.VE
    if V and V.Pointer and V.ViewMatrix and getbase then
        local ve = memory_read("uintptr", getbase() + V.Pointer)
        local buf = ve and ve ~= 0 and memory_read("buffer", ve + V.ViewMatrix, 64)
        if buf and #buf == 64 then
            local m = { string.unpack("<ffffffffffffffff", buf) }
            local len = sqrt(m[13] ^ 2 + m[14] ^ 2 + m[15] ^ 2)
            if len == len and abs(len - 1) < 0.05 then return m end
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
    local T2 = DCUI.ShotTracers
    if not (T2.on and T2.on.value) then
        if #T2.list > 0 then T2.list = {} end
        T2.left, T2.node = nil, nil
        return
    end
    local left, node = DCUI.GunBullets()
    if left and node == T2.node and T2.left and left < T2.left and T2.left - left <= 2 then T2.add(now) end
    T2.left, T2.node = left, node
    if #T2.list == 0 then return end
    local vp = ctx.vp
    if not vp then return end
    local m = T2.view(vp)
    if not m then return end
    local life = T2.time.value
    local glow, glowCol, thick = T2.glow.value, T2.glowColor.value, T2.thick.value
    for i = #T2.list, 1, -1 do
        local tr = T2.list[i]
        local age = now - tr.at
        if age >= life then
            table.remove(T2.list, i)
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
                    Line(x1, y1, x2, y2, T2.color.value, Z.box, a, thick)
                end
            end
        end
    end
end)

-- ═══════════════════════════════════════════════════════════════════════
-- ★ Weapon Mods (controller scan + springs + guard)
-- ═══════════════════════════════════════════════════════════════════════
local wm = win:Tab("Weapon")
local wms = wm:Section("Weapon Mods", "Left")
local wmToggle = function(name, def, cb, tip) return wms:Toggle(name, def, cb, tip) end

local iads = wmToggle("Instant ADS", false, nil, "Aims in and out almost instantly")
local noBob = wmToggle("No Weapon Bob", false, nil, "Stops the weapon swaying")
wmToggle("No Sway", false, nil, "The gun stays centred on your crosshair: no lag behind the camera and no free-aim drift from the hip")
local fauto = wmToggle("Unlock Firemodes", false, nil, "Semi-auto guns keep firing while you hold the trigger (not bolt-action guns)")
wmToggle("Instant Bolt", false, nil, "Bolt-action guns skip the bolt between shots (they fire while you hold the trigger)")
local fr = wmToggle("Fire Rate", false, nil, "Fires faster")
local frMult = wms:Slider("Fire Rate Multiplier", 1.5, 0.1, 1, 3, "x"):DependsOn(fr)
local noWall = wmToggle("No Tilt", false, nil, "The gun stays put next to walls instead of tilting back")
local noRecoil = wms:Toggle("No Recoil", false, nil, "Stops the camera and gun kick")
local recoilPct = wms:Slider("Recoil Reduction", 100, 5, 0, 100, "%", nil, "Below 100% scales the spring instead of freezing it"):DependsOn(noRecoil)
local irec = wmToggle("Instant Recovery", false, nil, "The recoil pattern steps back every frame so bursts start from the first shot")
local noAnim = wms:Toggle("No Kick", false, nil, "No Use animation swing on the view model")

-- Bullet Tracers (настройки)
local btSec = wm:Section("Bullet Tracers", "Right")
local T3 = DCUI.ShotTracers
T3.on = btSec:Toggle("Enabled", false, nil, "Draws the path of each shot you fire")
T3.color = btSec:Colorpicker("Color", RGB(255, 200, 60)):DependsOn(T3.on)
T3.time = btSec:Slider("Time", 1.5, 0.1, 0.3, 5, "s", nil, "How long each line stays"):DependsOn(T3.on)
T3.thick = btSec:Slider("Thickness", 1, 1, 1, 3, "px"):DependsOn(T3.on)
T3.glow = btSec:Toggle("Glow", false, nil, "Soft wider line under each tracer"):DependsOn(T3.on)
T3.glowColor = btSec:Colorpicker("Glow Color", RGB(255, 140, 0)):DependsOn(T3.glow)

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
        for i = 0, 15 do local ok, v = pcall(memory_read, "byte", t + i); b[i] = ok and v or 0 end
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
                if nodeOff ~= off then nodeOff = off end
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
    local noSway = DCUI.Flags["Weapon.Weapon Mods.No Sway"]
    SPRING_MODS.sway.on = function() return noSway and noSway.value end
    SPRING_MODS.bob.on = function() return noBob.value end
    SPRING_MODS.wall.on = function() return noWall.value end
    SPRING_MODS.recoil.on = function() return noRecoil.value and recoilPct.value > 0 end

    local function findSprings(springsNode, names)
        local outer, nOuter
        if springsNode then outer, nOuter = nodesOf(springsNode) end
        if not outer then return nil end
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
            if pct < 100 then scaleSprings(list, max(0.1, 1 - pct / 100)) return end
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
        if bestScore < 2 or not (best and best.AimInSpeed) then return nil end
        if needEquipped and bestScore < 3 then return nil end
        ctrlSprings = bestSprings
        ctrlTracks, best.__tracks = best.__tracks, nil
        ctrlAimPart, best.__aimPart = best.__aimPart, nil
        ctrlReloading, best.__reloading = best.__reloading, nil
        best.__frs = nil
        for kind, sm in pairs(SPRING_MODS) do
            frozen[kind] = findSprings(bestSprings, sm.names)
            if sm.on() then applySprings(kind) end
        end
        local aim2 = best.AimInSpeed.a
        addSeed(aim2)
        local okK, k = pcall(memory_read, "uintptr", aim2 + 16)
        aimKey = okK and k or nil
        return best
    end

    local function findController()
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
                local found = useController(hits, "near", needEquipped)
                if found then return found end
            end
        end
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
        if x ~= x or y ~= y or z ~= z or abs(x) > 50 or abs(y) > 50 or abs(z) > 50 then return nil end
        return { x, y, z }
    end
    local function viewSame(a, b)
        for i = 1, 3 do if abs(a[i] - b[i]) > 1e-4 then return false end end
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
                if abs(x - w[1]) <= 1e-4 and abs(y - w[2]) <= 1e-4 and abs(z - w[3]) <= 1e-4
                    and abs(w[1] - e.orig[1] - g.x.value) <= 1e-4 and abs(w[2] - e.orig[2] - g.y.value) <= 1e-4
                    and abs(w[3] - e.orig[3] - g.z.value) <= 1e-4 then return end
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
        if f.wrote == nil or abs(cur - f.wrote) > 1e-6 then f.base = cur end
        local want = wantValue(name, f.base)
        if abs(cur - want) > 1e-6 then pcall(memory_write, "double", f.a, want) end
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
                if okR and abs(cur - f.wrote) <= 1e-6 then pcall(memory_write, "double", f.a, f.base) end
            end
            if f then f.base, f.wrote = nil, nil end
        end
    end
    DCUI.OnUnload = DCUI.OnUnload or {}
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
        end
        return heldAddr, heldMode
    end
    local ctrlChar = nil
    local bootScanned = false
    local rescanAt = nil
    local fullScanOnEquip = false
    local rescanTries = 0
    local on = { ads = false, bob = false, rate = false, mode = false, rec = false, wall = false, recoil = false, bolt = false, kick = false }
    local noBolt = DCUI.Flags["Weapon.Weapon Mods.Instant Bolt"]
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
        end
        animDone, animBolt = t, mode == "Bolt Action"
    end

    DCUI.Loop("weapon mods", function()
        while not DCUI.dead do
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
                    rec = irec.value, wall = noWall.value, sway = noSway and noSway.value,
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
                    end
                end
                local triedNear = false
                for kind, v in pairs(want) do
                    if on[kind] and not v then restore(kind, inUse) end
                    if v and not on[kind] and SPRING_MODS[kind] and ctrl and frozen[kind] then applySprings(kind) end
                    if v and not on[kind] and not ctrl and not DCUI.Boot and not rescanAt and not fullScanOnEquip and not triedNear then
                        triedNear = true
                        ctrl = findNear()
                        if ctrl then ctrlChar = charAddr() end
                    end
                    if v and kind == "recoil" and frozen.recoil and appliedPct ~= recoilPct.value then
                        releaseSprings(frozen.recoil); applySprings("recoil")
                    end
                    on[kind] = v
                end
                if ctrl and noAnim.value and not DCUI.Boot then stopFireAnim(hm) end
                if rescanAt and not ctrl and not DCUI.Boot and os.clock() >= rescanAt then
                    local anyCtrl = noAnim.value or want.ads or want.bob or want.rate or want.mode
                        or want.bolt or want.rec or want.wall or want.recoil or want.view or want.shots or (noBolt and noBolt.value)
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
                    ctrl = findController()
                    ctrlChar = charAddr()
                    if ctrl then fullScanOnEquip = false
                    else fullScanOnEquip = ha end
                elseif fullScanOnEquip and ctrl then
                    fullScanOnEquip = false
                end
            end)
            if not okPass then DCUI.Crumb("wm err: " .. tostring(errPass):sub(1, 150)) end
            for _ = 1, 10 do
                if wake then break end
                Sleep(0.05)
            end
            wake = false
        end
    end)
end)()

print("[DeltaCore V6] part 3/4 loaded — aimbot/weapon mods/target hud")

-- ═══════════════════════════════════════════════════════════════════════
-- Часть 4/4 — Финальная
-- ESP + Inventory View + Server Inv + Skin Changer + Quest Tracker +
-- Camera + Movement + Alerts + Hit Log + UI-телеметрия HUD + Autoload
-- ═══════════════════════════════════════════════════════════════════════

local vis = win:Tab("Visuals")
local combat = win:Tab("Combat")

-- ═══════════════════════════════════════════════════════════════════════
-- ★ UI-телеметрия HUD (новый) — читает Vital/Protection/Stats/Enemies
-- ═══════════════════════════════════════════════════════════════════════
;(function()
    local teleSec = vis:Section("Telemetry HUD", "Left")
    local teleOn = teleSec:Toggle("Show Telemetry", false, nil, "Показывает VitalSigns/Protection/статы оружия")
    local teleVital = teleSec:Toggle("Vital Signs", true, nil, "Health/Hunger/Hydration/Radiation/Sanity/Speed"):DependsOn(teleOn)
    local teleProt  = teleSec:Toggle("Protection", true, nil, "Burn/Electricity/Explosion/Melee/Projectile/Radiation"):DependsOn(teleOn)
    local teleStats = teleSec:Toggle("Weapon Stats", true, nil, "Damage/ArmorPen/MuzzleVelocity/..."):DependsOn(teleOn)
    local teleEnemies = teleSec:Toggle("Enemies Track", true, nil, "GodMode/Invisible/Premium/Positions (LastVerifiedPos)"):DependsOn(teleOn)
    local teleEnemiesAll = teleSec:Toggle("Show All Enemies", false, nil, "Показать всех, не только подозрительных"):DependsOn(teleEnemies)

    DCUI:AddHud(function(now)
        if not teleOn.value or DCUI.Boot then return end
        local vp = ctx.vp
        if not vp then return end
        local x, y = DCUI.HudPlace("telemetry", 12, 40, 240, 200)
        local rowH = FS + 3

        if teleVital.value and DCUI.Vital then
            local v = DCUI.Vital
            local rows = {}
            for _, k in ipairs({ "Health", "Hunger", "Hydration", "Radiation", "Sanity", "Speed" }) do
                if v[k] ~= nil then rows[#rows + 1] = string.format("%s: %s", k, tostring(v[k])) end
            end
            if #rows > 0 then
                local h = 22 + #rows * rowH + 4
                Box3(x, y, 240, h, T.Border, T.Bg, Z.note)
                Txt("Vital Signs", x + 6, y + 4, T.Accent, Z.note + 1)
                for i, r in ipairs(rows) do Txt(r, x + 6, y + 22 + (i - 1) * rowH, T.Text, Z.note + 1) end
                y = y + h + 6
            end
        end

        if teleProt.value and DCUI.Protection then
            local p = DCUI.Protection
            local rows = {}
            for _, k in ipairs({ "Burn", "Electricity", "Explosion", "Melee", "Projectile", "Radiation" }) do
                if p[k] ~= nil then rows[#rows + 1] = string.format("%s: %s", k, tostring(p[k])) end
            end
            if #rows > 0 then
                local h = 22 + #rows * rowH + 4
                Box3(x, y, 240, h, T.Border, T.Bg, Z.note)
                Txt("Protection", x + 6, y + 4, T.Accent, Z.note + 1)
                for i, r in ipairs(rows) do Txt(r, x + 6, y + 22 + (i - 1) * rowH, T.Text, Z.note + 1) end
                y = y + h + 6
            end
        end

        if teleStats.value and DCUI.Stats then
            local s = DCUI.Stats
            local rows = {}
            for _, k in ipairs({ "Damage", "ArmorPen", "FireRate", "MuzzleVelocity", "Range", "LoadedAmmo", "AmmoType" }) do
                if s[k] ~= nil then rows[#rows + 1] = string.format("%s: %s", k, tostring(s[k])) end
            end
            if #rows > 0 then
                local h = 22 + #rows * rowH + 4
                Box3(x, y, 240, h, T.Border, T.Bg, Z.note)
                Txt("Weapon Stats", x + 6, y + 4, T.Accent, Z.note + 1)
                for i, r in ipairs(rows) do Txt(r, x + 6, y + 22 + (i - 1) * rowH, T.Text, Z.note + 1) end
                y = y + h + 6
            end
        end

        if teleEnemies.value and DCUI.Enemies then
            local rows = {}
            for name, e in pairs(DCUI.Enemies) do
                local interesting = e.god or e.invisible or e.premium >= 4
                if interesting or teleEnemiesAll.value then
                    local flags = {}
                    if e.god then flags[#flags + 1] = "GOD" end
                    if e.invisible then flags[#flags + 1] = "INV" end
                    if e.premium and e.premium >= 4 then flags[#flags + 1] = "PREM" .. e.premium end
                    local pos = ""
                    if e.pos then pos = string.format(" (%.0f, %.0f)", e.pos.x, e.pos.z) end
                    rows[#rows + 1] = string.format("%s %s%s", name, table.concat(flags, ","), pos)
                end
            end
            table.sort(rows)
            if #rows > 0 then
                local shown = math.min(#rows, 20)
                local h = 22 + shown * rowH + 4 + (#rows > shown and rowH or 0)
                Box3(x, y, 240, h, T.Border, T.Bg, Z.note)
                Txt("Enemies (" .. #rows .. ")", x + 6, y + 4, T.Warn, Z.note + 1)
                for i = 1, shown do Txt(rows[i], x + 6, y + 22 + (i - 1) * rowH, T.Text, Z.note + 1) end
                if #rows > shown then Txt("... +" .. (#rows - shown) .. " more", x + 6, y + 22 + shown * rowH, T.Dim, Z.note + 1) end
            end
        end
    end)
end)()

-- ═══════════════════════════════════════════════════════════════════════
-- ESP (Item / Container / Body / Quest) — переосмысленный item_esp_dev
-- ═══════════════════════════════════════════════════════════════════════
;(function()
    local espSec = vis:Section("ESP", "Right")
    local lootOn = espSec:Toggle("Loot ESP", false, nil, "Workspace.DroppedItems")
    local lootDist = espSec:Slider("Loot Distance", 300, 10, 50, 2000):DependsOn(lootOn)
    local lootFilter = espSec:Textbox("Loot Filter", "", nil, "comma, separated, items"):DependsOn(lootOn)
    local bodyOn = espSec:Toggle("Body ESP", false, nil, "Workspace.DroppedItems с Humanoid")
    local bodyDist = espSec:Slider("Body Distance", 300, 10, 50, 2000):DependsOn(bodyOn)
    local contOn = espSec:Toggle("Container ESP", false, nil, "Workspace.Containers")
    local contDist = espSec:Slider("Container Distance", 500, 10, 50, 3000):DependsOn(contOn)
    local contHover = espSec:Toggle("Show Container Contents on Hover", false, nil, "Панель с содержимым при наведении"):DependsOn(contOn)
    local questOn = espSec:Toggle("Quest ESP", false, nil, "Workspace.QuestItems")
    local questDist = espSec:Slider("Quest Distance", 300, 10, 50, 2000):DependsOn(questOn)
    local hitboxOn = espSec:Toggle("Hitbox Increaser", false, nil, "Расширяет hitbox предметов")
    local hitboxSize = espSec:Slider("Hitbox Size", 15, 1, 5, 50):DependsOn(hitboxOn)

    local ESP = {
        hitboxCache = setmetatable({}, { __mode = "k" }),
    }
    DCUI.ESP = ESP

    local function parseFilter(txt)
        local set = {}
        for w in tostring(txt or ""):gmatch("[^,]+") do
            local t = w:match("^%s*(.-)%s*$"):lower()
            if t ~= "" then set[t] = true end
        end
        return set
    end

    local function filterOK(set, name)
        if next(set) == nil then return true end
        return set[tostring(name):lower()] == true
    end

    local espPool = setmetatable({}, { __mode = "k" })
    local function espDraw(kind, idx)
        local list = espPool[kind]
        if not list then list = {}; espPool[kind] = list end
        local e = list[idx]
        if not e then
            local ok, d = pcall(Drawing.new, kind)
            if not ok or not d then return nil end
            e = { d = d, lastText = "", lastPos = V2(0, 0), lastColor = Color3.new(0, 0, 0) }
            list[idx] = e
        end
        return e
    end
    local function espClear(kind, from)
        local list = espPool[kind]
        if not list then return end
        for i = from or 1, #list do
            local e = list[i]
            if e and e.d.Visible then e.d.Visible = false end
        end
    end

    -- Loot ESP
    DCUI:AddHud(function(now)
        if not lootOn.value or DCUI.Boot then espClear("Text", 1); espClear("Circle", 1); return end
        local ch = LP.Character
        local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
        if not hrp then return end
        local myPos = hrp.Position
        local dist = lootDist.value
        local filt = parseFilter(lootFilter.value)
        local dropped = WS:FindFirstChild("DroppedItems")
        if not dropped then return end

        local idx = 1
        for _, item in ipairs(dropped:GetChildren()) do
            local part = item:FindFirstChild("Part")
            if part and part:IsA("BasePart") then
                local p = part.Position
                local d = (myPos - p).Magnitude
                if d <= dist and filterOK(filt, item.Name) then
                    local cache = ESP.hitboxCache[item]
                    if hitboxOn.value then
                        if not cache then
                            ESP.hitboxCache[item] = { origSize = part.Size, origTrans = part.Transparency, applied = 0 }
                            cache = ESP.hitboxCache[item]
                        end
                        if cache.applied ~= hitboxSize.value then
                            pcall(function()
                                part.Size = V3(hitboxSize.value, hitboxSize.value, hitboxSize.value)
                                part.CanCollide = false
                                part.Transparency = 0.8
                            end)
                            cache.applied = hitboxSize.value
                        end
                    elseif cache and cache.applied > 0 then
                        pcall(function()
                            if part.Parent then
                                part.Size = cache.origSize
                                part.Transparency = cache.origTrans
                            end
                        end)
                        cache.applied = 0
                    end

                    local sp, vis = WorldToScreen(p)
                    if vis then
                        local t = espDraw("Text", idx)
                        local c = espDraw("Circle", idx)
                        if t and c then
                            local label = item.Name .. " [" .. floor(d) .. "m]"
                            if t.lastText ~= label then t.d.Text = label; t.lastText = label end
                            local tp = V2(sp.X, sp.Y + 8)
                            if t.lastPos.X ~= tp.X or t.lastPos.Y ~= tp.Y then t.d.Position = tp; t.lastPos = tp end
                            t.d.Size = 16; t.d.Center = true; t.d.Outline = true; t.d.Font = 1
                            t.d.Color = T.Ok; t.d.Visible = true
                            if c.lastPos.X ~= sp.X or c.lastPos.Y ~= sp.Y then c.d.Position = sp; c.lastPos = sp end
                            c.d.Radius = 3; c.d.NumSides = 12; c.d.Thickness = 1; c.d.Color = T.Ok; c.d.Visible = true
                        end
                        idx = idx + 1
                    end
                end
            end
        end
        espClear("Text", idx); espClear("Circle", idx)
    end)

    -- Body ESP
    DCUI:AddHud(function(now)
        if not bodyOn.value or DCUI.Boot then return end
        local ch = LP.Character
        local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
        if not hrp then return end
        local myPos = hrp.Position
        local dist = bodyDist.value
        local dropped = WS:FindFirstChild("DroppedItems")
        if not dropped then return end

        local idx = 1
        for _, item in ipairs(dropped:GetChildren()) do
            if item:FindFirstChildOfClass("Humanoid") then
                local part = item:FindFirstChild("HumanoidRootPart")
                    or item:FindFirstChild("Torso")
                    or item:FindFirstChild("UpperTorso")
                    or item:FindFirstChildWhichIsA("BasePart")
                if part then
                    local p = part.Position
                    local d = (myPos - p).Magnitude
                    if d <= dist then
                        local sp, vis = WorldToScreen(p)
                        if vis then
                            local t = espDraw("Text", 100 + idx)
                            local c = espDraw("Circle", 100 + idx)
                            if t and c then
                                local label = item.Name .. " [" .. floor(d) .. "m]"
                                if t.lastText ~= label then t.d.Text = label; t.lastText = label end
                                local tp = V2(sp.X, sp.Y + 10)
                                if t.lastPos.X ~= tp.X or t.lastPos.Y ~= tp.Y then t.d.Position = tp; t.lastPos = tp end
                                t.d.Size = 15; t.d.Center = true; t.d.Outline = true; t.d.Font = 1
                                t.d.Color = RGB(180, 0, 180); t.d.Visible = true
                                if c.lastPos.X ~= sp.X or c.lastPos.Y ~= sp.Y then c.d.Position = sp; c.lastPos = sp end
                                c.d.Radius = 4; c.d.NumSides = 12; c.d.Color = RGB(180, 0, 180); c.d.Visible = true
                            end
                            idx = idx + 1
                        end
                    end
                end
            end
        end
        espClear("Text", 100 + idx); espClear("Circle", 100 + idx)
    end)

    -- Container ESP
    DCUI:AddHud(function(now)
        if not contOn.value or DCUI.Boot then return end
        local ch = LP.Character
        local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
        if not hrp then return end
        local myPos = hrp.Position
        local dist = contDist.value
        local containers = WS:FindFirstChild("Containers")
        if not containers then return end
        local mouse = ctx.mouse
        local mX, mY = mouse and mouse.X or 0, mouse and mouse.Y or 0
        local hoverRadius = 30
        local hoverBest, hoverBestD = nil, hoverRadius * hoverRadius

        local idx = 1
        for _, item in ipairs(containers:GetChildren()) do
            local part
            if item:IsA("Model") then
                part = item.PrimaryPart or item:FindFirstChild("Part") or item:FindFirstChildWhichIsA("BasePart")
            elseif item:IsA("BasePart") then part = item end
            if part then
                local p = part.Position
                local d = (myPos - p).Magnitude
                if d <= dist then
                    local sp, vis = WorldToScreen(p)
                    if vis then
                        local t = espDraw("Text", 200 + idx)
                        local c = espDraw("Circle", 200 + idx)
                        if t and c then
                            local label = item.Name .. " [" .. floor(d) .. "m]"
                            if t.lastText ~= label then t.d.Text = label; t.lastText = label end
                            local tp = V2(sp.X, sp.Y + 10)
                            if t.lastPos.X ~= tp.X or t.lastPos.Y ~= tp.Y then t.d.Position = tp; t.lastPos = tp end
                            t.d.Size = 15; t.d.Center = true; t.d.Outline = true; t.d.Font = 1
                            t.d.Color = RGB(200, 50, 50); t.d.Visible = true
                            if c.lastPos.X ~= sp.X or c.lastPos.Y ~= sp.Y then c.d.Position = sp; c.lastPos = sp end
                            c.d.Radius = 4; c.d.NumSides = 12; c.d.Color = RGB(200, 50, 50); c.d.Visible = true
                        end
                        if contHover.value then
                            local dx, dy = mX - sp.X, mY - sp.Y
                            local dd = dx * dx + dy * dy
                            if dd < hoverBestD then hoverBest, hoverBestD = item, dd end
                        end
                        idx = idx + 1
                    end
                end
            end
        end
        espClear("Text", 200 + idx); espClear("Circle", 200 + idx)

        if contHover.value and hoverBest then
            local inv = hoverBest:FindFirstChild("Inventory")
            local items = {}
            if inv then for _, c in ipairs(inv:GetChildren()) do items[#items + 1] = c.Name end end
            if #items == 0 then items = { "(пусто)" } end
            local w, rowH = 220, 16
            local h = 22 + #items * rowH + 4
            local x = mX + 20
            local y = mY + 16
            Box3(x, y, w, h, T.Border, T.Bg, Z.note)
            Txt(hoverBest.Name, x + 8, y + 4, T.Accent, Z.note + 1)
            for i, nm in ipairs(items) do
                Txt("• " .. nm, x + 8, y + 20 + (i - 1) * rowH, T.Text, Z.note + 1)
            end
        end
    end)

    -- Quest ESP
    DCUI:AddHud(function(now)
        if not questOn.value or DCUI.Boot then return end
        local ch = LP.Character
        local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
        if not hrp then return end
        local myPos = hrp.Position
        local dist = questDist.value
        local items = WS:FindFirstChild("QuestItems")
        if not items then return end

        local idx = 1
        for _, item in ipairs(items:GetChildren()) do
            local part = item:FindFirstChildWhichIsA("BasePart")
            if part and part.Transparency < 1 then
                local p = part.Position
                local d = (myPos - p).Magnitude
                if d <= dist then
                    local sp, vis = WorldToScreen(p)
                    if vis then
                        local t = espDraw("Text", 300 + idx)
                        local c = espDraw("Circle", 300 + idx)
                        if t and c then
                            local label = item.Name .. " [" .. floor(d) .. "m]"
                            if t.lastText ~= label then t.d.Text = label; t.lastText = label end
                            local tp = V2(sp.X, sp.Y + 8)
                            if t.lastPos.X ~= tp.X or t.lastPos.Y ~= tp.Y then t.d.Position = tp; t.lastPos = tp end
                            t.d.Size = 16; t.d.Center = true; t.d.Outline = true; t.d.Font = 1
                            t.d.Color = T.Accent; t.d.Visible = true
                            if c.lastPos.X ~= sp.X or c.lastPos.Y ~= sp.Y then c.d.Position = sp; c.lastPos = sp end
                            c.d.Radius = 3; c.d.NumSides = 12; c.d.Color = T.Accent; c.d.Visible = true
                        end
                        idx = idx + 1
                    end
                end
            end
        end
        espClear("Text", 300 + idx); espClear("Circle", 300 + idx)
    end)
end)()

-- ═══════════════════════════════════════════════════════════════════════
-- Inventory View (под прицелом) + Server Inventory View
-- ═══════════════════════════════════════════════════════════════════════
local invSec = combat:Section("Inventory View", "Right")
local invOn = invSec:Toggle("Inventory View", false, function(v) DCUI.InvViewOn = v end, "Инвентарь игрока под прицелом")
local invDist = invSec:Slider("Max Distance", 200, 5, 10, 1000):DependsOn(invOn)

local INV_CACHE = { name = nil, rows = nil, recent = {} }

local function walkInv(folder, depth, out, budget)
    if depth > 4 or budget.left <= 0 then return 0 end
    local ok, kids = pcall(folder.GetChildren, folder)
    if not ok then return 0 end
    local added = 0
    for _, item in ipairs(kids) do
        if budget.left <= 0 then break end
        budget.left = budget.left - 1
        local sub = item:FindFirstChild("Inventory")
        if sub then
            local at = #out + 1
            out[at] = { text = item.Name, depth = depth, head = true }
            local got = walkInv(sub, depth + 1, out, budget)
            if got == 0 then out[at] = nil else added = added + 1 + got end
        else
            local amt = tonumber(Attr(item, "Amount"))
            local suffix = (amt and amt > 1) and (" x" .. amt) or ""
            out[#out + 1] = { text = (depth > 0 and "- " or "") .. item.Name .. suffix, depth = depth }
            added = added + 1
        end
    end
    return added
end

DCUI.Loop("inventory view", function()
    while not DCUI.dead do
        if not DCUI.Boot and invOn.value then
            local th = DCUI.TargetHud
            local cur = th and th.cur
            local now = os.clock()
            if cur and cur.name ~= INV_CACHE.name then
                local r = INV_CACHE.recent[cur.name]
                if r and now - r.at < 3 then
                    INV_CACHE.name, INV_CACHE.rows = cur.name, r.rows
                elseif DCUI.TargetsStale() then
                    -- skip
                else
                    local ok, node = pcall(DCUI.PD.inventory, cur.name)
                    if ok and node then
                        local rows = {}
                        walkInv(node, 0, rows, { left = 80 })
                        INV_CACHE.name, INV_CACHE.rows = cur.name, rows
                        INV_CACHE.recent[cur.name] = { rows = rows, at = now }
                        for n, e in pairs(INV_CACHE.recent) do if now - e.at > 3 then INV_CACHE.recent[n] = nil end end
                    end
                end
            elseif not cur then
                INV_CACHE.name, INV_CACHE.rows = nil, nil
            end
        else
            INV_CACHE.name, INV_CACHE.rows = nil, nil
        end
        Sleep(0.05)
    end
end)

DCUI:AddHud(function()
    if DCUI.Boot or not invOn.value or not ctx.vp then return end
    local th = DCUI.TargetHud
    local cur = th and th.cur
    local rows, name = INV_CACHE.rows, INV_CACHE.name
    if not cur or cur.name ~= name then rows = nil end
    if not rows then return end
    local vp = ctx.vp
    local rowH = FS + 3
    local w = max(160, TW(name) + 16)
    for _, r in ipairs(rows) do w = max(w, TW(r.text) + 16 + (r.depth or 0) * 14) end
    local h = 26 + max(#rows, 1) * rowH + 4
    local x, y = DCUI.HudPlace("invview", vp.X - w - 12, 200, w, h)
    Box3(x, y, w, h, T.Border, T.Bg, Z.box)
    Rect(x, y, w, 1, T.Accent, Z.boxC)
    Txt(name, x + 8, y + 4, T.Text, Z.boxT)
    Line(x + 1, y + 21, x + w - 1, y + 21, T.Border, Z.boxC)
    for i, r in ipairs(rows) do
        local ry = y + 26 + (i - 1) * rowH
        local dx = (r.depth or 0) * 14
        if r.head then
            Rect(x + 4 + dx, ry - 1, w - 8 - dx, rowH, T.Row, Z.boxC)
            Rect(x + 4 + dx, ry - 1, 2, rowH, T.Accent, Z.boxC + 1)
        end
        Txt(r.text, x + 8 + dx + (r.head and 2 or 0), ry, T.Text, Z.boxT)
    end
end)

-- Server Inventory View (агрегация по всем игрокам)
local svinvSec = combat:Section("Server Inventory", "Left")
local svOn = svinvSec:Toggle("Server Inventory", false, nil, "Собирает инвентари всех игроков")
local svShowHeads = svinvSec:Toggle("Show Names", true, nil, "Показывать имена игроков"):DependsOn(svOn)

local SV = { names = {}, idx = 0, at = -99 }
DCUI.SV = SV

DCUI.Loop("server inventory", function()
    while not DCUI.dead do
        if not DCUI.Boot and svOn.value then
            local plist = DCUI.PlayerList()
            local me = LP.Name
            local order = {}
            for _, pl in ipairs(plist) do
                if pl.Name ~= me then order[#order + 1] = pl.Name end
            end
            table.sort(order)
            SV.order = order
            if #order > 0 and not DCUI.TargetsStale() then
                SV.idx = SV.idx % #order + 1
                local who = order[SV.idx]
                local ok, node = pcall(DCUI.PD.inventory, who)
                if ok and node then
                    local counts = {}
                    local function collect(folder, depth)
                        if depth > 3 then return end
                        for _, item in ipairs(folder:GetChildren()) do
                            local nm = item.Name
                            counts[nm] = (counts[nm] or 0) + 1
                            local sub = item:FindFirstChild("Inventory")
                            if sub then collect(sub, depth + 1) end
                        end
                    end
                    pcall(collect, node, 0)
                    local items = {}
                    for nm, n in pairs(counts) do items[#items + 1] = { name = nm, n = n } end
                    table.sort(items, function(a, b) return a.name < b.name end)
                    SV.names[who] = { items = items }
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
    if DCUI.Boot or not svOn.value or not ctx.vp then return end
    local order = SV.order or {}
    local rows = {}
    for _, who in ipairs(order) do
        local e = SV.names[who]
        if e then
            if svShowHeads.value then rows[#rows + 1] = { text = who, head = true } end
            for _, it in ipairs(e.items) do
                rows[#rows + 1] = { text = "- " .. it.name .. (it.n > 1 and (" x" .. it.n) or "") }
            end
        end
    end
    if #rows == 0 then return end
    if #rows > 25 then
        local trimmed = {}
        for i = 1, 25 do trimmed[i] = rows[i] end
        trimmed[#trimmed + 1] = { text = "... +" .. (#rows - 25) .. " more" }
        rows = trimmed
    end
    local vp = ctx.vp
    local rowH = FS + 3
    local w = 220
    for _, r in ipairs(rows) do w = max(w, TW(r.text) + 16) end
    local h = 26 + #rows * rowH + 4
    local x, y = DCUI.HudPlace("svinv", 12, 220, w, h)
    Box3(x, y, w, h, T.Border, T.Bg, Z.box)
    Rect(x, y, w, 1, T.Accent, Z.boxC)
    Txt("Server Inventory", x + 8, y + 4, T.Text, Z.boxT)
    Line(x + 1, y + 21, x + w - 1, y + 21, T.Border, Z.boxC)
    for i, r in ipairs(rows) do
        local ry = y + 26 + (i - 1) * rowH
        if r.head then
            Rect(x + 4, ry - 1, w - 8, rowH, T.Row, Z.boxC)
            Rect(x + 4, ry - 1, 2, rowH, T.Accent, Z.boxC + 1)
            Txt(r.text, x + 10, ry, T.Text, Z.boxT)
        else
            Txt(r.text, x + 22, ry, T.Sub, Z.boxT)
        end
    end
end)

-- ═══════════════════════════════════════════════════════════════════════
-- Skin Changer (через Remotes.ChangeSkin)
-- ═══════════════════════════════════════════════════════════════════════
;(function()
    local skinSec = combat:Section("Skin Changer", "Right")
    local skinOn = skinSec:Toggle("Enabled", false, nil, "Меняет скин предметов (только для тебя)")
    local skinAllParts = skinSec:Toggle("Skin All Parts", true, nil, "Применять скин ко всем частям оружия"):DependsOn(skinOn)
    local skinPick = skinSec:Dropdown("Skin", { "Default" }, { "Default" }, false, nil, "Скин для применения")

    skinSec:Button("Apply to Equipped", function()
        local equipped = DCUI.Equipped and DCUI.Equipped.item
        if not equipped then DCUI:Notify("Skin", "Нет предмета в руках", 3, "warning") return end
        local ok, res = DCUI.RemoteProxy.changeSkin(nil, skinPick.value[1] or "Default", skinAllParts.value)
        DCUI:Notify("Skin", "ChangeSkin(" .. tostring(res) .. ")", 3, ok and "success" or "error")
    end):DependsOn(skinOn)

    DCUI.Loop("skin updater", function()
        while not DCUI.dead do
            if not DCUI.Boot and skinOn.value then
                local me = LP.Name
                local node = DCUI.PD.inventory(me)
                if node then
                    for _, item in ipairs(node:GetChildren()) do
                        local name = item.Name
                        local skin = Attr(item, "Skin")
                        local skinsFolder = Svc("ReplicatedStorage"):FindFirstChild("Skins")
                        local sFolder = skinsFolder and skinsFolder:FindFirstChild(name)
                        if sFolder and type(skin) == "string" then
                            local want = skinPick.value[1]
                            if want and want ~= "Default" and skin ~= want and sFolder:FindFirstChild(want) then
                                pcall(function() item:SetAttribute("Skin", want) end)
                            end
                        end
                    end
                end
                Sleep(3)
            else
                Sleep(0.5)
            end
        end
    end)

    -- Quest Tracker
    local qtSec = combat:Section("Quest Tracker", "Right")
    local qtOn = qtSec:Toggle("Quest Tracker", false, nil, "Показывает активные квесты")
    local qtCACHE_FILE = "DeltaCore/questtext.txt"
    local qtWords = {}
    pcall(function()
        for line in readfile(qtCACHE_FILE):gmatch("[^\n]+") do
            local k, v = line:match("^(.-)=(.*)$")
            if k then qtWords[k] = v end
        end
    end)

    local QT = { rows = {}, at = -99, busy = false }
    local function qtTitle(name) return (name:gsub("(%l)(%u)", "%1 %2")) end
    local VERB = { Elimination = "Eliminate", HandOver = "Hand over", Explore = "Explore", OpenContainer = "Open containers" }

    local function qtRefresh()
        QT.busy = true
        task.spawn(function()
            local rows = {}
            pcall(function()
                local me = LP.Name
                local quests = Svc("ReplicatedStorage").Players[me].Status.Journey.Quests
                for _, quest in ipairs(quests:GetChildren()) do
                    local state = Attr(quest, "State")
                    if state == "Active" then
                        local seed = Attr(quest, "Seed")
                        local objs = {}
                        for _, o in ipairs(quest:GetChildren()) do
                            if not Attr(o, "Complete") then
                                local typ = Attr(o, "Type")
                                local amt = tonumber(Attr(o, "Amount"))
                                local prog = tonumber(Attr(o, "Progress")) or 0
                                local key = quest.Name .. "|" .. tostring(seed or "story") .. "|" .. o.Name
                                local text = qtWords[key] or VERB[typ] or tostring(typ or o.Name)
                                objs[#objs + 1] = { text = text, prog = prog, amt = amt }
                            end
                        end
                        if #objs > 0 then
                            rows[#rows + 1] = { head = qtTitle(quest.Name) }
                            for _, ob in ipairs(objs) do rows[#rows + 1] = ob end
                        end
                    end
                end
            end)
            QT.rows, QT.at, QT.busy = rows, os.clock(), false
        end)
    end

    DCUI:AddHud(function(now)
        if not (DCUI.Open and qtOn.value) or DCUI.Boot then return end
        if not QT.busy and now - QT.at > 2 then qtRefresh() end
        local vp = ctx.vp
        local W = 330
        local x = DCUI.X + DCUI.W + 8
        if vp and x + W > vp.X then x = DCUI.X - W - 8 end
        local y = DCUI.Y
        local h = max(DCUI.Y + DCUI.H - y, 60)
        Box3(x, y, W, h, T.Border, T.Bg, Z.win)
        Rect(x, y, W, 2, T.Accent, Z.panel)
        Txt("Quest Tracker", x + 8, y + 8, T.Text, Z.txt)
        local rowH = FS + 7
        local ry, last = y + 30, y + h - rowH - 4
        if #QT.rows == 0 then Txt(QT.at < 0 and "loading..." or "No active quests", x + 10, ry, T.Dim, Z.txt) end
        for _, r in ipairs(QT.rows) do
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

-- ═══════════════════════════════════════════════════════════════════════
-- Camera — No Visor / FOV / Zoom / Gun Position
-- ═══════════════════════════════════════════════════════════════════════
;(function()
    local camSec = vis:Section("Camera", "Left")
    local noVisor = camSec:Toggle("No Visor FX", false, nil, "Убирает визор/маску/защиту лица")
    local zoom = camSec:Toggle("Zoom", false, nil, "Удерживать для зума"):AddKeybind("C", "Hold")
    local zoomFov = camSec:Slider("Zoom FOV", 30, 1, 10, 70)

    DCUI.GunPos = { on = camSec:Toggle("Gun Position", false, nil, "Двигает оружие на экране (не при прицеливании)") }
    DCUI.GunPos.x = camSec:Slider("Gun Side", 0, 0.05, -4, 4, "st"):DependsOn(DCUI.GunPos.on)
    DCUI.GunPos.y = camSec:Slider("Gun Height", 0, 0.05, -4, 4, "st"):DependsOn(DCUI.GunPos.on)
    DCUI.GunPos.z = camSec:Slider("Gun Depth", 0, 0.05, -4, 4, "st"):DependsOn(DCUI.GunPos.on)

    -- No Visor
    local FOLDERS = { "Visor", "HelmetMask", "Mask" }
    local VISIBLE = DCUI.Mem.GUI_VISIBLE
    local OFFSET = { ImageLabel = 0x7d4, Frame = 0x2fc }
    local saved = {}
    local function effects()
        local n = LP:FindFirstChild("PlayerGui")
        for _, name in ipairs({ "NoInsetGui", "MainFrame", "ScreenEffects" }) do n = n and n:FindFirstChild(name) end
        return n
    end
    local function eachPart(se, fn)
        for _, fname in ipairs(FOLDERS) do
            local folder = se:FindFirstChild(fname)
            if folder then
                for _, c in ipairs(folder:GetChildren()) do
                    local all = { c }
                    local okD, desc = pcall(function() return c:GetDescendants() end)
                    if okD then for _, d in ipairs(desc) do all[#all + 1] = d end end
                    for _, x in ipairs(all) do
                        local okC, cls = pcall(function() return x.ClassName end)
                        local off = okC and OFFSET[cls]
                        if off then fn(x.Address + off) end
                    end
                end
            end
        end
    end
    local function hide(se)
        eachPart(se, function(a)
            local okR, v = pcall(memory_read, "float", a)
            if okR and v ~= 1 then
                if saved[a] == nil then saved[a] = v end
                pcall(memory_write, "float", a, 1)
            end
        end)
    end
    local function show(se)
        eachPart(se, function(a)
            local v = saved[a]
            if v ~= nil then pcall(memory_write, "float", a, v) end
        end)
        saved = {}
    end
    DCUI.OnUnload = DCUI.OnUnload or {}
    DCUI.OnUnload[#DCUI.OnUnload + 1] = function()
        if DCUI.serverLeft then return end
        local ok, se = pcall(effects)
        if ok and se then show(se) end
    end
    local nextSync = 0
    DCUI:AddHud(function(now)
        if now < nextSync then return end
        nextSync = now + 1
        local ok, se = pcall(effects)
        if not ok or not se then return end
        if noVisor.value then pcall(hide, se) else pcall(show, se) end
    end)

    -- Zoom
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
    DCUI.OnUnload = DCUI.OnUnload or {}
    DCUI.OnUnload[#DCUI.OnUnload + 1] = function()
        if active and pre and addr and World.ok and not DCUI.serverLeft then
            pcall(memory_write, "float", addr + World.Cam.FieldOfView, pre)
        end
        active, pre = false, nil
    end
    local conn2 = RunService.RenderStepped:Connect(function()
        if DCUI.dead then
            pcall(function() conn2:Disconnect() end)
            return
        end
        zoomStep(true)
    end)
end)()

-- ═══════════════════════════════════════════════════════════════════════
-- Movement — Omni Sprint / Hover / Quick Peek / Auto Sprint
-- ═══════════════════════════════════════════════════════════════════════
;(function()
    local mvSec = combat:Section("Movement", "Left")
    local omni = mvSec:Toggle("Omni Sprint", false, nil, "Держит walk speed на Sprint Speed")
    local sprintSpd = mvSec:Slider("Sprint Speed", 16, 1, 8, 21):DependsOn(omni)
    local autoSpd = mvSec:Toggle("Auto Sprint Speed", false, nil, "Берёт скорость из UI + 2.7"):DependsOn(omni)
    local hov = mvSec:Toggle("Hover", false, nil, "Поднимает над землёй"):AddKeybind("V", "Toggle")
    local hoverH = mvSec:Slider("Hover Height", 4, 0.1, 0.5, 6.4, "st"):DependsOn(hov)
    local qp = mvSec:Toggle("Quick Peek", false, nil, "Быстро встать для обзора"):AddKeybind("Q", "Hold")
    local PEEK_HEIGHT = 6.4

    local lpRef, hum, humChar = nil, nil, nil
    local origH, origS = nil, nil
    local heightOn, peeking, speedOn = false, false, false
    local KNOWN_HIP = 0x188
    local hipSeen, hipOk = nil, false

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
    local function settle()
        pcall(function()
            local hrp = lpRef.Character:FindFirstChild("HumanoidRootPart")
            local v = hrp.AssemblyLinearVelocity
            if v.Y > 1 then hrp.AssemblyLinearVelocity = V3(v.X, 0, v.Z) end
        end)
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
        speedOn = false
    end
    DCUI.OnUnload = DCUI.OnUnload or {}
    DCUI.OnUnload[#DCUI.OnUnload + 1] = function()
        if DCUI.serverLeft then return end
        local H = offs()
        if not H then return end
        if heightOn then pcall(stopHeight, H) end
        if speedOn then pcall(stopSpeed, H) end
    end

    local autoAt = 0
    local function autoSpeed()
        local now = os.clock()
        if now - autoAt < 0.25 then return end
        autoAt = now
        local v = DCUI.Vital and DCUI.Vital.Speed
        if type(v) == "number" then
            local n = math.clamp(v + 2.7, 8, 21)
            pcall(function() sprintSpd:Set(n) end)
        end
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

-- ═══════════════════════════════════════════════════════════════════════
-- Alerts — Mod Alert + Cheat Detector + staff list
-- ═══════════════════════════════════════════════════════════════════════
;(function()
    local alertSec = combat:Section("Alerts", "Right")
    local modOn = alertSec:Toggle("Mod Alert", true, nil, "Флаги модераторов и V6 владельцев")
    local cd = alertSec:Toggle("Cheat Detector", false, nil, "Флаги по KDR (15+ kills) или 3+ репортам")
    local kdrLimit = alertSec:Slider("KDR Limit", 3, 0.1, 1, 10):DependsOn(cd)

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
    local mods, cheats, nodes = {}, {}, {}

    local function modReason(p, name, n)
        if p.UserId == OWNER_ID then return "V6 Owner", C_OWNER end
        local tag = Attr(p, "SpecialChatTag")
        if type(tag) == "string" and V4_TAGS[tag] then return "tag: " .. tag, C_TAG end
        local owner = n.tags and n.tags:FindFirstChild("players")
        if owner and Attr(owner, "1") == true then return "tag: Owner", C_TAG end
        local g = groupOf(p.UserId)
        if g and staffRank(g.rank) then return "tag: " .. g.role, C_TAG end
        local prem = n.gv and Attr(n.gv, "PremiumLevel")
        if type(prem) == "number" and prem >= 4 then return "premium " .. prem, C_PREM end
    end

    local function cheatInfo(n)
        local kp = tonumber(Attr(n.stats, "K_PVP")) or 0
        local dp = tonumber(Attr(n.stats, "D_PVP")) or 0
        local reports = n.reports and tonumber(Attr(n.reports, "1")) or 0
        local kdr = dp > 0 and kp / dp or kp
        local kdrHit = kp >= MIN_KILLS and kdr >= kdrLimit.value
        if not kdrHit and reports < REPORT_LIMIT then return nil end
        return { kdr = kdr, reports = reports }
    end

    DCUI.Loop("alerts", function()
        while not DCUI.dead do
            if not DCUI.Boot and (modOn.value or cd.value) then
                local plist, sig = DCUI.PlayerList()
                local okP = sig ~= false
                local me = LP.Name
                if okP then
                    local here = {}
                    local names = {}
                    for _, p in ipairs(plist) do
                        local okN, name = pcall(function() return p.Name end)
                        if okN and name and name ~= me then names[#names + 1] = name end
                    end
                    for _, name in ipairs(names) do
                        if DCUI.TargetsStale() then break end
                        local okL, p = pcall(function() return Svc("Players"):FindFirstChild(name) end)
                        if okL and p then
                            here[name] = true
                            local r = DCUI.PD.get(name)
                            if r then
                                local n = nodes[name]
                                if not n or n.addr ~= r.addr then
                                    n = { addr = r.addr }
                                    nodes[name] = n
                                end
                                n.stats, n.reports, n.gv, n.tags = r.stats, r.reports, r.gv, r.tags
                                if modOn.value and not n.modDone and groupReady() then
                                    n.modDone = true
                                    local okM, why, col = pcall(modReason, p, name, n)
                                    if okM and why and not mods[name] then
                                        mods[name] = { text = name .. " - " .. why }
                                        DCUI:Notify("Mod Alert", name .. " - " .. why, 6, "warning")
                                    end
                                end
                                if cd.value and os.clock() >= (n.cdAt or 0) then
                                    n.cdAt = os.clock() + 30
                                    local okC, info = pcall(cheatInfo, n)
                                    if okC and info and not cheats[name] then
                                        DCUI:Notify("Cheat Detector", string.format("%s KDR %.1f R:%d", name, info.kdr, info.reports), 6, "warning")
                                    end
                                    if info then cheats[name] = info else cheats[name] = nil end
                                end
                            end
                        end
                        Sleep(0.001)
                    end
                    for name in pairs(nodes) do if not here[name] then nodes[name] = nil end end
                    for name in pairs(mods) do if not here[name] then mods[name] = nil end end
                    for name in pairs(cheats) do if not here[name] then cheats[name] = nil end end
                end
            end
            if not modOn.value then mods = {}; for _, n in pairs(nodes) do n.modDone = nil end end
            if not cd.value then cheats = {}; for _, n in pairs(nodes) do n.cdAt = nil end end
            Sleep(5)
        end
    end)
end)()

-- ═══════════════════════════════════════════════════════════════════════
-- Hit Log — через Combat.Headshots/Bodyshots
-- ═══════════════════════════════════════════════════════════════════════
;(function()
    local hitFeed = DCUI:CreateFeed({ max = 8, duration = 4, visible = false, name = "Hit Log" })
    local hlSec = combat:Section("Hit Log", "Right")
    local hlOn = hlSec:Toggle("Enabled", false, function(v) hitFeed:SetVisible(v); DCUI.HitLogOn = v end, "Показывает попадания")
    hlSec:Slider("Max Lines", 8, 1, 3, 15, nil, function(v) hitFeed:SetMax(v) end):DependsOn(hlOn)
    hlSec:Slider("Duration", 4, 0.5, 1, 10, "s", function(v) hitFeed:SetDuration(v) end):DependsOn(hlOn)
    local logKills = hlSec:Toggle("Log Kills", true):DependsOn(hlOn)
    local hsCol = hlSec:Colorpicker("Headshot Color", RGB(220, 80, 80)):DependsOn(hlOn)
    local bsCol = hlSec:Colorpicker("Bodyshot Color", RGB(230, 175, 60)):DependsOn(hlOn)
    local kCol = hlSec:Colorpicker("Kill Color", RGB(235, 235, 235)):DependsOn(hlOn)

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
        local txt = kind .. (n > 1 and (" x" .. n) or "") .. (name and ("  " .. name) or "")
            .. (dmg and ("  " .. floor(dmg + 0.5) .. " dmg") or "")
        hitFeed:Push(txt, kind == "Headshot" and hsCol.value or bsCol.value)
    end
    DCUI:AddHud(function(now)
        if not hlOn.value or DCUI.Boot or now - HL.at < 0.15 then return end
        HL.at = now
        local ok, hs, bs = pcall(function()
            local c = HL.node
            if not c then
                local me = LP.Name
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
            if now > w.untilT or not live[w.t] then HL.watch[uid] = nil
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
end)()

-- ═══════════════════════════════════════════════════════════════════════
-- ★ UI-телеметрия HUD render
-- ═══════════════════════════════════════════════════════════════════════
DCUI:AddHud(function(now)
    if not teleOn.value or DCUI.Boot then return end
    local vp = ctx.vp
    if not vp then return end
    local x, y = DCUI.HudPlace("telemetry", 12, 40, 240, 200)
    local rowH = FS + 3

    if teleVital.value and DCUI.Vital then
        local v = DCUI.Vital
        local rows = {}
        for _, k in ipairs({ "Health", "Hunger", "Hydration", "Radiation", "Sanity", "Speed" }) do
            if v[k] ~= nil then
                rows[#rows + 1] = string.format("%s: %s", k, tostring(v[k]))
            end
        end
        if #rows > 0 then
            local h = 22 + #rows * rowH + 4
            Box3(x, y, 240, h, T.Border, T.Bg, Z.note)
            Txt("Vital Signs", x + 6, y + 4, T.Accent, Z.note + 1)
            for i, r in ipairs(rows) do
                Txt(r, x + 6, y + 22 + (i - 1) * rowH, T.Text, Z.note + 1)
            end
            y = y + h + 6
        end
    end

    if teleProt.value and DCUI.Protection then
        local p = DCUI.Protection
        local rows = {}
        for _, k in ipairs({ "Burn", "Electricity", "Explosion", "Melee", "Projectile", "Radiation" }) do
            if p[k] ~= nil then
                rows[#rows + 1] = string.format("%s: %s", k, tostring(p[k]))
            end
        end
        if #rows > 0 then
            local h = 22 + #rows * rowH + 4
            Box3(x, y, 240, h, T.Border, T.Bg, Z.note)
            Txt("Protection", x + 6, y + 4, T.Accent, Z.note + 1)
            for i, r in ipairs(rows) do
                Txt(r, x + 6, y + 22 + (i - 1) * rowH, T.Text, Z.note + 1)
            end
            y = y + h + 6
        end
    end

    if teleStats.value and DCUI.Stats then
        local s = DCUI.Stats
        local rows = {}
        for _, k in ipairs({ "Damage", "ArmorPen", "FireRate", "MuzzleVelocity", "Range", "LoadedAmmo", "AmmoType" }) do
            if s[k] ~= nil then
                rows[#rows + 1] = string.format("%s: %s", k, tostring(s[k]))
            end
        end
        if #rows > 0 then
            local h = 22 + #rows * rowH + 4
            Box3(x, y, 240, h, T.Border, T.Bg, Z.note)
            Txt("Weapon Stats", x + 6, y + 4, T.Accent, Z.note + 1)
            for i, r in ipairs(rows) do
                Txt(r, x + 6, y + 22 + (i - 1) * rowH, T.Text, Z.note + 1)
            end
            y = y + h + 6
        end
    end

    if teleEnemies.value and DCUI.Enemies then
        local rows = {}
        for name, e in pairs(DCUI.Enemies) do
            local interesting = e.god or e.invisible or e.premium >= 4
            if interesting or teleEnemiesAll.value then
                local flags = {}
                if e.god then flags[#flags + 1] = "GOD" end
                if e.invisible then flags[#flags + 1] = "INV" end
                if e.premium and e.premium >= 4 then flags[#flags + 1] = "PREM" .. e.premium end
                local pos = ""
                if e.pos then
                    pos = string.format(" (%.0f, %.0f)", e.pos.x, e.pos.z)
                end
                rows[#rows + 1] = string.format("%s %s%s", name, table.concat(flags, ","), pos)
            end
        end
        table.sort(rows)
        if #rows > 0 then
            local shown = math.min(#rows, 20)
            local h = 22 + shown * rowH + 4 + (#rows > shown and rowH or 0)
            Box3(x, y, 240, h, T.Border, T.Bg, Z.note)
            Txt("Enemies (" .. #rows .. ")", x + 6, y + 4, T.Warn, Z.note + 1)
            for i = 1, shown do
                Txt(rows[i], x + 6, y + 22 + (i - 1) * rowH, T.Text, Z.note + 1)
            end
            if #rows > shown then
                Txt("... +" .. (#rows - shown) .. " more", x + 6, y + 22 + shown * rowH, T.Dim, Z.note + 1)
            end
        end
    end
end)

-- ═══════════════════════════════════════════════════════════════════════
-- ★ Reports / Suicide / Anti-AFK / Panic
-- ═══════════════════════════════════════════════════════════════════════
;(function()
    local miscSec = combat:Section("Misc", "Left")
    local repLabel = miscSec:Label("Reports: -")
    local notifyRep = miscSec:Toggle("Notify on New Report", false)
    local antiAfk = miscSec:Toggle("Anti AFK", true, nil, "Двигает мышь раз в 8 минут")
    local panicKey = miscSec:Keybind("Panic Key", "End", nil, "Полная выгрузка", "Toggle")
    panicKey.onPress = function() DCUI:Destroy() end
    miscSec:Button("Panic (Unload)", function() DCUI:Destroy() end)

    local text, col = "Reports: -", T.Dim
    repLabel:SetText(text)
    local folder, last = nil, nil
    DCUI.Loop("reports", function()
        while not DCUI.dead do
            if not DCUI.Boot then
                local ok, n = pcall(function()
                    if not folder then
                        local lp = LP
                        folder = Svc("ReplicatedStorage").Players[lp.Name].Status.UAC.Reports
                    end
                    return Attr(folder, "1")
                end)
                if ok then
                    n = tonumber(n) or 0
                    text = "Reports: " .. n
                    if last and n > last and notifyRep.value then
                        DCUI:Notify("Reports", "You were reported: now " .. n, 6, "warning")
                    end
                    last = n
                else
                    folder, text = nil, "Reports: unavailable"
                end
            end
            Sleep(5)
        end
    end)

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
        end
    end)
end)()

-- ═══════════════════════════════════════════════════════════════════════
-- ★ Autoload
-- ═══════════════════════════════════════════════════════════════════════

;(function()
    local auto = DCUI:GetAutoLoad()
    if auto then pcall(function() DCUI:LoadConfig(auto) end) end
end)()

-- ═══════════════════════════════════════════════════════════════════════
-- Финальный print
-- ═══════════════════════════════════════════════════════════════════════
print("[DeltaCore V6] part 4/4 loaded — ESP/Inv/Skin/Quest/Camera/Movement/Alerts/HitLog/UI-HUD")
print("[DeltaCore V6] ready! Insert opens the menu")
DCUI.Boot.featuresAt = tick()