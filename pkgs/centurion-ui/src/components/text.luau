local fade = require("../fade")
local px = require("../px")
local state = require("../state")
local theme = require("../theme")
local types = require("../types")
local vide = require("../../vide")

local create = vide.create
local read = vide.read :: (<T>(() -> T) -> T) & (<T>(T) -> T)

type Can<T> = T | () -> T
type Text = {
	read size: Can<UDim2>?,
	read auto: Can<Enum.AutomaticSize | "X" | "Y" | "XY">?,
	read order: Can<number>?,

	read text: Can<string>,
	read weight: Can<Enum.FontWeight>?,
	read text_size: Can<number>?,
	read text_style: Can<types.TextStyle>?,
	-- overrides the color from text_style
	read color: Can<Color3>?,
	read xalignment: Can<Enum.TextXAlignment>?,
	read wrapped: Can<boolean>?,
	read rich_text: Can<boolean>?,
	read zindex: Can<number>?,
	read transparency: Can<number>?,
	-- whether roblox captures and translates the text. off by default, since most
	-- of it is either translated already or not meant to be
	read localize: Can<boolean>?,

	[number]: unknown,
}

return function(props: Text)
	return create "TextLabel" {
		Size = props.size,
		AutomaticSize = props.auto,
		LayoutOrder = props.order,

		Text = props.text,
		TextSize = props.text_size or px(state.text_size),
		TextTransparency = fade.fade(props.transparency),
		TextColor3 = function()
			if props.color then
				return read(props.color)
			end
			return theme.text_color(state.theme(), props.text_style and read(props.text_style) or "normal")
		end,
		FontFace = function()
			local f: Font = state.font()
			local weight = read(props.weight) or Enum.FontWeight.Regular
			return Font.new(f.Family, weight)
		end,
		TextWrapped = props.wrapped,
		TextXAlignment = props.xalignment,
		RichText = props.rich_text,
		ZIndex = props.zindex,

		AutoLocalize = props.localize or false,
		BackgroundTransparency = 1,

		unpack(props),
	}
end
