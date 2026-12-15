local de = require("@self/de")
local en = require("@self/en")
local es = require("@self/es")
local fr = require("@self/fr")
local id = require("@self/id")
local ja = require("@self/ja")
local ko = require("@self/ko")
local pl = require("@self/pl")
local pt = require("@self/pt")
local ru = require("@self/ru")
local th = require("@self/th")
local tr = require("@self/tr")
local types = require("../types")
local zh = require("@self/zh")
local zh_tw = require("@self/zh_tw")

-- the built-in translations, by locale. every other locale falls back to its
-- language, and then to `en`. words in braces are replaced, and can go anywhere
-- in the string
local translations: types.Translations = {
	de = de,
	en = en,
	es = es,
	fr = fr,
	id = id,
	ja = ja,
	ko = ko,
	pl = pl,
	pt = pt,
	ru = ru,
	th = th,
	tr = tr,
	zh = zh,
	-- roblox has both a locale and a language code for traditional chinese
	["zh-tw"] = zh_tw,
	["zh-hant"] = zh_tw,
}

return translations
