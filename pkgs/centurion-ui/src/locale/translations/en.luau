local types = require("../../types")

-- text from centurion, like errors, comes in english already, so it's left out
local strings: types.Strings = {
	placeholder = "Type a command",
	running = "Running {command}...",
	clear = "Clear",
	close = "Close",
	close_hint = "{key} to close",
	more = "+{count} more",

	hint_complete = "complete",
	hint_select = "select",
	hint_edit = "edit",
	hint_run = "run",
	hint_close = "close",

	error = "error",
	command_executed = "Command executed",
	unknown_command = "Unknown command",
	unclosed_quote = "Unclosed quote at position {position}",
	execute_failed = "Failed to execute command",

	clear_description = "Clear the command history",
	theme_description = "Change the terminal theme",
	theme_argument = "The name of the theme to switch to",
	theme_changed = "Theme changed to {theme}",
	theme_missing = "Theme '{theme}' does not exist.",
}

return strings
