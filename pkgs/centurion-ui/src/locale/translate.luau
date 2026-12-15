local centurion = require("../../centurion")
local translations = require("./translations")
local types = require("../types")

-- locales are matched ignoring case, and `pt_BR` is the same as `pt-br`
local function normalize(locale: string): string
	return (locale:lower():gsub("_", "-"))
end

-- chinese locales are named after either a region or a script, and players can
-- have any of them, so strings for one are also used for the others
local TRADITIONAL = { "zh-hant", "zh-tw" }
local SIMPLIFIED = { "zh-hans", "zh-cn" }
local equivalents: { [string]: { string } } = {
	["zh-hant"] = TRADITIONAL,
	["zh-tw"] = TRADITIONAL,
	["zh-hk"] = TRADITIONAL,
	["zh-mo"] = TRADITIONAL,
	["zh-hans"] = SIMPLIFIED,
	["zh-cn"] = SIMPLIFIED,
	["zh-sg"] = SIMPLIFIED,
}

-- finds a string in one set of translations, for a locale or one equivalent to it
local function lookup(set: types.Translations, locale: string, key: string): string?
	local strings: any = set[locale]
	if strings and strings[key] then
		return strings[key]
	end

	for _, equivalent in equivalents[locale] or {} do
		strings = set[equivalent]
		if strings and strings[key] then
			return strings[key]
		end
	end
	return nil
end

-- the locales to look a string up in, most specific first, e.g. `es-mx`, `es`
-- and then `en`
local function candidates(locale: string): { string }
	local list = {}
	local current: string? = normalize(locale)
	while current and current ~= "" do
		table.insert(list, current)
		current = current:match("^(.*)%-[^%-]*$")
	end

	if not table.find(list, "en") then
		table.insert(list, "en")
	end
	return list
end

-- finds a string for a locale. each one is looked up on its own, so `custom`
-- can leave some out, and a custom string wins over a built-in one for the same
-- locale. `custom` must be keyed by normalized locales
local function find(locale: string, custom: types.Translations, key: string): string?
	for _, candidate in candidates(locale) do
		for _, source in { custom, translations } do
			local found = lookup(source, candidate, key)
			if found then
				return found
			end
		end
	end
	return nil
end

-- the text for an error or response, which is `text` if there's no translation
-- for its key. it can have another error as a param, such as why a value is
-- invalid, which is translated too. names in braces that aren't in `params` are
-- left as they are
local function message(
	locale: string,
	custom: types.Translations,
	text: string,
	key: string?,
	params: centurion.ErrorParams?
): string
	local template = key and find(locale, custom, key)
	if not template then
		return text
	end

	return (
		template:gsub("{([%w_]+)}", function(name: string): string
			local value: any = params and (params :: any)[name]
			if value == nil then
				return `\{{name}}`
			elseif type(value) == "table" then
				return message(locale, custom, value.error, value.key, value.params)
			end
			return tostring(value)
		end)
	)
end

local function translate(
	locale: string,
	custom: types.Translations,
	key: string,
	params: centurion.ErrorParams?
): string
	assert(find(locale, custom, key), `Unknown string '{key}'`)
	return message(locale, custom, "", key, params)
end

-- the built-in english text. errors and responses hold this next to their key,
-- and are translated when they're shown
local function english(key: string, params: centurion.ErrorParams?): string
	return translate("en", {}, key, params)
end

return {
	english = english,
	normalize = normalize,
	message = message,
	translate = translate,
}
