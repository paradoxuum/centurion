local centurion = require("../../pkgs/centurion/src")
local fakes = require("./fakes")
local limit = require("../../pkgs/centurion/src/limit")
local messages = require("../../pkgs/centurion/src/messages")
local testkit = require("./testkit").test()

local TEST, CASE, CHECK = testkit.TEST, testkit.CASE, testkit.CHECK

local player = fakes.add_player("Messenger")

TEST("messages", function()
	do
		CASE("errors carry their key and params")
		local err = messages.err("missing_argument", { name = "target" })
		CHECK(not err.success and err.error == "Missing required argument: target")
		CHECK(err.key == "missing_argument" and err.params ~= nil and err.params.name == "target")
	end

	do
		CASE("params are filled in literally")
		CHECK(messages.err("invalid_number", { text = "%1 {text}" }).error == "'%1 {text}' is not a number")
	end

	do
		CASE("unknown keys are an error")
		CHECK(not pcall(messages.err, "nonexistent"))
	end

	do
		CASE("an invalid value keeps the reason's key")
		local res = centurion.transform_args(player, { "abc" }, { centurion.args.number("count") :: any })
		assert(not res.success and res.params, "expected an error with params")
		CHECK(res.key == "invalid_value" and res.params.name == "count")
		local reason: any = res.params.error
		CHECK(reason.key == "invalid_number" and reason.params.text == "abc")
	end

	do
		CASE("only the known fields of a custom type's error are kept")
		local custom = centurion.register_type("messages_custom", {
			transform = function(_text: string): centurion.Result<string>
				return { success = false, error = "Nope", extra = print } :: any
			end,
		})
		local res = centurion.transform_args(player, { "a" }, { custom("item") :: any })
		assert(not res.success and res.params, "expected an error with params")
		local reason: any = res.params.error
		CHECK(reason.error == "Nope" and reason.key == nil and reason.extra == nil)
	end

	do
		CASE("params that can't be sent are left out or turned into text")
		local err: any = { success = false, error = "Nope", key = "custom" }
		local cyclic = {}
		cyclic.self = cyclic
		err.params = { text = "a", count = 2, flag = true, cyclic = cyclic, reason = err, [1] = "b" }

		local copy: any = messages.sanitize(err)
		CHECK(copy.error == "Nope" and copy.key == "custom")
		CHECK(copy.params.text == "a" and copy.params.count == 2 and copy.params.flag == "true")
		CHECK(copy.params.cyclic == nil and copy.params[1] == nil)

		-- an error that contains itself ends in one that's only text
		local depth = 0
		local current = copy
		while current.params and depth < 100 do
			current = current.params.reason
			depth += 1
		end
		CHECK(depth < 100 and current.error == "Nope" and current.key == nil)
	end

	do
		CASE("a check can return an error instead of text")
		local custom = centurion.register_type("messages_check", {
			transform = function(text: string): centurion.Result<string>
				return centurion.result.ok(text)
			end,
			check = function(text: string)
				return if text == "a" then messages.err("invalid_option", { text = text }) else "Nope"
			end,
		})
		local arg = custom("item") :: any
		local keyed = centurion.check_arg(player, arg, "a")
		CHECK(not keyed.success and keyed.key == "invalid_option")
		local plain = centurion.check_arg(player, arg, "b")
		CHECK(not plain.success and plain.error == "Nope" and plain.key == nil)
	end

	do
		CASE("responses carry the key of the error")
		centurion.register_command("messages_test", {
			arguments = function()
				return centurion.args.number("count")
			end,
			callback = function(ctx, _count)
				ctx.error("Custom")
			end,
		})
		local unknown = centurion.execute_command(player, "messages_unknown").response
		CHECK(unknown and unknown.message == "Unknown command" and unknown.key == "unknown_command")
		local missing = centurion.execute_command(player, "messages_test").response
		CHECK(missing and missing.key == "missing_argument" and missing.params ~= nil)
		local custom = centurion.execute_command(player, "messages_test", { "1" }).response
		CHECK(custom and custom.message == "Custom" and custom.key == nil)
	end

	do
		CASE("a response set after an error drops its key")
		local disconnect = centurion.events.on_command_fail(function(ctx)
			ctx.error("Replaced")
		end)
		local replaced = centurion.execute_command(player, "messages_unknown").response
		disconnect()
		CHECK(replaced and replaced.message == "Replaced" and replaced.key == nil)
	end

	do
		CASE("a message changed by a listener drops its key")
		local disconnect = centurion.events.on_command_fail(function(ctx)
			local response: any = ctx.response
			response.message ..= ". Try help"
		end)
		local changed = centurion.execute_command(player, "messages_unknown").response
		disconnect()
		CHECK(changed and changed.message == "Unknown command. Try help")
		CHECK(changed and changed.key == nil and changed.params == nil)
	end

	do
		CASE("limits carry their key")
		limit.reset(player)
		local err = limit.check(player, ("a"):rep(300))
		CHECK(err and err.key == "command_too_long" and err.params ~= nil and err.params.max ~= nil)
		limit.reset(player)
	end
end)

return nil
