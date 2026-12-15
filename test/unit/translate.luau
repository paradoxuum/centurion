local analyse = require("../../pkgs/centurion-ui/src/analyse")
local centurion = require("../../pkgs/centurion/src")
local fakes = require("./fakes")
local messages = require("../../pkgs/centurion/src/messages")
local testkit = require("./testkit").test()
local translate = require("../../pkgs/centurion-ui/src/locale/translate")
local translations = require("../../pkgs/centurion-ui/src/locale/translations")
local types = require("../../pkgs/centurion-ui/src/types")

local TEST, CASE, CHECK = testkit.TEST, testkit.CASE, testkit.CHECK

local tr = translate.translate
local executor = fakes.add_player("Translatee")

-- the names in braces that a string uses, sorted
local function placeholders(text: string): string
	local names = {}
	for name in text:gmatch("{([%w_]+)}") do
		table.insert(names, name)
	end
	table.sort(names)
	return table.concat(names, ",")
end

TEST("translate", function()
	do
		CASE("an exact locale is used")
		CHECK(tr("es", {}, "close") == "Cerrar")
	end

	do
		CASE("a locale falls back to its language")
		CHECK(tr("es-mx", {}, "close") == "Cerrar")
		CHECK(tr("pt-br", {}, "close") == "Fechar")
	end

	do
		CASE("chinese is simplified, except for traditional locales")
		for _, locale in { "zh", "zh-cn", "zh-hans" } do
			CHECK(tr(locale, {}, "close") == "关闭")
		end
		for _, locale in { "zh-tw", "zh-hant", "zh-hk", "zh-mo", "zh-hant-hk" } do
			CHECK(tr(locale, {}, "close") == "關閉")
		end
	end

	do
		CASE("custom chinese strings are used for equivalent locales")
		CHECK(tr("zh-tw", { ["zh-hant"] = { close = "離開" } }, "close") == "離開")
		CHECK(tr("zh-hant", { ["zh-tw"] = { close = "離開" } }, "close") == "離開")
		CHECK(tr("zh-cn", { ["zh-hans"] = { close = "离开" } }, "close") == "离开")
		CHECK(tr("zh-cn", { ["zh-hant"] = { close = "離開" } }, "close") == "关闭")

		local both = { ["zh-hant"] = { close = "離開" }, ["zh-hk"] = { close = "閂" } }
		CHECK(tr("zh-hk", both, "close") == "閂")
		CHECK(tr("zh-tw", both, "close") == "離開")
	end

	do
		CASE("an unsupported locale falls back to english")
		CHECK(tr("xx-yy", {}, "close") == "Close")
		CHECK(tr("", {}, "close") == "Close")
	end

	do
		CASE("locales ignore case and accept underscores")
		CHECK(tr("ES_MX", {}, "close") == "Cerrar")
		CHECK(translate.normalize("pt_BR") == "pt-br")
	end

	do
		CASE("custom strings win over built-in ones")
		CHECK(tr("es", { es = { close = "Salir" } }, "close") == "Salir")
	end

	do
		CASE("strings left out of a custom translation use the built-in ones")
		CHECK(tr("es", { es = { close = "Salir" } }, "clear") == "Limpiar")
	end

	do
		CASE("a regional string wins over one for the language")
		local custom = { es = { close = "Salir" }, ["es-mx"] = { close = "Cerrar ya" } }
		CHECK(tr("es-mx", custom, "close") == "Cerrar ya")
		CHECK(tr("es-es", custom, "close") == "Salir")
	end

	do
		CASE("new languages fall back to custom english, then built-in english")
		local custom = { it = { close = "Chiudi" }, en = { clear = "Wipe" } }
		CHECK(tr("it-it", custom, "close") == "Chiudi")
		CHECK(tr("it-it", custom, "clear") == "Wipe")
		CHECK(tr("it-it", custom, "hint_run") == "run")
	end

	do
		CASE("params are filled in literally")
		CHECK(tr("en", {}, "running", { command = "100% {command}" }) == "Running 100% {command}...")
		CHECK(tr("en", {}, "more", { count = 3 }) == "+3 more")
	end

	do
		CASE("unknown names in braces are left alone")
		CHECK(tr("en", { en = { more = "{oops} {count}" } }, "more", { count = 3 }) == "{oops} 3")
	end

	do
		CASE("unknown strings are an error")
		CHECK(not pcall(tr, "en", {}, "nonexistent"))
	end

	do
		CASE("built-in translations have every string, with the same placeholders")
		local english = table.clone(messages.templates) :: { [string]: string }
		for key, template in translations.en :: any do
			english[key] = template
		end

		local problems = {}
		for locale, strings: any in translations do
			if locale == "en" then
				continue
			end
			for key, template in english do
				if strings[key] == nil or placeholders(strings[key]) ~= placeholders(template) then
					table.insert(problems, `{locale}.{key}`)
				end
			end
			for key in strings do
				if english[key] == nil then
					table.insert(problems, `{locale}.{key}`)
				end
			end
		end
		CHECK(table.concat(problems, " ") == "")
	end
end)

