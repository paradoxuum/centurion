local argument = require("./.")
local finite = require("./finite")
local messages = require("../messages")
local result = require("../result")
local types = require("../types")

local vector2 = argument.register_list_type("vector2", {
	transform = function(text: { string }, _executor: Player): types.Result<Vector2>
		if #text ~= 2 then
			return messages.err("vector_count", { count = 2 })
		end

		local x = finite(text[1])
		local y = finite(text[2])

		if not x or not y then
			return messages.err("vector_invalid")
		end
		return result.success(Vector2.new(x, y))
	end,
})

local vector3 = argument.register_list_type("vector3", {
	transform = function(text: { string }, _executor: Player): types.Result<vector>
		if #text ~= 3 then
			return messages.err("vector_count", { count = 3 })
		end

		local x = finite(text[1])
		local y = finite(text[2])
		local z = finite(text[3])

		if not x or not y or not z then
			return messages.err("vector_invalid")
		end
		return result.success(vector.create(x, y, z))
	end,
})

return {
	vector2 = vector2,
	vector3 = vector3,
}
