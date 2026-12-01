--!strict
local centurion = require("../../centurion")
local types = require("../types")

type Kind = "command" | "argument" | "string" | "invalid"

local function is_valid(executor: Player, raw: string, arg: centurion.Argument): boolean
	-- this runs while vide updates, which breaks if a transform yields
	local ok, result = pcall(centurion.check_arg, executor, arg, raw)
	return ok and result.success
end

local function classify(executor: Player, text: string): { { span: vector, kind: Kind } }
	local resolution = centurion.resolve_command(text)
	local tokens = resolution.tokens
	local cmds = centurion.registry.commands

	local highlights = {}
	local function add(token: centurion.Token, kind: Kind)
		table.insert(highlights, { span = token.span, kind = kind })
	end

	local cmd_name = resolution.name
	local cmd_index = resolution.name_end

	if not cmd_name then
		for _, token in tokens do
			add(token, "invalid")
		end
		return highlights
	end

	for i = 1, cmd_index do
		add(tokens[i], "command")
	end

	local cmd = cmds[cmd_name]
	local args: { centurion.Argument } = if cmd.arguments then { cmd.arguments() } :: { centurion.Argument } else {}

	local ranges, next_index = centurion.assign_args(args, #tokens - cmd_index)
	for i, arg in args do
		for j = ranges[i].first, ranges[i].last do
			local token = tokens[cmd_index + j]
			local raw = text:sub(token.span.x, token.span.y)

			if not is_valid(executor, raw, arg) then
				add(token, "invalid")
			elseif raw:match("^[\"']") then
				add(token, "string")
			else
				add(token, "argument")
			end
		end
	end

	-- input past the last argument is rejected, including by commands that
	-- take no arguments at all
	for j = cmd_index + next_index, #tokens do
		add(tokens[j], "invalid")
	end

	if resolution.unclosed_quote and #highlights > 0 then
		highlights[#highlights].kind = "invalid"
	end

	return highlights
end

-- splits the text into colored segments, covering everything but whitespace
local function highlight(executor: Player, text: string, theme: types.Theme): { types.TextSegment }
	local colors: { [Kind]: Color3 } = {
		command = theme.highlight,
		argument = theme.text,
		string = theme.success,
		invalid = theme.error,
	}

	local out: { types.TextSegment } = {}
	-- the tokens leave out the whitespace between them, but anything else
	-- still has to be drawn
	local function gap(first: number, last: number)
		if text:sub(first, last):find("%S") then
			table.insert(out, { first = first, last = last, color = theme.text })
		end
	end

	local pos = 1
	for _, item in classify(executor, text) do
		gap(pos, item.span.x - 1)
		table.insert(out, { first = item.span.x, last = item.span.y, color = colors[item.kind] })
		pos = item.span.y + 1
	end
	gap(pos, #text)

	return out
end

return highlight
