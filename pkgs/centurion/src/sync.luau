local command = require("./command")
local context = require("./context")
local limit = require("./limit")
local log = require("./log")
local messages = require("./messages")
local permission = require("./permission")
local resolve = require("./resolve")
local services = require("./services")
local types = require("./types")

-- a command as sent to the client. the callback, guards and permissions stay on
-- the server, and `arguments` is a plain array since functions can't be sent
export type SyncedCommand = {
	description: string?,
	arguments: { types.Argument }?,
}

-- the state of a command for a player. `none` means it was removed, or that they
-- can no longer see it
export type NetworkedState = { kind: "command", data: SyncedCommand } | { kind: "none" }

export type NetworkedMap = { [string]: NetworkedState }

export type SyncPayload =
	{
		type: "init",
		data: NetworkedMap,
	}
	| {
		type: "patch",
		data: NetworkedMap,
	}

export type SyncCallback = (player: Player, payload: SyncPayload) -> ()

export type SyncServer = {
	-- sends a player every command they can see. call it after `connect`
	hydrate: (player: Player) -> (),
	-- calls `callback` with each payload to send. returns a function that disconnects it
	connect: (callback: SyncCallback) -> () -> (),
}

export type SyncClient = {
	-- applies payloads from the server, in the order they arrived
	sync: (...SyncPayload) -> (),
}

local function client(): SyncClient
	local hydrated = false
	local synced: types.CommandMap = {}

	-- a synced command has no callback, so it runs on the server through the
	-- network handler. registering accepts that, but `Command` needs one
	local function to_command(cmd: SyncedCommand): types.Command<unknown>
		local args = cmd.arguments
		local registered = {
			description = cmd.description,
			arguments = if args
				then function()
					return table.unpack(args)
				end
				else nil,
		}
		return registered :: any
	end

	local function remove(key: string)
		local cmd = synced[key]
		if cmd == nil then
			return
		end

		synced[key] = nil
		if command.commands[key] == cmd then
			command.unregister(key)
		end
	end

	local function add(key: string, data: SyncedCommand)
		remove(key)

		if command.commands[key] ~= nil then
			log.warn(`Command '{key}' is already registered on the client, so the server's command was not synced.`, {
				command = key,
			})
			return
		end

		-- one command failing to register (e.g. an argument type that only
		-- exists on the server) shouldn't stop the rest of the payload
		local cmd = to_command(data)
		local ok, err = pcall(function()
			command.register_synced(key, cmd)
		end)
		if not ok then
			log.warn(`Failed to sync command '{key}': {err}`, { command = key })
			return
		end

		synced[key] = cmd
	end

	local function hydrate(state: NetworkedMap)
		hydrated = true

		for key in synced do
			if state[key] == nil then
				remove(key)
			end
		end

		for key, value in state do
			if value.kind == "command" then
				add(key, value.data)
			end
		end
	end

	local function apply(data: NetworkedMap)
		-- removed first, since a new name can conflict with a removed one that
		-- only differs in case, and the map has no order
		for key, value in data do
			if value.kind == "none" then
				remove(key)
			end
		end

		for key, value in data do
			if value.kind == "command" then
				add(key, value.data)
			end
		end
	end

	local function sync(...)
		for index = 1, select("#", ...) do
			local payload: SyncPayload = select(index, ...)

			if payload.type == "init" then
				hydrate(payload.data)
			elseif hydrated then
				apply(payload.data)
			end
		end
	end

	return {
		sync = sync,
	}
end

-- only what the client needs: the callback, guards and permissions stay on the
-- server, and the client executes over the network handler instead
local function serialize(cmd: types.Command<unknown>): NetworkedState
	return {
		kind = "command",
		data = {
			description = cmd.description,
			arguments = if cmd.arguments then { cmd.arguments() } :: { types.Argument } else nil,
		},
	}
end

type PlayerState = {
	-- the commands this player can currently see, as last sent to them
	visible: types.CommandMap,
	hydrated: boolean,
	dirty: boolean,
	disconnect: () -> (),
}

