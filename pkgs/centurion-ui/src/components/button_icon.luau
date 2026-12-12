local button = require("../button")
local container = require("./container")
local image = require("./image")
local px = require("../px")
local state = require("../state")
local text = require("./text")
local vide = require("../../vide")

local show = vide.show

type Can<T> = T | () -> T
type ButtonIcon = {
	read key: Enum.KeyCode,
	read order: Can<number>?,
}

-- a gamepad button as the connected controller draws it, e.g. a cross on
-- PlayStation and an A on Xbox
return function(props: ButtonIcon)
	local images = button.images()

	local function icon()
		return images(props.key)
	end

	return container {
		auto = "XY",
		order = props.order,

		show(function()
			return icon() ~= ""
		end, function()
			return image {
				image = icon,
				-- the icons are drawn as keycaps, so they stand a little taller than
				-- the text to match the keys shown for keyboards
				size = px(function()
					local size = state.subtext_size() + 2
					return UDim2.fromOffset(size, size)
				end),
				color = function()
					return state.theme().text
				end,
			}
		end, function()
			-- controllers Roblox has no icons for get the button's name instead
			return text {
				auto = "XY",
				text = button.name(props.key),
				text_size = px(state.subtext_size),
				weight = Enum.FontWeight.Bold,
			}
		end),
	}
end
