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
T.eq(N.seconds("1e9"), 60, "seconds: at most 60")
T.eq(N.seconds("0.01"), 0.1, "seconds: at least 0.1")

-- Geometry: centred at the top, below the title only when it would cover it.
local b = N.box({ w = 1280, h = 720, scale = 1 }, 100, nil)
T.near(b.x1 - b.x0, 141, "box: the text, the stripe and the paddings")
T.near((b.x0 + b.x1) / 2, 640, "box: centred")
T.eq(b.y0, 24, "box: at the top, as the title")
T.eq(b.y1 - b.y0, 36, "box: 36 px tall")
T.near(b.tx, b.x0 + 27, "box: the text after the stripe")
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

T.done("test_notices")
