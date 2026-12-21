-- Mouse position, distance to the bar, the zone under the cursor and the
-- bindings. Zones come from the layout: the timeline's above the row and
-- one per module of the row. A module whose press returns true holds the
-- mouse until the button goes up (dragging); a module hears when the
-- cursor comes onto its zone and leaves it (hover).
-- MBTN_LEFT is only bound over a visible zone or while a module holds the
-- mouse, the wheel only over a module that takes it; elsewhere input goes
-- through, so double click and window dragging keep working. Forced
-- bindings still let mpv start a window drag that cancels ours, so
-- input-builtin-dragging is off while they are on (see restore_dragging).
-- An open menu (core/menu.lua) comes first: MBTN_LEFT is bound everywhere,
-- a click on the menu is a choice and a click anywhere else only closes
-- it, and the controls stay on screen.
-- Action buttons (modules/actions.lua) bind MBTN_LEFT too, only while the
-- cursor is on one that is on screen: a click there runs its command. A
-- double click on one, or on a module with once (prev, next, pip), runs it
-- once.
-- With the cursor moved onto one, the controls stay on screen, as over
-- the row.
-- A seek with a key brings the controls up as a move of the mouse would
-- (M.nudge, from core/osd.lua).

local msg = require "mp.msg"
local opts = require "core.options"
local state = require "core.state"
local painter = require "core.painter"
local visibility = require "core.visibility"
local layout = require "core.layout"
local modules = require "core.modules"
local menu = require "core.menu"
local actions = require "modules.actions"

local M = {}

local pos           -- { x, y } in OSD pixels, nil when unknown or outside
local seen_real = false
local last_move = 0
local nudged_at = -math.huge -- mp.get_time() of the last seek with a key (M.nudge)
local hit           -- zone under the cursor (see layout.hit) or nil
-- The action button under the cursor when it last moved, or nil. Only
-- that one keeps the controls on screen: a button that comes up under a
-- cursor resting there does not bring them up by itself.
local moved_onto
local captured      -- module holding the mouse, or nil
-- A click on a menu or an action button may close it (an action button is
-- hidden by its script), and with it the reason to bind the mouse;
-- the second click of a double click would then reach mpv (fullscreen).
-- So the bindings stay until the cursor goes away or mpv's double-click
-- time is over, whichever comes first: { x, y } of that click, or nil.
local held
local HELD_DISTANCE = 16 -- px at scale 1
local bound, wheel_bound = false, false
local took_dragging = false -- suji set input-builtin-dragging=no
local reported_error = false

-- Ends held after the double-click time, also with a still cursor. One
-- shot, armed by a click on a menu or an action button: no timer at rest.
local held_timer = mp.add_timeout(0.3, function()
    held = nil
    M.refresh()
end, true)

local function drop_held()
    held = nil
    held_timer:kill()
end

-- Re-evaluates visibility once the mouse has been still hide_delay (M.rearm).
local idle_timer = mp.add_timeout(1, function() M.refresh() end, true)

function M.input(now)
    local distance
    -- In picture in picture the whole window is close: the way back is at
    -- the top, far from the timeline.
    if pos then distance = state.pip and 0 or math.max(0, layout.bar_zone().y0 - pos.y) end
    return {
        distance = distance,
        proximity = opts.proximity * state.scale,
        idle_time = now - last_move,
        hide_delay = opts.hide_delay,
        on_bar = hit ~= nil and hit.bar == true,
        on_controls = (hit ~= nil and not hit.bar) or menu.is_open()
            or (pos ~= nil and moved_onto ~= nil and actions.at(pos.x, pos.y) == moved_onto),
        paused = state.paused,
        dragging = captured ~= nil,
        nudged = now - nudged_at < opts.hide_delay,
    }
end

-- visibility.compute(), guarded: an error or a non-number counts as 0.
function M.target(now)
    local ok, v = pcall(visibility.compute, M.input(now))
    if not ok or type(v) ~= "number" or v ~= v then
        if not reported_error then
            reported_error = true
            msg.error("visibility.compute failed or returned no number: " .. tostring(v))
        end
        return 0
    end
    return math.max(0, math.min(1, v))
end

function M.pos() return pos end
function M.on_bar() return hit ~= nil and hit.bar == true end
function M.captured() return captured end

