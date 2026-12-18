local argument = require("@self/argument")
local color = require("@self/argument/color")
local command = require("@self/command")
local duration = require("@self/argument/duration")
local guard = require("@self/guard")
local limit = require("@self/limit")
local log = require("@self/log")
local parse = require("@self/parse")
local permission = require("@self/permission")
local player = require("@self/argument/player")
local primitives = require("@self/argument/primitives")
local resolve = require("@self/resolve")
local result = require("@self/result")
local sync = require("@self/sync")
local team = require("@self/argument/team")
local types = require("@self/types")
local user = require("@self/argument/user")
local vector = require("@self/argument/vector")

export type Argument<O = any> = types.Argument<O>
export type ArgumentType<T = unknown> = types.ArgumentType<T>
export type SingleArgumentType<T = unknown> = types.SingleArgumentType<T>
export type ListArgumentType<T = unknown> = types.ListArgumentType<T>
export type ArgumentFn<T, O = any> = types.ArgumentFn<T, O>
export type Suggestion = types.Suggestion
export type SuggestionData = types.SuggestionData
export type SuggestionList = types.SuggestionList
export type SuggestionContext = types.SuggestionContext
export type Command<T...> = types.Command<T...>
export type CommandDefinition<T...> = types.CommandDefinition<T...>
export type CommandBuilder<T...> = types.CommandBuilder<T...>

export type Ok<T = unknown> = types.Ok<T>
export type Err = types.Err
export type ErrorParams = types.ErrorParams
export type Result<T = unknown> = types.Result<T>
export type ExecutionContext = types.ExecutionContext
export type ExecutionResult = types.ExecutionResult
export type SyncedCommand = sync.SyncedCommand
export type NetworkedState = sync.NetworkedState
export type NetworkedMap = sync.NetworkedMap
export type SyncPayload = sync.SyncPayload
export type SyncCallback = sync.SyncCallback
export type SyncServer = sync.SyncServer
export type SyncClient = sync.SyncClient
export type Response = types.Response
export type FailReason = types.FailReason
export type Guard = types.Guard
export type GuardList = types.GuardList
export type PlayerOptions = player.PlayerOptions
export type PlayersOptions = player.PlayersOptions
export type UserInfo = user.UserInfo

export type ArgumentRange = argument.ArgumentRange
export type ExecuteLimits = limit.ExecuteLimits

export type PermissionRole = types.PermissionRole
export type RoleOptions = permission.RoleOptions

export type LogLevel = log.LogLevel
export type LogInfo = log.LogInfo
export type Logger = log.Logger

export type Token = parse.Token
export type ParseResult = parse.ParseResult
export type Resolution = resolve.Resolution

return {
	register_command = command.register,
	command = command.command,
	register_guard = guard.register,
	unregister_guard = guard.unregister,
	add_global_guard = guard.add_global,
	register_type = argument.register_type,
	register_list_type = argument.register_list_type,
	unregister_command = command.unregister,

	create_enum = argument.enum,
	optional = argument.optional,
	num_args = argument.num_args,
	rest = argument.rest,
	transform_args = argument.transform,
	check_args = argument.check,
	transform_arg = argument.transform_value,
	check_arg = argument.check_value,
	assign_args = argument.assign,

	execute_command = command.execute,
	set_network_handler = command.set_network_handler,
	setup_networking = sync.setup,
	set_execute_limits = limit.set_options,
	set_logger = log.set_logger,

	create_role = permission.create_role,
	update_role = permission.update_role,
	delete_role = permission.delete_role,
	set_roles = permission.set_roles,
	get_roles = permission.get_roles,
	add_roles = permission.add_roles,
	remove_roles = permission.remove_roles,
	can_execute = permission.can_execute,
	has_permission = permission.has_permission,
	set_permission_options = permission.set_permission_options,

	parse_text = parse,
	resolve_command = function(text: string): resolve.Resolution
		return resolve(command.commands, text, command.by_lower)
	end,

	result = {
		ok = result.success,
		err = result.error,
	},

	registry = {
		commands = command.commands,
		types = argument.types,
		guards = guard.guards,
		global_guards = guard.global_guards,
		roles = permission.roles,
	},
	-- not the whole module, which has helpers that `execute` already covers
	sync = {
		setup = sync.setup,
		server = sync.server,
		client = sync.client,
		execute = sync.execute,
	},
	args = {
		string = primitives.string,
		boolean = primitives.boolean,
		number = primitives.number,
		integer = primitives.integer,
		player = player.player,
		players = player.players,
		fuzzy_player = player.fuzzy_player,
		fuzzy_players = player.fuzzy_players,
		user = user,
		brick_color = color.brick_color,
		hex_color = color.hex_color,
		rgb_color = color.rgb_color,
		team = team,
		duration = duration,
		vector2 = vector.vector2,
		vector3 = vector.vector3,
	},
	events = {
		on_command_register = command.on_register,
		on_command_unregister = command.on_unregister,
		on_command_execute = command.on_execute,
		on_command_fail = command.on_fail,
		on_roles_changed = permission.on_roles_changed,
	},
}
