local UserInputService = game:GetService("UserInputService")

local background = require("../components/background")
local button_icon = require("../components/button_icon")
local centurion = require("../../centurion")
local container = require("../components/container")
local corner = require("../components/corner")
local divider = require("../components/divider")
local fade = require("../fade")
local flex = require("../components/flex")
local locale = require("../locale")
local padding = require("../components/padding")
local preferred_input = require("../input")
local px = require("../px")
local rich = require("../rich")
local state = require("../state")
local stroke = require("../components/stroke")
local text = require("../components/text")
local theme = require("../theme")
local types = require("../types")
local vide = require("../../vide")

local action = vide.action
local changed = vide.changed
local cleanup = vide.cleanup
local create = vide.create
local derive = vide.derive
local effect = vide.effect
local indexes = vide.indexes
local show = vide.show
local source = vide.source
local spring = vide.spring
local untrack = vide.untrack

export type Suggestions = {
	read analysis: () -> types.AnalysisResult,
	read selected_suggestion: () -> number,
	read on_select: (suggestion: types.AnalysisSuggestion) -> (),
	-- a chip was pressed, which, like any tap, takes focus from the input
	read on_press: (() -> ())?,
	-- the press on a chip ended, whether it was a tap, a hold or a drag
	read on_release: (() -> ())?,
	-- the most room the popover can take up, in pixels, so it fits on screen
	read max_height: (() -> number)?,
	read order: number?,

	[number]: unknown,
}

-- e.g. <name: type>, [name: type] if optional, <name: type...> if it takes the rest of the input
local function format_argument(arg: centurion.Argument): string
	local label = `{arg.name}: {arg.type}`

	local num_args = arg.num_args
	if num_args == "rest" then
		label ..= "..."
	elseif typeof(num_args) == "number" and num_args > 1 then
		label ..= ` x{num_args}`
	end

	return if arg.optional then `[{label}]` else `<{label}>`
end

-- small filled label, e.g. the type of an argument
local function pill(props: { text: () -> string, color: () -> Color3, order: number? })
	return background {
		auto = "XY",
		order = props.order,
		color = props.color,

		corner(px(4)),
		padding { x = px(4), y = px(2) },

		text {
			auto = "XY",
			text = props.text,
			text_size = px(state.subtext_size),
			text_style = "bg",
			weight = Enum.FontWeight.Bold,
		},
	}
end

-- the suggestion's name, with the characters matching the input emphasised
local function highlighted_name(suggestion: types.AnalysisSuggestion): string
	local name = suggestion.name
	local highlight = state.theme().highlight

	local out = {}
	local pos = 1
	for _, range in suggestion.matches do
		table.insert(out, rich.escape(name:sub(pos, range.x - 1)))
		table.insert(out, `<b>{rich.color(rich.escape(name:sub(range.x, range.y)), highlight)}</b>`)
		pos = range.y + 1
	end
	table.insert(out, rich.escape(name:sub(pos)))

	return table.concat(out)
end

-- whether a command's descriptions are written by the developer, rather than
-- coming with the interface, which translates its own
local function is_custom_command(name: string?): boolean
	local cmd = name and centurion.registry.commands[name]
	return cmd ~= nil and not state.built_in[cmd]
end

-- the developer's own translation of a description of a command or one of its
-- arguments, if they have one
local function custom_description(name: string?, description: string?): string?
	local translate = state.translate_description()
	if translate == nil or description == nil or not is_custom_command(name) then
		return nil
	end
	return translate(description, locale.normalized())
end

local function command_description(name: string?, description: string?): string
	return custom_description(name, description) or description or ""
end

-- whether roblox should translate a description of a command or one of its
-- arguments, which it doesn't need to if the developer already has. it translates
-- to the player's language, so descriptions are left as they are when another one
-- was chosen with the `locale` option
local function localize_command(name: string?, description: string?): boolean
	if not state.auto_localize() or locale.override() ~= nil then
		return false
	end
	return is_custom_command(name) and custom_description(name, description) == nil
end

-- an argument's suggestions can be described by anything, such as a player's
-- display name, so only commands are left for roblox to translate
local function localize_suggestion(suggestion: types.AnalysisSuggestion): boolean
	return suggestion.kind == "command" and localize_command(suggestion.name, suggestion.description)
end

local function suggestion_description(suggestion: types.AnalysisSuggestion): string
	if suggestion.kind == "command" then
		return command_description(suggestion.name, suggestion.description)
	end
	return locale.tr_message(suggestion.description or "", suggestion.description_key)