local function error_of(locale: string, custom: types.Translations, res: centurion.Result<unknown>): string?
	return if res.success then nil else translate.message(locale, custom, res.error, res.key, res.params)
end

TEST("translate errors", function()
	local count = centurion.args.number("count") :: any

	do
		CASE("an error inside another is translated too")
		local res = centurion.check_args(executor, { "abc" }, { count })
		CHECK(error_of("es-mx", {}, res) == "Valor no válido para 'count': 'abc' no es un número")
	end

	do
		CASE("languages without a translation use the error's text")
		local res = centurion.check_args(executor, { "abc" }, { count })
		CHECK(error_of("it-it", {}, res) == "Invalid value for 'count': 'abc' is not a number")
		CHECK(error_of("en-us", {}, res) == "Invalid value for 'count': 'abc' is not a number")
	end

	do
		CASE("english errors can be customised")
		local res = centurion.check_args(executor, {}, { count })
		CHECK(error_of("en-us", { en = { missing_argument = "{name}?" } }, res) == "count?")
	end

	do
		CASE("errors from custom types are shown as they are")
		local custom = centurion.register_type("translate_custom", {
			transform = function(_text: string): centurion.Result<string>
				return centurion.result.err("Nope") :: any
			end,
		})
		local res = centurion.check_args(executor, { "a" }, { custom("item") :: any })
		CHECK(error_of("es", {}, res) == "Valor no válido para 'item': Nope")
	end

	do
		CASE("text in an error isn't filled in again")
		local res = centurion.check_args(executor, { "{name}" }, { count })
		CHECK(error_of("es", {}, res) == "Valor no válido para 'count': '{name}' no es un número")
	end

	do
		CASE("analysis errors are translated")
		CHECK(error_of("es", {}, analyse(executor, "nonexistent", 12).result) == "Comando desconocido")
		CHECK(
			error_of("es", {}, analyse(executor, 'nonexistent "a', 15).result)
				== "Comillas sin cerrar en la posición 13"
		)
	end
end)

TEST("translate suggestions", function()
	centurion.register_command("translate_target", {
		arguments = function()
			return centurion.args.players(
				"targets",
				nil,
				{
					{ text = "@staff", description = "Every moderator" },
					{ text = "@team", description = "Your team", description_key = "team_description" },
				} :: any
			)
		end,
		callback = function() end,
	})

	local function description_of(locale: string, custom: types.Translations, name: string): string?
		for _, suggestion in analyse(executor, "translate_target ", 18).suggestions do
			if suggestion.name == name then
				return translate.message(locale, custom, suggestion.description or "", suggestion.description_key)
			end
		end
		return nil
	end

	do
		CASE("player suggestions are translated")
		CHECK(description_of("es", {}, "@me") == "Tú")
		CHECK(description_of("es", {}, "@random") == "Un jugador al azar")
		CHECK(description_of("es", {}, "@all") == "Todos los jugadores")
		CHECK(description_of("es", {}, "@others") == "Todos los jugadores menos tú")
		CHECK(description_of("en-us", {}, "@all") == "Every player")
	end

	do
		CASE("other descriptions are shown as they are, unless they have a key")
		CHECK(description_of("es", {}, "@staff") == "Every moderator")
		CHECK(description_of("es", {}, "@team") == "Your team")
		CHECK(description_of("es", { es = { team_description = "Tu equipo" } }, "@team") == "Tu equipo")
	end

	centurion.unregister_command("translate_target")
end)

return nil