-- End what the module holding the mouse is doing. commit = false drops it
-- (no final seek, for example); see the module contract.
function M.release(commit)
    local mod = captured
    if not mod then return end
    captured = nil
    modules.call(mod, "release", commit)
end
local release = M.release

-- mpv's double-click time in seconds: 300 ms when it is not a number
-- from 0 to 1000 ms (NaN and negative values too), as mpv's option is.
local function doubleclick_time()
    local ms = mp.get_property_number("input-doubleclick-time")
    if type(ms) ~= "number" or not (ms >= 0 and ms <= 1000) then ms = 300 end
    return ms / 1000
end

-- Keep the bindings for the second click of a double click at (x, y).
-- On a menu, item and title say which item that click was on (nil: none).
local function hold(x, y, on_menu, item, title)
    held = { x = x, y = y, menu = on_menu, item = item, title = title }
    held_timer:kill()
    held_timer.timeout = doubleclick_time()
    held_timer:resume()
end

local function press(x, y)
    if captured then release(false) end -- its button up was lost
    if menu.is_open() then
        local item, title = menu.item_under(x, y)
        -- The second click of a double click on a menu only counts on the
        -- item the first was on: a choice may have moved the rows (a new
        -- size) or replaced them. Anywhere else it does nothing, not even
        -- close the menu.
        if held and held.menu and (item == nil or item ~= held.item or title ~= held.title) then return end
        if menu.contains(x, y) then
            hold(x, y, true, item, title)
            menu.press(x, y)
        else
            menu.close()
        end
        return
    end
    local action = actions.at(x, y)
    if action then
        -- The second click of a double click, after a click on a menu or
        -- on a button (which may have changed since), runs nothing.
        if held then return end
        hold(x, y)
        return actions.press(action)
    end
    -- The same for a module that a second press would harm (prev and next
    -- would skip an entry, or hit what took their place).
    if hit and hit.mod.once then
        if held then return end
        hold(x, y)
    end
    if hit and modules.call(hit.mod, "press", hit, x, y) == true then captured = hit.mod end
end

-- The cursor moved while a module holds the mouse. It gets its box of now;
-- if it is no longer laid out, it lets go.
local function drag(x, y)
    local box = layout.find(layout.current(), captured)
    if not box then return release(false) end
    state.own_change = mp.get_time()
    modules.call(captured, "move", box, x, y)
end

-- A click, a drag or the wheel on suji: what it changes is suji's own
-- doing, with no notice (state.own_change, core/osd.lua).
local function on_button(e)
    state.own_change = mp.get_time()
    if e.event == "down" then
        if pos then press(pos.x, pos.y) end
    elseif e.event == "up" then
        release(not e.canceled)
    elseif e.event == "press" then
        -- Down and up could not be tracked separately: treat it as a click.
        if pos then press(pos.x, pos.y); release() end
    end
    M.refresh()
end

local function wheel(dir)
    return function()
        state.own_change = mp.get_time()
        if pos and menu.contains(pos.x, pos.y) then menu.wheel(dir)
        elseif hit then modules.call(hit.mod, "wheel", dir) end
    end
end

-- Put window dragging back, unless someone changed it since suji turned
-- it off. A write of "no" by another script in the meantime cannot be
-- told apart: the value does not change, so not even an observer sees it.
local function restore_dragging()
    if not took_dragging then return end
    took_dragging = false
    if mp.get_property_bool("input-builtin-dragging") == false then
        mp.set_property_bool("input-builtin-dragging", true)
    end
end

local function set_bindings(enable, wheel_too)
    if wheel_too ~= wheel_bound then
        wheel_bound = wheel_too
        if wheel_too then
            mp.add_forced_key_binding("WHEEL_UP", "suji-wheel-up", wheel(1))
            mp.add_forced_key_binding("WHEEL_DOWN", "suji-wheel-down", wheel(-1))
        else
            mp.remove_key_binding("suji-wheel-up")
            mp.remove_key_binding("suji-wheel-down")
        end
    end
    if enable == bound then return end
    bound = enable
    if enable then
        if mp.get_property_bool("input-builtin-dragging") == true then
            mp.set_property_bool("input-builtin-dragging", false)
            took_dragging = true
        end
        mp.add_forced_key_binding("MBTN_LEFT", "suji-bar", on_button, { complex = true })
        -- Swallow double clicks on our zones so they do not toggle fullscreen.
        mp.add_forced_key_binding("MBTN_LEFT_DBL", "suji-bar-dbl", function() end)
    else
        mp.remove_key_binding("suji-bar")
        mp.remove_key_binding("suji-bar-dbl")
        restore_dragging()
    end
