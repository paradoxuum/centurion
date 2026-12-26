local argument = require("./argument")
local context = require("./context")
local guard = require("./guard")
local log = require("./log")
local messages = require("./messages")
local permission = require("./permission")
local resolve = require("./resolve")
local services = require("./services")
local types = require("./types")

local commands: types.CommandMap = {}
-- lowercased name -> registered name, so input can name a command in any case
local by_lower: { [string]: string } = {}

type RegisterCallback = (name: string, command: types.Command<unknown>) -> ()

local on_register_callbacks: { RegisterCallback } = {}
local on_unregister_callbacks: { RegisterCallback } = {}
local on_execute_callbacks: { (ctx: types.ExecutionContext) -> () } = {}
local on_fail_callbacks: { (ctx: types.ExecutionContext, reason: types.FailReason) -> () } = {}

type NetworkHandler = (command: string, args: { string }, input: string?) -> types.ExecutionResult

local network_handler: NetworkHandler?

local function set_network_handler(callback: NetworkHandler)
	network_handler = callback
end

local function notify(event: string, listeners: { (...any) -> () }, ctx: types.ExecutionContext, ...: any)
	for _, callback in table.clone(listeners) do
		local ok, err = xpcall(callback :: any, log.capture, ctx, ...)
		if not ok then
			local caught: log.CaughtError = err
			log.error(`{event} listener failed for '{ctx.input}': {caught.message}`, {
				executor = ctx.executor,
				command = ctx.command,
				input = ctx.input,
				traceback = caught.traceback,
			})
		end
	end
end

local function fail(ctx: types.ExecutionContext, reason: types.FailReason): types.ExecutionContext
	local before = ctx.response
	local message = before and before.message
	local key = before and before.key

	notify("on_command_fail", on_fail_callbacks :: any, ctx, reason)

	-- a ui shows the key's translation instead of the message, which would undo a
	-- listener's changes to the message
	local response = ctx.response
	if response and key ~= nil and response.key == key and response.message ~= message then
		response.key = nil
		response.params = nil
	end

	return ctx
end

local function call_guard(ctx: types.ExecutionContext, name: string, callback: (ctx: types.ExecutionContext) -> boolean)
	local result, value = xpcall(callback :: any, log.capture, ctx)
	if not result then
		local caught: log.CaughtError = value
		log.error(`Guard execution failed for '{name}': {caught.message}`, {
			executor = ctx.executor,
			command = ctx.command,
			input = ctx.input,
			guard = name,
			traceback = caught.traceback,
		})
		messages.respond(ctx, messages.err("execute_failed"))
		return false
	end

	if value == true then
		return true
	end

	if value ~= false then
		log.warn(`Guard '{name}' returned {typeof(value)} instead of a boolean. Did you forget to return true?`, {
			executor = ctx.executor,
			command = ctx.command,
			input = ctx.input,
			guard = name,
		})
	end

	if not ctx.response then
		messages.respond(ctx, messages.err("not_executable"))
	end

	return false
end

-- takes the executor and name from `execute`'s own parameters rather than the
-- context, since guards and transforms receive the context and can modify it
local function check_access(
	executor: Player,
	name: string,
	command: types.Command<unknown>?
): (types.FailReason?, types.Err?)
	if command == nil or commands[name] ~= command then
		return "unknown", messages.err("unknown_command")
	end

	if not permission.can_execute(executor, command) then
		if permission.options.hide then
			return "permission", messages.err("unknown_command")
		end

		return "permission", messages.err("no_permission")
	end

	return nil, nil
end

