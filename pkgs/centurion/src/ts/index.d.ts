declare const argumentValue: unique symbol;

export interface SuggestionData {
	text: string;
	description?: string;
	/** Identifies the description, so that a UI can show it in another language. */
	description_key?: string;
	/** Other names the input is matched against, e.g. a player's display name. */
	aliases?: string[];
}

/** A suggestion offered while typing an argument. A string is inserted as-is. */
export type Suggestion = string | SuggestionData;

/**
 * An argument definition. `T` is the type of value it's passed to the command callback as, and `O` is the options its
 * type accepts. Options are synced to the client with the rest of the argument, so they must be plain data.
 */
export interface Argument<T = unknown, O = unknown> {
	name: string;
	type: string;
	optional?: boolean;
	description?: string;
	num_args?: number | "rest";
	suggestions?: Suggestion[];
	options?: O;

	/** Type-only marker for the value this argument produces. Never exists at runtime. */
	readonly [argumentValue]?: T;
}

/** The value an argument is passed to the command callback as. */
export type ArgumentValue<A> = A extends Argument<infer T> ? T : never;

/** Maps a tuple of arguments to the values they're passed to the command callback as. */
export type ArgumentValues<A extends readonly Argument[]> = { [K in keyof A]: ArgumentValue<A[K]> };

/** A command as stored in the registry, where `arguments` returns a tuple rather than an array. */
export interface CommandData<T extends unknown[] = unknown[]> {
	description?: string;
	arguments?: () => LuaTuple<Argument[]>;
	callback: (ctx: ExecutionContext, ...args: T) => any;
	guards?: (string | GuardCallback)[];
	roles?: string[];
	permissions?: string[];
}

export interface Ok<T> {
	success: true;
	value: T;
}

/** What fills in an error's text. An error can be about another one, such as the reason a value is invalid. */
export type ErrorParams = { [name: string]: string | number | Err };

export interface Err {
	success: false;
	error: string;
	/** Identifies the framework's own errors, so that they can be translated. */
	key?: string;
	params?: ErrorParams;
}

export type Result<T> = Ok<T> | Err;

export interface Response {
	success: boolean;
	message: string;
	timestamp: number;
	/** Set on errors from the framework, like on `Err`. */
	key?: string;
	params?: ErrorParams;
}

/** What the server sends back for a command run from a client: the context without `reply` and `error`, which can't be sent. */
export interface ExecutionResult {
	executor: Player;
	command: string;
	input: string;
	arguments: string[];
	response?: Response;
}

export interface ExecutionContext extends ExecutionResult {
	reply: (message: string) => void;
	error: (message: string) => void;
}

export type GuardCallback = (context: ExecutionContext) => boolean;

export type FailReason = "unknown" | "permission" | "guard" | "arguments" | "callback";

export type PermissionRole = {
	name: string;
	permissions: Set<string>;
	inherits: string[];
};

export interface RoleOptions {
	permissions?: string[];
	inherits?: string[];
}

/** What a type's `suggestions` receives about the command being typed. */
export interface SuggestionContext {
	/** The resolved command's name. */
	command: string;
	/** The arguments before the one being typed, exactly as typed. */
	arguments: string[];
}

export interface SingleArgumentType<T, O = unknown> {
	kind: "single";
	transform: (text: string, executor: Player, arg: Argument<unknown, O>) => Result<T>;
	suggestions?: (
		text: string,
		executor: Player,
		arg: Argument<unknown, O>,
		context: SuggestionContext,
	) => Suggestion[] | undefined;
	/**
	 * Used instead of `transform` while typing, for types whose transform is slow or yields. Returns an error, or
	 * `undefined` if the text may be valid.
	 */
	check?: (text: string, executor: Player, arg: Argument<unknown, O>) => string | Err | undefined;
}

export interface ListArgumentType<T, O = unknown> {
	kind: "list";
	transform: (text: string[], executor: Player, arg: Argument<unknown, O>) => Result<T>;
	suggestions?: (
		text: string,
		executor: Player,
		arg: Argument<unknown, O>,
		context: SuggestionContext,
	) => Suggestion[] | undefined;
	check?: (text: string[], executor: Player, arg: Argument<unknown, O>) => string | Err | undefined;
}

export type ArgumentType<T> = SingleArgumentType<T> | ListArgumentType<T>;

