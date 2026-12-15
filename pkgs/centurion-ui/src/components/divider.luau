local fade = require("../fade")
local px = require("../px")
local state = require("../state")
local theme = require("../theme")
local vide = require("../../vide")

local create = vide.create
local read = vide.read

type Can<T> = T | () -> T
type Divider = {
	read order: Can<number>?,
	read visible: Can<boolean>?,
	-- takes the parent's width, for parents that don't fit their contents
	read span: Can<boolean>?,
}

-- a 1px horizontal rule. Unless it spans its parent, it has no width of its own
-- and relies on the parent's list layout filling it horizontally: a scale width
-- would make an automatically sized parent grow to fill its own parent
return function(props: Divider?)
	return create "Frame" {
		Size = px(function()
			return UDim2.new(if props and read(props.span) then 1 else 0, 0, 0, 1)
		end),
		BackgroundColor3 = function()
			return theme.border(state.theme())
		end,
		BackgroundTransparency = fade.fade(),
		BorderSizePixel = 0,
		LayoutOrder = props and props.order,
		Visible = props and props.visible,
	}
end
