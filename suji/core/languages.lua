-- Language codes of tracks, as mpv gives them in track-list (lang), to the
-- name of the language in English and the flag that goes with it
-- (core/flags.lua). No state and no mpv dependencies.
--
-- Codes: ISO 639-1 ("es"), 639-2/B and /T ("spa"; "fre" and "fra", "ger"
-- and "deu"...), which is what Matroska files carry, and IETF tags with a
-- script or a region ("es-419", "pt-BR", "zh-Hant", "zh-Hant-TW"), with
-- "-" or "_", in any case. A known region or script can change the name
-- and the flag (REGIONS); any other is left out, and the language keeps
-- its own. A language without a clear country (Latin, Esperanto...) has
-- no flag; an unknown code, neither name nor flag. The codes that say
-- there is no language to name (und, mul, zxx, mis) are M.none.

local M = {}

M.MAX = 35 -- bytes of a code read; a longer one is not a language code

-- key -> { English name, flag (core/flags.lua) or nil }. The flag of a
-- language spoken in several countries is that of its main one (choices
-- of the project: en the United Kingdom, pt Portugal, ar Saudi Arabia).
local LANGS = {
    en = { "English", "gb" }, ja = { "Japanese", "jp" }, es = { "Spanish", "es" },
    pt = { "Portuguese", "pt" }, fr = { "French", "fr" }, de = { "German", "de" },
    it = { "Italian", "it" }, ru = { "Russian", "ru" }, zh = { "Chinese", "cn" },
    ko = { "Korean", "kr" }, ar = { "Arabic", "sa" }, hi = { "Hindi", "in" },
    id = { "Indonesian", "id" }, ms = { "Malay", "my" }, th = { "Thai", "th" },
    vi = { "Vietnamese", "vn" }, tr = { "Turkish", "tr" }, pl = { "Polish", "pl" },
    nl = { "Dutch", "nl" }, sv = { "Swedish", "se" }, no = { "Norwegian", "no" },
    nb = { "Norwegian Bokm\195\165l", "no" }, nn = { "Norwegian Nynorsk", "no" },
    da = { "Danish", "dk" }, fi = { "Finnish", "fi" }, cs = { "Czech", "cz" },
    sk = { "Slovak", "sk" }, hu = { "Hungarian", "hu" }, ro = { "Romanian", "ro" },
    el = { "Greek", "gr" }, he = { "Hebrew", "il" }, uk = { "Ukrainian", "ua" },
    bg = { "Bulgarian", "bg" }, hr = { "Croatian", "hr" }, sr = { "Serbian", "rs" },
    sl = { "Slovenian", "si" }, et = { "Estonian", "ee" }, lv = { "Latvian", "lv" },
    lt = { "Lithuanian", "lt" }, is = { "Icelandic", "is" }, ga = { "Irish", "ie" },
    fa = { "Persian", "ir" }, bn = { "Bengali", "bd" }, tl = { "Tagalog", "ph" },
    fil = { "Filipino", "ph" }, ur = { "Urdu", "pk" }, ta = { "Tamil", "in" },
    te = { "Telugu", "in" },
    -- No country of their own, or none clear: no flag.
    ca = { "Catalan" }, eu = { "Basque" }, gl = { "Galician" }, la = { "Latin" },
    eo = { "Esperanto" },
    -- ISO 639-3, for the Chinese languages that files tag on their own.
    cmn = { "Chinese (Mandarin)", "cn" }, yue = { "Chinese (Cantonese)", "cn" },
}

-- Undetermined, multiple languages, no linguistic content, uncoded: no
-- language to name, so a track with one is named as one without.
local NONE = { und = true, mul = true, zxx = true, mis = true }

