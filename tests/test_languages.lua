-- Language codes, names and flags (core/languages.lua, core/flags.lua),
-- and the tracks in the menus with them (modules/menu_button.lua).
local T = require "lib"

mp = T.fake_mp({})
local languages = require "core.languages"
local flags = require "core.flags"

local function name(code) local l = languages.lookup(code); return l and l.name end
local function flag(code) local l = languages.lookup(code); return l and l.flag end

-- Codes ------------------------------------------------------------------------
T.eq(name("es"), "Spanish", "639-1")
T.eq(name("spa"), "Spanish", "639-2")
T.eq(name("fre"), "French", "639-2/B")
T.eq(name("fra"), "French", "639-2/T")
T.eq(name("ger"), "German", "639-2/B ger")
T.eq(name("deu"), "German", "639-2/T deu")
T.eq(name("chi"), "Chinese", "639-2/B chi")
T.eq(name("zho"), "Chinese", "639-2/T zho")
T.eq(name("JPN"), "Japanese", "upper case")
T.eq(name("Ja"), "Japanese", "mixed case")
T.eq(name("es-419"), "Spanish (Latin America)", "es-419")
T.eq(flag("es-419"), "mx", "es-419: Mexico")
T.eq(name("es_419"), "Spanish (Latin America)", "with _")
T.eq(name("spa-419"), "Spanish (Latin America)", "a 639-2 code with a region")
T.eq(name("es-MX"), "Spanish (Mexico)", "es-MX")
T.eq(name("pt-BR"), "Portuguese (Brazil)", "pt-BR")
T.eq(flag("pt-br"), "br", "pt-BR: Brazil")
T.eq(name("en-US"), "English (US)", "en-US")
T.eq(flag("en-US"), "us", "en-US: the United States")
T.eq(name("zh-Hans"), "Chinese (Simplified)", "zh-Hans")
T.eq(name("zh-Hant"), "Chinese (Traditional)", "zh-Hant")
T.eq(name("zh-TW"), "Chinese (Traditional)", "zh-TW")
T.eq(name("zh-Hant-TW"), "Chinese (Traditional)", "script and region")
T.eq(name("zh-Hans-CN"), "Chinese (Simplified)", "script and region, simplified")
T.eq(name("zh-HK"), "Chinese (Hong Kong)", "zh-HK")
T.eq(flag("zh-HK"), nil, "zh-HK: no flag")
T.eq(name("de-AT"), "German", "an unknown region: the language as it is")
T.eq(flag("de-AT"), "de", "an unknown region: the language's flag")
-- Flags of the languages without a country in their code.
for code, f in pairs({ en = "gb", pt = "pt", es = "es", fr = "fr", de = "de", ja = "jp", zh = "cn", ko = "kr",
                       ar = "sa" }) do
    T.eq(flag(code), f, "flag of " .. code)
end
for _, code in ipairs({ "la", "eo", "ca", "eu", "gl" }) do
    T.check(name(code) ~= nil, code .. " has a name")
    T.eq(flag(code), nil, code .. " has no flag")
end
-- No language to name.
for _, code in ipairs({ "und", "UND", "mul", "zxx", "mis", "und-419" }) do
    T.check(languages.none(code), code .. ": no language")
    T.eq(languages.lookup(code), nil, code .. ": neither name nor flag")
end
for _, code in ipairs({ "es", "xyz", "", "undx" }) do
    T.check(not languages.none(code), code .. ": not the no-language codes")
end
T.check(not languages.none(nil), "nil: not the no-language codes")
-- Withdrawn codes and the Chinese languages of ISO 639-3.
for code, want in pairs({ iw = { "Hebrew", "il" }, ["in"] = { "Indonesian", "id" }, scc = { "Serbian", "rs" },
                          scr = { "Croatian", "hr" }, cmn = { "Chinese (Mandarin)", "cn" },
                          yue = { "Chinese (Cantonese)", "cn" }, IW = { "Hebrew", "il" } }) do
    T.eq(name(code), want[1], "name of " .. code)
    T.eq(flag(code), want[2], "flag of " .. code)
end
-- Garbage.
for _, code in ipairs({ "", "x", "abcd", "e1", "es-", "-es", "es--419", "es 419", "es.419", "\195\169s",
                        "es-419\n", ("a"):rep(36), "es-" .. ("x"):rep(40), "xyz", "qaa" }) do
    T.eq(languages.lookup(code), nil, "not a known code: " .. code:gsub("[%c\128-\255]", "?"))
end
T.eq(languages.lookup(nil), nil, "nil")
T.eq(languages.lookup(42), nil, "a number")
T.eq(name("es-" .. ("x"):rep(8)), "Spanish", "a long subtag within the limit: the language")
T.check(languages.count() >= 40, "about 40 languages or more (" .. languages.count() .. ")")

