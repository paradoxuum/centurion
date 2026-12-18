local fakes = require("./fakes")

local centurion = require("../../pkgs/centurion/src")
local command = require("../../pkgs/centurion/src/command")
local permission = require("../../pkgs/centurion/src/permission")
local testkit = require("./testkit").test()

local TEST, CASE, CHECK = testkit.TEST, testkit.CASE, testkit.CHECK

local alice = fakes.add_player("Alice")
local bob = fakes.add_player("Bob")
fakes.add_team("Red")
fakes.add_team("Gold")
fakes.add_team("gold")
fakes.add_team("Green", "Folder")
fakes.add_team("Green")

centurion.create_role("member", { permissions = { "chat" } })
centurion.create_role("moderator", { permissions = { "kick" }, inherits = { "member" } })
centurion.create_role("builder", { permissions = { "build" } })
centurion.create_role("admin", { inherits = { "moderator", "builder" } })

centurion.register_command("echo", {
	arguments = function()
		return centurion.args.string("text")
	end,
	callback = function(_ctx, text: string)
		return text
	end,
})

centurion.register_command("kick", {
	roles = { "moderator" },
	arguments = function()
		return centurion.args.player("target")
	end,
	callback = function(_ctx, target: Player)
		return `kicked {target.Name}`
	end,
})

centurion.register_command("mute", {
	permissions = { "chat" },
	callback = function()
		return "muted"
	end,
})

centurion.register_command("join", {
	arguments = function()
		return centurion.args.team("team")
	end,
	callback = function(_ctx, team: Team)
		return `joined {team.Name}`
	end,
})

local function message(ctx: centurion.ExecutionContext): string?
	return ctx.response and ctx.response.message
end

TEST("execute", function()
	local ctx = centurion.execute_command(alice, "echo", { "hi" })

	CASE("runs a command with no restrictions")
	CHECK(ctx.response and ctx.response.success and message(ctx) == "hi")

	CASE("command names ignore case")
	local upper = centurion.execute_command(alice, "ECHO", { "hi" })
	CHECK(message(upper) == "hi")
	CHECK(upper.command == "echo" and upper.input == "echo hi")

	CASE("an unknown name is reported as given")
	local unknown = centurion.execute_command(alice, "NOPE")
	CHECK(message(unknown) == "Unknown command" and unknown.command == "NOPE")

	CASE("resolves player arguments through Players")
	centurion.set_roles(alice, { "moderator" })
	CHECK(message(centurion.execute_command(alice, "kick", { "bob" })) == "kicked Bob")

	CASE("resolves team arguments through Teams")
	CHECK(message(centurion.execute_command(alice, "join", { "Red" })) == "joined Red")
	CHECK(
		message(centurion.execute_command(alice, "join", { "Blue" }))
			== "Invalid value for 'team': Team 'Blue' not found."
	)

	CASE("team names ignore case")
	CHECK(message(centurion.execute_command(alice, "join", { "red" })) == "joined Red")
	CHECK(message(centurion.execute_command(alice, "join", { "GOLD" })) == "joined Gold")

	CASE("an exact team name wins over one that differs in case")
	CHECK(message(centurion.execute_command(alice, "join", { "gold" })) == "joined gold")

	CASE("other children of Teams don't hide a team")
	CHECK(message(centurion.execute_command(alice, "join", { "Green" })) == "joined Green")
end)

TEST("command builder", function()
	CASE("registers the command once a callback is given")
	local builder = centurion.command({ "greet", "hello" }, {
		permissions = { "chat" },
		arguments = function()
			return centurion.args.string("name"), centurion.optional(centurion.args.integer("times"))
		end,
	})
	CHECK(centurion.registry.commands.greet == nil)

	builder:callback(function(_ctx, name, times)
		return string.rep(`hi {name} `, times or 1):sub(1, -2)
	end)
	CHECK(centurion.registry.commands.greet ~= nil)
	CHECK(centurion.registry.commands.hello == centurion.registry.commands.greet)

	CASE("passes the definition through")
	local permissions = centurion.registry.commands.greet.permissions
	CHECK(permissions and permissions[1] == "chat")

	CASE("executes with transformed arguments")
	centurion.set_roles(alice, { "member" })
	CHECK(message(centurion.execute_command(alice, "greet", { "Bob", "2" })) == "hi Bob hi Bob")
	CHECK(message(centurion.execute_command(alice, "hello", { "Bob" })) == "hi Bob")

	CASE("works without arguments")
	centurion.command("ping", {}):callback(function()
		return "pong"
	end)
	CHECK(message(centurion.execute_command(alice, "ping", {})) == "pong")
end)