-- `input` is the raw, untokenized string the executor submitted. Pass it
-- whenever it's available so that `ctx.input` keeps the original quoting.
local function execute(
	executor: Player,
	given_name: string,
	raw_args: { string }?,
	input: string?
): types.ExecutionContext
	-- names ignore case like typed input does, and from here on are the name as
	-- registered. one that isn't registered is kept as given for the response
	local name = if commands[given_name] ~= nil then given_name else by_lower[given_name:lower()] or given_name

	-- normalised up front so the network handler always gets a table too
	local args = raw_args or {}
	local command = commands[name]
	local denied, denied_error = check_access(executor, name, command)
	if denied then
		local ctx = context(executor, name, args, input)
		messages.respond(ctx, denied_error :: types.Err)
		return fail(ctx, denied)
	end

	if not command.callback then
		assert(network_handler, "Network handler must be set before server command execution on the client.")
		-- the result came from the server, so it has no reply or error
		return network_handler(name, args, input) :: any
	end

	local ctx = context(executor, name, args, input)

	-- clone so that a guard removing itself (or another global
	-- guard) mid-loop can't cause the next one to be skipped
	for i, v in table.clone(guard.global_guards) do
		if not call_guard(ctx, `global guard #{i}`, v) then
			return fail(ctx, "guard")
		end
	end

	if command.guards then
		for i, cmd_guard in command.guards do
			if type(cmd_guard) ~= "string" then
				if not call_guard(ctx, `guard #{i}`, cmd_guard :: types.Guard) then
					return fail(ctx, "guard")
				end
				continue
			end

			-- registration checks that named guards exist, but one can be
			-- unregistered afterwards. fail closed rather than skip it
			local guard_callback = guard.guards[cmd_guard]
			if not guard_callback then
				log.warn(`Guard '{cmd_guard}' used by command '{name}' is not registered.`, {
					executor = executor,
					command = name,
					input = ctx.input,
					guard = cmd_guard,
				})
				messages.respond(ctx, messages.err("execute_failed"))
				return fail(ctx, "guard")
			end

			if not call_guard(ctx, cmd_guard, guard_callback) then
				return fail(ctx, "guard")
			end
		end
	end

	-- always transform, even with no declared arguments, so that commands
	-- taking none still reject extra input
	local command_args: { types.Argument } = if command.arguments
		then { command.arguments() } :: { types.Argument }
		else {}

	-- transforms are user code too, so a throwing one is handled like a
	-- throwing guard or callback rather than escaping to the network handler
	local transformed, res = xpcall(argument.transform :: any, log.capture, executor, args, command_args)
	if not transformed then
		local caught: log.CaughtError = res
		log.error(`Failed to transform arguments for '{ctx.input}': {caught.message}`, {
			executor = executor,
			command = name,
			input = ctx.input,
			traceback = caught.traceback,
		})
		messages.respond(ctx, messages.err("execute_failed"))
		return fail(ctx, "arguments")
	end

	if not res.success then
		messages.respond(ctx, res)
		return fail(ctx, "arguments")
	end

	-- guards and transforms can yield, so the executor's roles may have been revoked,
	-- or the command replaced, since the previous check
	denied, denied_error = check_access(executor, name, command)
	if denied then
		messages.respond(ctx, denied_error :: types.Err)
		return fail(ctx, denied)
	end

	-- unpack up to the declared argument count so that omitted optional
	-- arguments don't truncate the ones after them
	local success, value = xpcall(command.callback :: any, log.capture, ctx, unpack(res.value, 1, #command_args))
	if not success then
		local caught: log.CaughtError = value
		log.error(`Failed to execute '{ctx.input}': {caught.message}`, {
			executor = executor,
			command = name,
			input = ctx.input,
			traceback = caught.traceback,
		})
		messages.respond(ctx, messages.err("execute_failed"))
		return fail(ctx, "callback")
	end

	if type(value) == "string" then
		ctx.reply(value)
	end

	notify("on_command_execute", on_execute_callbacks :: any, ctx)
	return ctx
end

local function check_arity(name: string, callback: (...any) -> any, declared: number, offset: number)
	local nparams, is_vararg = debug.info(callback, "a")

	if is_vararg or nparams == 0 then
		return
	end

	local takes = (nparams :: number) - offset
	if takes ~= declared then
		log.warn(
			`Command '{name}' declares {declared} {declared == 1 and "argument" or "arguments"} but its callback takes {takes}.`,
			{ command = name }
		)
	end
end

-- a name has to be what typing it resolves to, or the command could only be run
-- from code
local function validate_name(name: string)
	local resolved = resolve({ [name] = true } :: any, name)
	if resolved.name ~= name or resolved.name_end ~= #resolved.tokens or name:find("[^%S ]") then
		error(
			`Command name '{name}' can't be typed. Names need at least one word, with single spaces between words, no backslashes, and no word starting with a quote.`
		)
	end
end

local function validate_command(name: string, command: types.Command<unknown>)
	local args: { types.Argument } = command.arguments and { command.arguments() } :: { types.Argument } or {}

	if command.guards then
		for _, cmd_guard in command.guards do
			if type(cmd_guard) == "string" then
				assert(guard.guards[cmd_guard], `Guard '{cmd_guard}' used by command '{name}' is not registered.`)
			end
		end
	end

	local has_roles = command.roles ~= nil and #command.roles > 0
	local has_permissions = command.permissions ~= nil and #command.permissions > 0

	-- roles only exist on the server, so a restricted command registered on the
	-- client could never pass can_execute. synced commands have these stripped
	if (has_roles or has_permissions) and services.RunService:IsRunning() and not services.RunService:IsServer() then
		error(
			`Command '{name}' restricts roles or permissions, which are only checked on the server. Register it on the server instead.`
		)
	end

	if command.roles then
		for _, role_name in command.roles do
			assert(permission.roles[role_name], `Role '{role_name}' used by command '{name}' is not registered.`)
		end
	end

	local optional_found = false
	for i, arg in args do
		assert(argument.types[arg.type], `Argument type '{arg.type}' for argument '{arg.name}' is not registered.`)

		if arg.optional then
			optional_found = true
		elseif optional_found then
			error(`Required argument '{arg.name}' cannot follow an optional argument.`)
		end

		local n = arg.num_args
		if n == "rest" then
			if i ~= #args then
				error(`Argument '{arg.name}' is declared as 'rest' but is not the last argument.`)
			end
		elseif n ~= nil and (type(n) ~= "number" or n < 1 or n % 1 ~= 0) then
			error(`Argument '{arg.name}' has an invalid num_args: {n}. Expected a whole number of at least 1.`)
		end
	end

	-- a command synced from the server has no callback on the client, since it
	-- executes over the network handler instead
	if command.callback then
		check_arity(name, command.callback :: any, #args, 1)
	end
end

-- also takes commands without a callback, which is how ones synced from the
-- server are registered on the client
local function register_synced<T...>(name: string | { string }, command: types.Command<T...>)
	local names: { string } = typeof(name) == "string" and { name } or (name :: { string })

	assert(#names > 0, "A command needs at least one name.")
	for _, v in names do
		validate_name(v)
	end
	validate_command(names[1], command :: types.Command<unknown>)

	-- names are matched ignoring case, so two that differ only in case would be
	-- ambiguous, including two aliases of the same command
	local claimed: { [string]: string } = {}
	for _, v in names do
		assert(commands[v] == nil, "Command with name '" .. v .. "' is already registered.")

		local lower = v:lower()
		local existing = by_lower[lower] or claimed[lower]
		if existing ~= nil then
			error(`Command name '{v}' conflicts with '{existing}', since command names ignore case.`)
		end
		claimed[lower] = v
	end

	for _, v in names do
		commands[v] = command :: any
		by_lower[v:lower()] = v
	end

	-- once per name, so listeners see every alias
	for _, v in names do
		for _, callback in table.clone(on_register_callbacks) do
			callback(v, command :: types.Command<unknown>)
		end
	end
end

-- `N` works around a new solver bug. a table literal can only omit optional props
-- in a generic call if one of its type parameters is inferred, and packs like
-- `T...` don't count, so `N` is there to always be inferred from the name
local function register<N, T...>(name: N & (string | { string }), command: types.Command<T...>)
	if type(command.callback) ~= "function" then
		local names = name :: string | { string }
		local first = if type(names) == "table" then names[1] else names
		error(`Command '{first}' needs a callback function.`)
	end
	register_synced(name, command)
end

-- `N` is needed for the same reason as in `register`
local function command<N, T...>(
	name: N & (string | { string }),
	definition: types.CommandDefinition<T...>
): types.CommandBuilder<T...>
	return {
		callback = function(_self, callback)
			local cmd = table.clone(definition) :: any
			cmd.callback = callback
			register(name, cmd :: types.Command<T...>)
		end,
	}
end

local function unregister(name: string)
	assert(commands[name] ~= nil, "Command with name '" .. name .. "' is not registered.")

	local cmd_definition = commands[name]

	-- unregistering any name removes the command's aliases too
	local names: { string } = {}
	for k, v in commands do
		if cmd_definition == v then
			table.insert(names, k)
		end
	end
	table.sort(names)

	for _, v in names do
		commands[v] = nil
		by_lower[v:lower()] = nil
	end

	for _, v in names do
		for _, callback in table.clone(on_unregister_callbacks) do
			callback(v, cmd_definition :: types.Command<unknown>)
		end
	end
end

local function on_register(callback: RegisterCallback)
	table.insert(on_register_callbacks, callback)

	return function()
		local index = table.find(on_register_callbacks, callback)
		if index then
			table.remove(on_register_callbacks, index)
		end
	end
end

local function on_unregister(callback: RegisterCallback)
	table.insert(on_unregister_callbacks, callback)

	return function()
		local index = table.find(on_unregister_callbacks, callback)
		if index then
			table.remove(on_unregister_callbacks, index)
		end
	end
end

local function on_execute(callback: (ctx: types.ExecutionContext) -> ())
	table.insert(on_execute_callbacks, callback)

	return function()
		local index = table.find(on_execute_callbacks, callback)
		if index then
			table.remove(on_execute_callbacks, index)
		end
	end
end

local function on_fail(callback: (ctx: types.ExecutionContext, reason: types.FailReason) -> ())
	table.insert(on_fail_callbacks, callback)

	return function()
		local index = table.find(on_fail_callbacks, callback)
		if index then
			table.remove(on_fail_callbacks, index)
		end
	end
end

return {
	set_network_handler = set_network_handler,
	execute = execute,
	register = register,
	register_synced = register_synced,
	command = command,
	unregister = unregister,
	on_register = on_register,
	on_unregister = on_unregister,
	on_execute = on_execute,
	on_fail = on_fail,
	commands = commands,
	by_lower = by_lower,
	check_arity = check_arity,
}
