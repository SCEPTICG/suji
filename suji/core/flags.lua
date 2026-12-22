-- Small flags for the languages of tracks and of menu items
-- (core/languages.lua), drawn with
-- ASS vectors like the icons: no images, no fonts. Each one is simplified
-- to read at the size of text: no coats of arms, no writing and no fine
-- detail (the stars of the United States and the emblems of Spain and
-- Saudi Arabia are left out; Mexico's eagle is a brown dot, so it does
-- not read as Italy). All of them are 3:2, on a grid 30 wide
-- and 20 high, and get a thin dark frame, so white stripes read on a
-- light background too. No state and no mpv dependencies.

local draw = require "core.draw"

local M = {}

local W, H = 30, 20

-- Shapes on the grid: a rectangle, a polygon and a circle, each with its
-- colour as rrggbb.
local function R(x0, y0, x1, y1, c) return { "r", x0, y0, x1, y1, c } end
local function P(points, c) return { "p", points, c } end
local function C(x, y, r, c) return { "c", x, y, r, c } end

-- Equal stripes, from the top down or from the hoist (the left) across.
local function h(...)
    local cs, out = { ... }, {}
    for i, c in ipairs(cs) do out[i] = R(0, H * (i - 1) / #cs, W, H * i / #cs, c) end
    return out
end
local function v(...)
    local cs, out = { ... }, {}
    for i, c in ipairs(cs) do out[i] = R(W * (i - 1) / #cs, 0, W * i / #cs, H, c) end
    return out
end

-- n stripes from the top down, a and b in turn, a first.
local function stripes(n, a, b)
    local out = {}
    for i = 1, n do out[i] = R(0, H * (i - 1) / n, W, H * i / n, i % 2 == 1 and a or b) end
    return out
end

-- A star with n points (5 by default) of radius r, a point up (or at
-- angle a, in degrees, 0 to the right).
local function star(cx, cy, r, c, n, a)
    n, a = n or 5, a or -90
    local p = {}
    for i = 0, 2 * n - 1 do
        local t, rr = math.rad(a + 180 * i / n), i % 2 == 0 and r or r * 0.4
        p[#p + 1], p[#p + 2] = cx + rr * math.cos(t), cy + rr * math.sin(t)
    end
    return P(p, c)
end

-- A triangle of radius r around (cx, cy), a point up (up) or down.
local function triangle(cx, cy, r, up, c)
    local p, s = {}, up and -1 or 1
    for i = 0, 2 do
        local t = math.rad(90 * s + 120 * i)
        p[#p + 1], p[#p + 2] = cx + r * math.cos(t), cy + r * math.sin(t)
    end
    return P(p, c)
end

-- A bar len long and w wide, centred on (cx, cy), turned a degrees.
local function bar(cx, cy, len, w, a, c)
    local t = math.rad(a)
    local dx, dy = math.cos(t) * len / 2, math.sin(t) * len / 2
    local nx, ny = -math.sin(t) * w / 2, math.cos(t) * w / 2
    return P({ cx - dx + nx, cy - dy + ny, cx + dx + nx, cy + dy + ny,
               cx + dx - nx, cy + dy - ny, cx - dx - nx, cy - dy - ny }, c)
end

-- A diagonal band across the whole flag, hw from its centre line on each
-- side, cut at the edges: from the top left (down) or the bottom left.
local function diagonal(hw, down, c)
    local len = math.sqrt(W * W + H * H)
    local a, b = hw * len / H, hw * len / W -- across and down the edges
    if down then return P({ 0, 0, a, 0, W, H - b, W, H, W - a, H, 0, b }, c) end
    return P({ 0, H, a, H, W, b, W, 0, W - a, 0, 0, H - b }, c)
end

-- A cross from edge to edge, centred on (x, y), w wide.
local function cross(x, y, w, c)
    return { R(x - w / 2, 0, x + w / 2, H, c), R(0, y - w / 2, W, y + w / 2, c) }
end

-- A small shield, its top from x0 to x1 at y0, its point at y1.
local function shield(x0, y0, x1, y1, c)
    local mid = y0 + (y1 - y0) * 0.6
    return P({ x0, y0, x1, y0, x1, mid, (x0 + x1) / 2, y1, x0, mid }, c)
end

local function join(...)
    local out = {}
    for _, part in ipairs({ ... }) do
        if part[1] and type(part[1]) == "table" then
            for _, s in ipairs(part) do out[#out + 1] = s end
        else
            out[#out + 1] = part
        end
    end
    return out
end

local WHITE = "ffffff"

local FLAGS = {
    gb = join(R(0, 0, W, H, "012169"), diagonal(2.4, true, WHITE), diagonal(2.4, false, WHITE),
        diagonal(0.9, true, "c8102e"), diagonal(0.9, false, "c8102e"),
        cross(15, 10, 6, WHITE), cross(15, 10, 3.6, "c8102e")),
    us = join(stripes(7, "b22234", WHITE), R(0, 0, 13, H * 4 / 7, "3c3b6e")),
    jp = join(R(0, 0, W, H, WHITE), C(15, 10, 6, "bc002d")),
    es = join(R(0, 0, W, 5, "aa151b"), R(0, 5, W, 15, "f1bf00"), R(0, 15, W, H, "aa151b")),
    mx = join(v("006847", WHITE, "ce1126"), C(15, 10, 1.5, "8c5a2b")),
    pt = join(R(0, 0, 12, H, "046a38"), R(12, 0, W, H, "da291c"), C(12, 10, 3.6, "ffe900"), C(12, 10, 2.2, WHITE)),
    br = join(R(0, 0, W, H, "009c3b"), P({ 3, 10, 15, 2.2, 27, 10, 15, 17.8 }, "ffdf00"), C(15, 10, 4.5, "002776")),
    fr = v("002654", WHITE, "ce1126"),
    de = h("000000", "dd0000", "ffce00"),
    it = v("009246", WHITE, "ce2b37"),
    ru = h(WHITE, "0039a6", "d52b1e"),
    cn = join(R(0, 0, W, H, "ee1c25"), star(5, 5, 3, "ffff00"), star(10, 2, 1, "ffff00"),
        star(12, 4, 1, "ffff00"), star(12, 7, 1, "ffff00"), star(10, 9, 1, "ffff00")),
    tw = join(R(0, 0, W, H, "fe0000"), R(0, 0, 15, 10, "000095"), C(7.5, 5, 2.6, WHITE)),
    kr = join(R(0, 0, W, H, WHITE), C(15, 10, 5, "0047a0"),
        P({ 10, 10, 10.3, 8.3, 11.5, 6.5, 13, 5.3, 15, 5, 17, 5.3, 18.5, 6.5, 19.7, 8.3, 20, 10 }, "cd2e3a"),
        bar(6.5, 4.5, 5, 1.8, 33.7 + 90, "000000"), bar(23.5, 15.5, 5, 1.8, 33.7 + 90, "000000"),
        bar(23.5, 4.5, 5, 1.8, -33.7 + 90, "000000"), bar(6.5, 15.5, 5, 1.8, -33.7 + 90, "000000")),
    sa = join(R(0, 0, W, H, "006c35"), R(7, 13, 23, 14.2, WHITE)),
    ["in"] = join(h("ff9933", WHITE, "138808"), C(15, 10, 2.6, "000080"), C(15, 10, 1.9, WHITE), C(15, 10, 0.7, "000080")),
    id = join(R(0, 0, W, 10, "ff0000"), R(0, 10, W, H, WHITE)),
    my = join(stripes(7, "cc0001", WHITE), R(0, 0, 15, H * 4 / 7, "010066"), C(5.5, 5.7, 3, "ffcc00"),
        C(6.6, 5.7, 2.5, "010066"), star(10.6, 5.7, 1.7, "ffcc00", 7)),
    th = join(R(0, 0, W, H, "a51931"), R(0, 3.33, W, 16.67, "f4f5f8"), R(0, 6.67, W, 13.33, "2d2a4a")),
    vn = join(R(0, 0, W, H, "da251d"), star(15, 10, 5, "ffff00")),
    tr = join(R(0, 0, W, H, "e30a17"), C(12, 10, 5, WHITE), C(13.3, 10, 4, "e30a17"), star(18.2, 10, 2, WHITE, 5, 180)),
    pl = join(R(0, 0, W, 10, WHITE), R(0, 10, W, H, "dc143c")),
    nl = h("ae1c28", WHITE, "21468b"),
    se = join(R(0, 0, W, H, "006aa7"), cross(11, 10, 4, "fecc02")),
    no = join(R(0, 0, W, H, "ba0c2f"), cross(11, 10, 6, WHITE), cross(11, 10, 3, "00205b")),
    dk = join(R(0, 0, W, H, "c8102e"), cross(10.75, 10, 3.5, WHITE)),
    fi = join(R(0, 0, W, H, WHITE), cross(11.25, 10, 5.5, "002f6c")),
    is = join(R(0, 0, W, H, "02529c"), cross(11, 10, 6, WHITE), cross(11, 10, 3, "dc1e35")),
    cz = join(R(0, 0, W, 10, WHITE), R(0, 10, W, H, "d7141a"), P({ 0, 0, 15, 10, 0, 20 }, "11457e")),
    sk = join(h(WHITE, "0b4ea2", "ee1c25"), shield(6.5, 4, 14.5, 16, WHITE), shield(7.3, 4.8, 13.7, 15, "ee1c25"),
        R(10, 6.2, 11, 12.5, WHITE), R(8.4, 7.8, 12.6, 8.8, WHITE)),
    si = join(h(WHITE, "005ce5", "ed1c24"), shield(5.5, 3, 11.5, 10.5, "ed1c24"), shield(6.2, 3.6, 10.8, 9.6, "005ce5")),
    rs = join(h("c6363c", "0c4076", WHITE), shield(7, 4, 13, 14, WHITE), shield(7.7, 4.7, 12.3, 13, "c6363c")),
    hu = h("ce2939", WHITE, "477050"),
    ro = v("002b7f", "fcd116", "ce1126"),
    bg = h(WHITE, "00966e", "d62612"),
    gr = join(stripes(5, "0d5eaf", WHITE), R(0, 0, 12, 12, "0d5eaf"), R(4, 0, 8, 12, WHITE), R(0, 4, 12, 8, WHITE)),
    il = join(R(0, 0, W, H, WHITE), R(0, 2, W, 5, "0038b8"), R(0, 15, W, 18, "0038b8"),
        triangle(15, 10, 4.4, true, "0038b8"), triangle(15, 10, 4.4, false, "0038b8"),
        triangle(15, 10, 3.2, true, WHITE), triangle(15, 10, 3.2, false, WHITE)),
    ua = join(R(0, 0, W, 10, "0057b7"), R(0, 10, W, H, "ffd700")),
    hr = join(h("ff0000", WHITE, "171796"), R(11.5, 5.5, 18.5, 14, "ff0000"), R(12, 6, 14, 8, WHITE),
        R(16, 6, 18, 8, WHITE), R(14, 8, 16, 10, WHITE), R(12, 10, 14, 12, WHITE), R(16, 10, 18, 12, WHITE)),
    ir = join(h("239f40", WHITE, "da0000"), C(15, 10, 2, "da0000")),
    bd = join(R(0, 0, W, H, "006a4e"), C(13.5, 10, 6, "f42a41")),
    ph = join(R(0, 0, W, 10, "0038a8"), R(0, 10, W, H, "ce1126"), P({ 0, 0, 17.3, 10, 0, 20 }, WHITE),
        C(5.8, 10, 2, "fcd116")),
    ee = h("0072ce", "000000", WHITE),
    lv = join(R(0, 0, W, H, "9e3039"), R(0, 8, W, 12, WHITE)),
    lt = h("fdb913", "006a44", "c1272d"),
    ie = v("169b62", WHITE, "ff883e"),
    pk = join(R(0, 0, 7.5, H, WHITE), R(7.5, 0, W, H, "01411c"), C(19, 10, 6, WHITE), C(20.5, 8.6, 5.2, "01411c"),
        star(22.3, 7.3, 1.8, WHITE)),
}

-- True when there is a drawing for code.
function M.has(code) return FLAGS[code] ~= nil end

-- Every code that has a drawing, sorted.
function M.codes()
    local out = {}
    for k in pairs(FLAGS) do out[#out + 1] = k end
    table.sort(out)
    return out
end

-- ASS for flag code, w px wide, its left edge at x0 and its middle at cy,
-- at opacity op; nil for a code with no drawing.
function M.ass(code, x0, cy, w, op)
    local shapes = FLAGS[code]
    if not shapes then return nil end
    local k = w / W
    local y0 = cy - H * k / 2
    local function X(x) return x0 + x * k end
    local function Y(y) return y0 + y * k end
    local t = math.max(0.75, k)
    local out = { draw.rect(x0 - t, y0 - t, X(W) + t, Y(H) + t, { color = "&H000000&", opacity = 0.45 * op }) }
    for _, s in ipairs(shapes) do
        local style = { color = draw.color(s[#s]), opacity = op }
        if s[1] == "r" then
            out[#out + 1] = draw.rect(X(s[2]), Y(s[3]), X(s[4]), Y(s[5]), style)
        elseif s[1] == "c" then
            out[#out + 1] = draw.circle(X(s[2]), Y(s[3]), s[4] * k, style)
        else
            local p = {}
            for i = 1, #s[2], 2 do p[i], p[i + 1] = X(s[2][i]), Y(s[2][i + 1]) end
            out[#out + 1] = draw.poly({ p }, style)
        end
    end
    return table.concat(out, "\n")
end

-- A function that draws flag code, for the left of a menu item
-- (core/menu.lua).
function M.drawing(code)
    return function(x0, cy, w, op) return M.ass(code, x0, cy, w, op) end
end

return M
