-- Notices: one card at the top centre of the window with a short line,
-- "Volume 52%" or "Subtitles English", for a moment (message_duration).
-- suji shows them in place of mpv's own messages when it takes those over
-- (core/osd.lua), and other scripts send theirs with suji-message
-- (core/messages.lua, docs/api.md).
--
-- One card at a time: a new notice replaces the one on screen at once,
-- with no fade between them. A stripe on its left tells the kind: info in
-- the accent colour, success green, warn amber, error red. It fades in and
-- out like the menus (core/animation.lua), and it moves below the title
-- when the title is on screen and the card would cover it. None in picture
-- in picture.
--
-- The only timer is the one that ends the card, armed while it is on
-- screen; the fades are painted while they run, and nothing is left
-- running once the card is gone.

local msg = require "mp.msg"
local state = require "core.state"
local opts = require "core.options"
local draw = require "core.draw"
local text = require "core.text"
local animation = require "core.animation"
local painter = require "core.painter"
local modules = require "core.modules"

local M = {}

M.KINDS = { info = true, success = true, warn = true, error = true }
M.MAX_TEXT = 120 -- characters of a text
M.SECONDS = opts.LIMITS.message_duration -- how long one can stay, at least and at most

-- Sizes in px at scale 1. The look is the menus' and the action buttons'.
local H = 36           -- the card's height
local TOP = 24         -- from the top edge, as the title
local BELOW = 10       -- under the title, when the card moves there
local SIDE = 20        -- kept free on both sides of the window
local PAD = 14         -- from the card's edges to the stripe and the text
local STRIPE_W, STRIPE_H, STRIPE_GAP = 3, 16, 10
local SIZE = 15
local BG_OPACITY = 0.6
local RADIUS = 8
local LABEL_DIM = 0.7  -- the label before a value ("Volume" in "Volume 52%")

-- rrggbb of each kind but info, which takes the accent.
local COLORS = { success = "55c77a", warn = "f2b234", error = "e5534b" }

local card -- { label, value, kind } on screen or fading out, nil: none
local tween = animation.new(0.15)

-- Ends the card: armed by show, for as long as it should stay.
local timer = mp.add_timeout(1, function()
    animation.set_target(tween, 0, mp.get_time())
    painter.request()
end, true)

-- Outside text for a card: one line of at most MAX_TEXT characters,
-- printable, without the spaces around it; nil when nothing is left.
function M.clean(t)
    if type(t) ~= "string" then return nil end
    t = text.prefix(t:sub(1, 4 * M.MAX_TEXT), M.MAX_TEXT):gsub("[\r\n\t]", " ")
    t = draw.printable(t):match("^ *(.-) *$")
    return t ~= "" and t or nil
end

-- A kind of M.KINDS; anything else is info.
function M.kind(k) return M.KINDS[k] and k or "info" end

-- Seconds from a message: a number in M.SECONDS, else message_duration.
function M.seconds(v)
    v = tonumber(v)
    if not v or v ~= v or v <= 0 or v == math.huge then return opts.message_duration end
    return math.max(M.SECONDS[1], math.min(M.SECONDS[2], v))
end

-- Show a card: label, and after it value (nil: none), dimmer; kind, see
-- M.kind; seconds, see M.seconds. Nothing in picture in picture or with
-- suji turned off.
function M.show(label, value, kind, seconds)
    if not opts.enabled or state.pip or type(label) ~= "string" then return end
    local now = mp.get_time()
    card = { label = label, value = value, kind = M.kind(kind) }
    if opts.debug then
        msg.info(("notice %s: %s%s"):format(card.kind, label, value and " " .. value or ""))
    end
    animation.set_target(tween, 1, now) -- already 1 on screen: no fade
    timer:kill()
    timer.timeout = M.seconds(seconds)
    timer:resume()
    painter.request()
end

-- Take the card away at once, with no fade.
function M.clear()
    timer:kill()
    if not card then return end
    card = nil
    tween = animation.new(0.15)
    painter.request()
end

-- True while a card is on screen or fading out.
function M.shown() return card ~= nil end

-- The card's box in a window st for a text tw px wide: { x0, y0, x1, y1,
-- cy, tx }, tx where the text starts. Centred, at most the window's width
-- less SIDE on each side. title: the title's zone when it is on screen
-- (modules/title.lua), else nil; the card goes below it if it would cover
-- it.
function M.box(st, tw, title)
    local s = st.scale
    local w = math.min((2 * PAD + STRIPE_W + STRIPE_GAP) * s + tw, st.w - 2 * SIDE * s)
    local x0 = (st.w - w) / 2
    local y0 = TOP * s
    if title and x0 < title.x1 + SIDE * s then y0 = title.y1 + BELOW * s end
    return { x0 = x0, y0 = y0, x1 = x0 + w, y1 = y0 + H * s, cy = y0 + H * s / 2,
             tx = x0 + (PAD + STRIPE_W + STRIPE_GAP) * s }
end

-- The widest a text can be in a window st.
local function room(st)
    return st.w - 2 * SIDE * st.scale - (2 * PAD + STRIPE_W + STRIPE_GAP) * st.scale
end

-- ASS for the card at time now, and whether it is still fading. title:
-- true while the title is on screen (its zone is read only then, and only
-- with a card).
function M.render(now, title)
    if not card then return nil, false end
    local p, running = animation.value(tween, now), animation.running(tween, now)
    if p <= 0 and not running then
        card = nil
        return nil, false
    end
    if state.w <= 0 or state.h <= 0 then return nil, running end
    local s, ctx = state.scale, modules.ctx
    local function width(t) return ctx.text_width(t, SIZE) end
    local whole = card.value and card.label .. " " .. card.value or card.label
    local tw, parts = width(whole), nil
    if tw <= room(state) then
        parts = card.value and { { card.label .. " ", LABEL_DIM * p }, { card.value, p } } or { { whole, p } }
    else
        -- Too wide for the window: cut, in one colour.
        whole = text.fit(whole, room(state), width)
        tw, parts = width(whole), { { whole, p } }
    end
    local b = M.box(state, tw, title and modules.title.zone(state) or nil)
    local color = draw.color(COLORS[card.kind] or opts.accent) or "&HFFFFFF&"
    return table.concat({
        draw.round_rect(b.x0, b.y0, b.x1, b.y1, RADIUS * s, { color = "&H000000&", opacity = BG_OPACITY * p }),
        draw.round_rect(b.x0 + PAD * s, b.cy - STRIPE_H * s / 2, b.x0 + (PAD + STRIPE_W) * s,
            b.cy + STRIPE_H * s / 2, STRIPE_W * s / 2, { color = color, opacity = p }),
        draw.text(b.tx, b.cy, 4, parts, ctx.style(SIZE, p)),
    }, "\n"), running
end

return M