export type ArgumentFn<T, O = unknown> = (
	name: string,
	description?: string,
	suggestions?: Suggestion[],
	options?: O,
) => Argument<T, O>;

export interface PlayerOptions {
	/** Whether `@random` and `?` are accepted. `true` by default. */
	random?: boolean;
}

export interface PlayersOptions extends PlayerOptions {
	/** Whether `@all` and `@others` are accepted. `true` by default. */
	all?: boolean;
}

/** A user found by `args.user`, who may not be in the server. */
export interface UserInfo {
	id: number;
	/** Their current username. */
	name: string;
	/** Set if they're in the server. */
	player?: Player;
}

export interface Token {
	span: vector;
	text: string;
	quoted: boolean;
}

export interface ParseResult {
	tokens: Token[];
	unclosed_quote: boolean;
}

export interface Resolution {
	name?: string;
	name_end: number;
	args: string[];
	tokens: Token[];
	unclosed_quote: boolean;
}

export function Command<const A extends readonly Argument[] = []>(options: {
	name?: string | string[];
	description?: string;
	arguments?: () => A;
	guards?: Array<string | GuardCallback>;
	roles?: string[];
	permissions?: string[];
}): (
	target: object,
	key: string,
	descriptor: TypedPropertyDescriptor<(ctx: ExecutionContext, ...args: ArgumentValues<A>) => unknown>,
) => void;

export function Group(...groups: string[]): (target: unknown, key?: string) => void;

export function Guard(...guards: Array<string | GuardCallback>): (target: unknown, key?: string) => void;

export function Role(...roles: string[]): (target: unknown, key?: string) => void;

export function Permission(...permissions: string[]): (target: unknown, key?: string) => void;

export function register_classes(classConstructor?: (ctor: new (...args: never[]) => object) => object): void;

export function register_command<const A extends readonly Argument[] = []>(
	name: string | string[],
	command: {
		description?: string;
		arguments?: () => A;
		callback: (ctx: ExecutionContext, ...args: ArgumentValues<A>) => unknown;
		guards?: (string | GuardCallback)[];
		roles?: string[];
		permissions?: string[];
	},
): void;

export function register_guard(name: string, guard: GuardCallback): void;

export function unregister_guard(name: string): void;

/** Adds a guard that runs before every command. Returns a function that removes it. */
export function add_global_guard(guard: GuardCallback): () => void;

/** `O` is inferred from the type of `arg` in `transform`. */
export function register_type<T, O = unknown>(
	name: string,
	argumentFn: Omit<SingleArgumentType<T, O>, "kind">,
): ArgumentFn<T, O>;

export function register_list_type<T, O = unknown>(
	name: string,
	argumentFn: Omit<ListArgumentType<T, O>, "kind">,
): ArgumentFn<T, O>;

export function unregister_command(name: string): void;

export function create_enum(values: string[]): Omit<SingleArgumentType<string>, "kind">;

export function optional<T, O>(arg: Argument<T, O>): Argument<T | undefined, O>;

export function num_args<T, O>(arg: Argument<T, O>, count: number): Argument<T[], O>;

export function rest<T, O>(arg: Argument<T, O>): Argument<T[], O>;

export function transform_args(executor: Player, input: string[], args: Argument[]): Result<unknown[]>;

/** Like `transform_args`, but uses each type's `check` where it has one, so it's cheap enough to run while typing. */
export function check_args(executor: Player, input: string[], args: Argument[]): Result<unknown[]>;

export function transform_arg<T>(executor: Player, arg: Argument<T>, raw: string): Result<T>;

/** Like `transform_arg`, but uses the type's `check` if it has one, in which case the value is `undefined`. */
export function check_arg(executor: Player, arg: Argument, raw: string): Result<unknown>;

export interface ArgumentRange {
	first: number;
	last: number;
}

export function assign_args(args: Argument[], count: number): LuaTuple<[ArgumentRange[], number]>;

export function execute_command(executor: Player, command: string, args?: string[], input?: string): ExecutionContext;

export function set_network_handler(
	handler: (command: string, args: string[], input?: string) => ExecutionResult,
): void;

export function create_role(name: string, options?: RoleOptions): void;

export function update_role(name: string, options: RoleOptions): void;

export function delete_role(name: string): void;

export function set_roles(player: Player, roles: string[]): void;

export function add_roles(player: Player, ...roles: string[]): void;

