-- suji in place of mpv's own messages (the messages option). mpv shows a
-- line when a key changes a property ("Volume: 52%") and a bar when a key
-- seeks; with osd-level=0 it shows neither, while mp.osd_message of other
-- scripts and show-text still show. So suji sets osd-level=0 and shows
-- its own: a notice (core/notices.lua) when one of PROPS changes, and its
-- controls on a seek, as if the mouse had moved (core/mouse.lua, nudge).
-- The level it found goes back when suji is turned off, with messages=no
-- and when mpv quits.
--
-- The user decides:
--   - with osd-level=0 already (no messages wanted) suji takes nothing,
--     and shows no notices of properties and no controls on a seek;
--   - when something else changes osd-level while suji holds it (the O
--     key: 3, then 1), it is theirs: suji lets go and shows neither, until
--     messages or enabled is turned off and on again.
--
-- No notice for what the user did on suji itself, which already shows it:
-- a click, a drag, the wheel or a choice in a menu writes state.own_change
-- (core/mouse.lua, core/menu.lua), and changes and seeks less than OWN
-- seconds after it are left out. Nor while files change, when the tracks,
-- the chapter and more settle by themselves: from the end of a file or
-- the start of the next until SETTLE seconds after it plays, or after mpv
-- is left idle. Nor while a script asks for it (suji-quiet, M.hush), for
-- changes of its own that the user did not make.
--
-- No timers. Each property costs one observer (shared with the modules
-- that watch it already, see modules.watch), only while suji holds
-- osd-level.

local msg = require "mp.msg"
local opts = require "core.options"
local state = require "core.state"
local modules = require "core.modules"
local notices = require "core.notices"
local menu_button = require "modules.menu_button"
local format_time = require("modules.time").format_time

local M = {}

local OWN = 0.5           -- s: a change this soon after a click on suji is its own
local SETTLE = 1          -- s after playback starts on a new file
local AFTER_SEEK = 1      -- s: a new chapter this soon after a seek with a key
local LOOP_MARGIN = 1     -- s before the end of a loop: a seek from there is the loop's
local TIMES = "\195\151"  -- ×

local held = false        -- suji set osd-level=0 and gives saved back
local saved               -- the user's osd-level
local handles = {}        -- the watches of PROPS while held
local loading = false     -- between files: from end-file or start-file until one plays
local settled_at = -math.huge -- mp.get_time() when it played, or mpv went idle
local key_seek = -math.huge   -- mp.get_time() of the last seek with a key
local seek_listener
local HUSH, MAX_HUSH = 1, 5   -- s without notices of properties: by default, at most
local hush_until = -math.huge -- mp.get_time() when they come back

-- Numbers ---------------------------------------------------------------------

-- 1.25, 0.1, 2: at most two decimals, no zeros at the end.
local function number(v)
    if math.abs(v) < 0.005 then return "0" end
    return (("%.2f"):format(v):gsub("0+$", ""):gsub("%.$", ""))
end

local function signed(v)
    local n = number(v)
    return (v > 0 and n ~= "0") and "+" .. n or n
end

local function ms(v)
    local n = math.floor(v * 1000 + 0.5)
    return (n > 0 and "+" or "") .. ("%d ms"):format(n)
end

local function on_off(v) return (v == true or v == "yes") and "on" or (v == false or v == "no") and "off" or nil end

-- Notices ------------------------------------------------------------------------

-- The track called id of type kind ("audio", "sub", "video"), named as the
-- menus name it; "off" when none.
local function track(kind, label)
    return function(id)
        if id == false or id == "no" then return label .. " off" end
        id = tonumber(id)
        if not id then return nil end
        local list = mp.get_property_native("track-list")
        for _, t in ipairs(type(list) == "table" and list or {}) do
            if type(t) == "table" and t.type == kind and tonumber(t.id) == id then
                -- The language too, as the menus show it beside a title.
                local name, lang = menu_button.track_name(t, id), menu_button.track_language(t)
                if lang and lang ~= name then name = name .. " (" .. lang .. ")" end
                return label, notices.clean(name)
            end
        end
    end
end

