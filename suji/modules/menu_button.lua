-- A button of the row that opens a menu: what subtitles, audio, playlist,
-- speed and more have in common, and the helpers they share. See core/menu.lua
-- for the menu and core/modules.lua for the module contract.
--
-- spec: { icon, build, live, on_live?, init?, available? }
--   build(ctx)  the menu, read from mpv's properties when it opens
--   live        properties watched only while the menu is open: when one
--               changes (another script picks a track, a new file starts)
--               the menu is built again and replaces the one on screen.
--               Watched with no value (kind "none"): build reads them.
--   on_live(ctx, prop)  optional: true when it handled the change itself
--               (a cheaper update), so the menu is not built again
-- init and available are the module's own (see the contract).

local msg = require "mp.msg"
local draw = require "core.draw"
local opts = require "core.options"
local languages = require "core.languages"
local flags = require "core.flags"

local unpack = table.unpack or unpack

local M = {}

M.MAX_ITEMS = 50000 -- items a menu can list (the menu service keeps as many)
local MAX_TRACKS = 500
local MAX_CLIPBOARD = 4096 -- bytes of the clipboard read

function M.new(spec)
    local b = { init = spec.init, available = spec.available }
    local handles -- watches of spec.live while the menu is open

    function b.width(ctx) return ctx.BUTTON * ctx.state.scale end

    function b.render(ctx, box, v)
        return ctx.icon(spec.icon, (box.x0 + box.x1) / 2, box.cy, v)
    end

    function b.menu_closed(ctx)
        for _, h in ipairs(handles or {}) do ctx.unwatch(h) end
        handles = nil
    end

    function b.press(ctx, box)
        if not ctx.open_menu(spec.build(ctx), box) then return end
        b.menu_closed(ctx)
        handles = {}
        for _, prop in ipairs(spec.live) do
            -- The first delivery is the value of now, already in the menu:
            -- at once when the property was observed already, else when
            -- mpv sends it, a moment later.
            local first = true
            handles[#handles + 1] = ctx.watch(prop, "none", function()
                if first then first = false; return end
                if not (spec.on_live and spec.on_live(ctx, prop)) then ctx.update_menu(spec.build(ctx)) end
            end)
        end
    end

    return b
end

-- A group header: an item with no value that cannot be chosen.
function M.header(title, hint)
    return { title = title, hint = hint, selectable = false, muted = true, italic = true }
end

-- The language of track t (an entry of track-list): its name in English
-- (core/languages.lua), else the code as it is, and the code of its flag
-- (core/flags.lua) or nil; nil and nil when the track has none.
function M.track_language(t)
    local lang = type(t.lang) == "string" and t.lang ~= "" and t.lang or nil
    if not lang or languages.none(lang) then return nil, nil end
    local known = languages.lookup(lang)
    if not known then return lang, nil end
    return known.name, known.flag
end

-- The name of track t with the number id, as the menus show it: its
-- title, else its language, else "Track N". The notices (core/osd.lua)
-- use it too.
function M.track_name(t, id)
    local title = type(t.title) == "string" and t.title ~= "" and t.title or nil
    return title or M.track_language(t) or ("Track %d"):format(id)
end

-- A function for the left of a menu item (core/menu.lua) that draws flag.
local function flag_drawing(flag)
    return function(x0, cy, w, op) return flags.ass(flag, x0, cy, w, op) end
end

-- The tracks of one type ("sub", "audio", "video") in track-list, as
-- items that write the id to prop (sid, aid, vid). Title: see track_name;
-- hint: the language when the title is not it, and the flags; on the left,
-- the flag of the language, with track_flags.
function M.track_items(list, kind, prop)
    local out = {}
    for _, t in ipairs(type(list) == "table" and list or {}) do
        if #out >= MAX_TRACKS then break end
        local id = type(t) == "table" and t.type == kind and tonumber(t.id)
        if id then
            local lang, flag = M.track_language(t)
            local title = M.track_name(t, id)
            local hint = {}
            if lang and title ~= lang then hint[1] = lang end
            for _, f in ipairs({ "forced", "default", "external" }) do
                if t[f] == true then hint[#hint + 1] = f end
            end
            out[#out + 1] = { title = title, hint = #hint > 0 and table.concat(hint, ", ") or nil,
                              left = opts.track_flags and flag and flag_drawing(flag) or nil,
                              value = { "set", prop, ("%d"):format(id) }, active = t.selected == true }
        end
    end
    return out
end

-- How many tracks of type kind track-list has.
function M.count(list, kind)
    local n = 0
    for _, t in ipairs(type(list) == "table" and list or {}) do
        if type(t) == "table" and t.type == kind then n = n + 1 end
    end
    return n
end

-- mpv 0.40 added the clipboard property; older versions have none.
local clipboard
function M.has_clipboard()
    if clipboard == nil then
        clipboard = false
        local list = mp.get_property_native("property-list")
        for _, p in ipairs(type(list) == "table" and list or {}) do
            if p == "clipboard" then clipboard = true; break end
        end
    end
    return clipboard
end

-- First line of s without the spaces around it; linear in the length.
local function first_line(s)
    s = s:sub(1, MAX_CLIPBOARD):match("^[^\r\n]*")
    local i = s:find("%S")
    return i and s:match("^.*%S", i) or ""
end

-- What a web page can put in the clipboard must not reach mpv's other
-- protocols: av://lavfi:... builds a filter graph that can write any file
-- of the user, and there are more (fd://, edl://, memory://...). So only a
-- local path, file:// or http(s):// is taken. The scheme is compared in
-- lower case, as mpv does; a single letter is a Windows drive (C://).
local SCHEMES = { file = true, http = true, https = true }
function M.clipboard_allowed(s)
    local scheme = s:match("^([%w+.-]+)://")
    return not scheme or #scheme == 1 or SCHEMES[scheme:lower()] == true
end

-- A short warning for the user: a notice (core/notices.lua), or mpv's
-- own OSD while suji's messages are off. Required here, not at the top:
-- the notices need the modules, which need this file.
local function tell(t)
    local opts = require "core.options"
    if opts.enabled and opts.messages then
        require("core.notices").show(t, nil, "warn")
    else
        mp.commandv("show-text", t, "1500")
    end
end

-- An item that runs command with the first line of the clipboard, read
-- when it is chosen. The text is one argument of mp.commandv: it is never
-- parsed as commands, and ${...} in it is not expanded.
function M.clipboard_item(title, command, ...)
    local extra = { ... }
    return { title = title, action = function()
        local s = mp.get_property_native("clipboard/text")
        local line = type(s) == "string" and first_line(s) or ""
        if line == "" then
            tell("Clipboard is empty")
            return
        end
        if not M.clipboard_allowed(line) then
            tell("Clipboard: unsupported address")
            return
        end
        local ok, err = mp.commandv(command, line, unpack(extra))
        if ok == nil and err then
            msg.warn(("%s from the clipboard failed: %s"):format(command, draw.printable(err, 300)))
        end
    end }
end

return M