export function remove_roles(player: Player, ...roles: string[]): void;

export function get_roles(player: Player): string[];

export function can_execute(player: Player, command: CommandData<unknown[]>): boolean;

export function has_permission(player: Player, permission: string): boolean;

export function set_permission_options(options: {
	hide?: boolean;
	default_roles?: string[];
	deny_unrestricted?: boolean;
}): void;

export function setup_networking(): void;

/** A command as sent to the client. The callback, guards and permissions stay on the server. */
export interface SyncedCommand {
	description?: string;
	/** The command's arguments as a plain array, since functions can't be sent to the client. */
	arguments?: Argument[];
}

/** The state of a command for a player. `none` means it was removed, or that they can no longer see it. */
export type NetworkedState = { kind: "command"; data: SyncedCommand } | { kind: "none" };

export type NetworkedMap = Record<string, NetworkedState>;

export type SyncPayload = { type: "init"; data: NetworkedMap } | { type: "patch"; data: NetworkedMap };

export type SyncCallback = (player: Player, payload: SyncPayload) => void;

export interface SyncServer {
	/** Sends the full initial state to a player. Must be called after `connect`. */
	hydrate: (player: Player) => void;
	/** Calls `callback` with each payload to send to a player. Returns a function that disconnects it. */
	connect: (callback: SyncCallback) => () => void;
}

export interface SyncClient {
	/** Applies payloads received from the server, in order. */
	sync: (...payloads: SyncPayload[]) => void;
}

/** The lower-level sync API, for custom networking setups. */
export const sync: {
	/** Alias for `setup_networking`. */
	setup: () => void;
	server: () => SyncServer;
	client: () => SyncClient;
	/**
	 * Runs a command that a client asked the server to run, with the same checks as the built-in networking: the
	 * types of the request, `set_execute_limits`, and that `input` matches the command. Returns a result that can be
	 * sent back to the client.
	 */
	execute: (player: Player, command: unknown, args?: unknown, input?: unknown) => ExecutionResult;
};

export interface ExecuteLimits {
	rate?: number;
	burst?: number;
	max_args?: number;
	max_arg_length?: number;
	max_input_length?: number;
}

export function set_execute_limits(limits: ExecuteLimits): void;

export type LogLevel = "warn" | "error";

export interface LogInfo {
	executor?: Player;
	command?: string;
	input?: string;
	guard?: string;
	traceback?: string;
}

export type Logger = (level: LogLevel, message: string, info: LogInfo) => void;

export function set_logger(logger?: Logger): void;

export function parse_text(text: string, split_char: string): ParseResult;

export function resolve_command(text: string): Resolution;

export const result: {
	ok: <T>(value: T) => Ok<T>;
	err: (message: string) => Err;
};

export const registry: {
	commands: Record<string, CommandData<unknown[]>>;
	types: Record<string, ArgumentType<unknown>>;
	guards: Record<string, GuardCallback>;
	global_guards: GuardCallback[];
	roles: Record<string, PermissionRole>;
};

export const args: {
	string: ArgumentFn<string>;
	boolean: ArgumentFn<boolean>;
	number: ArgumentFn<number>;
	integer: ArgumentFn<number>;
	player: ArgumentFn<Player, PlayerOptions>;
	players: ArgumentFn<Player[], PlayersOptions>;
	fuzzy_player: ArgumentFn<Player, PlayerOptions>;
	fuzzy_players: ArgumentFn<Player[], PlayersOptions>;
	user: ArgumentFn<UserInfo>;
	brick_color: ArgumentFn<BrickColor>;
	hex_color: ArgumentFn<Color3>;
	rgb_color: ArgumentFn<Color3>;
	team: ArgumentFn<Team>;
	duration: ArgumentFn<number>;
	vector2: ArgumentFn<Vector2>;
	vector3: ArgumentFn<vector>;
};

export const events: {
	on_command_register: (callback: (name: string, command: CommandData<unknown[]>) => void) => () => void;
	on_command_unregister: (callback: (name: string, command: CommandData<unknown[]>) => void) => () => void;
	on_command_execute: (callback: (ctx: ExecutionContext) => void) => () => void;
	on_command_fail: (callback: (ctx: ExecutionContext, reason: FailReason) => void) => () => void;
	on_roles_changed: (player: Player, callback: (roles: string[]) => void) => () => void;
};
