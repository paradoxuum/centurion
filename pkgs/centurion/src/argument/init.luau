local messages = require("./messages")
local parse = require("./parse")
local result = require("./result")
local types = require("./types")

local arg_types: { [string]: types.ArgumentType<unknown> } = {}

-- the declarator returns an `Argument`, but it is typed as the transformed
-- value so that a command's `arguments()` tuple types its callback parameters
local function declarator<T, O>(type_name: string): types.ArgumentFn<T, O>
	local function create(
		name: string,
		description: string?,
		suggestions: types.SuggestionList?,
		options: O?
	): types.Argument<O>
		return {
			name = name,
			description = description,
			type = type_name,
			optional = false,
			suggestions = suggestions,
			options = options,
		}
	end

	return (create :: any) :: types.ArgumentFn<T, O>
end

-- `O` is inferred from the type of `arg` in `transform`. props are read-only so
-- that a table which isn't a literal, like the one from `enum`, is accepted
local function register_type<T, O>(
	type_name: string,
	data: {
		read transform: (text: string, executor: Player, arg: types.Argument<O>) -> types.Result<T>,
		read suggestions: ((
			text: string,
			executor: Player,
			arg: types.Argument<O>,
			context: types.SuggestionContext
		) -> types.SuggestionList)?,
		read check: ((text: string, executor: Player, arg: types.Argument<O>) -> (string | types.Err)?)?,
	}
): types.ArgumentFn<T, O>
	assert(arg_types[type_name] == nil, `Argument type '{type_name}' is already registered.`)

	arg_types[type_name] = {
		kind = "single",
		transform = data.transform,
		suggestions = data.suggestions,
		check = data.check,
	} :: any

	return declarator(type_name)
end

local function register_list_type<T, O>(
	type_name: string,
	data: {
		read transform: (text: { string }, executor: Player, arg: types.Argument<O>) -> types.Result<T>,
		read suggestions: ((
			text: string,
			executor: Player,
			arg: types.Argument<O>,
			context: types.SuggestionContext
		) -> types.SuggestionList)?,
		read check: ((text: { string }, executor: Player, arg: types.Argument<O>) -> (string | types.Err)?)?,
	}
): types.ArgumentFn<T, O>
	assert(arg_types[type_name] == nil, `Argument type '{type_name}' is already registered.`)

	arg_types[type_name] = {
		kind = "list",
		transform = data.transform,
		suggestions = data.suggestions,
		check = data.check,
	} :: any

	return declarator(type_name)
end

-- includes `check`, even though enums don't have one, because luau rejects a
-- table passed to `register_type` if its type leaves out an optional prop
type EnumType = {
	transform: (text: string, executor: Player, arg: types.Argument) -> types.Result<string>,
	suggestions: (
		text: string,
		executor: Player,
		arg: types.Argument,
		context: types.SuggestionContext
	) -> types.SuggestionList,
	check: ((text: string, executor: Player, arg: types.Argument) -> (string | types.Err)?)?,
}

local function enum(values: { string }): EnumType
	local transform = function(value: string): types.Result<string>
		if not table.find(values, value) then
			return messages.err("invalid_option", { text = value })
		end
		return result.success(value)
	end

	local suggestions = function()
		return values
	end

	return {
		transform = transform,
		suggestions = suggestions,
	}
end

-- `num_args` and `rest` are typed as `{ T }` so the callback receives an array.
-- that holds at runtime because any argument with `num_args` set, even to 1, is
-- passed as an array; only arguments without it are passed as a single value
local function num_args<T>(argument: T, num: number): { T }
	local arg = table.clone(argument :: types.Argument)
	arg.num_args = num
	return arg :: { T }
end

local function rest<T>(argument: T): { T }
	local arg = table.clone(argument :: types.Argument)
	arg.num_args = "rest"
	return arg :: { T }
end

local function optional<T>(argument: T): T | nil
	local arg = table.clone(argument :: types.Argument)
	arg.optional = true
	return arg
end

export type ArgumentRange = {
	first: number,
	last: number,
}