TEST("roles", function()
	centurion.set_roles(bob, {})

	CASE("a player without the role can't execute")
	CHECK(not centurion.can_execute(bob, centurion.registry.commands.kick))

	CASE("having the role satisfies it")
	centurion.set_roles(bob, { "moderator" })
	CHECK(centurion.can_execute(bob, centurion.registry.commands.kick))

	CASE("a role that inherits it, even indirectly, satisfies it")
	centurion.set_roles(bob, { "admin" })
	CHECK(centurion.can_execute(bob, centurion.registry.commands.kick))

	CASE("a role it inherits from doesn't")
	centurion.set_roles(bob, { "member" })
	CHECK(not centurion.can_execute(bob, centurion.registry.commands.kick))

	CASE("an unrelated role doesn't")
	centurion.set_roles(bob, { "builder" })
	CHECK(not centurion.can_execute(bob, centurion.registry.commands.kick))
end)

TEST("permissions", function()
	CASE("granted directly by a role")
	centurion.set_roles(bob, { "member" })
	CHECK(centurion.can_execute(bob, centurion.registry.commands.mute))

	CASE("inherited from a parent role")
	centurion.set_roles(bob, { "moderator" })
	CHECK(centurion.can_execute(bob, centurion.registry.commands.mute))

	CASE("inherited through several levels")
	centurion.set_roles(bob, { "admin" })
	CHECK(centurion.can_execute(bob, centurion.registry.commands.mute))

	CASE("not granted by an unrelated role")
	centurion.set_roles(bob, { "builder" })
	CHECK(not centurion.can_execute(bob, centurion.registry.commands.mute))

	CASE("inheritance doesn't mutate the role")
	CHECK(centurion.registry.roles.moderator.permissions.chat == nil)
end)

