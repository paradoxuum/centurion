local centurion = require("../centurion")
local locale = require("./locale")
local theme = require("./theme")
local types = require("./types")
local vide = require("../vide")

local source = vide.source

-- the text size the layout's spacing is designed around
local DEFAULT_TEXT_SIZE = 19

local text_size = source(DEFAULT_TEXT_SIZE)

return {
	opened = source(false),
	focused = source(false),
	logs = source({} :: { types.Log }),

	-- options
	activation_keys = source({ Enum.KeyCode.F2 }),
	hide_on_lost_focus = source(true),
	theme = source(theme.themes.mocha),
	font = source(Font.fromId(16658246179)),
	transparency = source(0.1),
	format_date = source(function(log: types.Log): string
		-- some locales use a 24-hour clock, or put the AM/PM marker first
		return (locale.format_time(log.response.timestamp):gsub("%d+[:.]%d+", "<b>%0</b>"))
	end),
	visible_suggestions = source(5),
	max_suggestions = source(50),

	header_title = source("Centurion"),
	header_icon = source("rbxassetid://115292290730914"),
	clear_button = source(false),

	text_size = text_size,
	subtext_size = source(16),
	-- how much bigger the text is than the default, to scale spacing that has
	-- to fit around it, like the prompt beside the input
	text_scale = function(): number
		return text_size() / DEFAULT_TEXT_SIZE
	end,

	anchor = source(Vector2.new(0.5, 0)),
	position = source(UDim2.new(0.5, 0, 0, 0)),
	width = source(UDim.new(0, 1000)),
	display_order = source(1000),

	-- whether roblox can translate commands' descriptions
	auto_localize = source(true),
	-- used instead of roblox's translation of a description when it returns one
	translate_description = source(nil :: types.TranslateDescription?),
	-- commands that come with the interface, whose descriptions it translates itself
	built_in = {} :: { [centurion.Command<...any>]: true },
}
