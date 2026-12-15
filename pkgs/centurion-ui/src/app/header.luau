local background = require("../components/background")
local button_icon = require("../components/button_icon")
local container = require("../components/container")
local corner = require("../components/corner")
local flex = require("../components/flex")
local image = require("../components/image")
local locale = require("../locale")
local padding = require("../components/padding")
local preferred_input = require("../input")
local px = require("../px")
local state = require("../state")
local text = require("../components/text")
local theme = require("../theme")
local vide = require("../../vide")

local create = vide.create
local show = vide.show
local source = vide.source

type Header = {
	read order: number?,
	read on_clear: () -> (),
	read on_close: () -> (),
}

-- KeyCode names that aren't what's printed on the key
local key_labels: { [string]: string } = {
	Backquote = "`",
	Tilde = "~",
	Semicolon = ";",
	Quote = "'",
	Slash = "/",
	BackSlash = "\\",
	Comma = ",",
	Period = ".",
	Minus = "-",
	Equals = "=",
	LeftBracket = "[",
	RightBracket = "]",
}

local function key_label(key: Enum.KeyCode): string
	return key_labels[key.Name] or key.Name
end

local function text_button(props: { order: number, label: () -> string, on_activated: () -> () })
	local hovered = source(false)

	return create "TextButton" {
		AutomaticSize = Enum.AutomaticSize.XY,
		AutoButtonColor = false,
		BackgroundTransparency = 1,
		LayoutOrder = props.order,
		Text = "",

		Activated = props.on_activated,
		MouseEnter = function()
			hovered(true)
		end,
		MouseLeave = function()
			hovered(false)
		end,

		text {
			auto = "XY",
			text = props.label,
			text_size = px(state.subtext_size),
			text_style = function()
				return if hovered() then "highlight" else "subtext"
			end,
			weight = Enum.FontWeight.Bold,
		},
	}
end

-- the close hint's text before (1) or after (2) its key. the key is drawn as a
-- keycap or an icon rather than text, and where it goes depends on the language
local function close_hint_text(order: number, part: number)
	local function label(): string
		local hint = locale.tr("close_hint")
		local first, last = hint:find("{key}", 1, true)
		if not first or not last then
			return if part == 2 then hint else ""
		end

		local side = if part == 1 then hint:sub(1, first - 1) else hint:sub(last + 1)
		return (side:gsub("^%s*(.-)%s*$", "%1"))
	end

	-- an empty label would still leave a gap
	return show(function()
		return label() ~= ""
	end, function()
		return text {
			auto = "XY",
			order = order,
			text = label,
			text_size = px(state.subtext_size),
			text_style = "subtext",
		}
	end)
end

local function header(props: Header)
	local input = preferred_input()

	local function show_clear()
		return state.clear_button() and #state.logs() > 0
	end

	local function show_hint()
		if input() == Enum.PreferredInput.Gamepad then
			return true
		end
		return input() == Enum.PreferredInput.KeyboardAndMouse and #state.activation_keys() > 0
	end

	-- touch devices have no key to close with, so give them a button instead
	local function show_close()
		return input() == Enum.PreferredInput.Touch
	end

	return container {
		size = px(UDim2.new(1, 0, 0, 23)),
		order = props.order,

		padding { x = px(8) },
		flex():column():vertical("center"):between("horizontal"),

		container {
			auto = "XY",
			order = 1,

			flex():column():vertical("center"):gap(5),

			image {
				image = state.header_icon,
				size = px(function()
					return UDim2.fromOffset(state.subtext_size(), state.subtext_size())
				end),
				color = function()
					return state.theme().highlight
				end,
				visible = function()
					return state.header_icon() ~= ""
				end,
				order = 1,
			},

			text {
				auto = "XY",
				order = 2,
				text = state.header_title,
				text_size = px(state.subtext_size),
				text_style = "subtext",
				weight = Enum.FontWeight.Bold,
			},
		},

		container {
			auto = "XY",
			order = 2,

			flex():column():vertical("center"):gap(8),

			-- only shown while there's something to clear
			show(show_clear, function()
				return text_button {
					order = 1,
					label = function()
						return locale.tr("clear")
					end,
					on_activated = props.on_clear,
				}
			end),

			-- vertical rule between the clear button and the close hint or button
			show(function()
				return show_clear() and (show_hint() or show_close())
			end, function()
				return background {
					order = 2,
					size = px(function()
						return UDim2.fromOffset(1, state.subtext_size())
					end),
					color = function()
						return theme.border(state.theme())
					end,
				}
			end),

			show(show_hint, function()
				return container {
					auto = "XY",
					order = 3,

					flex():column():vertical("center"):gap(4),

					close_hint_text(1, 1),

					-- gamepads close with B rather than an activation key
					show(function()
						return input() == Enum.PreferredInput.Gamepad
					end, function()
						return button_icon { key = Enum.KeyCode.ButtonB, order = 2 }
					end, function()
						return background {
							auto = "XY",
							order = 2,
							color = function()
								return state.theme().surface
							end,

							corner(px(4)),
							padding { x = px(4), y = px(1) },

							text {
								auto = "XY",
								text = function()
									return #state.activation_keys() > 0 and key_label(state.activation_keys()[1]) or ""
								end,
								text_size = px(state.subtext_size),
								weight = Enum.FontWeight.Bold,
							},
						}
					end),

					close_hint_text(3, 2),
				}
			end),

			show(show_close, function()
				return text_button {
					order = 4,
					label = function()
						return locale.tr("close")
					end,
					on_activated = props.on_close,
				}
			end),
		},
	}
end

return header