end

local function suggestion_row(
	value: () -> types.AnalysisSuggestion,
	i: number,
	props: Suggestions,
	widths: vide.Source<{ [number]: number }>
)
	local function selected()
		return props.selected_suggestion() == i
	end
	local hovered = source(false)

	-- the width the row needs without being stretched, so the list can fit the widest
	local name_width = source(0)
	local description_width = source(0)

	effect(function()
		local width = name_width() + description_width() + px.convert(10)
		if untrack(widths)[i] ~= width then
			local current = table.clone(untrack(widths))
			current[i] = width
			widths(current)
		end
	end)
	cleanup(function()
		local current = table.clone(untrack(widths))
		current[i] = nil
		widths(current)
	end)

	return create "TextButton" {
		AutomaticSize = Enum.AutomaticSize.XY,
		AutoButtonColor = false,
		BackgroundColor3 = function()
			return state.theme().surface
		end,
		BackgroundTransparency = fade.fade(spring(function()
			if selected() then
				return state.transparency()
			elseif hovered() then
				return 1 - (1 - state.transparency()) * 0.5
			end
			return 1
		end, 0.1)),
		LayoutOrder = i,
		Text = "",
		-- the gamepad binding already moves through the suggestions, and the
		-- selection outline isn't clipped to the console
		Selectable = false,

		MouseEnter = function()
			hovered(true)
		end,
		MouseLeave = function()
			hovered(false)
		end,
		Activated = function()
			props.on_select(value())
		end,

		corner(px(4)),
		padding { x = px(5), y = px(3) },
		flex():column():vertical("center"):between("horizontal"),

		container {
			auto = "XY",
			order = 1,

			flex():column():vertical("center"),
			changed("AbsoluteSize", function(size: Vector2)
				name_width(size.X)
			end),

			-- marks the suggestion Tab will complete
			text {
				size = px(function()
					return UDim2.fromOffset(12 * state.text_scale(), 0)
				end),
				auto = "Y",
				order = 1,
				text = ">",
				text_style = "highlight",
				weight = Enum.FontWeight.Bold,
				xalignment = Enum.TextXAlignment.Left,
				transparency = spring(function()
					return if selected() then 0 else 1
				end, 0.1),
			},

			text {
				auto = "XY",
				order = 2,
				text = function()
					return highlighted_name(value())
				end,
				rich_text = true,
				text_style = function()
					return if selected() then "normal" else "subtext"
				end,
				xalignment = Enum.TextXAlignment.Left,
			},
		},

		show(function()
			return value().description ~= nil
		end, function()
			cleanup(function()
				description_width(0)
			end)

			return text {
				auto = "XY",
				order = 2,
				text = function()
					return suggestion_description(value())
				end,
				localize = function()
					return localize_suggestion(value())
				end,
				text_size = px(state.subtext_size),
				text_style = "subtext",
				xalignment = Enum.TextXAlignment.Right,

				padding { left = px(28) },
				changed("AbsoluteSize", function(size: Vector2)
					description_width(size.X)
				end),
			}
		end),
	}
end

-- the widest a command's description gets before wrapping, where the popover
-- fits its contents rather than spanning the input
local command_description_max_width = 400

-- in points. the tap area's height is short of the usual 44 to leave the
-- history some room above the keyboard on a landscape phone
local chip_tap_height = 36
local chip_tap_width = 44
-- the chip drawn inside the tap area is smaller, since the text is small on
-- phones and a chip filling the whole area looked heavy next to it
local chip_height = 28
-- how long a chip is held to show its description, in seconds
local chip_hold_time = 0.35
-- how far a press can move, in pixels, before it's a scroll rather than a hold
local chip_drag_distance = 10