-- ISO 639-2/B and /T codes of LANGS -> its key.
local ALIASES = {
    eng = "en", jpn = "ja", spa = "es", por = "pt", fre = "fr", fra = "fr", ger = "de", deu = "de",
    ita = "it", rus = "ru", chi = "zh", zho = "zh", kor = "ko", ara = "ar", hin = "hi", ind = "id",
    may = "ms", msa = "ms", tha = "th", vie = "vi", tur = "tr", pol = "pl", dut = "nl", nld = "nl",
    swe = "sv", nor = "no", nob = "nb", nno = "nn", dan = "da", fin = "fi", cze = "cs", ces = "cs",
    slo = "sk", slk = "sk", hun = "hu", rum = "ro", ron = "ro", gre = "el", ell = "el", heb = "he",
    ukr = "uk", bul = "bg", hrv = "hr", srp = "sr", slv = "sl", est = "et", lav = "lv", lit = "lt",
    ice = "is", isl = "is", gle = "ga", per = "fa", fas = "fa", ben = "bn", tgl = "tl", urd = "ur",
    tam = "ta", tel = "te", cat = "ca", baq = "eu", eus = "eu", glg = "gl", lat = "la", epo = "eo",
    -- Codes withdrawn from the standards that old files still carry.
    iw = "he", ["in"] = "id", scc = "sr", scr = "hr",
}

-- key-script or key-region -> { name, flag or nil }.
local REGIONS = {
    ["es-419"] = { "Spanish (Latin America)", "mx" }, ["es-mx"] = { "Spanish (Mexico)", "mx" },
    ["es-es"] = { "Spanish (Spain)", "es" },
    ["pt-br"] = { "Portuguese (Brazil)", "br" }, ["pt-pt"] = { "Portuguese (Portugal)", "pt" },
    ["en-us"] = { "English (US)", "us" }, ["en-gb"] = { "English (UK)", "gb" },
    ["zh-hans"] = { "Chinese (Simplified)", "cn" }, ["zh-cn"] = { "Chinese (Simplified)", "cn" },
    ["zh-sg"] = { "Chinese (Simplified)", "cn" },
    ["zh-hant"] = { "Chinese (Traditional)", "tw" }, ["zh-tw"] = { "Chinese (Traditional)", "tw" },
    ["zh-hk"] = { "Chinese (Hong Kong)" },
    ["fr-ca"] = { "French (Canada)" },
}

-- The key of LANGS and the subtags after it (script, region...) of code,
-- in lower case; nil for anything that is not a language code.
function M.parse(code)
    if type(code) ~= "string" or #code > M.MAX then return nil end
    code = code:lower():gsub("_", "-")
    if not code:match("^[a-z]+[%-a-z0-9]*$") then return nil end
    local parts = {}
    for p in code:gmatch("[^%-]+") do parts[#parts + 1] = p end
    local base = parts[1]
    if #base < 2 or #base > 3 or #parts ~= select(2, code:gsub("%-", "")) + 1 then return nil end
    base = ALIASES[base] or base
    table.remove(parts, 1)
    return base, parts
end

-- { name, flag } of code, flag nil when the language has none; nil when
-- the code is unknown.
function M.lookup(code)
    local base, subtags = M.parse(code)
    if not base or not LANGS[base] then return nil end
    -- The region before the script: zh-Hant-TW is Taiwan's.
    for i = #subtags, 1, -1 do
        local r = REGIONS[base .. "-" .. subtags[i]]
        if r then return { name = r[1], flag = r[2] } end
    end
    return { name = LANGS[base][1], flag = LANGS[base][2] }
end

-- Whether code says there is no language (und, mul, zxx, mis).
function M.none(code)
    local base = M.parse(code)
    return base ~= nil and NONE[base] == true
end

-- Every flag the tables name (for the tests: each one must be drawn).
function M.flags()
    local out, seen = {}, {}
    local function add(f) if f and not seen[f] then seen[f], out[#out + 1] = true, f end end
    for _, l in pairs(LANGS) do add(l[2]) end
    for _, r in pairs(REGIONS) do add(r[2]) end
    table.sort(out)
    return out
end

-- How many languages LANGS knows.
function M.count()
    local n = 0
    for _ in pairs(LANGS) do n = n + 1 end
    return n
end

return M
