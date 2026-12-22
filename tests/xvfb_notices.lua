-- Real test of suji's own messages in a virtual X display (see
-- tests/run.sh), with mpv's terminal OSD forced on, so run.sh can tell
-- what mpv itself shows. At start suji must have set osd-level=0. Then F1,
-- bound in the test's input.conf to "add volume 7", must give suji's
-- notice and not mpv's "Volume: 107%" (run.sh reads both); a message of
-- this script with mp.osd_message must still show; a suji-message of
-- several lines and suji-message-clear must not fail; a walk
-- with sub-step gives cards of sub-delay, and none after suji-quiet; a seek
-- with a key
-- (RIGHT, mpv's default binding) must bring suji's controls up (suji says
-- so with debug=yes); messages=no and yes at run time must give the level
-- back and take it again; and when mpv quits the level must be back.
-- Playing, not paused: paused, the controls are always up.

local msg = require "mp.msg"

local done = false

local function finish(ok, text)
    if done then return end
    done = true
    if ok then msg.info("xvfb-notices: ok " .. text) else msg.error("xvfb-notices: FAIL " .. text) end
    mp.commandv("quit", ok and "0" or "1")
end

local function level() return mp.get_property_number("osd-level") end

local steps = {}
local function after(dt, fn) steps[#steps + 1] = { dt, fn } end
local function run(i)
    local s = steps[i]
    if not s or done then return end
    mp.add_timeout(s[1], function()
        if done then return end
        s[2]()
        run(i + 1)
    end)
end

-- Past suji's wait after a new file starts playing.
after(1.5, function()
    if level() ~= 0 then finish(false, "osd-level at start: " .. tostring(level())) end
end)
after(0.1, function() mp.commandv("keypress", "F1") end)
after(0.5, function() mp.osd_message("other-script-osd", 2) end)
-- Three lines, measured by libass, and taken away.
after(0.2, function()
    mp.commandv("script-message-to", "suji", "suji-message", "One\n" .. ("words "):rep(40), "success", "600")
end)
after(0.3, function() mp.commandv("script-message-to", "suji", "suji-message-clear") end)
-- A walk through the subtitles with sub-step, which moves sub-delay, and
-- back: with suji-quiet no card, without it a card (run.sh looks for both
-- after each mark).
local function walk(mark, before)
    after(1.5, function()
        msg.info("xvfb-notices: " .. mark)
        before()
        mp.commandv("sub-step", "1")
        mp.commandv("sub-step", "1")
    end)
    after(0.2, function() msg.info("xvfb-notices: sub-delay " .. mp.get_property("sub-delay")) end)
    after(0, function() mp.set_property_number("sub-delay", 0) end)
end
after(0.1, function() mp.commandv("sub-add", mp.get_opt("xvfb_notices-sub")) end)
walk("quiet walk", function() mp.commandv("script-message-to", "suji", "suji-quiet") end)
walk("loud walk", function() end)
after(0.5, function() mp.commandv("keypress", "RIGHT") end)
after(0.5, function() mp.commandv("change-list", "script-opts", "append", "suji-messages=no") end)
after(0.2, function()
    if level() ~= 1 then finish(false, "osd-level with messages=no: " .. tostring(level())) end
    mp.commandv("change-list", "script-opts", "append", "suji-messages=yes")
end)
after(0.2, function()
    if level() ~= 0 then finish(false, "osd-level with messages=yes again: " .. tostring(level())) end
end)
after(0.1, function() finish(true, "osd-level 0 at start, 1 with messages=no, 0 again with yes") end)

-- At quit suji gives the level back in its own shutdown, which may come
-- after this one: wait for it a little.
mp.register_event("shutdown", function()
    local v
    for _ = 1, 40 do
        v = level()
        if v == 1 then break end
        os.execute("sleep 0.05")
    end
    msg.info("xvfb-notices: osd-level at quit " .. tostring(v))
end)

mp.register_event("file-loaded", function() run(1) end)
mp.add_timeout(30, function() finish(false, "timed out") end)
