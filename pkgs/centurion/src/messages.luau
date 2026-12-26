local types = require("./types")

-- the text the framework shows, in english. names in braces are filled in.
-- errors carry their key and params besides the finished text, so that a ui can
-- show them in another language
local templates: { [string]: string } = {
	unknown_command = "Unknown command",
	no_permission = "You do not have permission to execute this command.",
	not_executable = "You cannot execute this command.",
	execute_failed = "Failed to execute command.",

	rate_limited = "You're running commands too quickly. Try again in a moment.",
	command_too_long = "Command name is too long (max {max} characters).",
	too_many_arguments = "Too many arguments (max {max}).",
	argument_too_long = "Argument is too long (max {max} characters).",
	input_too_long = "Input is too long (max {max} characters).",

	-- `error` is the error of the value itself, which has its own key
	invalid_value = "Invalid value for '{name}': {error}",
	invalid_list_value = "Invalid value #{index} for '{name}': {error}",
	missing_argument = "Missing required argument: {name}",
	expected_value = "Expected {expected} value for '{name}', got {count}",
	expected_values = "Expected {expected} values for '{name}', got {count}",
	expected_no_arguments = "Expected no arguments, got {count}",
	expected_argument = "Expected at most {expected} argument, got {count}",
	expected_arguments = "Expected at most {expected} arguments, got {count}",

	invalid_option = "'{text}' is not a valid option",
	invalid_number = "'{text}' is not a number",
	invalid_integer = "'{text}' is not an integer",
	invalid_boolean = "'{text}' is not a boolean",

	player_not_found = "Player '{text}' not found.",
	player_suggestion = "Player '{text}' not found. Did you mean {name}?",
	player_ambiguous = "'{text}' matches more than one player: {names}.",
	player_ambiguous_more = "'{text}' matches more than one player: {names} and {count} more.",
	player_not_allowed = "'{text}' can't be used here.",
	no_players = "There are no players to choose from.",

	invalid_user = "'{text}' is not a valid username or #id.",
	user_not_found = "User '{text}' not found.",
	user_id_not_found = "User #{id} not found.",
	team_not_found = "Team '{text}' not found.",

	brick_color_not_found = "BrickColor '{text}' not found.",
	invalid_hex = "Invalid hex code: {text}",
	rgb_count = "RGB color must have exactly 3 components.",
	rgb_invalid = "All RGB components must be valid numbers.",
	rgb_range = "RGB components must be between 0 and 255.",
	vector_count = "Vector must have {count} components.",
	vector_invalid = "All vector components must be valid numbers.",

	invalid_duration = "Invalid duration format: {text}",
	invalid_duration_unit = "Invalid duration unit: {text}",
	duration_too_long = "Duration is too long: {text}",

	-- descriptions of the player suggestions
	me_description = "Yourself",
	random_description = "A random player",
	all_description = "Every player",
	others_description = "Every player except you",
}

-- names in braces that aren't in `params` are left as they are
local function fill(template: string, params: types.ErrorParams): string
	return (
		template:gsub("{([%w_]+)}", function(name: string): string
			local value: any = (params :: any)[name]
			if value == nil then
				return `\{{name}}`
			end
			return if type(value) == "table" then value.error else tostring(value)
		end)
	)
end

local function err(key: string, params: types.ErrorParams?): types.Err
	local template = templates[key]
	assert(template, `Unknown message '{key}'`)

	return {
		success = false,
		error = if params then fill(template, params) else template,
		key = key,
		params = params,
	}
end

-- how deep errors can be nested in each other's params. the framework's own only
-- go one level deep, and a custom type's could contain itself
local MAX_NESTING = 4

-- a copy of an error with only what's safe to send to the client. it can come
-- from someone else's type, and a value that a remote rejects would stop every
-- later event from reaching the player too
local function sanitize(res: types.Err, nesting: number?): types.Err
	local level = nesting or 1
	local copy = {
		success = false :: false,
		error = tostring(res.error),
		key = nil :: string?,
		params = nil :: types.ErrorParams?,
	}

	-- without its params, the error can only be shown as its finished text
	if type(res.key) ~= "string" or level > MAX_NESTING then
		return copy
	end

	local params: { [string]: string | number | types.Err }? = nil
	if type(res.params) == "table" then
		local copied: { [string]: string | number | types.Err } = {}
		for name, value: any in res.params :: any do
			if type(name) ~= "string" then
				continue
			end

			if type(value) == "string" or type(value) == "number" then
				copied[name] = value
			elseif type(value) ~= "table" then
				copied[name] = tostring(value)
			elseif value.error ~= nil then
				copied[name] = sanitize(value, level + 1)
			end
		end
		params = copied
	end

	return { success = false, error = copy.error, key = res.key, params = params }
end

-- responds with an error, keeping its key and params
local function respond(ctx: types.ExecutionContext, res: types.Err)
	ctx.error(res.error)

	local response = ctx.response :: types.Response
	response.key = res.key
	response.params = res.params
end

return {
	err = err,
	respond = respond,
	sanitize = sanitize,
	templates = templates,
}
