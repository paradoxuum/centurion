local centurion = require("../centurion")
local detect = require("@self/detect")
local translate = require("@self/translate")
local types = require("./types")
local vide = require("../vide")

local source = vide.source

-- languages that use a 24-hour clock, but that roblox can't format times in. it
-- would use the american format for them instead
local UNFORMATTED_24_HOUR = { id = true, pl = true, th = true, tr = true }

-- it also uses the american format for languages without a region
local FORMAT_REGIONS = {
	de = "de-de",
	es = "es-es",
	fr = "fr-fr",
	it = "it-it",
	ja = "ja-jp",
	ko = "ko-kr",
	nl = "nl-nl",
	pt = "pt-br",
	ru = "ru-ru",
	zh = "zh-cn",
}

local detected = source("en-us")
-- used instead of the detected locale when set
local override = source(nil :: string?)
-- translations that add to the built-in ones, keyed by normalized locales
local custom = source({} :: types.Translations)

local function current(): string
	return override() or detected()
end

-- the locale as it's given to developers, e.g. `pt-br`
local function normalized(): string
	return translate.normalize(current())
end

local function set_translations(translations: types.Translations)
	local by_locale: types.Translations = {}
	for locale, strings in translations do
		by_locale[translate.normalize(locale)] = strings
	end
	custom(by_locale)
end

-- makes the calling scope rerun when any translated text could change
local function track()
	current()
	custom()
end

-- the interface's text for a key, in the player's language
local function tr(key: string, params: centurion.ErrorParams?): string
	return translate.translate(current(), custom(), key, params)
end

-- text that may have a translation, such as an error or a description, in the
-- player's language. it's left as it is when it has no key
local function tr_message(text: string, key: string?, params: centurion.ErrorParams?): string
	return translate.message(current(), custom(), text, key, params)
end

local function format_time(timestamp: number): string
	local locale = normalized()
	local language = locale:match("^%a+")
	local format = if language and UNFORMATTED_24_HOUR[language] then "HH:mm" else "LT"
	return DateTime.fromUnixTimestamp(timestamp):FormatLocalTime(format, FORMAT_REGIONS[locale] or locale)
end

return {
	override = override,
	normalized = normalized,
	detect = function()
		detect(detected)
	end,
	set_translations = set_translations,
	track = track,

	tr = tr,
	tr_message = tr_message,
	format_time = format_time,
}
