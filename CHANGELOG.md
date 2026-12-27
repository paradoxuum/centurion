# Centurion Changelog

## v2.0.0 centurion, centurion-ui (unreleased)

A full rewrite in Luau with a reworked API. Both packages are now available on Wally and pesde as well as npm.
See the [migration guide](https://centurion.paradoxum.dev/docs/guides/migration) for upgrading from 1.x.

### centurion

**Breaking changes**

- `Centurion.server()` and `Centurion.client()` are replaced by `setup_networking()`, called on both server and client.
- Commands are registered with `register_command(name, { ... })`. Decorators are still supported, but `@Register` and `registry.load()` are removed: require your command modules, then call `register_classes()` once.
- `CommandContext` is now `ExecutionContext`. `ctx.args` is now `ctx.arguments`, `ctx.path` is now `ctx.command` (a string), `ctx.getReply()` is now `ctx.response`, and `ctx.state` is removed. `ctx.input` is the raw input string, including for commands run on the server from the client.
- Arguments are created with factory functions (`args.player("target", "The player")`) instead of objects with a `CenturionType`, and are returned from an `arguments` function.
- `optional`, `num_args` and `rest` are wrapper functions instead of argument fields. Any argument wrapped in `num_args` is passed to the callback as an array, even with a count of 1.
- Input after the last argument is rejected with an error instead of being ignored. Use `rest` for an argument that takes all of the remaining input.
- Custom types are registered with `register_type(name, { transform, suggestions })`, which returns an argument factory. `transform` returns a plain `Result`, and `TransformResult` and the `expensive` option are removed: give slow types a `check` instead.
- Global guards are added with `add_global_guard`, which returns a function that removes the guard, instead of being passed through config.
- Guards must return `true` to pass. A guard that returns anything other than a boolean denies execution and logs a warning.
- The `shortcuts` command option is removed. Use `execute_command` with UserInputService instead.
- The `*` and `**` shorthands for `@all` and `@others` are removed.

**New**

- Built-in roles and permissions with inheritance (`create_role`, `update_role`, `delete_role`, `set_roles`, `add_roles`, `remove_roles`, `can_execute`, `has_permission`). A role that inherits from another gets its permissions and satisfies commands that require it. Default roles apply to every player on top of their assigned roles.
- `set_permission_options` sets the default roles, whether commands a player can't run are hidden, and whether commands without `roles` or `permissions` are denied (`deny_unrestricted`).
- Players are only synced the commands they're allowed to run, and stay up to date as commands or roles change.
- `args.vector2`, `args.vector3` and `args.rgb_color` argument types, plus `create_enum` and `register_list_type` for custom types.
- `args.fuzzy_player` and `args.fuzzy_players` match display names and the start of a name as well as usernames, and reject input that matches more than one player. `args.player` and `args.players` still only match exact usernames, but now name the username to type when a display name or prefix would have matched.
- `args.user` finds any user by username or `#` and their user ID, including users who aren't in the server, and passes `{ id, name, player? }`. Use it for commands like unban.
- Argument types can have a `check` function, used instead of `transform` while typing so that types which are slow or yield stay responsive. `check_args` runs it.
- Argument types can take options, passed as the fourth parameter of the declarator. `transform` and `suggestions` receive the argument to read them from. The player types use this to turn off `@random`, `@all` and `@others`, e.g. `args.players("targets", nil, nil, { random = false, all = false })`.
- Suggestions can be tables with a `description` shown next to them and `aliases` they can also be found by. Player suggestions show display names, and typing a display name finds them.
- A type's `suggestions` function receives the command being typed and the arguments before the current one, so suggestions can depend on them.
- Command names ignore case, both when typed and when passed to `execute_command`.
- Unknown commands respond with `Unknown command`, as do commands the player can't run when `hide` is set (the default).
- Command definitions are validated at registration, so missing callbacks, names that can't be typed, unknown argument types, optional arguments before required ones, misplaced `rest` arguments, unknown guards, unknown roles and role restrictions on client-registered commands are load-time errors. Registering a role twice is also an error.
- `on_command_register`, `on_command_unregister`, `on_command_execute`, `on_command_fail` and `on_roles_changed` events. `on_command_fail` reports commands stopped by a missing command, a permission check, a guard, an invalid argument or a callback error, with the reason.
- `sync` exposes the lower-level syncing API (`sync.server` and `sync.client`) for custom networking setups. `sync.execute` runs a command a client sent over your own remotes, with the same checks as the built-in networking, and returns a result that can be sent back.
- Execute requests from clients are rate limited and size capped, configurable with `set_execute_limits`.
- Responses over 65,535 bytes are cut to fit when sent by the built-in networking, and a warning is logged.
- `args.team` ignores case, so `red` finds a team called `Red`.
- Errors from Centurion have a `key` and `params` next to their English text, on both `Err` and `Response`, so that a UI can translate them. A type's `check` can return an `Err` as well as a string. Suggestions can have a `description_key` for the same reason.
- `set_logger` to route warnings and errors elsewhere. Errors thrown by guards and commands are logged with a traceback.
- Luau: `command(name, { ... }):callback(fn)` registers a command with the callback's parameters inferred from its `arguments`.
- Luau exports the `ExecutionContext`, `Guard` and `GuardList` types, `SingleArgumentType` and `ListArgumentType`, and the sync types (`SyncServer`, `SyncClient`, `SyncPayload`, `SyncCallback`, `NetworkedMap`, `NetworkedState` and `SyncedCommand`).
- `unregister_command`, `unregister_guard`, `parse_text`, `resolve_command`, `transform_args`, `check_args`, `transform_arg`, `check_arg` and `assign_args` are exported.
- TypeScript: arguments are typed as `Argument<T>`, where `T` is the value the callback receives, instead of as the value itself. `optional`, `num_args` and `rest` only accept arguments. `@Command` methods are type-checked against their `arguments`.

### centurion-ui

**Breaking changes**

- `CenturionUI.start(client)` is replaced by `CenturionUI.mount()`, which takes optional activation keys (`F2` by default). Options are set separately with `CenturionUI.configure()`, and built-in commands are registered with `CenturionUI.register_commands()`.

**New**

- Redesigned interface with open and close animations, and a built-in `theme` command.
- Syntax highlighting in the input, including invalid arguments.
- A full usage line for the current command with the current argument highlighted.
- Suggestion navigation, clickable suggestions and matched characters highlighted in suggestions.
- Touch support: suggestions are a row of chips to tap, or hold for a description, and the header has a `Close` button. The terminal shrinks to stay above the on-screen keyboard.
- Gamepad and console support: select and complete suggestions, browse history, edit, run and close with the gamepad, with hints that show the connected controller's buttons.
- Subcommands are suggested alongside a command's first argument.
- Argument suggestions show their description, and can be found by their aliases.
- Arguments are checked with `check_args` and `check_arg` while typing, so a type with a `check` isn't transformed on every keystroke.
- A spinner and `Running <command>...` placeholder while a command yields.
- Click a history entry to reuse its command.
- Long output wraps, and history only scrolls to new output when already at the bottom.
- `open`, `close`, `toggle`, `is_open` and `clear` functions.
- An optional `Clear` button in the header, enabled with `configure({ clear_button = true })`.
- The interface is shown in the player's language, with Chinese (Simplified and Traditional), English, French, German, Indonesian, Japanese, Korean, Polish, Portuguese, Russian, Spanish, Thai and Turkish built in. Add or change translations with `configure({ translations = ... })`, or set the language with `locale`. Errors and player suggestions from `centurion` are translated too, and timestamps follow the player's locale.
- Descriptions of commands and arguments can be translated by Roblox's automatic text capture and translation. Turn this off with `configure({ auto_localize = false })`, or translate them yourself with `translate_description`.
- Suggestions scroll, with `visible_suggestions` rows shown at once (5 by default) out of up to `max_suggestions` (50 by default). Matches past the limit are counted as "+N more".

## v1.0.4 centurion-ui (2024-11-11)

- Only check arguments for non-empty argument inputs.
- Remove Charm in favor of Vide for global UI state, decreasing package size.

## v1.0.3 centurion-ui (2024-11-01)

- Fix yield error when retrieving text bounds.
- Fix command names always being lowercase in command suggestions.

## v1.0.1 centurion (2024-10-04)

- Force registry paths to be lowercase to fix issues with commands containing uppercase characters.
- Restrict command/group names to alphanumeric characters and underscores.
- `BaseRegistry#getChildPaths` is now case-insensitive.

## v1.0.2 centurion-ui (2024-09-29)

- Surround suggestions in quotes if the argument being typed begins with a quote.

## v1.0.1 centurion-ui (2024-09-28)

- Fix suggestions for invalid arguments.
- Fix suggestion traversal when the previous suggestion ends with a quote.

## v1.0.0 centurion-ui (2024-09-28)

- Initial release

## v1.0.0 centurion (2024-09-28)

- Initial release
