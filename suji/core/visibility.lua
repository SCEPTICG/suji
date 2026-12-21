-- How much of the timeline is visible, from 0 (at rest) to 1 (fully grown).
--
-- This file decides the feel of suji. compute() is a pure function: it gets
-- a snapshot of the situation and returns a number. The rest of suji works
-- with any value in 0..1, including a fixed 0 or 1, and smooths the changes
-- with a short transition, so this does not need to animate anything.
--
-- input fields:
--   distance       number|nil  Distance in px from the cursor to the bar's
--                              active zone, above the row. 0 when the
--                              cursor is inside it or below it, and
--                              anywhere in the window in picture in
--                              picture (core/pip.lua).
--                              nil when the cursor is outside the window or
--                              has not moved yet.
--   proximity      number      options.proximity already multiplied by the
--                              scale, in the same px as `distance`.
--   idle_time      number      Seconds since the mouse last moved.
--   hide_delay     number      options.hide_delay, in seconds. When the mouse
--                              stops, suji asks for this value again once
--                              `hide_delay` seconds have passed, so a rule
--                              like "idle_time >= hide_delay" just works.
--   on_bar         boolean     The cursor is inside the bar's active zone.
--   on_controls    boolean     The cursor is on the zone of any element of
--                              the row (a button, the time, the volume...),
--                              or on an action button ("Skip opening")
--                              it was moved onto.
--                              Also true while a menu is open, wherever
--                              the cursor is.
--   paused         boolean     Playback is paused.
--   dragging       boolean     The user is dragging the timeline or something
--                              in the row (the volume slider).
--   nudged         boolean     A seek with a key less than hide_delay
--                              seconds ago, while suji shows its own
--                              messages instead of mpv's (core/osd.lua):
--                              the controls show it as mpv's bar would.
--
-- Questions this function answers:
--   * Does closeness grow linearly, or along a curve (slow at first, then
--     quickly)?
--   * If the mouse stays still in the middle of the video, does the bar
--     hide after hide_delay seconds?
--   * Should it never hide while the cursor is on the bar, or while
--     dragging?
--   * What happens while paused? (Some players keep the bar visible.)

local M = {}

function M.compute(input)
    -- Never hide while the user is working with the bar or has paused, nor
    -- right after a seek with a key.
    if input.dragging or input.on_bar or input.on_controls or input.paused or input.nudged then return 1 end
    -- Cursor outside the window, or the mouse has been still long enough.
    if not input.distance then return 0 end
    if input.idle_time >= input.hide_delay then return 0 end
    -- Squared so the bar barely reacts from afar and grows when you go for it.
    -- Clamp first: a negative value squared would turn positive.
    local v = 1 - input.distance / input.proximity
    v = math.max(0, math.min(1, v))
    return v * v
end

return M
