local centurion = require("../centurion")
export type Suggestion = {
	name: string,
	type: string,
	description: string?,
}

-- translates a command's or argument's description, or returns nil to leave it
export type TranslateDescription = (description: string, locale: string) -> string?

export type Options = {
	hide_on_lost_focus: boolean,
	activation_keys: { Enum.KeyCode },
	theme: Theme,
	font: Font,
	transparency: number,
	format_date: (log: Log) -> string,
	visible_suggestions: number,
	max_suggestions: number,

	header_title: string,
	header_icon: string,
	clear_button: boolean,

	text_size: number,
	subtext_size: number,

	anchor: Vector2,
	width: UDim,
	position: UDim2,
	display_order: number,

	locale: string?,
	translations: Translations,
	auto_localize: boolean,
	translate_description: TranslateDescription?,
}

export type OptionsPartial = {
	hide_on_lost_focus: boolean?,
	activation_keys: { Enum.KeyCode }?,
	theme: Theme?,
	font: Font?,
	transparency: number?,
	format_date: ((log: Log) -> string)?,
	visible_suggestions: number?,
	max_suggestions: number?,

	header_title: string?,
	header_icon: string?,
	clear_button: boolean?,

	text_size: number?,
	subtext_size: number?,

	anchor: Vector2?,
	width: UDim?,
	position: UDim2?,
	display_order: number?,

	locale: string?,
	translations: Translations?,
	auto_localize: boolean?,
	translate_description: TranslateDescription?,
}

export type Theme = {
	background: Color3,
	surface: Color3,
	text: Color3,
	subtext: Color3,
	highlight: Color3,
	success: Color3,
	error: Color3,
}

-- text that can be translated. anything left out falls back to another locale
export type Strings = {
	placeholder: string?,
	running: string?,
	clear: string?,
	close: string?,
	close_hint: string?,
	more: string?,
	hint_complete: string?,
	hint_select: string?,
	hint_edit: string?,
	hint_run: string?,
	hint_close: string?,
	error: string?,
	command_executed: string?,
	unknown_command: string?,
	unclosed_quote: string?,
	execute_failed: string?,
	clear_description: string?,
	theme_description: string?,
	theme_argument: string?,
	theme_changed: string?,
	theme_missing: string?,

	-- errors from centurion
	no_permission: string?,
	not_executable: string?,
	rate_limited: string?,
	command_too_long: string?,
	too_many_arguments: string?,
	argument_too_long: string?,
	input_too_long: string?,
	invalid_value: string?,
	invalid_list_value: string?,
	missing_argument: string?,
	expected_value: string?,
	expected_values: string?,
	expected_no_arguments: string?,
	expected_argument: string?,
	expected_arguments: string?,
	invalid_option: string?,
	invalid_number: string?,
	invalid_integer: string?,
	invalid_boolean: string?,
	player_not_found: string?,
	player_suggestion: string?,
	player_ambiguous: string?,
	player_ambiguous_more: string?,
	player_not_allowed: string?,
	no_players: string?,
	invalid_user: string?,
	user_not_found: string?,
	user_id_not_found: string?,
	team_not_found: string?,
	brick_color_not_found: string?,
	invalid_hex: string?,
	rgb_count: string?,
	rgb_invalid: string?,
	rgb_range: string?,
	vector_count: string?,
	vector_invalid: string?,
	invalid_duration: string?,
	invalid_duration_unit: string?,
	duration_too_long: string?,

	-- descriptions of centurion's player suggestions
	me_description: string?,
	random_description: string?,
	all_description: string?,
	others_description: string?,

	-- for the keys of your own errors and suggestion descriptions
	[string]: string,
}

-- strings by locale, e.g. `es` or `pt-br`
export type Translations = { [string]: Strings }

export type AnalysisSuggestion = {
	kind: "command" | "argument",
	name: string,
	description: string?,
	-- the translation to use for the description, if there is one
	description_key: string?,
	-- ranges of `name` that match the input
	matches: { vector },

	span: vector,
	replace: string,
}

export type AnalysisArgument = {
	index: number,
	type: string,
	kind: "single" | "list",
}

export type AnalysisResult = {
	result: centurion.Result<unknown>,
	command: string?,
	argument: AnalysisArgument?,
	suggestions: { AnalysisSuggestion },
	-- matches left out by the suggestion limit
	hidden_suggestions: number?,
}

export type Log = {
	command: string,
	response: centurion.Response,
}

export type TextStyle = "normal" | "error" | "subtext" | "bg" | "highlight"

-- a range of text drawn in one color, from first to last inclusive
export type TextSegment = {
	first: number,
	last: number,
	color: Color3,
}

return nil
