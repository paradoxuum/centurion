-- props are read-only to work around a new solver bug where a table literal
-- that omits an optional prop fails to infer a generic pack like `T...`
export type Command<T...> = {
	read callback: (ctx: ExecutionContext, T...) -> ...any,
	read description: string?,
	read arguments: (() -> T...)?,
	read guards: GuardList?,
	read roles: { string }?,
	read permissions: { string }?,
}

export type CommandDefinition<T...> = {
	read description: string?,
	read arguments: (() -> T...)?,
	read guards: GuardList?,
	read roles: { string }?,
	read permissions: { string }?,
}

-- the callback is passed separately so that `T...` is already known when the
-- callback is checked, which lets its parameters be inferred from `arguments`
export type CommandBuilder<T...> = {
	callback: (self: CommandBuilder<T...>, callback: (ctx: ExecutionContext, T...) -> ...any) -> (),
}

export type SuggestionData = {
	text: string,
	description: string?,
	-- identifies the description, so that a ui can show it in another language
	description_key: string?,
	-- other names the input is matched against, e.g. a player's display name
	aliases: { string }?,
}

export type Suggestion = string | SuggestionData

export type SuggestionList = { read [number]: Suggestion }

export type Argument<O = any> = {
	name: string,
	type: string,
	optional: boolean?,
	description: string?,
	num_args: (number | "rest")?,
	suggestions: SuggestionList?,
	options: O?,
}

-- what a type's `suggestions` receives about the command being typed
export type SuggestionContext = {
	-- the resolved command's name
	command: string,
	-- the arguments before the one being typed, exactly as typed
	arguments: { string },
}

export type SingleArgumentType<T = unknown> = {
	kind: "single",
	transform: (text: string, executor: Player, arg: Argument) -> Result<T>,
	suggestions: ((text: string, executor: Player, arg: Argument, context: SuggestionContext) -> SuggestionList)?,
	-- used instead of `transform` while typing. returns an error, or nil if the text may be valid
	check: ((text: string, executor: Player, arg: Argument) -> (string | Err)?)?,
}

export type ListArgumentType<T = unknown> = {
	kind: "list",
	transform: (text: { string }, executor: Player, arg: Argument) -> Result<T>,
	suggestions: ((text: string, executor: Player, arg: Argument, context: SuggestionContext) -> SuggestionList)?,
	check: ((text: { string }, executor: Player, arg: Argument) -> (string | Err)?)?,
}

export type ArgumentType<T = unknown> = SingleArgumentType<T> | ListArgumentType<T>

export type ArgumentFn<T, O = any> = (
	name: string,
	description: string?,
	suggestions: SuggestionList?,
	options: O?
) -> T

-- what the server sends back for a command run from a client. it's the context
-- without `reply` and `error`, since functions can't be sent
export type ExecutionResult = {
	executor: Player,
	command: string,
	input: string,
	arguments: { string },
	response: Response?,
}

export type ExecutionContext = {
	executor: Player,
	command: string,
	input: string,
	arguments: { string },
	response: Response?,

	reply: (message: string) -> (),
	error: (message: string) -> (),
}

export type Guard = (context: ExecutionContext) -> boolean

-- read-only so that a list with only functions or only names is accepted, since
-- a writable array must match `string | Guard` exactly
export type GuardList = { read [number]: string | Guard }

export type FailReason = "unknown" | "permission" | "guard" | "arguments" | "callback"

export type Response = {
	success: boolean,
	message: string,
	timestamp: number,
	-- set on errors from the framework, see `Err`
	key: string?,
	params: ErrorParams?,
}

export type Ok<T = unknown> = {
	success: true,
	read value: T,
}

-- what fills in an error's text. an error can be about another one, such as the
-- reason a value is invalid
export type ErrorParams = { read [string]: string | number | Err }

export type Err = {
	success: false,
	read error: string,
	-- identifies the framework's own errors, so that they can be translated
	read key: string?,
	read params: ErrorParams?,
}

export type Result<T = unknown> = Ok<T> | Err

export type CommandMap = { [string]: Command<unknown> }

export type PermissionRole = {
	name: string,
	permissions: { [string]: boolean },
	inherits: { string },
}

return nil
