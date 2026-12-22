-- suji's own messages: the card (core/notices.lua), osd-level taken and
-- given back, the notices of properties and the controls on a seek with
-- a key (core/osd.lua), and the suji-message message, driven through
-- main.lua and the fake mp.
local T = require "lib"

local function start(script_opts, props)
    T.unload()
    props = props or {}
    props["mpv-version"] = "mpv v0.40.0"
    if props["osd-level"] == nil then props["osd-level"] = 1 end
    mp = T.fake_mp(props)
    mp.script_opts = script_opts
    dofile("suji/main.lua")
    mp.fire("osd-dimensions", { w = 1280, h = 720 })
    mp.fire("display-hidpi-scale", nil)
    mp.fire("duration", 100)
    mp.fire("pause", false)
    mp.fire("time-pos", 50)
    mp.mouse(0, 0, false) -- the cursor outside the window
    mp.advance(1)
    return mp
end

local function notices() return package.loaded["core.notices"] end
local function painted() return mp.updates[#mp.updates] and mp.updates[#mp.updates].data or "" end
-- The first value of a property is what it is, not a change.
local function base(name, v) mp.props[name] = v; mp.fire(name, v) end
local function set(name, v)
    mp.props[name] = v
    mp.fire(name, v)
    mp.advance(0.05)
end
-- Wait until the card is gone (its time, the fade and a margin).
local function wait_gone() mp.advance(5) end
local function card_text() return notices().shown() and painted() or "" end
local function has(s, part) return s:find(part, 1, true) ~= nil end
-- suji-message from another script, painted.
local function say(...)
    mp.send("suji-message", ...)
    mp.advance(0.05)
end

-- Pure parts ----------------------------------------------------------------
start()
local N = notices()
T.eq(N.clean(nil), nil, "clean: no text")
T.eq(N.clean(42), nil, "clean: not a string")
T.eq(N.clean("   "), nil, "clean: only spaces")
T.eq(N.clean("  Saved  "), "Saved", "clean: spaces around go")
T.eq(N.clean("one\ntwo\tthree"), "one two three", "clean: one line")
T.eq(N.clean("a\27[31mb"), "a?[31mb", "clean: control characters show as ?")
T.eq(N.clean("x" .. ("\195\169"):rep(200)), "x" .. ("\195\169"):rep(119), "clean: at most 120 characters, whole")
T.eq(N.clean("\226\128\174evil"), "???evil", "clean: bidi overrides show as ?")
T.eq(N.kind("warn"), "warn", "kind: warn")
T.eq(N.kind("bogus"), "info", "kind: anything else is info")
T.eq(N.kind(nil), "info", "kind: none is info")
T.eq(N.seconds(nil), 1.5, "seconds: none, the option")
T.eq(N.seconds("3"), 3, "seconds: a number in a string")
T.eq(N.seconds("nan"), 1.5, "seconds: NaN, the option")
T.eq(N.seconds("-1"), 1.5, "seconds: negative, the option")
T.eq(N.seconds("inf"), 1.5, "seconds: infinite, the option")
T.eq(N.seconds("600"), 600, "seconds: 600")
T.eq(N.seconds("1e9"), 600, "seconds: at most 600")
T.eq(N.seconds("0.01"), 0.1, "seconds: at least 0.1")

-- The text of a suji-message.
T.eq(N.clean_message(nil), nil, "clean_message: no text")
T.eq(N.clean_message(" \n\t\r\n "), nil, "clean_message: only spaces and line breaks")
T.eq(N.clean_message("  Saved  "), "Saved", "clean_message: spaces around go")
T.eq(N.clean_message("one\r\ntwo\n\n  \nthree\tx"), "one\ntwo\nthree x", "clean_message: lines, no empty ones, tabs as spaces")
T.eq(N.clean_message("a\nb\nc\nd"), "a\nb\nc\226\128\166", "clean_message: a fourth line is left out, with …")
T.eq(N.clean_message("a\nb\nc\n \n"), "a\nb\nc", "clean_message: an empty fourth one is nothing left out")
T.eq(N.clean_message("a\27[1m\nb\226\128\174"), "a?[1m\nb???", "clean_message: control characters and bidi show as ?")
T.eq(N.clean_message(("\195\169"):rep(300)), ("\195\169"):rep(300), "clean_message: 300 characters, whole")
T.eq(N.clean_message(("\195\169"):rep(301)), ("\195\169"):rep(299) .. "\226\128\166", "clean_message: 301: 299 and …")
T.eq(N.clean_message(("a"):rep(300) .. (" \n"):rep(50)), ("a"):rep(300), "clean_message: only spaces past 300: nothing left out")
T.eq(N.clean_message(("a"):rep(298) .. " \nbcd"), ("a"):rep(298) .. "\226\128\166",
    "clean_message: … right after the text, not on a line of its own")
T.eq(N.clean_message("a\nb\nc\n" .. ("d"):rep(400)), "a\nb\nc\226\128\166", "clean_message: too many lines and characters: one …")
T.eq(N.clean_message("a\nb\nc\226\128\166\nd"), "a\nb\nc\226\128\166", "clean_message: never two …")
T.eq(N.clean_message((" "):rep(300) .. "\n\tHello"), "Hello", "clean_message: the space before the text does not count")
T.eq(N.clean_message(("\128"):rep(1200)), ("?"):rep(299) .. "\226\128\166", "clean_message: 300 also when broken bytes show as ?")
T.eq(N.clean_message(("\226\128\174"):rep(200)), ("?"):rep(299) .. "\226\128\166", "clean_message: and bidi overrides")
T.eq(N.clean_message((" "):rep(4095) .. "\195\169"), nil, "clean_message: nothing in the first 4 KiB")
T.eq(N.clean_message((" "):rep(4094) .. "a\195\169"), "a\226\128\166", "clean_message: a character cut at 4 KiB goes whole")
do
    local huge = (" "):rep(32 * 1024 * 1024) .. "x"
    local spaces = "a" .. (" "):rep(4000) .. "b"
    local t0 = os.clock()
    T.eq(N.clean_message(huge), nil, "clean_message: 32 MiB of spaces")
    N.clean_message(spaces)
    T.check(os.clock() - t0 < 0.05, ("and they cost little (%.3f s)"):format(os.clock() - t0))
end

-- Wrapping, with every character 10 px wide.
local text = require "core.text"
local function wrap(t, w) return table.concat(text.wrap(t, w, 3, function(l) return 10 * text.len(l) end), "|") end
T.eq(wrap("one two", 70), "one two", "wrap: it fits")
T.eq(wrap("one two three", 70), "one two|three", "wrap: from a space, the word that ends at the edge stays")
T.eq(wrap("one two three", 60), "one|two|three", "wrap: a word that does not fit goes to the next line")
T.eq(wrap("a\nb c", 100), "a|b c", "wrap: a line break")
T.eq(wrap("abcdefghij", 40), "abcd|efgh|ij", "wrap: a word wider than a line is cut")
T.eq(wrap("ab cdefghij", 40), "ab|cdef|ghij", "wrap: a long word after a short one starts its own line")
T.eq(wrap(("\227\129\130"):rep(7), 30), ("\227\129\130"):rep(3) .. "|" .. ("\227\129\130"):rep(3) .. "|\227\129\130",
    "wrap: Japanese, between characters")
T.eq(wrap("one two three four five", 50), "one|two|thre\226\128\166", "wrap: too much for three lines: cut, with …")
T.eq(wrap("one two\nx\nyy", 50), "one|two|x\226\128\166", "wrap: a line break past the third line: … too")
T.eq(wrap("one two\nabcde\nyy", 50), "one|two|abcd\226\128\166", "wrap: … takes the place of what does not fit")
T.eq(wrap("one two\nabcd\226\128\166\nyy", 50), "one|two|abcd\226\128\166", "wrap: never two …")
T.eq(wrap("abc", 5), "a|b|", "wrap: narrower than a character: it ends all the same")

-- Geometry: centred at the top, below the title only when it would cover it.
local b = N.box({ w = 1280, h = 720, scale = 1 }, 100, nil)
T.near(b.x1 - b.x0, 141, "box: the text, the stripe and the paddings")
T.near((b.x0 + b.x1) / 2, 640, "box: centred")
T.eq(b.y0, 24, "box: at the top, as the title")
T.eq(b.y1 - b.y0, 36, "box: 36 px tall")
T.near(b.tx, b.x0 + 27, "box: the text after the stripe")
b = N.box({ w = 1280, h = 720, scale = 1 }, 100, nil, 3)
T.eq(b.y1 - b.y0, 76, "box: three lines, 40 px taller")
T.eq(b.cy, 62, "box: its middle")
b = N.box({ w = 1280, h = 720, scale = 1 }, 100, { x0 = 32, x1 = 300, y0 = 24, y1 = 70 })
T.eq(b.y0, 24, "box: a short title is far: it stays at the top")
b = N.box({ w = 1280, h = 720, scale = 1 }, 100, { x0 = 32, x1 = 1248, y0 = 24, y1 = 70 })
T.eq(b.y0, 80, "box: a long title: below it")
b = N.box({ w = 1280, h = 720, scale = 2 }, 100, nil)
T.eq(b.y0, 48, "box: scale 2, twice as far down")
T.eq(b.y1 - b.y0, 72, "box: scale 2, twice as tall")
T.near(b.x1 - b.x0, 182, "box: scale 2, the paddings double, the text is measured")
b = N.box({ w = 200, h = 200, scale = 1 }, 500, nil)
T.near(b.x1 - b.x0, 160, "box: never wider than the window less the sides")

-- osd-level taken and given back ----------------------------------------------
start()
T.eq(mp.props["osd-level"], 0, "start: suji sets osd-level=0")
T.eq(package.loaded["core.osd"].held(), true, "start: and holds it")
mp.set_opts({ enabled = false })
T.eq(mp.props["osd-level"], 1, "enabled=no: the user's level back")
mp.set_opts({ enabled = true })
T.eq(mp.props["osd-level"], 0, "enabled=yes: 0 again")
mp.set_opts({ messages = false })
T.eq(mp.props["osd-level"], 1, "messages=no: the user's level back")
mp.set_opts({ messages = true })
T.eq(mp.props["osd-level"], 0, "messages=yes: 0 again")
mp.emit("shutdown")
T.eq(mp.props["osd-level"], 1, "quit: the user's level back")

start({}, { ["osd-level"] = 3 })
T.eq(mp.props["osd-level"], 0, "level 3: taken")
mp.emit("shutdown")
T.eq(mp.props["osd-level"], 3, "level 3: given back as it was")

-- The user's own 0: suji takes nothing and tells nothing.
start({}, { ["osd-level"] = 0 })
local writes = 0
local set_number = mp.set_property_number
mp.set_property_number = function(name, v)
    if name == "osd-level" then writes = writes + 1 end
    return set_number(name, v)
end
T.eq(package.loaded["core.osd"].held(), false, "the user's 0: not held")
base("volume", 100)
set("volume", 107)
T.eq(notices().shown(), false, "the user's 0: no notice of the volume")
mp.set_opts({ messages = false })
mp.emit("shutdown")
T.eq(mp.props["osd-level"], 0, "the user's 0: still 0")
T.eq(writes, 0, "the user's 0: never written")

-- Someone else sets osd-level while suji holds it: it is theirs.
start()
base("volume", 100)
mp.set_property_number("osd-level", 3) -- the O key
T.eq(package.loaded["core.osd"].held(), false, "O key: suji lets go")
set("volume", 107)
T.eq(notices().shown(), false, "O key: mpv shows the volume, not suji")
mp.emit("shutdown")
T.eq(mp.props["osd-level"], 3, "O key: their value stays at quit")

-- No properties watched while not held: one observer each, only then.
start({ messages = false })
T.eq(mp.observed["sub-delay"], nil, "messages=no: sub-delay not observed")
mp.set_opts({ messages = true })
T.eq(mp.live("sub-delay"), 1, "messages=yes: observed")
mp.set_opts({ messages = false })
T.eq(mp.live("sub-delay"), 0, "messages=no again: not observed any more")

-- Notices of properties ----------------------------------------------------------
start()
T.eq(mp.active_timers(), 0, "no timers at rest")
base("volume", 100)
T.eq(notices().shown(), false, "the first value is no change")
set("volume", 107)
T.check(has(card_text(), "Volume ") and has(card_text(), "107%"), "volume: Volume 107%")
mp.advance(0.3)
T.eq(mp.active_timers(), 1, "one timer while the card is up, after the fade")
T.check(has(card_text(), "\\an4"), "the text is left aligned after the stripe")
mp.advance(1)
T.eq(notices().shown(), true, "still there after 1 s")
wait_gone()
T.eq(notices().shown(), false, "gone after message_duration and the fade")
T.eq(mp.active_timers(), 0, "no timers once it is gone")

-- One card at a time: the new one replaces the old at once.
set("volume", 108)
base("mute", false)
set("mute", true)
T.check(has(card_text(), "Mute") and not has(card_text(), "108"), "mute replaces the volume")
T.eq(select(2, card_text():gsub("\\an4", "")), 1, "one card, not two")
set("mute", false)
T.check(has(card_text(), "Unmute"), "unmute")
wait_gone()

-- Formats.
local function shows(name, first, v, want, why)
    base(name, first)
    set(name, v)
    T.check(has(card_text(), want), ("%s (got %s)"):format(why, card_text():match("}([^{]*)$") or ""))
    wait_gone()
end
shows("speed", 1, 1.25, "1.25\195\151", "speed: 1.25×")
shows("sub-delay", 0, 0.1, "+100 ms", "sub-delay: +100 ms")
shows("audio-delay", 0, -0.05, "-50 ms", "audio-delay: -50 ms")
shows("contrast", 0, 1, "+1", "contrast: +1")
shows("hwdec", "no", "auto", "Hardware decoding", "hwdec: its label")
shows("hwdec", "auto", "no", "off", "hwdec no: off")
shows("video-rotate", 0, 90, "90\194\176", "video-rotate: 90°")
shows("video-scale-x", 1, 1.01, "1.01", "video-scale-x: 1.01")
shows("video-align-y", 0, -0.01, "-0.01", "video-align-y: -0.01")
shows("sub-visibility", true, false, "Subtitles hidden", "sub-visibility")
shows("loop-file", false, "inf", "on", "loop-file inf: on")
mp.props["track-list"] = {
    { type = "audio", id = 1, lang = "jpn" },
    { type = "audio", id = 2, lang = "eng", title = "Commentary\nlong" },
    { type = "sub", id = 1 },
}
shows("aid", 1, 2, "Commentary long (English)", "aid: the title, made one line, and the language, as in the menus")
shows("aid", 2, 1, "Japanese", "aid: no title, the name of the language")
shows("sid", 1, false, "Subtitles off", "sid off")
base("sid", false)
set("sid", 1)
T.check(has(card_text(), "Track 1"), "sid: Track N without title or language")
wait_gone()
mp.props["ab-loop-b"] = "no"
mp.props["ab-loop-a"] = 5
base("ab-loop-a", "no")
set("ab-loop-a", 5)
T.check(has(card_text(), "A-B loop from") and has(card_text(), "00:05"), "ab-loop: from a")
mp.props["ab-loop-a"], mp.props["ab-loop-b"] = "no", "no"
set("ab-loop-a", "no")
T.check(has(card_text(), "A-B loop off"), "ab-loop: off")
wait_gone()

-- Nothing from suji's own controls: the wheel on the volume.
mp.mouse(94, 680)
mp.advance(0.1)
T.check(mp.bindings["suji-wheel-up"] ~= nil, "the wheel is bound over the volume")
mp.bindings["suji-wheel-up"].fn()
set("volume", 113)
T.eq(notices().shown(), false, "the wheel on suji: no notice")
mp.advance(1)
set("volume", 120)
T.eq(notices().shown(), true, "a key a moment later: a notice")
wait_gone()
-- A choice in a menu, with the keys too, is suji's own.
mp.mouse(0, 0, false)
mp.advance(3)
mp.send("open-menu", T.json({ type = "t", items = { { title = "x", value = { "set", "speed", "2" } } } }))
mp.advance(0.5)
mp.bindings["suji-menu-down"].fn()
mp.bindings["suji-menu-enter"].fn()
set("speed", 2)
T.eq(notices().shown(), false, "a menu choice with Enter: no notice")
mp.advance(3)

-- Nothing while a file loads.
mp.emit("start-file")
set("aid", 1)
T.eq(notices().shown(), false, "loading: no notice of the track")
mp.emit("playback-restart")
set("aid", 2)
T.eq(notices().shown(), false, "just played: still settling")
mp.advance(1)
set("aid", 1)
T.eq(notices().shown(), true, "settled: a notice")
wait_gone()
-- The last file ends: its tracks go, with no notice, and mpv is idle.
mp.emit("end-file")
set("aid", false)
set("sid", false)
T.eq(notices().shown(), false, "end of the file: no Audio off")
mp.fire("idle-active", true)
set("vid", false)
T.eq(notices().shown(), false, "idle: still settling")
mp.advance(1)
set("volume", 70)
T.eq(notices().shown(), true, "idle, settled: a key gives a notice")
wait_gone()
mp.fire("idle-active", false)

-- A chapter only after a seek with a key.
mp.props["chapter-list"] = { { title = "One", time = 0 }, { title = "Two", time = 10 }, { title = "Three", time = 20 } }
base("chapter", 0)
set("chapter", 1)
T.eq(notices().shown(), false, "chapter: playing into it, no notice")
mp.emit("seek")
set("chapter", 2)
T.check(has(card_text(), "Chapter 3/3") and has(card_text(), "Three"), "chapter: after a seek, Chapter 3/3 Three")
wait_gone()

-- Picture in picture: no cards, and the one on screen goes.
mp.props["current-window-scale"] = 1
set("volume", 100)
T.eq(notices().shown(), true, "a card")
mp.bindings.pip.fn()
T.eq(notices().shown(), false, "picture in picture: it goes at once")
mp.advance(1)
set("volume", 90)
T.eq(notices().shown(), false, "picture in picture: no cards")
mp.bindings.pip.fn()
mp.advance(1)
set("volume", 80)
T.eq(notices().shown(), true, "back: cards again")
wait_gone()

-- The controls on a seek with a key -------------------------------------------------
start({ hide_delay = 1 })
local mouse = package.loaded["core.mouse"]
mp.advance(2)
T.eq(mouse.target(mp.now), 0, "the cursor outside: hidden")
mp.emit("seek")
T.eq(mouse.target(mp.now), 1, "a seek with a key: the controls come up")
T.check(painted() ~= "" and has(painted(), "\\an7"), "and are painted")
mp.advance(0.5)
T.eq(mouse.target(mp.now), 1, "still up within hide_delay")
mp.advance(0.7)
T.eq(mouse.target(mp.now), 0, "hidden after hide_delay, with the cursor outside the window")
mp.advance(0.5)
T.eq(mp.active_timers(), 0, "no timers left once faded")
-- A seek made by suji (a click on the timeline) is not one with a key.
mp.mouse(640, 690)
mp.advance(3)
mp.mouse(640, 690, false)
mp.advance(3)
package.loaded["core.state"].own_change = mp.get_time()
mp.emit("seek")
T.eq(mouse.target(mp.now), 0, "a seek right after a click on suji: nothing")
mp.advance(1)
-- A loop going back to the start.
mp.props["loop-file"] = "inf"
mp.fire("time-pos", 99.6)
mp.emit("seek")
T.eq(mouse.target(mp.now), 0, "loop-file at the end: nothing")
mp.props["loop-file"] = false
mp.props["ab-loop-a"], mp.props["ab-loop-b"] = 10, 20
mp.fire("time-pos", 19.8)
mp.emit("seek")
T.eq(mouse.target(mp.now), 0, "an A-B loop at its end: nothing")
mp.fire("time-pos", 15)
mp.emit("seek")
T.eq(mouse.target(mp.now), 1, "inside the A-B loop, a key: up")
mp.advance(2)
-- messages=no: mpv's bar, not suji's controls.
mp.set_opts({ messages = false })
mp.emit("seek")
T.eq(mouse.target(mp.now), 0, "messages=no: nothing")
-- The user's 0: nothing either.
start({}, { ["osd-level"] = 0 })
mp.emit("seek")
T.eq(package.loaded["core.mouse"].target(mp.now), 0, "the user's 0: nothing on a seek")

-- suji-message ----------------------------------------------------------------------
start()
say("Saved", "success", "3")
T.check(has(card_text(), "Saved"), "suji-message: the text")
T.check(has(card_text(), "&H7AC755&"), "success: a green stripe")
mp.advance(2.5)
T.eq(notices().shown(), true, "its own seconds: still there at 2.5 s")
say("Oops", "error")
T.check(has(card_text(), "Oops") and not has(card_text(), "Saved"), "a new one replaces it at once")
T.check(has(card_text(), "&H4B53E5&"), "error: a red stripe")
wait_gone()
say("Careful", "warn")
T.check(has(card_text(), "&H34B2F2&"), "warn: an amber stripe")
wait_gone()
mp.set_opts({ accent = "ff8800" })
say("Hi", "bogus")
T.check(has(card_text(), "&H0088FF&"), "an unknown type is info: the accent")
wait_gone()
say("{\\b1}x")
T.check(has(card_text(), "\\{\\\226\128\139b1\\}x"), "ASS in the text is escaped")
wait_gone()
local logs = #mp.logs
say("")
T.eq(notices().shown(), false, "no text: nothing")
T.eq(#mp.logs, logs + 1, "no text: one warning")
say("Tag")
say("Tag")
mp.advance(0.3)
T.eq(mp.active_timers(), 1, "the same card twice: one timer")
wait_gone()
-- With messages=no or suji turned off, mpv shows the text.
mp.set_opts({ messages = false })
say("Plain", "warn", "2")
T.eq(notices().shown(), false, "messages=no: no card")
T.eq(mp.osd[#mp.osd] and mp.osd[#mp.osd][1], "Plain", "messages=no: mp.osd_message")
T.eq(mp.osd[#mp.osd] and mp.osd[#mp.osd][2], 2, "messages=no: with its seconds")
mp.set_opts({ messages = true, enabled = false })
say("Off")
T.eq(mp.osd[#mp.osd] and mp.osd[#mp.osd][1], "Off", "enabled=no: mp.osd_message")
mp.set_opts({ enabled = true })
say("On")
T.eq(notices().shown(), true, "on again: a card")
mp.set_opts({ enabled = false })
T.eq(notices().shown(), false, "turned off: the card goes at once")
mp.advance(0.1)
T.eq(mp.active_timers(), 0, "and its timer")

-- Lines, seconds and suji-message-clear ------------------------------------------------
-- The fake mp cannot measure: a character counts 0.55 x 15 = 8.25 px, so 67
-- of them fit in the 560 px of a line.
local function ys() -- the centre of each line of text
    local t = {}
    for y in card_text():gmatch("\\an4\\pos%([%d.]+,([%d.]+)%)") do t[#t + 1] = y end
    return table.concat(t, " ")
end
-- The box of the drawing in colour c at alpha a: x0, y0, x1, y1.
local function drawn(c, a)
    local m = card_text():match("\\1c" .. c .. "\\1a" .. a .. "\\p3}([^{]*)")
    local x0, x1, y0, y1 = math.huge, -math.huge, math.huge, -math.huge
    for x, y in m:gmatch("(%-?%d+) (%-?%d+)") do
        x, y = x / 4, y / 4
        x0, x1, y0, y1 = math.min(x0, x), math.max(x1, x), math.min(y0, y), math.max(y1, y)
    end
    return x0, y0, x1, y1
end
local function panel() return drawn("&H000000&", "&H66&") end -- the black one
start()
-- One line: the same card, to the byte, as suji's own of one line.
notices().show("Saved", nil, "success", 3)
mp.advance(1)
local own = card_text()
wait_gone()
mp.send("suji-message", "Saved", "success", "3")
mp.advance(1)
T.check(own ~= "" and card_text() == own, "one line: drawn as suji's own card")
local x0, y0, x1, y1 = panel()
T.eq(y1 - y0, 36, "one line: 36 px tall")
wait_gone()
-- Three lines.
mp.send("suji-message", "One\nLonger line\r\nThree", "warn", "3")
mp.advance(1)
T.eq(ys(), "42.0 62.0 82.0", "three lines, 20 px apart, the first where a single one goes")
x0, y0, x1, y1 = panel()
T.eq(y1 - y0, 76, "three lines: 76 px tall")
T.near(x1 - x0, 41 + 11 * 8.25, "as wide as the longest line", 0.5)
T.near((x0 + x1) / 2, 640, "centred", 0.5)
for x in card_text():gmatch("\\an4\\pos%(([%d.]+),") do T.near(tonumber(x), x0 + 27, "each line starts at the left", 0.2) end
local _, s0, _, s1 = drawn("&H34B2F2&", "&H00&")
T.eq(s0 .. " " .. s1, "34 90", "the stripe goes from the first line to the last")
T.eq(mp.active_timers(), 1, "one timer")
wait_gone()
-- Too wide: wrapped at 560 px, and only when something changes.
mp.send("suji-message", ("word "):rep(20), nil, "60")
mp.advance(1)
T.eq(ys(), "42.0 62.0", "100 characters: two lines")
x0, y0, x1, y1 = panel()
T.check(x1 - x0 <= 41 + 560, "never wider than 560 px of text")
local probes = mp.probes
local request = package.loaded["core.painter"].request
for _ = 1, 5 do request(); mp.advance(0.1) end
T.eq(mp.probes, probes, "nothing measured again on a repaint")
mp.fire("osd-dimensions", { w = 300, h = 720 })
mp.advance(0.1)
T.check(mp.probes > probes, "a narrower window: measured again")
T.eq(ys(), "42.0 62.0 82.0", "and wrapped to it")
T.check(has(card_text(), "\226\128\166"), "what does not fit in three lines: …")
probes = mp.probes
mp.fire("osd-font", "Other")
request()
mp.advance(0.1)
T.check(mp.probes > probes, "another font: measured again")
mp.fire("osd-dimensions", { w = 1280, h = 720 })
mp.send("suji-message-clear")
mp.advance(1)
T.eq(notices().shown(), false, "clear: gone")
-- At scale 2 everything doubles, the width to wrap at too.
mp.fire("osd-dimensions", { w = 2560, h = 1440 })
mp.fire("display-hidpi-scale", 2)
mp.send("suji-message", ("word "):rep(20), "warn", "60")
mp.advance(1)
T.eq(ys(), "84.0 124.0", "scale 2: the same two lines, 40 px apart")
x0, y0, x1, y1 = panel()
T.eq(y0 .. " " .. y1, "48 160", "scale 2: the card")
T.check(x1 - x0 > 82 + 560 and x1 - x0 <= 82 + 1120, "scale 2: up to 1120 px of text")
_, s0, _, s1 = drawn("&H34B2F2&", "&H00&")
T.eq(s0 .. " " .. s1, "68 140", "scale 2: the stripe")
mp.fire("display-hidpi-scale", 1)
mp.fire("osd-dimensions", { w = 1280, h = 720 })
mp.send("suji-message-clear")
mp.advance(1)
-- suji's own cards: still one line.
notices().show(("word "):rep(60))
mp.advance(0.3)
T.eq(ys(), "42.0", "suji's own card: one line, cut")
wait_gone()

-- Up to 600 s; the option of the user, up to 60.
mp.send("suji-message", "Long", nil, "600")
mp.advance(599)
T.eq(notices().shown(), true, "600 s: still there at 599")
mp.advance(2)
T.eq(notices().shown(), false, "and gone after them")
mp.send("suji-message", "Longer", nil, "5000")
mp.advance(599)
T.eq(notices().shown(), true, "over 600 s: 600")
mp.advance(2)
T.eq(notices().shown(), false, "and not more")
mp.set_opts({ message_duration = 100 })
T.eq(package.loaded["core.options"].message_duration, 60, "message_duration: at most 60")
mp.set_opts({ message_duration = 1.5 })

-- suji-message-clear: the card of a script, with the fade.
mp.send("suji-message", "Loading", nil, "600")
mp.advance(1)
mp.send("suji-message-clear")
mp.advance(0.05)
T.eq(notices().shown(), true, "clear: it fades out")
mp.advance(0.3)
T.eq(notices().shown(), false, "and goes")
T.eq(mp.active_timers(), 0, "clear: no timer left")
-- Nothing on screen: nothing happens.
local n_logs, n_osd, n_updates = #mp.logs, #mp.osd, #mp.updates
mp.send("suji-message-clear")
mp.advance(1)
T.eq(#mp.logs, n_logs, "clear with nothing: no word in the log")
T.eq(#mp.osd, n_osd, "clear with nothing: mpv's text is left alone")
T.eq(#mp.updates, n_updates, "clear with nothing: nothing drawn")
-- suji's own card stays, and a long one does not come back after it.
base("volume", 100)
mp.send("suji-message", "Loading", nil, "600")
mp.advance(1)
set("volume", 107)
T.check(has(card_text(), "107%") and not has(card_text(), "Loading"), "suji's card takes the place of a long one")
mp.send("suji-message-clear")
mp.advance(0.5)
T.check(has(card_text(), "107%"), "clear: suji's own card stays")
wait_gone()
T.eq(notices().shown(), false, "the long one does not come back")
-- mpv's text, only while it can still be there.
mp.set_opts({ messages = false })
mp.send("suji-message", "One\nTwo", nil, "10")
T.eq(mp.osd[#mp.osd][1], "One\nTwo", "mp.osd_message: with its lines")
mp.advance(5)
mp.send("suji-message-clear")
T.eq(mp.osd[#mp.osd][1], "", "clear: mpv's text too")
n_osd = #mp.osd
mp.send("suji-message-clear")
T.eq(#mp.osd, n_osd, "clear again: nothing to take away")
mp.send("suji-message", "Three", nil, "10")
mp.advance(11)
n_osd = #mp.osd
mp.send("suji-message-clear")
T.eq(#mp.osd, n_osd, "clear after its seconds: the text there now is of another script")
T.eq(mp.active_timers(), 0, "no timers at rest")

-- The id: clear with one takes away only what came with it.
start()
local function up(...) -- a fresh card, on screen
    mp.send("suji-message", ...)
    mp.advance(0.5)
end
local function clear(...) mp.send("suji-message-clear", ...); mp.advance(0.5); return notices().shown() end
up("Loading", "", "", "hikari")
T.check(has(card_text(), "Loading") and has(card_text(), "&HFFFFFF&\\1a&H00&\\p3"), "an empty type is info")
T.eq(clear("other"), true, "clear with another id: it stays")
T.eq(clear("hikari"), false, "clear with its id: gone")
up("Loading", "", "", "hikari")
mp.advance(1.5)
T.eq(notices().shown(), false, "empty seconds: message_duration")
up("Loading", nil, "600", "hikari")
T.eq(clear(), false, "clear without id: a card with one goes too")
up("Loading", nil, "600", "hikari")
T.eq(clear(""), false, "an empty id is none")
up("Loading", nil, "600")
T.eq(clear("hikari"), true, "clear with an id: a card without one stays")
up("Loading", nil, "600", "hikari")
up("Another", nil, "600", "fansubs")
T.eq(clear("hikari"), true, "replaced by another script's: that one stays")
T.check(has(card_text(), "Another"), "and it is the other one")
T.eq(clear("fansubs"), false, "which goes with its own id")
base("volume", 100)
up("Loading", nil, "600", "hikari")
set("volume", 107)
T.eq(clear("hikari"), true, "replaced by suji's own: it stays")
wait_gone()
n_logs = #mp.logs
up("Loading", nil, "600", "bad id")
T.eq(notices().shown(), true, "a bad id: the card all the same")
T.eq(#mp.logs, n_logs + 1, "and one warning")
T.eq(clear("bad id"), true, "clear with a bad id: nothing goes")
T.eq(clear(("x"):rep(65)), true, "nor with one too long")
T.eq(#mp.logs, n_logs + 3, "a warning each")
T.eq(clear(), false, "it had no id: a plain clear takes it")
mp.set_opts({ messages = false })
up("Loading", nil, "600", "hikari")
n_osd = #mp.osd
clear("other")
T.eq(#mp.osd, n_osd, "mpv's text, another id: it stays")
clear("bad id")
T.eq(#mp.osd, n_osd, "a bad id: it stays")
clear("hikari")
T.eq(mp.osd[n_osd + 1] and mp.osd[n_osd + 1][1], "", "its id: it goes")
up("Loading", nil, "600")
n_osd = #mp.osd
clear("hikari")
T.eq(#mp.osd, n_osd, "mpv's text without an id: an id leaves it")
up("Loading", nil, "600", "hikari")
up("Another", nil, "600", "fansubs")
n_osd = #mp.osd
clear("hikari")
T.eq(#mp.osd, n_osd, "replaced by another script's: it stays")
clear()
T.eq(#mp.osd, n_osd + 1, "clear without id: any")

-- A long address goes to the next line, and is whole when it fits.
start()
local url = "https://example.org/" .. ("abcdefghi/"):rep(8) -- 100 characters
up("Could not open " .. url, "error")
local lines = {}
for l in (card_text() .. "\n"):gmatch("\\an4[^\n]*}([^}\n]*)\n") do lines[#lines + 1] = l end
T.eq(#lines, 3, "a long address: three lines")
T.eq(lines[1], "Could not open", "it starts on its own line")
T.eq((lines[2] or "") .. (lines[3] or ""), url, "and is there whole")
-- Over 300 characters that fit in the lines there are: … all the same.
start()
mp.probe_result = { x0 = 0, x1 = 100 } -- libass says 100 px, whatever the text
up(("i"):rep(301), nil, "600")
T.eq(ys(), "42.0", "301 narrow characters: they fit in one line")
T.check(has(card_text(), "}" .. ("i"):rep(299) .. "\226\128\166"), "and end in …")

-- suji-quiet: no notices of properties for a moment.
start()
base("sub-delay", 0)
local function quiet(...) mp.send("suji-quiet", ...) end
-- A change dt seconds from now: does it bring a card? Then all is still again.
local delay = 0
local function told(dt)
    mp.advance(dt)
    delay = delay + 0.1
    set("sub-delay", delay)
    local shown = notices().shown()
    notices().clear()
    return shown
end
local function rest() quiet("0"); mp.advance(1) end
T.eq(told(0), true, "without suji-quiet: a card")
mp.advance(1)
quiet()
T.eq(mp.active_timers(), 0, "suji-quiet: no timer")
T.eq(told(0), false, "suji-quiet: no card")
T.eq(told(0.8), false, "nor before its second is over")
mp.advance(0.3)
T.eq(notices().shown(), false, "over: no late card")
T.eq(told(0), true, "and the next change has one")
rest()
quiet("3")
T.eq(told(2.8), false, "3 s: quiet at 2.8")
T.eq(told(0.3), true, "3 s: not at 3.1")
rest()
quiet("100")
T.eq(told(4.8), false, "at most 5 s: quiet at 4.8")
T.eq(told(0.3), true, "at most 5 s: not at 5.1")
rest()
for _, v in ipairs({ "nan", "inf", "-inf", "soon", "" }) do
    quiet(v)
    T.eq(told(0.8), false, "'" .. v .. "' is 1 s: quiet at 0.8")
    T.eq(told(0.3), true, "'" .. v .. "' is 1 s: not at 1.1")
    rest()
end
for _, v in ipairs({ "0", "-2" }) do
    quiet("5")
    quiet(v)
    T.eq(told(0), true, v .. " ends it")
    rest()
end
quiet("4")
quiet("1")
T.eq(told(3.8), false, "a shorter one does not make it shorter")
rest()
quiet("1")
quiet("4")
T.eq(told(3.8), false, "a longer one makes it longer")
rest()
-- The rest goes on.
quiet("5")
for _, kind in ipairs({ "info", "error" }) do
    say("Mine", kind)
    T.check(has(card_text(), "Mine"), "suji-message meanwhile: " .. kind)
end
set("sub-delay", 9)
T.check(has(card_text(), "Mine"), "a card on screen stays, and is not replaced")
notices().show("Clipboard is empty", nil, "warn")
mp.advance(0.05)
T.check(has(card_text(), "Clipboard is empty"), "suji's other notices too")
notices().clear()
mp.emit("seek")
T.eq(package.loaded["core.mouse"].target(mp.now), 1, "and the controls on a seek")
mp.advance(5)
T.eq(mp.active_timers(), 0, "no timers at rest")

-- Below the title while the title is on screen.
start()
mp.fire("media-title", "A title long enough to reach the middle of the window and well past it, really long")
mp.mouse(640, 690)
mp.advance(1)
say("Hello")
mp.advance(0.05)
local y = tonumber(painted():match("\\pos%([%d.]+,([%d.]+)%)[^\n]*Hello"))
T.check(y and y > 80, "with a long title on screen, the card goes below it (y " .. tostring(y) .. ")")
mp.mouse(640, 690, false)
mp.advance(1.8)
say("Hello")
mp.advance(0.05)
y = tonumber(painted():match("\\pos%([%d.]+,([%d.]+)%)[^\n]*Hello"))
T.eq(y, 42, "without the title, at the top: its centre 42 px down")

-- Three lines too, over a title they would cover.
mp.mouse(640, 690)
mp.advance(1)
say("Hello\nthere\nyou")
y = tonumber(painted():match("\\pos%([%d.]+,([%d.]+)%)[^\n]*Hello"))
T.check(y and y > 80, "three lines go below the title too (y " .. tostring(y) .. ")")

T.done("test_notices")