-- on touch, suggestions are a single row of chips, which leaves more of the
-- screen for the history while the keyboard is open, and gives each a bigger
-- target than a line of the list. descriptions are left out to keep them short
local function suggestion_chip(
	value: () -> types.AnalysisSuggestion,
	i: number,
	props: Suggestions,
	-- the chip being held, whose description is shown instead of the selected one's
	previewed: vide.Source<number?>
)
	local function selected()
		return (previewed() or props.selected_suggestion()) == i
	end

	-- a tap completes the suggestion, while holding the chip previews it and
	-- dragging scrolls the row. letting go after a hold or a drag can still
	-- activate the button, so that's ignored until the next press
	local press: InputObject? = nil
	local press_start = Vector2.zero
	local press_connections: { RBXScriptConnection } = {}
	local hold_thread: thread? = nil
	local held = false
	local dragged = false

	local function is_press(input: InputObject): boolean
		return input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1
	end

	-- whether an input belongs to the current press. a mouse's button and its
	-- movement are separate inputs, while a touch is one input throughout
	local function is_current(input: InputObject, movement: boolean): boolean
		local current = press
		if current == nil then
			return false
		end
		if current.UserInputType == Enum.UserInputType.MouseButton1 then
			return input.UserInputType
				== (if movement then Enum.UserInputType.MouseMovement else Enum.UserInputType.MouseButton1)
		end
		return input == current
	end

	-- forgets the press, returning whether there was one
	local function stop_press(): boolean
		if hold_thread then
			task.cancel(hold_thread)
			hold_thread = nil
		end
		for _, connection in press_connections do
			connection:Disconnect()
		end
		table.clear(press_connections)

		local pressed = press ~= nil
		press = nil
		if untrack(previewed) == i then
			previewed(nil)
		end
		return pressed
	end

	local function end_press()
		if stop_press() and props.on_release then
			props.on_release()
		end
	end

	cleanup(function()
		-- removed while pressed, so the press won't be let go of here
		if stop_press() and props.on_release then
			task.defer(props.on_release)
		end
	end)

	-- the button is the tap area, which the UI being scaled down on phones would
	-- leave too small to hit reliably, so it's sized in points rather than scaled
	return create "TextButton" {
		AutomaticSize = Enum.AutomaticSize.X,
		Size = function()
			return UDim2.fromOffset(0, math.max(chip_tap_height, px.convert(39)))
		end,
		AutoButtonColor = false,
		BackgroundTransparency = 1,
		LayoutOrder = i,
		Text = "",
		Selectable = false,

		Activated = function()
			if held or dragged then
				return
			end
			props.on_select(value())
		end,
		InputBegan = function(input: InputObject)
			if not is_press(input) then
				return
			end
			end_press()
			press = input
			held = false
			dragged = false
			press_start = Vector2.new(input.Position.X, input.Position.Y)
			if props.on_press then
				props.on_press()
			end

			hold_thread = task.delay(chip_hold_time, function()
				hold_thread = nil
				held = true
				previewed(i)
			end)

			-- the press is followed beyond the chip, since it can be let go of
			-- elsewhere, and the layout can move the chip out from under it
			table.insert(
				press_connections,
				UserInputService.InputChanged:Connect(function(changed_input: InputObject)
					if dragged or not is_current(changed_input, true) then
						return
					end
					-- dragging scrolls the row rather than holding the chip
					local moved = Vector2.new(changed_input.Position.X, changed_input.Position.Y) - press_start
					if moved.Magnitude > chip_drag_distance then
						dragged = true
						if hold_thread then
							task.cancel(hold_thread)
							hold_thread = nil
						end
					end
				end)
			)
			table.insert(
				press_connections,
				UserInputService.InputEnded:Connect(function(ended: InputObject)
					if is_current(ended, false) then
						end_press()
					end
				end)
			)
		end,
		InputEnded = function(input: InputObject)
			if is_current(input, false) then
				end_press()
			end
		end,

		-- spaces the chips apart while keeping the space between them tappable
		padding { x = px(3) },
		-- short names like "tp" would otherwise be a sliver to tap
		create "UISizeConstraint" {
			MinSize = Vector2.new(chip_tap_width, 0),
		},
		-- the chip is centered in the tap area, which can be bigger than it
		create "UIListLayout" {
			FillDirection = Enum.FillDirection.Horizontal,
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
			VerticalAlignment = Enum.VerticalAlignment.Center,
		},

		background {
			auto = "X",
			size = function()
				return UDim2.fromOffset(0, math.max(chip_height, px.convert(31)))
			end,
			color = function()
				return state.theme().surface
			end,
			-- unselected chips keep a faint background so they still read as buttons
			transparency = spring(function()
				if selected() then
					return state.transparency()
				end
				return 1 - (1 - state.transparency()) * 0.5
			end, 0.1),

			corner(px(6)),
			padding { x = px(10) },
			-- marks the chip whose description is shown below the row
			stroke {
				color = function()
					return state.theme().highlight
				end,
				transparency = spring(function()
					return if selected() then 0.3 else 1
				end, 0.1),
			},
			create "UIListLayout" {
				FillDirection = Enum.FillDirection.Horizontal,
				VerticalAlignment = Enum.VerticalAlignment.Center,
			},

			text {
				auto = "XY",
				text = function()
					return highlighted_name(value())
				end,
				rich_text = true,
				text_style = function()
					return if selected() then "normal" else "subtext"
				end,
			},
		},
	}