-- Flags --------------------------------------------------------------------------
local all = languages.flags()
T.check(#all >= 35, "at least 35 flags named (" .. #all .. ")")
for _, f in ipairs(all) do T.check(flags.has(f), "the flag " .. f .. " is drawn") end
T.eq(flags.ass("zz", 0, 10, 30, 1), nil, "no drawing: nil")
-- Every drawing stays inside its box and its frame.
local function coords(ass)
    local xs, ys = {}, {}
    for block in ass:gmatch("\\p3}([^{]*)") do
        for x, y in block:gmatch("(-?%d+) (-?%d+)") do xs[#xs + 1], ys[#ys + 1] = x / 4, y / 4 end
    end
    return xs, ys
end
for _, f in ipairs(flags.codes()) do
    local ass = flags.ass(f, 100, 50, 30, 1)
    local xs, ys = coords(ass)
    local inside = #xs > 0
    for i = 1, #xs do
        if xs[i] < 98.9 or xs[i] > 131.1 or ys[i] < 38.9 or ys[i] > 61.1 then inside = false end
    end
    T.check(inside, f .. ": inside its box (30 x 20 at x 100, middle at 50)")
    T.check(ass:find("&H000000&", 1, true) ~= nil, f .. ": a dark frame")
    local faded = flags.ass(f, 100, 50, 30, 0.5)
    T.check(not faded:find("\\1a&H00&", 1, true), f .. ": fades with the menu")
end
-- Mexico is not Italy: a brown dot in the middle.
local brown = "\\1c&H2B5A8C&"
T.check(flags.ass("mx", 0, 10, 30, 1):find(brown, 1, true) ~= nil, "Mexico: a brown dot")
T.check(not flags.ass("it", 0, 10, 30, 1):find(brown, 1, true), "Italy: no dot")
-- Greece: the arm of the cross in line with the white stripe beside it
-- (at 30 wide the grid is the pixel; \p3 counts quarters).
local gr = flags.ass("gr", 0, 10, 30, 1)
T.check(gr:find("&HFFFFFF&\\1a&H00&\\p3}m 0 16 l 120 16 l 120 32 l 0 32{", 1, true) ~= nil,
    "Greece: the second stripe is white, from 4 to 8")
T.check(gr:find("&HFFFFFF&\\1a&H00&\\p3}m 0 16 l 48 16 l 48 32 l 0 32{", 1, true) ~= nil,
    "Greece: the arm of the cross from 4 to 8, inside the canton")
T.check(gr:find("&HFFFFFF&\\1a&H00&\\p3}m 16 0 l 32 0 l 32 48 l 16 48{", 1, true) ~= nil,
    "Greece: the upright as wide, inside the canton")

-- Tracks in the menus ---------------------------------------------------------------
local function items(list, script_opts)
    T.unload()
    mp = T.fake_mp({})
    mp.script_opts = script_opts
    return require("modules.menu_button").track_items(list, "audio", "aid")
end
local list = {
    { type = "audio", id = 1, lang = "jpn", default = true },
    { type = "audio", id = 2, lang = "eng", title = "Commentary" },
    { type = "audio", id = 3, title = "Spanish", lang = "es-419" },
    { type = "audio", id = 4, lang = "xx-weird" },
    { type = "audio", id = 5 },
    { type = "audio", id = 6, title = "Mono", lang = "und" },
    { type = "sub", id = 1, lang = "fre" },
}
local it = items(list)
T.eq(#it, 6, "only the audio tracks")
T.eq(it[1].title, "Japanese", "no title: the language's name")
T.eq(it[1].hint, "default", "no title: the name is not in the hint again")
T.check(type(it[1].left) == "function", "a known language: a flag")
T.check(it[1].left(0, 10, 20, 1):find("&H2D00BC&", 1, true) ~= nil, "Japanese: the red disc of Japan")
T.eq(it[2].title, "Commentary", "a title: the title")
T.eq(it[2].hint, "English", "a title: the language in the hint")
T.eq(it[3].hint, "Spanish (Latin America)", "a title that is not the whole name: the name in the hint")
T.eq(it[4].title, "xx-weird", "an unknown code: as it is")
T.eq(it[4].left, nil, "an unknown code: no flag")
T.eq(it[5].title, "Track 5", "neither title nor language: Track N")
T.eq(it[5].left, nil, "no language: no flag")
T.eq(it[6].title, "Mono", "und with a title: the title")
T.eq(it[6].hint, nil, "und: not in the hint")
T.eq(it[6].left, nil, "und: no flag")
for i, code in ipairs({ "und", "zxx", "mul", "mis" }) do
    local one = items({ { type = "audio", id = 3, lang = code, default = i == 1 } })[1]
    T.eq(one.title, "Track 3", code .. " without a title: Track N")
    T.eq(one.left, nil, code .. " without a title: no flag")
    T.eq(one.hint, i == 1 and "default" or nil, code .. " without a title: not in the hint")
end
it = items(list, { track_flags = false })
T.eq(it[1].title, "Japanese", "track_flags=no: the name still")
T.eq(it[1].left, nil, "track_flags=no: no flag")

-- The menu leaves the flag's room in every item, so the titles stay in line.
local menu = require "core.menu"
local clean = menu.clean({ type = "t", items = { { title = "Off" }, { title = "A", left = function() return "" end } } }, true)
T.check(clean.lefts, "a menu with a drawing on the left: room for it")
T.eq(clean.items[1].left, nil, "the item without one has none")
clean = menu.clean({ type = "t", items = { { title = "A", left = function() return "" end } } }, false)
T.eq(clean.items[1].left, nil, "untrusted: no function kept")
T.check(not clean.lefts, "untrusted: no room")

T.done("test_languages")
