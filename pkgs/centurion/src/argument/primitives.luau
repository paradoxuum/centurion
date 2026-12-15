local argument = require("./.")
local finite = require("./finite")
local messages = require("../messages")
local result = require("../result")
local types = require("../types")

local register = argument.register_type

local str = register("string", {
	transform = function(value: string): types.Result<string>
		return result.success(value)
	end,
})

local number = register("number", {
	transform = function(value: string): types.Result<number>
		local num = finite(value)
		if num == nil then
			return messages.err("invalid_number", { text = value })
		end
		return result.success(num)
	end,
})

local int = register("integer", {
	transform = function(value: string): types.Result<number>
		local num = finite(value)
		if num == nil or math.floor(num) ~= num then
			return messages.err("invalid_integer", { text = value })
		end
		return result.success(num)
	end,
})

local bool_dict = {
	["true"] = true,
	["false"] = false,
	yes = true,
	ye = true,
	no = false,
	y = true,
	n = false,
}

local bool = register("boolean", {
	transform = function(value: string): types.Result<boolean>
		local bool_val = bool_dict[value:lower()]
		if bool_val == nil then
			return messages.err("invalid_boolean", { text = value })
		end
		return result.success(bool_val)
	end,
	suggestions = function(_value: string, _executor: Player): { string }
		return { "true", "false" }
	end,
})

return {
	string = str,
	number = number,
	integer = int,
	boolean = bool,
}
