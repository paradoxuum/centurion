import { Response } from "@rbxts/centurion";

export interface Options {
	hide_on_lost_focus: boolean;
	activation_keys: Enum.KeyCode[];
	theme: Theme;
	font: Font;
	transparency: number;
	format_date: (log: Log) => string;
	visible_suggestions: number;
	max_suggestions: number;

	header_title: string;
	header_icon: string;
	clear_button: boolean;

	text_size: number;
	subtext_size: number;

	anchor: Vector2;
	width: UDim;
	position: UDim2;
	display_order: number;

	locale?: string;
	translations: Translations;
	/** Whether Roblox can capture and translate the descriptions of your commands and their arguments. */
	auto_localize: boolean;
	/**
	 * Translates the description of a command or argument. Return `undefined` to leave it to `auto_localize`.
	 * `locale` is lowercase, e.g. `pt-br`. This can't yield.
	 */
	translate_description?: (description: string, locale: string) => string | undefined;
}

export interface Strings {
	placeholder: string;
	running: string;
	clear: string;
	close: string;
	close_hint: string;
	more: string;
	hint_complete: string;
	hint_select: string;
	hint_edit: string;
	hint_run: string;
	hint_close: string;
	error: string;
	command_executed: string;
	unknown_command: string;
	unclosed_quote: string;
	execute_failed: string;
	clear_description: string;
	theme_description: string;
	theme_argument: string;
	theme_changed: string;
	theme_missing: string;

	// Errors from `@rbxts/centurion`
	no_permission: string;
	not_executable: string;
	rate_limited: string;
	command_too_long: string;
	too_many_arguments: string;
	argument_too_long: string;
	input_too_long: string;
	invalid_value: string;
	invalid_list_value: string;
	missing_argument: string;
	expected_value: string;
	expected_values: string;
	expected_no_arguments: string;
	expected_argument: string;
	expected_arguments: string;
	invalid_option: string;
	invalid_number: string;
	invalid_integer: string;
	invalid_boolean: string;
	player_not_found: string;
	player_suggestion: string;
	player_ambiguous: string;
	player_ambiguous_more: string;
	player_not_allowed: string;
	no_players: string;
	invalid_user: string;
	user_not_found: string;
	user_id_not_found: string;
	team_not_found: string;
	brick_color_not_found: string;
	invalid_hex: string;
	rgb_count: string;
	rgb_invalid: string;
	rgb_range: string;
	vector_count: string;
	vector_invalid: string;
	invalid_duration: string;
	invalid_duration_unit: string;
	duration_too_long: string;

	// Descriptions of Centurion's player suggestions.
	me_description: string;
	random_description: string;
	all_description: string;
	others_description: string;
}

/** Strings by locale, e.g. `es` or `pt-br`. Can include keys of your own errors and suggestion descriptions. */
export type Translations = Record<string, Partial<Strings> | Record<string, string>>;

export interface Theme {
	background: Color3;
	surface: Color3;
	text: Color3;
	subtext: Color3;
	highlight: Color3;
	success: Color3;
	error: Color3;
}

export interface Log {
	command: string;
	response: Response;
}

export namespace CenturionUI {
	export function mount(keys?: Enum.KeyCode[]): void;

	export function configure(options: Partial<Options>): void;

	export function register_commands(options?: { exclude?: string[]; prefix?: string }): void;

	export function clear(): void;

	export function open(): void;

	export function close(): void;

	export function toggle(): void;

	export function is_open(): boolean;

	export const themes: {
		frappe: Theme;
		macchiato: Theme;
		latte: Theme;
		mocha: Theme;
		roblox: Theme;
	};
}
