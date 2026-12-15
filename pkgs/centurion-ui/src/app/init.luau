local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TextChatService = game:GetService("TextChatService")
local UserInputService = game:GetService("UserInputService")

local analyse = require("./analyse")
local background = require("./components/background")
local centurion = require("../centurion")
local container = require("./components/container")
local corner = require("./components/corner")
local divider = require("./components/divider")
local fade = require("./fade")
local flex = require("./components/flex")
local header = require("@self/header")
local highlight = require("./analyse/highlight")
local history = require("@self/history")
local locale = require("./locale")
local padding = require("./components/padding")
local preferred_input = require("./input")
local px = require("./px")
local segmented_text = require("./components/segmented_text")
local state = require("./state")
local stroke = require("./components/stroke")
local suggestions = require("@self/suggestions")
local text = require("./components/text")
local textbox = require("./components/textbox")
local theme = require("./theme")
local translate = require("./locale/translate")
local types = require("./types")
local vide = require("../vide")

local action = vide.action
local cleanup = vide.cleanup
local changed = vide.changed
local create = vide.create
local derive = vide.derive
local effect = vide.effect
local source = vide.source
local spring = vide.spring
local untrack = vide.untrack

local default_analysis = {
	result = {
		success = true,
		value = nil,
	},
	suggestions = {},
} :: types.AnalysisResult
local max_history_lines = 10
local max_logs = 100
local max_cmd_history = 100
local spinner_frames = { "|", "/", "-", "\\" }