end

-- Leave the player as suji found it.
function M.shutdown()
    drop_held()
    menu.close(true)
    set_bindings(false, false)
    restore_dragging()
end

local set_hit -- see below

-- Re-evaluate the bindings and ask for a paint. Bindings are switched on as
-- soon as the cursor enters the zone, never on the click itself, because
-- mpv applies them asynchronously and the first click would be lost.
function M.refresh()
    if not opts.enabled then
        pos = nil
        set_hit(nil)
        idle_timer:kill()
        nudged_at = -math.huge
        drop_held()
    end
    local usable = hit ~= nil and (not hit.bar or state.has_timeline())
    local want = captured ~= nil or menu.is_open() or held ~= nil or (usable and M.target(mp.get_time()) > 0)
        or (pos ~= nil and actions.at(pos.x, pos.y) ~= nil)
    local on_menu = pos ~= nil and menu.contains(pos.x, pos.y)
    set_bindings(want, want and (on_menu or (hit ~= nil and modules.takes(hit.mod, "wheel"))))
    painter.request()
end

-- The zone under the cursor is now z: the module it leaves and the one
-- it comes onto hear it.
function set_hit(z)
    local before, after = hit and hit.mod, z and z.mod
    hit = z
    if before == after then return end
    if before then modules.call(before, "hover", false) end
    if after then modules.call(after, "hover", true) end
end

local function update_zone()
    set_hit(pos and layout.hit(layout.current(), pos.x, pos.y) or nil)
end

-- Observer for the mouse-pos property.
function M.on_mouse_pos(p)
    if not opts.enabled then return end
    if type(p) ~= "table" or not p.hover then
        pos = nil
        drop_held()
        release()
        M.rearm() -- only for a nudge now
    elseif seen_real or p.x ~= 0 or p.y ~= 0 then
        -- Some backends report (0, 0) before the first real movement.
        seen_real = true
        if not pos or pos.x ~= p.x or pos.y ~= p.y then
            pos = { x = p.x, y = p.y }
            last_move = mp.get_time()
            moved_onto = actions.at(p.x, p.y)
            if captured then drag(p.x, p.y) end
            M.rearm()
            -- Gone far from the click on a menu.
            if held and math.abs(p.x - held.x) + math.abs(p.y - held.y) > HELD_DISTANCE * state.scale then
                drop_held()
            end
        end
    end
    update_zone()
    menu.pointer(pos and pos.x, pos and pos.y)
    actions.pointer(pos and pos.x, pos and pos.y)
    M.refresh()
end

-- Idle timer to hide_delay after the last move of a cursor in the window,
-- or after the last nudge, whichever is later (+ margin for its
-- resolution).
function M.rearm()
    idle_timer:kill()
    local left = math.max(pos and last_move or -math.huge, nudged_at) + opts.hide_delay + 0.05 - mp.get_time()
    if left > 0 then
        idle_timer.timeout = left
        idle_timer:resume()
    end
end

-- A seek with a key (core/osd.lua): the controls come up as if the mouse
-- had moved, wherever it is, for hide_delay.
function M.nudge()
    if not opts.enabled then return end
    nudged_at = mp.get_time()
    M.rearm()
    M.refresh()
end

-- The zones moved: the window size, the scale or the row changed. A module
-- that is no longer laid out lets go of the mouse.
function M.on_layout()
    menu.on_layout()
    if captured and not layout.find(layout.current(), captured) then release(false) end
    update_zone()
    M.refresh()
end

-- A menu opened or closed, an action button came or went: bindings and a
-- paint.
menu.on_change(M.refresh)
actions.on_change(M.refresh)

-- A module that failed loses the mouse and its zone. If it held the
-- mouse, it is still told to drop what it was doing (a pause it set, a
-- timer), protected: it is off, so modules.call would not reach it.
modules.on_failure(function(mod)
    if captured == mod then
        captured = nil
        if type(mod.release) == "function" then pcall(mod.release, modules.ctx_of(mod), false) end
    end
    if hit and hit.mod == mod and not hit.bar then hit = nil end
    M.refresh()
end)

return M