local function chapter(i)
    local list = mp.get_property_native("chapter-list")
    if type(i) ~= "number" or i < 0 or type(list) ~= "table" or not list[i + 1] then return nil end
    local c = list[i + 1]
    return ("Chapter %d/%d"):format(i + 1, #list), type(c) == "table" and notices.clean(c.title) or nil
end

local function loop(v)
    if v == "inf" or v == "force" or v == true then return "on" end
    if v == false or v == "no" or v == 0 then return "off" end
    if type(v) == "number" then return ("%d more"):format(v) end
end

local function time(t)
    return format_time(t, t >= 3600)
end

-- Both points read at once: the second observer only makes it more exact.
local function ab_loop()
    local a, b = mp.get_property_native("ab-loop-a"), mp.get_property_native("ab-loop-b")
    a, b = type(a) == "number" and a or nil, type(b) == "number" and b or nil
    if a and b then return "A-B loop", time(a) .. " \226\128\147 " .. time(b) end
    if a then return "A-B loop from", time(a) end
    if b then return "A-B loop until", time(b) end
    return "A-B loop off"
end

local function labelled(label, fmt)
    return function(v)
        local value = fmt(v)
        if value then return label, value end
    end
end

-- What suji tells, in the words of its notices: { property, kind, notice,
-- after_seek }, notice(value) -> label, value (nil: no notice). These are
-- the properties that mpv's default keys change and mpv reports at
-- osd-level=1, but edition, which reloads the file, and the ones whose
-- change is seen anyway (pause, fullscreen, window-scale); see the
-- README. after_seek: only after a seek with a key (a chapter also
-- changes while playing).
local PROPS = {
    { "volume", "number", labelled("Volume", function(v) return ("%d%%"):format(math.floor(v + 0.5)) end) },
    { "mute", "bool", function(v) return v and "Mute" or "Unmute" end },
    { "speed", "number", labelled("Speed", function(v) return number(v) .. TIMES end) },
    { "aid", "native", track("audio", "Audio") },
    { "sid", "native", track("sub", "Subtitles") },
    { "vid", "native", track("video", "Video") },
    { "sub-visibility", "bool", function(v) return v and "Subtitles visible" or "Subtitles hidden" end },
    { "secondary-sub-visibility", "bool",
      function(v) return v and "Secondary subtitles visible" or "Secondary subtitles hidden" end },
    { "sub-delay", "number", labelled("Subtitle delay", ms) },
    { "audio-delay", "number", labelled("Audio delay", ms) },
    { "chapter", "number", chapter, true },
    { "loop-file", "native", labelled("Loop file", loop) },
    { "ab-loop-a", "native", ab_loop },
    { "ab-loop-b", "native", ab_loop },
    { "sub-scale", "number", labelled("Subtitle scale", number) },
    { "sub-pos", "number", labelled("Subtitle position", function(v) return number(v) .. "%" end) },
    { "contrast", "number", labelled("Contrast", signed) },
    { "brightness", "number", labelled("Brightness", signed) },
    { "gamma", "number", labelled("Gamma", signed) },
    { "saturation", "number", labelled("Saturation", signed) },
    { "video-zoom", "number", labelled("Zoom", signed) },
    { "video-pan-x", "number", labelled("Pan x", signed) },
    { "video-pan-y", "number", labelled("Pan y", signed) },
    { "video-scale-x", "number", labelled("Scale x", number) },
    { "video-scale-y", "number", labelled("Scale y", number) },
    { "video-align-x", "number", labelled("Align x", signed) },
    { "video-align-y", "number", labelled("Align y", signed) },
    { "video-rotate", "number", labelled("Rotate", function(v) return number(v) .. "\194\176" end) },
    { "panscan", "number", labelled("Panscan", number) },
    { "video-aspect-override", "string",
      labelled("Aspect ratio", function(v) return v == "no" and "auto" or notices.clean(v) end) },
    { "deband", "native", labelled("Deband", on_off) },
    { "deinterlace", "native", labelled("Deinterlace", function(v) return on_off(v) or notices.clean(v) end) },
    { "sub-ass-override", "string", labelled("Subtitle styles", notices.clean) },
    { "sub-ass-use-video-data", "string", labelled("Subtitles use video data", notices.clean) },
    { "ontop", "bool", labelled("On top", on_off) },
    { "hwdec", "string", labelled("Hardware decoding", function(v) return on_off(v) or notices.clean(v) end) },
}
M.PROPS = PROPS

-- True when nothing should be told now: a file loading, or a click on
-- suji a moment ago.
local function quiet(now)
    return loading or now - settled_at < SETTLE or now - state.own_change < OWN
end

-- No notices of properties for seconds (HUSH when it is not a number), from
-- now: a change in that time is never told, not even later. It only makes a
-- hush in progress longer; 0 or less ends it. The controls on a seek and
-- the other notices go on.
function M.hush(seconds)
    local n = tonumber(seconds)
    if not n or n ~= n or n == math.huge or n == -math.huge then n = HUSH end
    if n <= 0 then hush_until = -math.huge; return end
    hush_until = math.max(hush_until, mp.get_time() + math.min(n, MAX_HUSH))
end

local function changed(p, first, v)
    if first.value then first.value = false; return end -- the value it had: no change
    local now = mp.get_time()
    if v == nil or quiet(now) or now < hush_until or (p[4] and now - key_seek > AFTER_SEEK) then return end
    local label, value = p[3](v)
    if label then notices.show(label, value, "info", opts.message_duration) end
end

local function watch(on)
    for _, h in ipairs(handles) do modules.unwatch(h) end
    handles = {}
    if not on then return end
    for _, p in ipairs(PROPS) do
        -- The first delivery is the value of now: at once when the
        -- property is watched already, else when mpv sends it.
        local first = { value = true }
        handles[#handles + 1] = modules.watch(p[1], p[2], function(v) changed(p, first, v) end)
    end
end

-- osd-level ------------------------------------------------------------------------

-- A 0 the user writes while suji holds osd-level changes nothing, so no
-- observer sees it: at quit suji still writes the saved level over it.
local function give_back()
    if not held then return end
    held = false
    watch(false)
    if mp.get_property_number("osd-level") == 0 then mp.set_property_number("osd-level", saved) end
end

-- Take osd-level or give it back, as enabled and messages say now. Called
-- at start and when either option changes.
function M.update()
    if not (opts.enabled and opts.messages) then return give_back() end
    if held then return end
    local level = mp.get_property_number("osd-level")
    if not level or level == 0 then return end -- the user wants no messages
    saved, held = level, true
    mp.set_property_number("osd-level", 0)
    watch(true)
end

-- mpv quits: the user's level back.
function M.quit() give_back() end

-- True while suji holds osd-level.
function M.held() return held end

-- Someone else set osd-level: it is theirs now (suji only ever writes 0,
-- and its own value back when it lets go).
modules.watch("osd-level", "number", function(v)
    if held and v and v ~= 0 then
        held = false
        watch(false)
    end
end)

-- Seeks --------------------------------------------------------------------------

-- fn() runs on a seek with a key (any seek that was not suji's, a loop's
-- or a new file's) while suji holds osd-level.
function M.on_seek(fn) seek_listener = fn end

-- A seek made by loop-file at the end of the file, or by an A-B loop at
-- its end: mpv shows no bar for those. Read only on a seek.
local function looped()
    local t = state.time
    if type(t) ~= "number" then return false end
    local a, b = mp.get_property_native("ab-loop-a"), mp.get_property_native("ab-loop-b")
    if type(a) == "number" and type(b) == "number" and t >= b - LOOP_MARGIN then return true end
    return loop(mp.get_property_native("loop-file")) ~= "off" and state.has_timeline()
        and t >= state.duration - LOOP_MARGIN
end

mp.register_event("seek", function()
    local now = mp.get_time()
    if not held or quiet(now) or looped() then return end
    key_seek = now
    if opts.debug then msg.info("seek with a key: the controls come up") end
    if seek_listener then seek_listener() end
end)

local function settle()
    if loading then loading, settled_at = false, mp.get_time() end
end
mp.register_event("start-file", function() loading = true end)
mp.register_event("end-file", function() loading = true end)
mp.register_event("playback-restart", settle)
-- The last file ended or failed: nothing will play, the tracks go now.
modules.watch("idle-active", "native", function(v) if v == true then settle() end end)

return M