local function server(): SyncServer
	local players: { [Player]: PlayerState } = {}
	local send: SyncCallback?

	local registry: types.CommandMap = {}
	local registry_dirty = false
	local options_dirty = false

	-- a command only changes by being registered again, so it can be
	-- serialized once and the result reused for every player and every tick
	local serialized: { [types.Command<unknown>]: NetworkedState } = setmetatable({}, { __mode = "k" }) :: any

	local function get_serialized(cmd: types.Command<unknown>): NetworkedState
		local state = serialized[cmd]
		if state == nil then
			state = serialize(cmd)
			serialized[cmd] = state
		end
		return state
	end

	local function is_visible(player: Player, cmd: types.Command<unknown>)
		return not permission.options.hide or permission.can_execute(player, cmd)
	end

	local function update_key(player: Player, state: PlayerState, key: string, changes: NetworkedMap)
		local cmd = registry[key]
		local now = if cmd ~= nil and is_visible(player, cmd) then cmd else nil

		if state.visible[key] ~= now then
			state.visible[key] = now
			changes[key] = if now then get_serialized(now) else { kind = "none" }
		end
	end

	local function add_player(player: Player): PlayerState
		local existing = players[player]
		if existing then
			return existing
		end

		local state: PlayerState
		state = {
			visible = {},
			hydrated = false,
			dirty = false,
			disconnect = permission.on_roles_changed(player, function()
				state.dirty = true
			end),
		}
		players[player] = state
		return state
	end

	local function remove_player(player: Player)
		local state = players[player]
		if state then
			state.disconnect()
			players[player] = nil
		end
	end

	local function hydrate(player: Player)
		assert(send, "connect() must be called before hydrate()")

		local state = players[player]
		if not state then
			if player.Parent ~= services.Players then
				return
			end
			state = add_player(player)
		end

		state.hydrated = true
		state.dirty = false
		state.visible = {}

		local data = {}
		for key, cmd in registry do
			if is_visible(player, cmd) then
				state.visible[key] = cmd
				data[key] = get_serialized(cmd)
			end
		end

		send(
			player,
			{
				type = "init",
				data = data,
			} :: SyncPayload
		)
	end

	local function connect(callback: SyncCallback)
		send = callback
		registry = table.clone(command.commands)

		local disconnect_register = command.on_register(function()
			registry_dirty = true
		end)

		local disconnect_unregister = command.on_unregister(function()
			registry_dirty = true
		end)

		local disconnect_options = permission.on_options_changed(function()
			options_dirty = true
		end)

		-- an edited role can be held directly, inherited or a default role, so
		-- everyone is rechecked like an options change
		local disconnect_role = permission.on_role_updated(function()
			options_dirty = true
		end)

		local heartbeat = services.RunService.Heartbeat:Connect(function()
			-- the registry is diffed once, and each player then only rechecks
			-- the keys that changed. a player whose roles changed, or everyone
			-- when the permission options change, is rechecked in full
			local changed_keys: { [string]: true } = {}
			if registry_dirty then
				for key, cmd in registry do
					if command.commands[key] ~= cmd then
						changed_keys[key] = true
					end
				end
				for key, cmd in command.commands do
					if registry[key] ~= cmd then
						changed_keys[key] = true
					end
				end
				registry = table.clone(command.commands)
			end

			local recheck_all = options_dirty
			registry_dirty = false
			options_dirty = false

			if next(changed_keys) == nil and not recheck_all then
				local any_dirty = false
				for _, state in players do
					if state.dirty then
						any_dirty = true
						break
					end
				end

				if not any_dirty then
					return
				end
			end

			for player, state in players do
				local full = recheck_all or state.dirty
				state.dirty = false

				if not state.hydrated then
					continue
				end

				local changes: NetworkedMap = {}
				if full then
					for key in state.visible do
						if registry[key] == nil then
							update_key(player, state, key, changes)
						end
					end
					for key in registry do
						update_key(player, state, key, changes)
					end
				else
					for key in changed_keys do
						update_key(player, state, key, changes)
					end
				end

				if next(changes) ~= nil then
					callback(
						player,
						{
							type = "patch",
							data = changes,
						} :: SyncPayload
					)
				end
			end
		end)

		local player_added = services.Players.PlayerAdded:Connect(function(player)
			add_player(player)
		end)
		local player_removing = services.Players.PlayerRemoving:Connect(remove_player)

		for _, player in services.Players:GetPlayers() do
			add_player(player)
		end

		return function()
			disconnect_register()
			disconnect_unregister()
			disconnect_options()
			disconnect_role()
			heartbeat:Disconnect()
			player_added:Disconnect()
			player_removing:Disconnect()

			for player in players do
				remove_player(player)
			end
			send = nil
		end
	end

	return {
		hydrate = hydrate,
		connect = connect,
	}
end

-- whether `input` is the text that `cmd` and `args` were resolved from: its
-- leading unquoted tokens spell the command name and the rest are the
-- arguments, verbatim. the client sends all three, and `input` ends up in
-- `ctx.input`, which guards, listeners and logs read, so it mustn't be able to
-- describe a different command than the one that runs
local function input_matches(cmd: string, args: { string }?, input: string): boolean
	-- resolving against only `cmd` splits the input exactly as the client did
	local resolved = resolve({ [cmd] = true } :: any, input)
	if resolved.name ~= cmd then
		return false
	end

	local given = args or {}
	if #resolved.args ~= #given then
		return false
	end

	for i, arg in given do
		if resolved.args[i] ~= arg then
			return false
		end
	end

	return true