end

-- a footer hint for gamepads: the buttons' icons followed by what they do
-- `label` is the key of a translated string
local function button_hint(keys: { Enum.KeyCode }, label: string, order: number)
	local icons = {}
	for i, key in keys do
		icons[i] = button_icon { key = key, order = i }
	end

	return container {
		auto = "XY",
		order = order,

		flex():column():vertical("center"):gap(4),

		container {
			auto = "XY",
			order = 1,

			flex():column():vertical("center"),

			icons,
		},

		text {
			auto = "XY",
			order = 2,
			text = function()
				return locale.tr(label)
			end,
			text_size = px(state.subtext_size),
			text_style = "subtext",
		},
	}
end

local function suggestions(props: Suggestions)
	local usage = derive(function()
		local analysis = props.analysis()
		if analysis.argument == nil or analysis.command == nil then
			return nil
		end

		local cmd = centurion.registry.commands[analysis.command]
		if cmd == nil or cmd.arguments == nil then
			return nil
		end

		local args: { centurion.Argument } = { cmd.arguments() }
		return {
			command = analysis.command,
			description = cmd.description,
			args = args,
			index = analysis.argument.index,
		}
	end)

	local arg = derive(function()
		local current = usage()
		return current and current.args[current.index]
	end)

	local failed = derive(function()
		return not props.analysis().result.success
	end)

	local has_suggestions = derive(function()
		return #props.analysis().suggestions > 0
	end)

	local input = preferred_input()
	local touch = derive(function()
		return input() == Enum.PreferredInput.Touch
	end)
	local has_list = derive(function()
		return has_suggestions() and not touch()
	end)
	local has_chips = derive(function()
		return has_suggestions() and touch()
	end)

	-- the chip being held on touch, if any
	local previewed = source(nil :: number?)
	-- chips have no room for descriptions, so the held chip's, or else the
	-- selected one's, is shown on a line below them
	local chip_description = derive(function(): types.AnalysisSuggestion?
		if not has_chips() then
			return nil
		end
		local suggestion = props.analysis().suggestions[previewed() or props.selected_suggestion()]
		return if suggestion and suggestion.description then suggestion else nil
	end)

	-- the sections above the list, which are divided from it when both are shown
	local has_details = derive(function()
		return failed() or arg() ~= nil
	end)

	-- set by the list, which is also at the bottom when it's too short to scroll
	local scrolled_to_bottom = source(true)

	-- height of everything in the popover besides the list, which is what the
	-- list has to leave room for when it's limited by max_height
	local root: GuiObject? = nil
	local list: GuiObject? = nil
	local chrome_height = source(0)

	-- the descriptions are left out when the popover would otherwise run past
	-- max_height, the chip's (on touch) before the command's. these are the
	-- frames they're shown in and their full heights, whether shown or not
	local chip_description_frame: GuiObject? = nil
	local command_description_frame: GuiObject? = nil
	local chip_description_height = source(0)
	local command_description_height = source(0)
	-- height of the popover without the descriptions
	local undescribed_height = source(0)

	local function measure()
		if root and list then
			-- read together so both sizes are from the same layout pass
			chrome_height(root.AbsoluteSize.Y - list.AbsoluteSize.Y)
		end
		if root then
			-- hidden descriptions keep their size, but take no room
			local shown = 0
			if chip_description_frame and chip_description_frame.Visible then
				shown += chip_description_frame.AbsoluteSize.Y
			end
			if command_description_frame and command_description_frame.Visible then
				shown += command_description_frame.AbsoluteSize.Y
			end
			undescribed_height(root.AbsoluteSize.Y - shown)
		end
	end

	local function description_room(): number
		if props.max_height == nil then
			return math.huge
		end
		return props.max_height() - undescribed_height()
	end
	local chip_description_fits = derive(function()
		return chip_description_height() <= description_room()
	end)
	local command_description_fits = derive(function()
		local room = description_room()
		if chip_description_fits() then
			room -= chip_description_height()
		end
		return command_description_height() <= room
	end)

	-- shows its contents while they fit, and otherwise hides them. a hidden
	-- frame takes no room in the layout but is still sized, so their height is
	-- known either way. (a frame of a set height can't be used to collapse them
	-- instead, as it would cap their automatic size, cutting wrapped text to a
	-- line.) they span their parent, unless `fill` says otherwise, when they're
	-- as wide as their contents instead
	local function fitted(
		order: number,
		height: vide.Source<number>,
		fits: () -> boolean,
		set_frame: (GuiObject?) -> (),
		contents: { unknown },
		fill: (() -> boolean)?
	)
		local function filled(): boolean
			return fill == nil or fill()
		end

		cleanup(function()
			set_frame(nil)
			height(0)
		end)

		return container {
			auto = function()
				return if filled() then "Y" else "XY"
			end,
			size = function()
				return if filled() then UDim2.fromScale(1, 0) else UDim2.new()
			end,
			order = order,
			visible = fits,

			action(function(instance: GuiObject)
				set_frame(instance)
				cleanup(instance:GetPropertyChangedSignal("AbsoluteSize"):Connect(measure))
			end),

			changed("AbsoluteSize", function(size: Vector2)
				height(size.Y)
			end),

			contents,
		}
	end

	return background {
		-- the chips scroll sideways, so on touch the popover spans the console
		-- rather than sizing to its contents
		auto = function()
			return if touch() then "Y" else "XY"
		end,
		size = function()
			return if touch() then UDim2.fromScale(1, 0) else UDim2.new()
		end,
		order = props.order,
		color = function()
			return state.theme().background
		end,
		transparency = state.transparency,

		corner(px(6)),
		stroke {
			color = function()
				return theme.border(state.theme())
			end,
		},
		create "UISizeConstraint" {
			MinSize = function()
				return Vector2.new(px.convert(213), 0)
			end,
		},
		create "UIListLayout" {
			SortOrder = Enum.SortOrder.LayoutOrder,
			-- on touch, everything that should span the popover sets its own width.
			-- filling it as well leaves the heights of wrapped text inside unstable,
			-- cutting it off
			HorizontalFlex = function()
				return if touch() then Enum.UIFlexAlignment.None else Enum.UIFlexAlignment.Fill
			end,
		},
		action(function(instance: Frame)
			root = instance
			cleanup(instance:GetPropertyChangedSignal("AbsoluteSize"):Connect(measure))
		end),

		-- why the input can't be run as it is
		show(failed, function()
			return container {
				auto = "XY",
				order = 1,

				padding { x = px(8), y = px(5) },
				flex():column():vertical("center"):gap(8),

				pill {
					order = 1,
					text = function()
						return locale.tr("error")
					end,
					color = function()
						return state.theme().error
					end,
				},

				text {
					auto = "XY",
					order = 2,
					text = function()
						local res = props.analysis().result
						return if res.success then "" else locale.tr_message(res.error, res.key, res.params)
					end,
					text_size = px(state.subtext_size),
					text_style = "error",
					xalignment = Enum.TextXAlignment.Left,
				},
			}
		end),

		-- the full signature, and details of the argument being typed
		show(arg, function()
			return container {
				auto = function()
					return if touch() then "Y" else "XY"
				end,
				size = function()
					return if touch() then UDim2.fromScale(1, 0) else UDim2.new()
				end,
				order = 2,

				padding { x = px(8), y = px(5) },
				flex():row():gap(4),

				container {
					auto = function()
						return if touch() then "Y" else "XY"
					end,
					size = function()
						return if touch() then UDim2.fromScale(1, 0) else UDim2.new()
					end,
					order = 1,

					flex():row(),

					text {
						-- wraps on touch, where the screen can be narrow
						auto = function()
							return if touch() then "Y" else "XY"
						end,
						size = function()
							return if touch() then UDim2.fromScale(1, 0) else UDim2.new()
						end,
						wrapped = touch,
						order = 1,
						text = function()
							local current = usage()
							if not current then
								return ""
							end

							local colors = state.theme()
							local parts = { `<b>{rich.escape(current.command)}</b>` }
							for i, value in current.args do
								local label = rich.escape(format_argument(value))
								table.insert(
									parts,
									if i == current.index
										then `<b>{rich.color(label, colors.highlight)}</b>`
										else rich.color(label, colors.subtext)
								)
							end
							return table.concat(parts, " ")
						end,
						rich_text = true,
						text_size = px(state.subtext_size),
						xalignment = Enum.TextXAlignment.Left,
					},

					-- completing a command moves the suggestions on to its arguments,
					-- which would leave nothing saying what it does, so say it here
					show(function()
						local current = usage()
						return current ~= nil and current.description ~= nil
					end, function()
						return fitted(2, command_description_height, command_description_fits, function(frame)
							command_description_frame = frame
						end, {
							text {
								-- on touch it wraps to the popover, which spans the input.
								-- elsewhere the popover fits its contents, so the description
								-- sets its own width, up to a limit past which it wraps
								auto = function()
									return if touch() then "Y" else "XY"
								end,
								size = function()
									return if touch() then UDim2.fromScale(1, 0) else UDim2.new()
								end,
								text = function()
									local current = usage()
									return if current
										then command_description(current.command, current.description)
										else ""
								end,
								localize = function()
									local current = usage()
									return current ~= nil and localize_command(current.command, current.description)
								end,
								wrapped = true,
								text_size = px(state.subtext_size),
								text_style = "subtext",
								xalignment = Enum.TextXAlignment.Left,

								create "UISizeConstraint" {
									MaxSize = function()
										local width = if touch()
											then math.huge
											else px.convert(command_description_max_width)
										return Vector2.new(width, math.huge)
									end,
								},
							},
						}, touch)
					end),
				},

				container {
					auto = "XY",
					order = 2,

					flex():column():vertical("center"):gap(8),

					pill {
						order = 1,
						text = function()
							return arg() and arg().type or ""
						end,
						color = function()
							return state.theme().highlight
						end,
					},

					text {
						auto = "XY",
						order = 2,
						text = function()
							return arg() and arg().name or ""
						end,
						weight = Enum.FontWeight.Bold,
						xalignment = Enum.TextXAlignment.Left,
					},

					show(function()
						return arg() and arg().description ~= nil
					end, function()
						return text {
							auto = "XY",
							order = 3,
							text = function()
								local current = usage()
								local current_arg = arg()
								return if current and current_arg
									then command_description(current.command, current_arg.description)
									else ""
							end,
							localize = function()
								local current = usage()
								local current_arg = arg()
								return current ~= nil
									and current_arg ~= nil
									and localize_command(current.command, current_arg.description)
							end,
							text_size = px(state.subtext_size),
							text_style = "subtext",
							xalignment = Enum.TextXAlignment.Left,
						}
					end),
				},
			}
		end),

		divider {
			order = 3,
			span = touch,
			visible = function()
				return has_details() and has_suggestions()
			end,
		},

		show(has_list, function()
			local content_height = source(0)
			local hovered = source(false)
			local widths = source({} :: { [number]: number })

			local canvas_y = source(0)

			-- the analysis is redone whenever the textbox loses focus, since its cursor
			-- position changes, which gives a new list even when the suggestions are
			-- the same. so these only change when the suggestions actually do, which
			-- stops the list from scrolling back to the selected row while a row is
			-- being clicked, as that would move it out from under the mouse
			local count = derive(function()
				return #props.analysis().suggestions
			end)
			local names = derive(function()
				local out = {}
				for i, suggestion in props.analysis().suggestions do
					out[i] = suggestion.name
				end
				return table.concat(out, "\0")
			end)

			-- rows are all the same height, so one is the average of them
			local function row_height()
				return content_height() / math.max(count(), 1)
			end

			local function visible_height()
				local height = math.min(content_height(), row_height() * state.visible_suggestions())
				local row = row_height()
				if props.max_height == nil or row == 0 then
					return height
				end

				-- only whole rows, around the list's padding, but always at least one
				local room = props.max_height() - chrome_height() - px.convert(6)
				return math.min(height, math.max(math.floor(room / row), 1) * row)
			end

			effect(function()
				scrolled_to_bottom(canvas_y() >= content_height() - visible_height() - 1)
			end)

			-- only the rows in view decide the width, so a long one further down
			-- doesn't widen the list until it's scrolled to
			local target_width = derive(function()
				local height = row_height()
				if height == 0 then
					return 0
				end

				local current = widths()
				local first = math.floor(canvas_y() / height) + 1
				local last = math.ceil((canvas_y() + visible_height() - 0.5) / height)

				local widest = 0
				for i = first, last do
					widest = math.max(widest, current[i] or 0)
				end
				return math.ceil(widest)
			end)
			local sprung_width = spring(target_width, 0.1, 0.8)

			-- the list grows out from nothing when it first appears
			local opening = source(true)
			effect(function()
				if untrack(opening) and target_width() > 0 and sprung_width() >= target_width() - 0.5 then
					opening(false)
				end
			end)

			-- after opening, grows instantly so rows are never clipped, and only eases when shrinking
			local function content_width()
				if opening() then
					return sprung_width()
				end
				return math.max(target_width(), sprung_width())
			end

			return create "ScrollingFrame" {
				AutomaticCanvasSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				CanvasSize = UDim2.new(),
				ScrollingDirection = Enum.ScrollingDirection.Y,
				LayoutOrder = 4,
				Size = function()
					return UDim2.fromOffset(content_width() + px.convert(6), visible_height() + px.convert(6))
				end,

				-- the bar sits in the right padding rather than insetting the rows
				ScrollBarThickness = px(3),
				ScrollBarImageColor3 = function()
					return state.theme().subtext
				end,
				ScrollBarImageTransparency = fade.fade(spring(function()
					return if hovered() then 0 else 0.6
				end, 0.2)),
				VerticalScrollBarInset = Enum.ScrollBarInset.None,

				MouseEnter = function()
					hovered(true)
				end,
				MouseLeave = function()
					hovered(false)
				end,

				changed("CanvasPosition", function(position: Vector2)
					canvas_y(position.Y)
				end),
				action(function(instance: ScrollingFrame)
					list = instance
					cleanup(instance:GetPropertyChangedSignal("AbsoluteSize"):Connect(measure))
					cleanup(function()
						list = nil
					end)
				end),

				padding(px(3)),

				create "UIListLayout" {
					HorizontalFlex = Enum.UIFlexAlignment.Fill,
					SortOrder = Enum.SortOrder.LayoutOrder,

					changed("AbsoluteContentSize", function(size: Vector2)
						content_height(size.Y)
					end),
				},

				-- keep the selected row in view when moving through the list
				action(function(instance: ScrollingFrame)
					effect(function()
						-- still scroll to the selected row when the suggestions change
						names()

						local height = row_height()
						if height == 0 then
							return
						end

						-- AbsoluteWindowSize lags behind and is 0 when the list first appears,
						-- which would scroll the first row out of view
						local top = (props.selected_suggestion() - 1) * height
						local window = visible_height()
						local y = instance.CanvasPosition.Y

						if top < y then
							y = top
						elseif top + height > y + window then
							y = top + height - window
						end

						instance.CanvasPosition = Vector2.new(0, y)
					end)
				end),

				indexes(function()
					return props.analysis().suggestions
				end, function(value: () -> types.AnalysisSuggestion, i)
					return suggestion_row(value, i, props, widths)
				end),
			}
		end),

		show(has_chips, function()
			local content_height = source(0)

			-- a new set of suggestions starts back at the first chip
			local names = derive(function()
				local out = {}
				for i, suggestion in props.analysis().suggestions do
					out[i] = suggestion.name
				end
				return table.concat(out, "\0")
			end)

			return create "ScrollingFrame" {
				AutomaticCanvasSize = Enum.AutomaticSize.X,
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				CanvasSize = UDim2.new(),
				ScrollingDirection = Enum.ScrollingDirection.X,
				ScrollBarThickness = 0,
				LayoutOrder = 4,
				Size = function()
					return UDim2.new(1, 0, 0, content_height() + px.convert(8))
				end,

				padding(px(4)),

				create "UIListLayout" {
					FillDirection = Enum.FillDirection.Horizontal,
					SortOrder = Enum.SortOrder.LayoutOrder,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					-- the tap areas' padding makes up the rest of the gap between chips
					Padding = px(UDim.new(0, 2)),

					changed("AbsoluteContentSize", function(size: Vector2)
						content_height(size.Y)
					end),
				},

				action(function(instance: ScrollingFrame)
					effect(function()
						names()
						instance.CanvasPosition = Vector2.zero
					end)
				end),

				indexes(function()
					return props.analysis().suggestions
				end, function(value: () -> types.AnalysisSuggestion, i)
					return suggestion_chip(value, i, props, previewed)
				end),

				-- matches past the limit, which typing more narrows down to
				show(function()
					return (props.analysis().hidden_suggestions or 0) > 0
				end, function()
					return text {
						auto = "XY",
						-- after every chip
						order = 2 ^ 31 - 1,
						text = function()
							return locale.tr("more", { count = props.analysis().hidden_suggestions or 0 })
						end,
						text_size = px(state.subtext_size),
						text_style = "subtext",

						padding { x = px(8) },
					}
				end),
			}
		end),

		show(chip_description, function()
			local width = source(0)

			return fitted(7, chip_description_height, chip_description_fits, function(frame)
				chip_description_frame = frame
			end, {
				padding { x = px(8), top = px(1), bottom = px(6) },

				container {
					auto = "Y",
					size = UDim2.fromScale(1, 0),

					flex():column():gap(8),
					changed("AbsoluteSize", function(size: Vector2)
						width(size.X)
					end),

					text {
						auto = "XY",
						order = 1,
						text = function()
							local suggestion = chip_description()
							return suggestion and suggestion.name or ""
						end,
						wrapped = true,
						weight = Enum.FontWeight.Bold,
						text_size = px(state.subtext_size),
						xalignment = Enum.TextXAlignment.Left,

						-- a long name wraps rather than leaving no room for the description
						create "UISizeConstraint" {
							MaxSize = function()
								return Vector2.new(if width() > 0 then width() / 2 else math.huge, math.huge)
							end,
						},
					},

					-- apart from the name, since roblox translates whole labels
					text {
						auto = "Y",
						order = 2,
						text = function()
							local suggestion = chip_description()
							return if suggestion then suggestion_description(suggestion) else ""
						end,
						localize = function()
							local suggestion = chip_description()
							return suggestion ~= nil and localize_suggestion(suggestion)
						end,
						wrapped = true,
						text_size = px(state.subtext_size),
						text_style = "subtext",
						xalignment = Enum.TextXAlignment.Left,

						create "UIFlexItem" {
							FlexMode = Enum.UIFlexMode.Fill,
						},
					},
				},
			})
		end),

		divider {
			order = 5,
			visible = has_list,
		},

		-- hints for keyboards and gamepads. touch has nothing to learn beyond
		-- tapping, so it keeps the room
		show(has_list, function()
			return container {
				auto = "XY",
				order = 6,

				padding { x = px(8), y = px(4) },
				flex():column():vertical("center"):between("horizontal"),

				-- the buttons are drawn as the controller's icons, which RichText can't
				-- hold, so gamepads lay their hints out as a row instead
				show(function()
					return input() == Enum.PreferredInput.Gamepad
				end, function()
					return container {
						auto = "XY",
						order = 1,

						flex():column():vertical("center"):gap(12),

						button_hint({ Enum.KeyCode.ButtonA }, "hint_complete", 1),
						button_hint({ Enum.KeyCode.DPadUp, Enum.KeyCode.DPadDown }, "hint_select", 2),
						button_hint({ Enum.KeyCode.ButtonX }, "hint_edit", 3),
						button_hint({ Enum.KeyCode.ButtonY }, "hint_run", 4),
						button_hint({ Enum.KeyCode.ButtonB }, "hint_close", 5),
					}
				end, function()
					return text {
						auto = "XY",
						order = 1,
						text = function()
							local function hint(key: string, label: string)
								return `<b>{rich.color(key, state.theme().text)}</b> {rich.escape(locale.tr(label))}`
							end
							local hints = {
								hint("Tab", "hint_complete"),
								hint("↑↓", "hint_select"),
								hint("Enter", "hint_run"),
							}
							return table.concat(hints, "    ")
						end,
						rich_text = true,
						text_size = px(state.subtext_size),
						text_style = "subtext",
						xalignment = Enum.TextXAlignment.Left,
					}
				end),

				-- matches past the limit can't be scrolled to, so typing more is the only way to reach them.
				-- only shown at the end of the list, where they would have been
				show(function()
					return (props.analysis().hidden_suggestions or 0) > 0
				end, function()
					return text {
						auto = "XY",
						order = 2,
						text = function()
							return locale.tr("more", { count = props.analysis().hidden_suggestions or 0 })
						end,
						text_size = px(state.subtext_size),
						text_style = "subtext",
						xalignment = Enum.TextXAlignment.Right,
						-- faded rather than removed, so the footer doesn't change width while scrolling
						transparency = spring(function()
							return if scrolled_to_bottom() then 0 else 1
						end, 0.1),

						padding { left = px(16) },
					}
				end),
			}
		end),

		unpack(props),
	}
end

return suggestions