TEST("role registration", function()
	CASE("registering a duplicate role errors")
	CHECK(not pcall(centurion.create_role, "member", { permissions = { "fly" } }))
	CHECK(centurion.registry.roles.member.permissions.fly == nil)

	CASE("inheriting from an unknown role errors")
	CHECK(not pcall(centurion.create_role, "helper", { inherits = { "moderater" } }))
	CHECK(centurion.registry.roles.helper == nil)

	CASE("the options table can't change the role afterwards")
	local options = { inherits = { "member" } }
	centurion.create_role("guest", options)
	table.insert(options.inherits, "admin")
	CHECK(#centurion.registry.roles.guest.inherits == 1)

	CASE("registering a command with an unknown role errors")
	CHECK(not pcall(centurion.register_command, "typo", {
		roles = { "moderater" },
		callback = function() end,
	}))
	CHECK(centurion.registry.commands.typo == nil)

	CASE("registering a restricted command on the client errors")
	fakes.set_server(false)
	CHECK(not pcall(centurion.register_command, "client_roles", {
		roles = { "moderator" },
		callback = function() end,
	}))
	CHECK(not pcall(centurion.register_command, "client_permissions", {
		permissions = { "chat" },
		callback = function() end,
	}))

	CASE("unrestricted commands still register on the client")
	centurion.register_command("client_only", {
		callback = function() end,
	})
	CHECK(centurion.registry.commands.client_only ~= nil)
	centurion.unregister_command("client_only")
	fakes.set_server(true)
end)

TEST("role lists", function()
	CASE("mutating the list passed to set_roles doesn't change roles")
	local list = { "member" }
	centurion.set_roles(bob, list)
	table.insert(list, "admin")
	CHECK(#centurion.get_roles(bob) == 1)

	CASE("mutating the list from get_roles doesn't change roles")
	table.insert(centurion.get_roles(bob), "admin")
	CHECK(#centurion.get_roles(bob) == 1)

	CASE("mutating the list given to listeners doesn't change roles")
	local disconnect = centurion.events.on_roles_changed(bob, function(roles)
		table.insert(roles, "admin")
	end)
	centurion.set_roles(bob, { "member" })
	disconnect()
	CHECK(#centurion.get_roles(bob) == 1)
end)

TEST("denied execution", function()
	centurion.set_roles(bob, {})

	CASE("looks like an unknown command while hidden")
	local hidden = centurion.execute_command(bob, "kick", { "Alice" })
	CHECK(hidden.response and not hidden.response.success)
	CHECK(message(hidden) == message(centurion.execute_command(bob, "no_such_command")))
	CHECK(message(hidden) == "Unknown command")

	CASE("reports an error when not hidden")
	centurion.set_permission_options({ hide = false })
	local ctx = centurion.execute_command(bob, "kick", { "Alice" })
	CHECK(ctx.response and not ctx.response.success)
	CHECK(message(ctx) == "You do not have permission to execute this command.")
	centurion.set_permission_options({ hide = true })
end)

TEST("deny unrestricted", function()
	centurion.set_roles(bob, { "admin" })
	centurion.set_permission_options({ deny_unrestricted = true })

	CASE("unrestricted commands can't be executed")
	CHECK(not centurion.can_execute(bob, centurion.registry.commands.echo))
	CHECK(message(centurion.execute_command(bob, "echo", { "hi" })) == "Unknown command")

	CASE("restricted commands are unaffected")
	CHECK(centurion.can_execute(bob, centurion.registry.commands.kick))

	CASE("unrestricted commands can be executed again when disabled")
	centurion.set_permission_options({ deny_unrestricted = false })
	CHECK(centurion.can_execute(bob, centurion.registry.commands.echo))

	centurion.set_roles(bob, {})
end)

TEST("has_permission", function()
	CASE("granted directly")
	centurion.set_roles(bob, { "builder" })
	CHECK(centurion.has_permission(bob, "build"))

	CASE("inherited")
	centurion.set_roles(bob, { "admin" })
	CHECK(centurion.has_permission(bob, "chat"))

	CASE("not granted")
	centurion.set_roles(bob, { "member" })
	CHECK(not centurion.has_permission(bob, "kick"))
	CHECK(not centurion.has_permission(bob, "nonexistent"))
end)

TEST("default roles", function()
	centurion.set_roles(bob, {})
	centurion.set_permission_options({ default_roles = { "member" } })
	local carol = fakes.add_player("Carol")

	CASE("apply to existing and joining players")
	CHECK(centurion.has_permission(bob, "chat"))
	CHECK(centurion.has_permission(carol, "chat"))
	CHECK(centurion.can_execute(carol, centurion.registry.commands.mute))

	CASE("aren't included in get_roles")
	CHECK(#centurion.get_roles(carol) == 0)

	CASE("aren't removed by set_roles")
	centurion.set_roles(carol, { "builder" })
	CHECK(centurion.has_permission(carol, "chat"))
	CHECK(centurion.has_permission(carol, "build"))

	CASE("stop applying when cleared")
	centurion.set_permission_options({ default_roles = {} })
	CHECK(not centurion.has_permission(carol, "chat"))

	CASE("an unknown default role errors")
	CHECK(not pcall(centurion.set_permission_options, { default_roles = { "moderater" } }))
	CHECK(not centurion.has_permission(carol, "chat"))

	fakes.remove_player(carol)
end)

TEST("deleting roles", function()
	centurion.create_role("trial", { permissions = { "fly" } })
	centurion.create_role("trial_plus", { inherits = { "trial" } })
	centurion.register_command("fly", {
		roles = { "trial_plus" },
		callback = function()
			return "flying"
		end,
	})

	CASE("deleting an unknown role errors")
	CHECK(not pcall(centurion.delete_role, "nonexistent"))

	CASE("deleting an inherited role errors")
	CHECK(not pcall(centurion.delete_role, "trial"))
	CHECK(centurion.registry.roles.trial ~= nil)

	CASE("deleting a default role errors")
	centurion.set_permission_options({ default_roles = { "trial" } })
	centurion.delete_role("trial_plus")
	CHECK(not pcall(centurion.delete_role, "trial"))
	CHECK(centurion.registry.roles.trial ~= nil)
	centurion.set_permission_options({ default_roles = {} })

	CASE("players lose the role and listeners are notified")
	centurion.set_roles(bob, { "member", "trial" })
	local notified: { string }? = nil
	local disconnect = centurion.events.on_roles_changed(bob, function(roles)
		notified = roles
	end)
	centurion.delete_role("trial")
	disconnect()
	CHECK(#centurion.get_roles(bob) == 1 and centurion.get_roles(bob)[1] == "member")
	CHECK(notified ~= nil and #notified == 1)
	CHECK(not centurion.has_permission(bob, "fly"))

	CASE("a command requiring a deleted role can't be run by anyone")
	centurion.set_roles(bob, { "admin" })
	CHECK(not centurion.can_execute(bob, centurion.registry.commands.fly))

	CASE("registering a command with a deleted role errors")
	CHECK(not pcall(centurion.register_command, "glide", {
		roles = { "trial" },
		callback = function() end,
	}))

	CASE("a deleted role can be created again")
	centurion.create_role("trial_plus")
	CHECK(centurion.registry.roles.trial_plus ~= nil)
	centurion.set_roles(bob, { "trial_plus" })
	CHECK(centurion.can_execute(bob, centurion.registry.commands.fly))

	centurion.set_roles(bob, {})
	centurion.delete_role("trial_plus")
	centurion.unregister_command("fly")
end)

TEST("player lifecycle", function()
	local dave = fakes.add_player("Dave")
	centurion.set_roles(dave, { "member" })

	CASE("roles are cleared when a player leaves")
	fakes.remove_player(dave)
	CHECK(#centurion.get_roles(dave) == 0)

	CASE("setting roles after a player leaves is ignored")
	centurion.set_roles(dave, { "admin" })
	CHECK(#centurion.get_roles(dave) == 0)
	centurion.add_roles(dave, "admin")
	CHECK(#centurion.get_roles(dave) == 0)
end)

TEST("global guards", function()
	CASE("block every command until removed")
	local remove = centurion.add_global_guard(function(ctx)
		ctx.error("blocked")
		return false
	end)
	CHECK(message(centurion.execute_command(alice, "echo", { "hi" })) == "blocked")
	remove()
	CHECK(message(centurion.execute_command(alice, "echo", { "hi" })) == "hi")

	CASE("removing twice is a no-op")
	local remove_other = centurion.add_global_guard(function()
		return true
	end)
	remove()
	CHECK(#centurion.registry.global_guards == 1)
	remove_other()
	remove_other()
	CHECK(#centurion.registry.global_guards == 0)

	CASE("a guard removing itself doesn't skip the next one")
	local remove_self
	remove_self = centurion.add_global_guard(function()
		remove_self()
		return true
	end)
	local remove_blocker = centurion.add_global_guard(function(ctx)
		ctx.error("blocked")
		return false
	end)
	CHECK(message(centurion.execute_command(alice, "echo", { "hi" })) == "blocked")
	remove_blocker()
	CHECK(#centurion.registry.global_guards == 0)
end)

TEST("named guards", function()
	CASE("registering a command with an unknown guard errors")
	CHECK(not pcall(centurion.register_command, "guarded", {
		guards = { "missing" },
		callback = function() end,
	}))
	CHECK(centurion.registry.commands.guarded == nil)

	CASE("can be unregistered and registered again")
	centurion.register_guard("deny", function()
		return false
	end)
	centurion.unregister_guard("deny")
	CHECK(centurion.registry.guards.deny == nil)
	centurion.register_guard("deny", function()
		return false
	end)
	CHECK(centurion.registry.guards.deny ~= nil)
	centurion.unregister_guard("deny")

	CASE("unregistering an unknown guard errors")
	CHECK(not pcall(centurion.unregister_guard, "deny"))
end)

TEST("guard responses", function()
	local remove

	CASE("a guard's own error is kept")
	remove = centurion.add_global_guard(function(ctx)
		ctx.error("blocked")
		return false
	end)
	CHECK(message(centurion.execute_command(alice, "echo", { "hi" })) == "blocked")
	remove()

	CASE("a guard's own reply is kept")
	remove = centurion.add_global_guard(function(ctx)
		ctx.reply("not now")
		return false
	end)
	local ctx = centurion.execute_command(alice, "echo", { "hi" })
	CHECK(message(ctx) == "not now")
	CHECK(ctx.response.success)
	remove()

	CASE("denying without a response gives a default error")
	remove = centurion.add_global_guard(function()
		return false
	end)
	ctx = centurion.execute_command(alice, "echo", { "hi" })
	CHECK(message(ctx) == "You cannot execute this command.")
	CHECK(not ctx.response.success)
	remove()

	CASE("a named guard gets the default error too")
	centurion.register_guard("deny", function()
		return false
	end)
	centurion.register_command("denied", {
		guards = { "deny" },
		callback = function()
			return "ran"
		end,
	})
	CHECK(message(centurion.execute_command(alice, "denied")) == "You cannot execute this command.")
	centurion.unregister_command("denied")
	centurion.unregister_guard("deny")
end)

TEST("argument types", function()
	CASE("registering a duplicate type errors")
	CHECK(not pcall(centurion.register_type, "string", {
		transform = function(text)
			return centurion.result.ok(text)
		end,
	}))
end)

TEST("number types", function()
	centurion.register_command("num", {
		arguments = function()
			return centurion.args.number("n")
		end,
		callback = function(_ctx, n: number)
			return tostring(n)
		end,
	})
	centurion.register_command("int", {
		arguments = function()
			return centurion.args.integer("n")
		end,
		callback = function(_ctx, n: number)
			return tostring(n)
		end,
	})
	centurion.register_command("vec", {
		arguments = function()
			return centurion.args.vector3("v")
		end,
		callback = function()
			return "ok"
		end,
	})
	centurion.register_command("rgb", {
		arguments = function()
			return centurion.args.rgb_color("c")
		end,
		callback = function()
			return "ok"
		end,
	})

	local function ok(cmd: string, arg: string): boolean
		local res = centurion.execute_command(alice, cmd, { arg }).response
		return res ~= nil and res.success
	end

	CASE("finite numbers are accepted")
	CHECK(ok("num", "1.5") and ok("num", "-3") and ok("num", "1e5"))
	CHECK(ok("int", "42") and ok("int", "1e3"))

	CASE("infinity and NaN are rejected")
	for _, text in { "inf", "-inf", "1e999", "-1e999", "nan" } do
		CHECK(not ok("num", text))
		CHECK(not ok("int", text))
	end

	CASE("vector components must be finite")
	CHECK(ok("vec", "1,2,3"))
	CHECK(not ok("vec", "1,inf,3"))
	CHECK(not ok("vec", "nan,0,0"))

	-- Color3 doesn't exist outside roblox, so only the rejection is checked
	CASE("NaN doesn't slip past the RGB range check")
	CHECK(
		message(centurion.execute_command(alice, "rgb", { "nan,0,0" }))
			== "Invalid value for 'c': All RGB components must be valid numbers."
	)

	for _, name in { "num", "int", "vec", "rgb" } do
		centurion.unregister_command(name)
	end
end)

TEST("empty arguments", function()
	centurion.register_command("flag", {
		arguments = function()
			return centurion.args.boolean("b")
		end,
		callback = function()
			return "ran"
		end,
	})

	-- only reachable by sending args directly, since parsing never yields
	-- an empty unquoted token. transforms used to receive nil and throw
	CASE("empty and blank arguments are passed as an empty string")
	for _, text in { "", "   " } do
		local ok, ctx = pcall(centurion.execute_command, alice, "flag", { text })
		CHECK(ok)
		CHECK(ok and message(ctx) == "Invalid value for 'b': '' is not a boolean")
	end

	CASE("a quoted empty string gives the same result")
	CHECK(message(centurion.execute_command(alice, "flag", { '""' })) == "Invalid value for 'b': '' is not a boolean")

	centurion.register_command("find", {
		arguments = function()
			return centurion.args.player("target")
		end,
		callback = function()
			return "ran"
		end,
	})

	CASE("blank player arguments are reported as not found")
	CHECK(
		message(centurion.execute_command(alice, "find", { "" })) == "Invalid value for 'target': Player '' not found."
	)

	centurion.unregister_command("flag")
	centurion.unregister_command("find")
end)

TEST("register events", function()
	local registered: { string } = {}
	local unregistered: { string } = {}
	local stop_register = centurion.events.on_command_register(function(name)
		table.insert(registered, name)
	end)
	local stop_unregister = centurion.events.on_command_unregister(function(name)
		table.insert(unregistered, name)
	end)

	centurion.register_command({ "teleport", "tp" }, {
		callback = function() end,
	})

	CASE("register fires once per alias")
	CHECK(table.concat(registered, ",") == "teleport,tp")

	centurion.unregister_command("tp")

	CASE("unregister fires for every name removed")
	table.sort(unregistered)
	CHECK(table.concat(unregistered, ",") == "teleport,tp")

	CASE("all aliases are removed")
	CHECK(centurion.registry.commands["teleport"] == nil)

	stop_register()
	stop_unregister()
end)

TEST("fail events", function()
	local failures: { string } = {}
	local executed: { string } = {}
	local stop_fail = centurion.events.on_command_fail(function(ctx, reason)
		table.insert(failures, `{ctx.command}:{reason}`)
	end)
	local stop_execute = centurion.events.on_command_execute(function(ctx)
		table.insert(executed, ctx.command)
	end)

	local remove_guard = centurion.add_global_guard(function(ctx)
		return ctx.command ~= "guarded_echo"
	end)
	centurion.register_command("guarded_echo", {
		callback = function() end,
	})
	centurion.register_command("broken", {
		callback = function()
			error("boom")
		end,
	})

	local function run(executor: Player, name: string, args: { string }?): string
		table.clear(failures)
		table.clear(executed)
		centurion.execute_command(executor, name, args)
		return table.concat(failures, ",")
	end

	-- keep the callback's error out of the test output
	centurion.set_logger(function() end)
	centurion.set_roles(bob, {})

	CASE("each step a command can stop at is reported")
	CHECK(run(bob, "no_such_command") == "no_such_command:unknown")
	CHECK(run(bob, "kick", { "Alice" }) == "kick:permission")
	CHECK(run(alice, "guarded_echo") == "guarded_echo:guard")
	CHECK(run(alice, "join", { "Blue" }) == "join:arguments")
	CHECK(run(alice, "broken") == "broken:callback")

	CASE("a failed command doesn't fire on_command_execute")
	CHECK(#executed == 0)

	CASE("a successful command fires on_command_execute only")
	CHECK(run(alice, "echo", { "hi" }) == "" and executed[1] == "echo")

	CASE("a broken listener doesn't stop the response")
	local stop_broken = centurion.events.on_command_fail(function()
		error("listener")
	end)
	local ctx = centurion.execute_command(alice, "no_such_command")
	CHECK(message(ctx) == "Unknown command")
	stop_broken()

	CASE("disconnecting stops the events")
	stop_fail()
	CHECK(run(alice, "no_such_command") == "")

	centurion.set_logger(nil)
	stop_execute()
	remove_guard()
	centurion.unregister_command("guarded_echo")
	centurion.unregister_command("broken")
end)

TEST("updating roles", function()
	centurion.create_role("helper", { permissions = { "warn" } })
	centurion.create_role("senior_helper", { inherits = { "helper" } })
	centurion.create_role("head_helper", { inherits = { "senior_helper" } })
	centurion.set_roles(bob, { "head_helper" })

	CASE("updating an unknown role errors")
	CHECK(not pcall(centurion.update_role, "nonexistent", {}))

	CASE("new permissions reach roles that inherit transitively")
	centurion.update_role("helper", { permissions = { "warn", "mute_chat" } })
	CHECK(centurion.has_permission(bob, "mute_chat"))

	CASE("replaced permissions are taken away")
	centurion.update_role("helper", { permissions = { "mute_chat" } })
	CHECK(not centurion.has_permission(bob, "warn"))

	CASE("omitted fields are kept")
	centurion.update_role("senior_helper", { permissions = { "slow" } })
	CHECK(centurion.has_permission(bob, "slow") and centurion.has_permission(bob, "mute_chat"))

	CASE("inheritance can be changed")
	centurion.update_role("senior_helper", { inherits = { "builder" } })
	CHECK(centurion.has_permission(bob, "build") and not centurion.has_permission(bob, "mute_chat"))
	CHECK(centurion.has_permission(bob, "slow"))

	CASE("an inheritance cycle is rejected")
	CHECK(not pcall(centurion.update_role, "senior_helper", { inherits = { "head_helper" } }))
	CHECK(not pcall(centurion.update_role, "senior_helper", { inherits = { "senior_helper" } }))
	CHECK(centurion.has_permission(bob, "build"))

	CASE("an unknown inherited role is rejected")
	CHECK(not pcall(centurion.update_role, "senior_helper", { inherits = { "nonexistent" } }))

	CASE("listeners are notified")
	local updated: string? = nil
	local disconnect = permission.on_role_updated(function(name)
		updated = name
	end)
	centurion.update_role("helper", { permissions = {} })
	disconnect()
	CHECK(updated == "helper")

	centurion.set_roles(bob, {})
	centurion.delete_role("head_helper")
	centurion.delete_role("senior_helper")
	centurion.delete_role("helper")
end)

TEST("permissions are rechecked before the callback", function()
	local ran = false
	centurion.register_command("recheck_revoke", {
		roles = { "moderator" },
		-- stands in for a yielding guard or transform during which roles change
		guards = {
			function()
				centurion.set_roles(bob, {})
				return true
			end,
		},
		callback = function()
			ran = true
			return "ran"
		end,
	})

	CASE("a role revoked mid-execution stops the callback")
	centurion.set_roles(bob, { "moderator" })
	local ctx = centurion.execute_command(bob, "recheck_revoke", {})
	CHECK(not ran)
	CHECK(message(ctx) == "Unknown command")
	centurion.unregister_command("recheck_revoke")

	CASE("a command replaced mid-execution doesn't run its old callback")
	ran = false
	centurion.register_command("recheck_replace", {
		guards = {
			function()
				centurion.unregister_command("recheck_replace")
				centurion.register_command("recheck_replace", {
					roles = { "admin" },
					callback = function()
						return "new"
					end,
				})
				return true
			end,
		},
		callback = function()
			ran = true
			return "old"
		end,
	})
	local replaced = centurion.execute_command(bob, "recheck_replace", {})
	CHECK(not ran)
	CHECK(message(replaced) == "Unknown command")
	centurion.unregister_command("recheck_replace")
end)

TEST("unusable commands", function()
	local function registers(name: any, callback: any): boolean
		local ok = pcall(centurion.register_command, name, { callback = callback } :: any)
		if ok then
			centurion.unregister_command(if type(name) == "table" then name[1] else name)
		end
		return ok
	end

	local function noop() end

	CASE("a command without a callback errors")
	CHECK(not registers("no_callback", nil))
	CHECK(not registers("no_callback", "text"))
	CHECK(centurion.registry.commands.no_callback == nil)

	CASE("names that can't be typed error")
	for _, name in { "", " ", "a  b", " a", "a ", "'a", 'a "b', "a\\b", "a\tb", "a\n" } do
		CHECK(not registers(name, noop))
	end
	CHECK(not registers({}, noop))

	CASE("one bad alias stops every name from registering")
	CHECK(not registers({ "good_alias", "bad  alias" }, noop))
	CHECK(centurion.registry.commands.good_alias == nil)

	CASE("other names are accepted")
	for _, name in { "a", "a b c", "Give-Item", "don't", "it's here", "été", "?" } do
		CHECK(registers(name, noop))
	end
end)

TEST("network handler", function()
	-- a command synced from the server has no callback on the client
	command.register_synced("remote", {} :: any)
	local received: { string }? = nil
	centurion.set_network_handler(function(_, args, input)
		received = args
		return centurion.execute_command(alice, "echo", { "sent" }, input)
	end)

	CASE("gets an empty table when no args are passed")
	centurion.execute_command(alice, "remote")
	CHECK(received ~= nil and #(received :: { string }) == 0)

	CASE("gets the args that are passed")
	centurion.execute_command(alice, "remote", { "a", "b" })
	CHECK(received ~= nil and table.concat(received :: { string }, ",") == "a,b")

	centurion.unregister_command("remote")
end)

TEST("command names ignore case", function()
	centurion.register_command("Shout", {
		arguments = function()
			return centurion.args.string("text")
		end,
		callback = function(_ctx, text: string)
			return text
		end,
	})

	CASE("input resolves to the registered name")
	CHECK(centurion.resolve_command("shout hi").name == "Shout")
	CHECK(centurion.resolve_command("SHOUT hi").name == "Shout")

	CASE("a name differing only in case can't be registered")
	CHECK(not pcall(centurion.register_command, "shout", { callback = function() end }))
	CHECK(not pcall(centurion.register_command, { "whisper", "Whisper" }, { callback = function() end }))
	CHECK(centurion.registry.commands["shout"] == nil)
	CHECK(centurion.registry.commands["whisper"] == nil)

	centurion.unregister_command("Shout")

	CASE("unregistering frees the name in any case")
	CHECK(centurion.resolve_command("shout hi").name == nil)
	CHECK(pcall(centurion.register_command, "shout", { callback = function() end }))

	centurion.unregister_command("shout")
end)

return nil