local function app()
	local raw_text = source("")
	local cursor_pos = source(0)
	local analysis = source(default_analysis)

	-- same as analysis, but isn't reset when submitting (used for animations)
	local display_analysis = source(default_analysis)

	-- commands waiting on a response
	local executing = source(0)
	local executing_command = source("")
	local busy = source(false)
	local spinner_frame = source(1)

	local selected_suggestion = source(1)
	-- set once the textbox has mounted
	local open_keyboard: () -> () = function() end
	local over_interface = source(false)

	-- touch devices draw a focused textbox with the native text field, which
	-- ignores TextTransparency and sits at a different offset, so the
	-- highlighted and suggested text overlays can't line up with it
	local preferred = preferred_input()
	local touch = derive(function()
		return preferred() == Enum.PreferredInput.Touch
	end)
	-- consoles always count, since their on-screen keyboard covers the screen
	-- even when typing on a keyboard, which changes the preferred input
	local ten_foot = GuiService:IsTenFootInterface()
	local gamepad = derive(function()
		return ten_foot or preferred() == Enum.PreferredInput.Gamepad
	end)
	-- top edge of the on-screen keyboard, in the same space as the console, or
	-- nil when there isn't one taking up the screen
	local function read_keyboard_top(): number?
		if UserInputService.OnScreenKeyboardSize.Y <= 0 then
			return nil
		end
		-- the keyboard is placed on the whole screen, while the console is placed below the topbar
		return UserInputService.OnScreenKeyboardPosition.Y - GuiService:GetGuiInset().Y
	end
	local keyboard_top = source(read_keyboard_top())

	-- android pans the whole screen up while the focused textbox is under the
	-- keyboard, which moves the keyboard down relative to the console. following
	-- that grows the history back under the keyboard, which ends the pan and
	-- shrinks it again, over and over. so while the keyboard stays open, its top
	-- is only allowed to move up
	local function update_keyboard_top()
		local top, current = read_keyboard_top(), untrack(keyboard_top)
		keyboard_top(if top and current then math.min(top, current) else top)
	end
	cleanup(UserInputService:GetPropertyChangedSignal("OnScreenKeyboardPosition"):Connect(update_keyboard_top))
	cleanup(UserInputService:GetPropertyChangedSignal("OnScreenKeyboardSize"):Connect(update_keyboard_top))

	-- returning a command or pressing a suggestion chip closes the keyboard, and
	-- refocusing afterwards opens it again. in between, the history would grow
	-- into where the keyboard was and push the input down, so the reopened
	-- keyboard would cover it and the screen would pan to show it. so the
	-- keyboard's room is kept until it's back. this holds where its top was, or
	-- nil when nothing is held
	local held_keyboard_top = source(nil :: number?)
	-- the keyboard can still be showing when the hold starts, so it only ends
	-- once the keyboard has closed and opened again
	local held_keyboard_closed = false
	local hold_id = 0
	-- the keyboard can also have closed just before the hold starts, so where
	-- its top was while it was last open, and when it closed, are kept
	local last_keyboard_top: number? = nil
	local keyboard_closed_at = -math.huge
	local keyboard_was_open = false

	local function update_held_keyboard()
		local top = untrack(keyboard_top)
		if UserInputService.OnScreenKeyboardVisible and top then
			last_keyboard_top = top
			keyboard_was_open = true
		elseif keyboard_was_open then
			keyboard_was_open = false
			keyboard_closed_at = os.clock()
		end

		if untrack(held_keyboard_top) == nil then
			return
		end
		if not UserInputService.OnScreenKeyboardVisible then
			held_keyboard_closed = true
		elseif held_keyboard_closed and read_keyboard_top() then
			held_keyboard_top(nil)
		end
	end
	cleanup(UserInputService:GetPropertyChangedSignal("OnScreenKeyboardPosition"):Connect(update_held_keyboard))
	cleanup(UserInputService:GetPropertyChangedSignal("OnScreenKeyboardSize"):Connect(update_held_keyboard))

	local keyboard_visible = source(UserInputService.OnScreenKeyboardVisible)
	cleanup(UserInputService:GetPropertyChangedSignal("OnScreenKeyboardVisible"):Connect(function()
		keyboard_visible(UserInputService.OnScreenKeyboardVisible)
		-- a keyboard that opens again can be a different size, so start over
		keyboard_top(read_keyboard_top())
		update_held_keyboard()
	end))

	local function hold_keyboard_room()
		-- this also stops a hold that's already going from running out
		hold_id += 1
		if untrack(held_keyboard_top) ~= nil then
			return
		end

		local current = untrack(keyboard_top)
		local open = UserInputService.OnScreenKeyboardVisible and current ~= nil
		local top = if open then current elseif os.clock() - keyboard_closed_at < 0.5 then last_keyboard_top else nil
		if not top then
			return
		end
		held_keyboard_closed = not open
		held_keyboard_top(top)
	end

	-- the keyboard has been asked to open again, so stop holding its room if it
	-- doesn't come back. this waits from now rather than from the start of the
	-- hold, which can be long before
	local function release_keyboard_room()
		hold_id += 1
		local id = hold_id
		task.delay(1, function()
			if hold_id == id then
				held_keyboard_top(nil)
			end
		end)
	end

	-- nothing is waiting for the keyboard once the console closes
	effect(function()
		if not state.opened() then
			hold_id += 1
			held_keyboard_top(nil)
		end
	end)

	local next_cursor_pos = false
	local refocus_deadline = 0
	local cmd_history = {}
	-- 0 while not browsing the history, otherwise the entry being shown
	local cmd_history_index = 0
	-- what was being typed before browsing the history, restored when leaving it
	local cmd_draft = ""
	-- an activation key can be a character, which the textbox types if it's
	-- focused when the key is pressed, so ignore it being typed until then
	local ignore_typed_until = 0
	-- the console's outermost frame, to tell its textboxes apart from others
	local root: GuiObject? = nil

	-- shakes the input and flashes its outline when a command fails
	local shake, shake_settings = spring(function()
		return 0
	end, 0.12, 0.25)
	local failed = source(false)
	local failures = 0

	local function signal_failure()
		failures += 1
		local id = failures

		shake_settings({ impulse = 300 })
		failed(true)
		task.delay(0.4, function()
			if failures == id then
				failed(false)
			end
		end)
	end

	local function catch_hover()
		return action(function(instance: Frame)
			cleanup(instance.MouseEnter:Connect(function()
				over_interface(true)
			end))
			cleanup(instance.MouseLeave:Connect(function()
				over_interface(false)
			end))
		end)
	end

	local function log(command: string, response: centurion.Response)
		local logs = state.logs()
		table.insert(logs, 1, {
			command = command,
			response = response,
		})
		while #logs > max_logs do
			table.remove(logs)
		end
		state.logs(logs)

		if not response.success then
			signal_failure()
		end
	end

	-- logs the interface's own text rather than a command's response
	local function log_own(command: string, success: boolean, key: string, params: centurion.ErrorParams?)
		log(command, {
			success = success,
			message = translate.english(key, params),
			key = key,
			params = params,
			timestamp = os.time(),
		})
	end

	-- whether a space should follow the completed suggestion, so that the next
	-- token can be typed straight away
	local function needs_space(suggestion: types.AnalysisSuggestion): boolean
		if suggestion.kind == "command" then
			local cmd = centurion.registry.commands[suggestion.name]
			if cmd and cmd.arguments and select("#", cmd.arguments()) > 0 then
				return true
			end

			-- subcommands still have to be typed after it
			local prefix = suggestion.name .. " "
			for name in centurion.registry.commands do
				if name:sub(1, #prefix) == prefix then
					return true
				end
			end
			return false
		end

		local arg = analysis().argument
		-- the command can be unregistered since the analysis, e.g. when roles change
		local cmd = arg and centurion.registry.commands[analysis().command]
		if arg ~= nil and cmd and cmd.arguments then
			local args = { cmd.arguments() }
			if arg.index == #args or arg.kind == "list" then
				return false
			end
		end
		return true
	end

	local function autofill(value: string, suggestion: types.AnalysisSuggestion, update_cursor_pos: boolean)
		local token, with = suggestion.span, suggestion.replace
		local span_start = token.x - 1
		local before = string.sub(value, 1, span_start)
		local after = string.sub(value, token.y + 1, -1)
		-- input already typed after the suggestion can be followed by a space
		local space = if needs_space(suggestion) and not after:match("^%s") then " " else ""

		if update_cursor_pos then
			-- moving the cursor shows it on consoles even with the keyboard
			-- closed, and suggestions there are always for the end of the input
			if not gamepad() then
				task.defer(cursor_pos, span_start + #with + #space + 1)
			end
			selected_suggestion(1)
		end

		return before .. with .. space .. after
	end

	-- tapping a history entry or suggestion releases the textbox, but on touch
	-- devices FocusLost can fire after the button activates, which would undo
	-- an immediate refocus. so also recapture focus if it's lost shortly after
	local function refocus()
		refocus_deadline = os.clock() + 0.5
		state.focused(true)
	end

	local activation_keys = derive(function()
		local keys = {}
		for _, key in ipairs(state.activation_keys()) do
			keys[key] = true
		end
		return keys
	end)

	local function step_history(up: boolean)
		local index = math.clamp(cmd_history_index + (up and 1 or -1), 0, #cmd_history)
		if index == cmd_history_index then
			return
		end

		if cmd_history_index == 0 then
			cmd_draft = raw_text()
		end
		cmd_history_index = index

		local value = if index == 0 then cmd_draft else cmd_history[index]
		raw_text(value)
		-- moving the cursor shows it on consoles even with the keyboard closed,
		-- and they always treat it as being at the end anyway
		if not gamepad() then
			cursor_pos(#value + 1)
		end
	end

	local function handle_navigation(up: boolean)
		local suggested = analysis().suggestions

		-- once browsing the history, both directions stay in it until the entry is
		-- edited, rather than moving through the entry's own suggestions
		if
			cmd_history_index > 0
			or #suggested == 0
			or UserInputService:IsKeyDown(Enum.KeyCode.LeftShift)
			or (selected_suggestion() == 1 and up)
		then
			step_history(up)
			return
		end

		selected_suggestion(math.clamp(selected_suggestion() + (up and -1 or 1), 1, #suggested))
	end

	-- whether a textbox outside the console has focus, like the chat. the chat
	-- is in CoreGui, which GetFocusedTextBox doesn't return to game scripts, but
	-- its config says when it's focused instead. input being processed isn't
	-- used, since it's also set for keys bound with ContextActionService, like
	-- the arrow keys moving the character
	local function typing_elsewhere(): boolean
		local focused = UserInputService:GetFocusedTextBox()
		if focused ~= nil then
			return not (root ~= nil and focused:IsDescendantOf(root))
		end

		local chat_bar = TextChatService:FindFirstChildOfClass("ChatInputBarConfiguration")
		return chat_bar ~= nil and chat_bar.IsFocused
	end

	effect(function()
		if raw_text() == "" then
			return
		end
		display_analysis(analysis())
	end)

	-- the list can shrink while a later suggestion is selected
	effect(function()
		local count = #analysis().suggestions
		if untrack(selected_suggestion) > count then
			selected_suggestion(math.max(count, 1))
		end
	end)

	cleanup(UserInputService.InputBegan:Connect(function(input)
		if input.UserInputState ~= Enum.UserInputState.Begin then
			return
		end

		if
			state.hide_on_lost_focus()
			and not over_interface()
			and (
				input.UserInputType == Enum.UserInputType.MouseButton1
				or input.UserInputType == Enum.UserInputType.Touch
			)
		then
			state.opened(false)
			return
		end

		-- keys pressed while typing in another textbox are meant for it
		if typing_elsewhere() then
			return
		end

		-- only while typing, since the arrow keys also move the character, which
		-- the textbox stops. consoles browse unfocused with the gamepad binding
		if state.opened() and state.focused() then
			if input.KeyCode == Enum.KeyCode.Up then
				handle_navigation(true)
			elseif input.KeyCode == Enum.KeyCode.Down then
				handle_navigation(false)
			end
		end

		if not activation_keys()[input.KeyCode] then
			return
		end

		if UserInputService:GetStringForKeyCode(input.KeyCode) ~= "" then
			ignore_typed_until = os.clock() + 0.1
		end
		local opened = not state.opened()
		state.opened(opened)
		state.focused(opened)
	end))

	-- argument types without a check are transformed while analysing, which can
	-- yield, so each analysis runs in its own thread. one that finishes after a
	-- newer one has started is outdated, and is dropped
	local analysis_id = 0
	-- the text the current analysis is for
	local analysed_text = ""
	local function reanalyse(value: string, pos: number)
		analysis_id += 1
		local id = analysis_id
		task.spawn(function()
			local result = analyse(Players.LocalPlayer, value, pos, untrack(state.max_suggestions))
			if id == analysis_id then
				analysed_text = value
				analysis(result)
			end
		end)
	end

	local function reset_analysis()
		analysis_id += 1
		analysed_text = ""
		analysis(default_analysis)
	end

	-- the suggestions, only while they're for the current input. the analysis
	-- runs after a keystroke, and a slow one would otherwise complete a
	-- suggestion's span in text that has moved on since, e.g. "giv" to "give v"
	local function current_suggestions(): { types.AnalysisSuggestion }
		local current = analysis()
		if analysed_text ~= raw_text() then
			return {}
		end
		return current.suggestions
	end

	-- refresh suggestions for leftover input whenever the console opens, which
	-- can also happen through the public open/toggle functions
	effect(function()
		if not state.opened() then
			return
		end

		local input_text = untrack(raw_text)
		if #input_text > 0 then
			reanalyse(input_text, #input_text + 1)
		end
	end)

	effect(function()
		if executing() == 0 then
			busy(false)
			return
		end

		local thread = task.delay(0.1, busy, true)
		cleanup(function()
			task.cancel(thread)
		end)
	end)

	effect(function()
		if not busy() then
			return
		end

		cleanup(RunService.Heartbeat:Connect(function()
			spinner_frame(math.floor(os.clock() * 10) % #spinner_frames + 1)
		end))
	end)

	local analysing = false
	-- where the cursor last was in the textbox, and the text it was in
	local last_cursor: { pos: number, text: string }? = nil
	effect(function()
		raw_text()
		cursor_pos()
		-- the analysis holds the built-in commands' translated descriptions
		locale.track()

		if analysing then
			return
		end

		analysing = true
		task.defer(function()
			analysing = false

			-- the textbox reports -1 while unfocused. clicking a suggestion takes
			-- focus away, so keep analysing where the cursor was until the text
			-- changes, otherwise the list would switch to suggestions for the end
			-- of the input before the click lands. consoles always use the end,
			-- since their keyboard covers the screen whenever the textbox is
			-- focused. dismissing it can leave the textbox focused with the
			-- cursor wherever it was, which completing a suggestion doesn't move
			local value = raw_text()
			local pos = #value + 1
			if not gamepad() then
				local current = cursor_pos()
				if current ~= -1 then
					pos = current
					last_cursor = { pos = current, text = value }
				elseif last_cursor and last_cursor.text == value then
					pos = last_cursor.pos
				end
			end

			reanalyse(value, pos)
		end)
	end)

	local function submit(value: string)
		local trimmed = value:gsub("^%s*(.-)%s*$", "%1")

		-- resolve from the submitted text rather than the analysis, which only
		-- carries arguments when the cursor happens to sit on one
		local submitted = centurion.resolve_command(trimmed)
		raw_text("")
		reset_analysis()

		if #value:gsub("%s", "") == 0 then
			state.opened(false)
			return
		end

		-- on consoles the keyboard would cover the result, so leave it closed
		if not gamepad() then
			if touch() then
				hold_keyboard_room()
			end
			task.delay(0.1, function()
				state.focused(true)
				release_keyboard_room()
			end)
		end

		cmd_history_index = 0

		local history_index = table.find(cmd_history, trimmed)
		if history_index ~= nil then
			table.remove(cmd_history, history_index)
		end
		table.insert(cmd_history, 1, trimmed)
		while #cmd_history > max_cmd_history do
			table.remove(cmd_history)
		end

		-- the quote would run to the end of the input, so the command could run
		-- with arguments other than the ones that were meant
		if submitted.unclosed_quote then
			local tokens = submitted.tokens
			log_own(trimmed, false, "unclosed_quote", { position = tokens[#tokens].span.x })
			return
		end

		local cmd = submitted.name
		if not cmd then
			log_own(trimmed, false, "unknown_command")
			return
		end

		executing_command(cmd)
		executing(executing() + 1)

		-- pass the submitted text so that ctx.input keeps its original quoting
		local ok, result = pcall(centurion.execute_command, Players.LocalPlayer, cmd, submitted.args, trimmed)
		executing(executing() - 1)

		if not ok then
			warn(`Failed to execute '{trimmed}': {result}`)
			log_own(trimmed, false, "execute_failed")
			return
		end

		if result.response then
			if result.response.message ~= "" then
				log(trimmed, result.response)
			end
		else
			log_own(trimmed, true, "command_executed")
		end
	end

	-- enter on a keyboard plugged into a console only confirms the on-screen
	-- keyboard, which shows suggestions rather than running the command, so
	-- pressing it again once the textbox has let go runs it, like the gamepad
	-- binding does
	if ten_foot then
		cleanup(UserInputService.InputBegan:Connect(function(input)
			if
				state.opened()
				and (input.KeyCode == Enum.KeyCode.Return or input.KeyCode == Enum.KeyCode.KeypadEnter)
				and not activation_keys()[input.KeyCode]
				-- while it's focused, enter belongs to the textbox, and submitting
				-- here too would run the command twice if it ever reports enter
				and UserInputService:GetFocusedTextBox() == nil
				and not typing_elsewhere()
				-- submitting nothing closes the console, but this press can come
				-- after the command has already run and cleared the input, such
				-- as when confirming the keyboard ran it
				and raw_text():match("%S") ~= nil
			then
				submit(raw_text())
			end
		end))
	end

	-- consoles can only browse suggestions while their keyboard is closed, so
	-- bind the gamepad to them until the textbox is focused again. confirming
	-- the keyboard doesn't run the command, so this runs it, as enter does
	effect(function()
		-- dismissing the keyboard can leave the textbox focused, so only treat it
		-- as busy while the keyboard is actually showing
		if not state.opened() or not gamepad() or (state.focused() and keyboard_visible()) then
			return
		end

		ContextActionService:BindActionAtPriority(
			"centurion_gamepad",
			function(_, input_state, input)
				if input_state ~= Enum.UserInputState.Begin then
					return Enum.ContextActionResult.Sink
				end

				if input.KeyCode == Enum.KeyCode.DPadUp then
					handle_navigation(true)
				elseif input.KeyCode == Enum.KeyCode.DPadDown then
					handle_navigation(false)
				elseif input.KeyCode == Enum.KeyCode.ButtonA then
					local selected = current_suggestions()[selected_suggestion()]
					if selected then
						raw_text(autofill(raw_text(), selected, true))
					end
				elseif input.KeyCode == Enum.KeyCode.ButtonX then
					open_keyboard()
				elseif input.KeyCode == Enum.KeyCode.ButtonY then
					submit(raw_text())
				elseif input.KeyCode == Enum.KeyCode.ButtonB then
					state.opened(false)
				end

				return Enum.ContextActionResult.Sink
			end,
			false,
			Enum.ContextActionPriority.High.Value,
			Enum.KeyCode.DPadUp,
			Enum.KeyCode.DPadDown,
			Enum.KeyCode.ButtonA,
			Enum.KeyCode.ButtonX,
			Enum.KeyCode.ButtonY,
			Enum.KeyCode.ButtonB
		)

		cleanup(function()
			ContextActionService:UnbindAction("centurion_gamepad")
		end)
	end)

	-- 0 when closed, 1 when open. The console fades and slides with it, and
	-- stays visible until it has finished closing
	local reveal = spring(function()
		return if state.opened() then 1 else 0
	end, 0.15)

	-- the popover only shows when there's something to say about the input
	local has_popover = derive(function()
		local value = analysis()
		return not value.result.success or value.argument ~= nil or #value.suggestions > 0
	end)
	local pop = spring(function()
		return if has_popover() then 1 else 0
	end, 0.12)

	-- on short screens the history gives up room first, then the suggestions,
	-- so that neither runs off the bottom of the screen
	local bounds_bottom = source(math.huge)
	local console_top = source(0)
	-- height of the console without its history
	local console_fixed = source(0)
	local popover_height = source(0)
	local frames: { [string]: GuiObject } = {}

	local function measure()
		local console, history_frame, popover = frames.console, frames.history, frames.popover
		if console and history_frame then
			console_top(console.AbsolutePosition.Y)
			-- read together so both sizes are from the same layout pass
			console_fixed(console.AbsoluteSize.Y - history_frame.AbsoluteSize.Y)
		end
		if popover then
			popover_height(popover.AbsoluteSize.Y)
		end
	end

	local function measured(name: string)
		return action(function(instance: GuiObject)
			frames[name] = instance
			cleanup(instance:GetPropertyChangedSignal("AbsoluteSize"):Connect(measure))
			cleanup(instance:GetPropertyChangedSignal("AbsolutePosition"):Connect(measure))
		end)
	end

	-- room for the history and suggestions, between the input and the bottom of the screen
	local function free_space()
		local bottom = bounds_bottom()
		-- shrink out of the way of the on-screen keyboard while it's open. consoles
		-- are left alone, since their keyboard covers the whole screen anyway
		local top_of_keyboard = keyboard_top()
		if touch() and keyboard_visible() and top_of_keyboard then
			bottom = math.min(bottom, top_of_keyboard)
		end
		-- kept while the keyboard closes and reopens after returning a command
		local held = held_keyboard_top()
		if touch() and held then
			bottom = math.min(bottom, held)
		end
		return bottom - px.convert(8) - console_top() - console_fixed()
	end

	-- the bottom of whatever the console is drawn in, usually the ScreenGui
	local track_bounds = action(function(instance: GuiObject)
		local connection: RBXScriptConnection? = nil

		local function update_parent()
			if connection then
				connection:Disconnect()
				connection = nil
			end

			local parent = instance.Parent
			if parent and parent:IsA("GuiBase2d") then
				local function update()
					bounds_bottom(parent.AbsolutePosition.Y + parent.AbsoluteSize.Y)
				end
				connection = parent:GetPropertyChangedSignal("AbsoluteSize"):Connect(update)
				update()
			end
		end

		cleanup(instance:GetPropertyChangedSignal("Parent"):Connect(update_parent))
		cleanup(function()
			if connection then
				connection:Disconnect()
			end
		end)
		update_parent()
	end)

	-- created inside the console so that it fades with it
	local function input_field()
		-- room for the prompt left of the input, which grows with the text
		local function prompt_gutter(): number
			return 15 * state.text_scale()
		end

		-- the highlight's colors across the input, set once the overlay is created
		local tint: () -> ColorSequence? = function()
			return nil
		end

		return background {
			auto = "XY",
			size = UDim2.fromScale(1, 0),
			color = function()
				return state.theme().surface
			end,
			transparency = state.transparency,

			corner(px(4)),
			padding {
				y = px(5),
				left = px(function()
					return 10 + prompt_gutter() + shake()
				end),
				right = px(function()
					return 10 - shake()
				end),
			},
			stroke {
				color = spring(function()
					local current = state.theme()
					if failed() or not analysis().result.success then
						return current.error
					elseif busy() or state.focused() then
						return current.highlight
					end
					return theme.border(current)
				end, 0.15),
			},

			text {
				text = function()
					return if busy() then spinner_frames[spinner_frame()] else ">"
				end,
				text_style = function()
					return (busy() or analysis().result.success) and "highlight" or "error"
				end,
				weight = Enum.FontWeight.Bold,
				auto = "XY",

				{
					AnchorPoint = Vector2.new(0, 0.5),
					Position = px(function()
						return UDim2.new(0, -prompt_gutter(), 0.5, 0)
					end),
				},
			},

			-- the rest of the selected suggestion, shown after the input
			text {
				size = UDim2.fromScale(1, 1),
				text = function()
					local analysis_suggestions = current_suggestions()
					if touch() or #analysis_suggestions == 0 then
						return ""
					end

					local selected = analysis_suggestions[selected_suggestion()]
					if selected == nil then
						return ""
					end

					local value = raw_text()
					local function preview(suggestion: types.AnalysisSuggestion): string?
						local suggested = autofill(value, suggestion, false)
						-- matching ignores case, so "b" still completes to "Bomb"
						if suggested:sub(1, #value):lower() ~= value:lower() then
							return nil
						end
						-- keep what was typed so the rest lines up behind the input,
						-- since "b" and "B" aren't the same width
						return value .. suggested:sub(#value + 1)
					end

					local shown = preview(selected)
					if shown == nil then
						-- a suggestion with spaces is quoted, and the quote would go before
						-- what was typed, e.g. "Cir" completes to "\"Circular Saw\"". so
						-- preview it unquoted, and the quotes appear once it's accepted
						local replace = selected.replace
						local quote = replace:sub(1, 1)
						if (quote == '"' or quote == "'") and #replace >= 2 and replace:sub(-1) == quote then
							local unquoted = table.clone(selected)
							unquoted.replace = replace:sub(2, -2)
							shown = preview(unquoted)
						end
					end
					return shown or ""
				end,
				text_style = "subtext",
				transparency = 0.3,
				xalignment = Enum.TextXAlignment.Left,
				zindex = -1,
			},

			-- syntax highlighted copy of the input, drawn over the textbox
			segmented_text {
				text = raw_text,
				segments = function()
					return if touch() then {} else highlight(Players.LocalPlayer, raw_text(), state.theme())
				end,
				zindex = 2,
				bind_tint = function(value)
					tint = value
				end,
			},

			textbox {
				placeholder = function()
					return if busy()
						then locale.tr("running", { command = executing_command() })
						else locale.tr("placeholder")
				end,
				xalignment = Enum.TextXAlignment.Left,
				-- the highlighted overlay draws the text, but hiding it completely would also hide the cursor
				transparency = function()
					return if raw_text() == "" or touch() then 0 else 0.5
				end,
				-- white while tinted, since the gradient multiplies the text color
				color = function()
					return if tint() then Color3.new(1, 1, 1) else theme.text_color(state.theme(), "normal")
				end,

				text = raw_text,
				update_text = function(value)
					local typed = value
					local pos = next_cursor_pos or cursor_pos()
					local last_char = string.sub(value, pos - 1, pos - 1)

					local suggested = current_suggestions()
					local without_last = string.sub(value, 1, pos - 2) .. string.sub(value, pos)
					if os.clock() < ignore_typed_until and without_last == raw_text() then
						-- the character of the activation key that opened or closed the console
						ignore_typed_until = 0
						value = without_last
						if not gamepad() then
							task.defer(cursor_pos, pos - 1)
						end
					elseif last_char == "\t" then
						if suggested[1] then
							local selected = suggested[selected_suggestion()] or suggested[1]
							value = autofill(raw_text(), selected, true)
						else
							-- nothing to complete, so drop the tab rather than leaving it in the input
							value = without_last
							if not gamepad() then
								task.defer(cursor_pos, pos - 1)
							end
						end
					end

					if value ~= raw_text() then
						cmd_history_index = 0
					end
					if value ~= typed then
						-- the textbox still holds the tab. sources ignore being set to the
						-- value they already have, which removing the tab or completing an
						-- already complete suggestion can give, so set what the textbox
						-- holds first to make sure the change reaches it
						raw_text(typed)
					end
					raw_text(value)
				end,

				focused = state.focused,
				update_focused = function(focused, enter)
					if focused or enter then
						-- pressing enter right after selecting an entry shouldn't refocus
						-- straight away, since capturing focus while enter is still being
						-- handled leaves whitespace in the textbox
						refocus_deadline = 0
					elseif os.clock() < refocus_deadline then
						-- the tap that selected an entry released the textbox, so take it back
						refocus_deadline = 0
						task.defer(state.focused, true)
					end
					state.focused(focused)
				end,

				enter = submit,
				-- the console keyboard only writes its text back when confirmed, so
				-- confirming has to show suggestions instead of running the command
				submit_on_keyboard_return = false,
				bind_open_keyboard = function(open)
					open_keyboard = open
				end,

				{
					AutomaticSize = Enum.AutomaticSize.None,
					Size = UDim2.fromScale(1, 1),
					CursorPosition = cursor_pos,

					-- the text still shows through at the overlay's antialiased edges,
					-- which would leave a light outline around colored text unless it's
					-- tinted to match. this also colors the cursor and selection
					create "UIGradient" {
						Enabled = function()
							return tint() ~= nil
						end,
						Color = function()
							return tint() or ColorSequence.new(Color3.new(1, 1, 1))
						end,
					},

					changed("CursorPosition", function(new)
						if next_cursor_pos then
							next_cursor_pos = new
							return
						end

						next_cursor_pos = new
						task.defer(function()
							cursor_pos(next_cursor_pos)
							next_cursor_pos = false
						end)
					end),
				},
			},
		}
	end

	return fade.opacity(reveal, function()
		return container {
			auto = "Y",
			anchor = state.anchor,
			position = function()
				local offset = px.convert((reveal() - 1) * 8)
				return px.get(state.position) + UDim2.fromOffset(0, offset)
			end,
			size = function()
				local w = state.width()
				local viewport = px.viewport().X
				-- never wider than the screen, leaving a margin on either side
				local max_offset = viewport * (1 - w.Scale) - px.convert(16) * 2
				return UDim2.new(w.Scale, math.min(px.convert(w.Offset), max_offset), 0, 0)
			end,

			padding(px(8)),
			flex():row():gap(1),
			track_bounds,
			action(function(instance: GuiObject)
				root = instance
			end),

			{
				Visible = function()
					return state.opened() or reveal() > 0.01
				end,
			},

			-- the console itself: header, history and input
			background {
				auto = "Y",
				size = UDim2.fromScale(1, 0),
				order = 1,
				color = function()
					return state.theme().background
				end,
				transparency = state.transparency,

				corner(px(8)),
				stroke {
					color = function()
						return theme.border(state.theme())
					end,
				},
				flex():row():fill("horizontal"),
				catch_hover(),
				measured("console"),

				header {
					order = 1,
					on_clear = function()
						state.logs({})
						refocus()
					end,
					on_close = function()
						state.opened(false)
						state.focused(false)
					end,
				},
				divider { order = 2 },

				history {
					order = 3,
					max_lines = max_history_lines,
					-- the suggestions take priority, since they're what's being typed into
					max_height = function()
						return free_space() - (if has_popover() then popover_height() else 0)
					end,
					on_select = function(command)
						cmd_history_index = 0
						raw_text(command)
						refocus()
						-- after the textbox has recaptured focus, move the cursor to the end
						task.defer(cursor_pos, #command + 1)
					end,

					measured("history"),
				},

				container {
					auto = "Y",
					size = UDim2.fromScale(1, 0),
					order = 4,

					padding(px(5)),

					input_field(),
				},
			},

			-- completion popover, dropping down from the input
			fade.opacity(function()
				return reveal() * pop()
			end, function()
				return container {
					-- on touch the suggestions are a row of chips that spans the input
					auto = function()
						return if touch() then "Y" else "XY"
					end,
					size = function()
						return if touch() then UDim2.fromScale(1, 0) else UDim2.new()
					end,
					order = 2,

					padding {
						left = px(5),
						right = px(function()
							return if touch() then 5 else 0
						end),
						top = px(function()
							return 4 * pop()
						end),
					},

					{
						Visible = function()
							return pop() > 0.01
						end,
					},
					measured("popover"),

					suggestions {
						analysis = display_analysis,
						selected_suggestion = selected_suggestion,
						max_height = function()
							return free_space() - px.convert(4)
						end,
						on_select = function(suggestion: types.AnalysisSuggestion)
							-- the list can be fading out, or behind the input
							if table.find(current_suggestions(), suggestion) == nil then
								return
							end
							raw_text(autofill(raw_text(), suggestion, true))
							if not gamepad() then
								refocus()
							end
						end,
						-- the press releases the textbox, so the keyboard's room is kept
						-- until letting go has opened it again
						on_press = hold_keyboard_room,
						on_release = function()
							refocus()
							release_keyboard_room()
						end,

						catch_hover(),
					},
				}
			end),
		}
	end)
end

return app