local function assign(args: { types.Argument }, count: number): ({ ArgumentRange }, number)
	local ranges: { ArgumentRange } = {}

	local index = 1
	for i, arg in args do
		local n_args = arg.num_args or 1
		local last = math.min(if n_args == "rest" then count else index + n_args - 1, count)

		ranges[i] = { first = index, last = last }
		index = math.max(index, last + 1)
	end

	return ranges, index
end

-- when `checking`, a type's `check` is used instead of its `transform` if it has
-- one, and the value is nil
local function value_of(executor: Player, arg: types.Argument, raw: string, checking: boolean): types.Result<unknown>
	local arg_type = arg_types[arg.type]
	assert(arg_type, `Argument type '{arg.type}' is not registered`)

	local parsed_text = {}
	for _, token in parse(raw, arg_type.kind == "single" and " " or ",").tokens do
		table.insert(parsed_text, token.text)
	end

	-- the text matches the type's kind, which the union of function types hides
	local text: any = if arg_type.kind == "single" then parsed_text[1] or "" else parsed_text
	local type_data: any = arg_type
	local check: ((any, Player, types.Argument) -> (string | types.Err)?)? = if checking then type_data.check else nil
	if check then
		local err = check(text, executor, arg)
		if type(err) == "string" then
			return result.error(err)
		end
		return err or result.success(nil)
	end

	return type_data.transform(text, executor, arg)
end

local function transform_value(executor: Player, arg: types.Argument, raw: string): types.Result<unknown>
	return value_of(executor, arg, raw, false)
end

local function check_value(executor: Player, arg: types.Argument, raw: string): types.Result<unknown>
	return value_of(executor, arg, raw, true)
end

local function run(
	executor: Player,
	input: { string },
	args: { types.Argument },
	checking: boolean
): types.Result<{ unknown }>
	local transformed_args: { unknown } = {}
	local ranges, next_index = assign(args, #input)

	for i, arg in args do
		local n_args = arg.num_args or 1
		local range = ranges[i]
		local count = range.last - range.first + 1

		if count <= 0 then
			if arg.optional then
				continue
			end

			return messages.err("missing_argument", { name = arg.name })
		end

		local values: { unknown } = {}
		for j = range.first, range.last do
			local res = value_of(executor, arg, input[j], checking)
			if not res.success then
				-- the type may be someone else's, and whatever it put in its error
				-- might not survive being sent to the client
				local reason = messages.sanitize(res)
				if count > 1 then
					local index = j - range.first + 1
					return messages.err("invalid_list_value", { index = index, name = arg.name, error = reason })
				end
				return messages.err("invalid_value", { name = arg.name, error = reason })
			end
			values[j - range.first + 1] = res.value
		end

		if type(n_args) == "number" and count ~= n_args then
			return messages.err(
				if n_args == 1 then "expected_value" else "expected_values",
				{ expected = n_args, name = arg.name, count = count }
			)
		end

		if arg.num_args == nil then
			transformed_args[i] = values[1]
		else
			transformed_args[i] = values
		end
	end

	if next_index <= #input then
		local expected = next_index - 1
		if expected == 0 then
			return messages.err("expected_no_arguments", { count = #input })
		end

		return messages.err(
			if expected == 1 then "expected_argument" else "expected_arguments",
			{ expected = expected, count = #input }
		)
	end

	return result.success(transformed_args)
end

local function transform(executor: Player, input: { string }, args: { types.Argument }): types.Result<{ unknown }>
	return run(executor, input, args, false)
end

-- like `transform`, but cheap enough to run while typing
local function check(executor: Player, input: { string }, args: { types.Argument }): types.Result<{ unknown }>
	return run(executor, input, args, true)
end

return {
	register_type = register_type,
	register_list_type = register_list_type,
	enum = enum,
	optional = optional,
	num_args = num_args,
	rest = rest,
	assign = assign,
	transform_value = transform_value,
	check_value = check_value,
	transform = transform,
	check = check,
	types = arg_types,
}