end

local function is_string_list(value: unknown): boolean
	if type(value) ~= "table" then
		return false
	end

	local count = 0
	for key, item in value :: { [unknown]: unknown } do
		if type(key) ~= "number" or type(item) ~= "string" then
			return false
		end
		count += 1
	end

	return count == #(value :: { unknown })
end

local function to_result(ctx: types.ExecutionContext): types.ExecutionResult
	return {
		executor = ctx.executor,
		command = ctx.command,
		input = ctx.input,
		arguments = ctx.arguments,
		response = ctx.response,
	}
end

-- runs a command that a client asked the server to run. everything but `player`
-- comes from the client, so it's checked before it reaches the registry, and the
-- result has no functions so that it can be sent back
local function execute(player: Player, cmd: unknown, args: unknown, input: unknown): types.ExecutionResult
	-- a remote with typed arguments rules these out, but a plain one doesn't
	if
		type(cmd) ~= "string"
		or (args ~= nil and not is_string_list(args))
		or (input ~= nil and type(input) ~= "string")
	then
		local ctx = context(player, "", {}, "")
		messages.respond(ctx, messages.err("execute_failed"))
		return to_result(ctx)
	end

	local name = cmd :: string
	local arg_list = args :: { string }?
	local raw = input :: string?

	local err = limit.check(player, name, arg_list, raw)
	if err then
		-- don't echo the rejected arguments or input back to the client
		local ctx = context(player, if limit.check_name(name) then name else "", {}, "")
		messages.respond(ctx, err)
		return to_result(ctx)
	end

	-- fall back to the input rebuilt from `cmd` and `args`
	if raw and not input_matches(name, arg_list, raw) then
		log.warn(`Discarded input from {player.Name} that doesn't match command '{name}'.`, {
			executor = player,
			command = name,
			input = raw,
		})
		raw = nil
	end

	local ok, value = xpcall(command.execute :: any, log.capture, player, name, arg_list, raw)
	if ok then
		return to_result(value)
	end

	local caught: log.CaughtError = value
	log.error(`Failed to execute '{raw or name}': {caught.message}`, {
		executor = player,
		command = name,
		input = raw,
		traceback = caught.traceback,
	})

	local ctx = context(player, name, arg_list or {}, raw)
	messages.respond(ctx, messages.err("execute_failed"))
	return to_result(ctx)
end

-- zap writes the length of a string as a u16. a longer one would wrap around, and
-- the client would read the rest of it as other events
local MAX_MESSAGE_LENGTH = 65535

-- cuts a response's message to what the built-in networking can send
local function fit_message(res: types.ExecutionResult): types.ExecutionResult
	local response = res.response
	if response == nil or #response.message <= MAX_MESSAGE_LENGTH then
		return res
	end

	-- a utf-8 character has up to 3 bytes after its first, and mustn't be split
	local message = response.message
	local last = MAX_MESSAGE_LENGTH
	for _ = 1, 3 do
		if bit32.band(string.byte(message, last + 1), 0xC0) ~= 0x80 then
			break
		end
		last -= 1
	end

	log.warn(
		`The response of command '{res.command}' was cut from {#message} to {last} bytes, the most that can be sent.`,
		{
			executor = res.executor,
			command = res.command,
			input = res.input,
		}
	)

	local fitted = table.clone(response)
	fitted.message = message:sub(1, last)
	local copy = table.clone(res)
	copy.response = fitted
	return copy
end

local function network_server()
	local syncer = server()

	local server_remotes = require("./network/server")

	local requested: { [Player]: true } = {}
	services.Players.PlayerRemoving:Connect(function(player)
		requested[player] = nil
	end)

	server_remotes.RequestState.SetCallback(function(player)
		if requested[player] then
			return
		end
		requested[player] = true
		syncer.hydrate(player)
	end)

	syncer.connect(function(player, payload)
		server_remotes.SyncState.Fire(player, payload :: any)
	end)

	server_remotes.Execute.SetCallback(function(player, cmd, args, input)
		return fit_message(execute(player, cmd, args, input)) :: any
	end)
end

local function network_client()
	local client_remotes = require("./network/client")
	local syncer = client()

	command.set_network_handler(function(cmd, args, input)
		return client_remotes.Execute.Call(cmd, args, input) :: types.ExecutionContext
	end)

	client_remotes.SyncState.SetCallback(function(...)
		syncer.sync(...)
	end)

	client_remotes.RequestState.Fire()
end

local function setup_networking()
	if services.RunService:IsServer() then
		network_server()
	else
		network_client()
	end
end

return {
	client = client,
	server = server,
	setup = setup_networking,
	execute = execute,
	input_matches = input_matches,
	fit_message = fit_message,
}
