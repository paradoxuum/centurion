local argument = require("./.")
local messages = require("../messages")
local result = require("../result")
local types = require("../types")
local DAY_SECONDS = 86400
local YEAR_DAYS = 365.25
local units = {}

local function unit(value: number, names: { string })
	for _, name in names do
		units[name] = value
	end
end

unit(1, { "s", "sec", "second", "seconds" })
unit(60, { "m", "min", "minute", "minutes" })
unit(3600, { "h", "hr", "hour", "hours" })
unit(DAY_SECONDS, { "d", "day", "days" })
unit(DAY_SECONDS * 7, { "w", "wk", "week", "weeks" })
unit(DAY_SECONDS * (YEAR_DAYS / 12), { "mo", "month", "months" })
unit(DAY_SECONDS * YEAR_DAYS, { "y", "yr", "year", "years" })

local duration = argument.register_type("duration", {
	transform = function(value: string): types.Result<number>
		if value == "0" then
			return result.success(0)
		end

		local total_seconds = 0
		local parsed = false
		local pos = value:find("[^%s,]")
		while pos do
			local _, last, amount, unit_name = value:find("^(%d*%.?%d+)%s*(%a+)", pos)
			if not last then
				return messages.err("invalid_duration", { text = value })
			end

			local unit_seconds = unit_name and units[unit_name:lower()]
			if not unit_seconds then
				return messages.err("invalid_duration_unit", { text = unit_name })
			end
			total_seconds += (tonumber(amount) :: number) * unit_seconds
			parsed = true
			pos = value:find("[^%s,]", last + 1)
		end

		-- zero is a duration like any other, so only input with nothing in it fails
		if not parsed then
			return messages.err("invalid_duration", { text = value })
		end

		-- a long enough run of digits overflows to infinity
		if total_seconds == math.huge then
			return messages.err("duration_too_long", { text = value })
		end

		return result.success(total_seconds)
	end,
	suggestions = function(_value: string, _executor: Player): { string }
		return {}
	end,
})

return duration
