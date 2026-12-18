local Players = game:GetService("Players")

local app = require("@self/app")
local centurion = require("./centurion")
local locale = require("@self/locale")
local px = require("@self/px")
local state = require("@self/state")
local theme = require("@self/theme")
local types = require("@self/types")
local vide = require("./vide")

local mounted = false

local function mount(keys: { Enum.KeyCode }?)
	if mounted then
		return
	end
	mounted = true

	if keys then
		state.activation_keys(keys)
	end

	locale.detect()

	vide.mount(function()
		px.mount()
		return vide.create "ScreenGui" {
			Name = "Centurion",
			ResetOnSpawn = false,
			ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
			DisplayOrder = state.display_order,

			app(),
		}
	end, Players.LocalPlayer:WaitForChild("PlayerGui"))
end

local function set_opt<T>(source: () -> T, value: T?)
	if value == nil then
		return
	end
	source(value)
end

local function configure(options: types.OptionsPartial)
	set_opt(state.hide_on_lost_focus, options.hide_on_lost_focus)
	set_opt(state.activation_keys, options.activation_keys)
	set_opt(state.theme, options.theme)
	set_opt(state.font, options.font)
	set_opt(state.transparency, options.transparency)

	set_opt(state.text_size, options.text_size)
	set_opt(state.subtext_size, options.subtext_size)

	set_opt(state.anchor, options.anchor)
	set_opt(state.position, options.position)
	set_opt(state.width, options.width)
	set_opt(state.display_order, options.display_order)

	set_opt(state.visible_suggestions, options.visible_suggestions)
	set_opt(state.max_suggestions, options.max_suggestions)
	set_opt(state.format_date, options.format_date)

	set_opt(state.header_title, options.header_title)
	set_opt(state.header_icon, options.header_icon)
	set_opt(state.clear_button, options.clear_button)

	set_opt(state.auto_localize, options.auto_localize)
	set_opt(state.translate_description, options.translate_description)
	set_opt(locale.override, options.locale)
	if options.translations then
		locale.set_translations(options.translations)
	end
end

local function clear()
	state.logs({})
end

local function open()
	state.opened(true)
	state.focused(true)
end

local function close()
	state.opened(false)
	state.focused(false)
end

local function toggle()
	if state.opened() then
		close()
	else
		open()
	end
end

local function is_open(): boolean
	return state.opened()
end

local function register_commands(options: { exclude: { string }?, prefix: string? }?)
	options = options or {}

	local cmd = function<T...>(name: string, description: string, cmd_data: centurion.Command<T...>)
		if options.exclude and table.find(options.exclude, name) then
			return
		end

		local cmd_name = name
		if options.prefix then
			cmd_name = options.prefix .. " " .. cmd_name
		end

		-- the language can change after registering, such as once it's detected
		vide.root(function()
			vide.effect(function()
				(cmd_data :: any).description = locale.tr(description)
			end)
		end)
		state.built_in[cmd_data :: any] = true
		centurion.register_command(cmd_name, cmd_data)
	end

	cmd("clear", "clear_description", {
		callback = function()
			clear()
			return ""
		end,
	})

	local theme_names: { types.Theme } = {}
	for name in pairs(theme.themes) do
		table.insert(theme_names, name)
	end

	local centurion_theme = centurion.register_type("centurion-theme", centurion.create_enum(theme_names))
	cmd("theme", "theme_description", {
		arguments = function()
			return centurion_theme("theme", locale.tr("theme_argument"))
		end,
		callback = function(ctx, theme_name)
			local data = theme.themes[theme_name]
			if not data then
				ctx.error(locale.tr("theme_missing", { theme = theme_name }))
				return
			end

			state.theme(data)
			return locale.tr("theme_changed", { theme = theme_name })
		end,
	})
end

return {
	mount = mount,
	configure = configure,
	register_commands = register_commands,
	clear = clear,
	open = open,
	close = close,
	toggle = toggle,
	is_open = is_open,
	themes = theme.themes,
}
