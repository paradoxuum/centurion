local container = require("./container")
local text = require("./text")
local types = require("../types")
local vide = require("../../vide")

local changed = vide.changed
local cleanup = vide.cleanup
local create = vide.create
local effect = vide.effect
local indexes = vide.indexes
local source = vide.source
local untrack = vide.untrack

type SegmentedText = {
	read text: () -> string,
	read segments: () -> { types.TextSegment },
	read zindex: number?,
	-- receives the segment colors as a gradient across the text, or nil while
	-- there are none, to tint the text drawn under this to match
	read bind_tint: ((tint: () -> ColorSequence?) -> ())?,
}

-- a ColorSequence holds at most 20 keypoints, and each change of color takes two
local max_color_changes = 9

-- draws single line text in several colors, lined up exactly with a plain label
-- of the same text, like a textbox under it.
--
-- rich text can't do this: once a string has more than one styled run, Roblox
-- drops the kerning of pairs like `"A`, which moves everything after them. so
-- each segment is drawn as a plain label of all the text up to its end, which
-- lays out its glyphs the same as the whole text does, and made transparent
-- up to where the segment starts. a gradient does that rather than clipping,
-- which would also cut off glyphs reaching above or below the line
return function(props: SegmentedText)
	-- the segments are sized from this in offsets, since text nested in frames
	-- sized by scale makes a parent sized to fit its contents keep growing
	local size = source(Vector2.zero)

	local function fill(): UDim2
		return UDim2.fromOffset(size().X, size().Y)
	end

	-- where each segment shows from, by its index. bumped when one is added or
	-- removed, since the table itself isn't tracked
	local lefts: { [number]: () -> number } = {}
	local lefts_changed = source(0)

	-- text under the segments still shows at their antialiased edges, so it's
	-- tinted with the same colors to keep those edges from going lighter
	local function tint(): ColorSequence?
		lefts_changed()
		local segments = props.segments()
		local width = size().X
		if #segments == 0 or width <= 0 then
			return nil
		end

		local color = segments[1].color
		local keypoints = { ColorSequenceKeypoint.new(0, color) }
		local changes = 0
		for i = 2, #segments do
			local segment = segments[i]
			local left = lefts[i]
			if segment.color == color or left == nil then
				continue
			end
			-- past the limit, the rest keeps the last color
			if changes == max_color_changes then
				break
			end

			-- switches at the same edge the segment is shown from
			local edge = left() / width
			local shown = edge + 0.1 / width
			if edge <= keypoints[#keypoints].Time or shown >= 1 then
				continue
			end
			table.insert(keypoints, ColorSequenceKeypoint.new(edge, color))
			table.insert(keypoints, ColorSequenceKeypoint.new(shown, segment.color))
			color = segment.color
			changes += 1
		end
		table.insert(keypoints, ColorSequenceKeypoint.new(1, color))

		return ColorSequence.new(keypoints)
	end

	if props.bind_tint then
		props.bind_tint(tint)
	end

	return container {
		size = UDim2.fromScale(1, 1),
		zindex = props.zindex,

		{ Interactable = false },
		changed("AbsoluteSize", size),

		indexes(props.segments, function(segment: () -> types.TextSegment, i: number)
			-- where the segment starts, measured from the text before it
			local start = source(0)

			-- how far left of that the segment shows from. whitespace before the
			-- segment has room to spare, which keeps rounding in the measurement
			-- from hiding the edge of the first glyph
			local function pad(): number
				local first = segment().first
				return if first > 1 and props.text():sub(first - 1, first - 1):match("%s") then 2 else 0
			end

			local function left(): number
				return start() - pad()
			end

			lefts[i] = left
			lefts_changed(untrack(lefts_changed) + 1)
			cleanup(function()
				if lefts[i] == left then
					lefts[i] = nil
					lefts_changed(untrack(lefts_changed) + 1)
				end
			end)

			local measurer: TextLabel

			-- TextBounds can be read straight after setting the text, but only once
			-- the label is in the game, and it reports the change a frame late. so
			-- this measures when the text changes and when the label is added,
			-- which places a new or moved segment before it's drawn
			local function measure()
				measurer.Text = props.text():sub(1, segment().first - 1)
				start(measurer.TextBounds.X)
			end

			measurer = text {
				size = fill,
				text = "",
				transparency = 1,

				{ AncestryChanged = measure },
				-- the text size changing or the font loading also moves it
				changed("TextBounds", function(bounds: Vector2)
					start(bounds.X)
				end),
			}
			effect(measure)

			return {
				measurer,

				text {
					size = fill,
					text = function()
						return props.text():sub(1, segment().last)
					end,
					color = function()
						return segment().color
					end,
					xalignment = Enum.TextXAlignment.Left,

					create "UIGradient" {
						Transparency = function()
							local width = size().X
							if width <= 0 or left() <= 0 then
								return NumberSequence.new(0)
							end
							-- hidden up to the edge, then shown from a tenth of a pixel after it
							local edge = left() / width
							local shown = edge + 0.1 / width
							if shown >= 1 then
								return NumberSequence.new(1)
							end
							return NumberSequence.new({
								NumberSequenceKeypoint.new(0, 1),
								NumberSequenceKeypoint.new(edge, 1),
								NumberSequenceKeypoint.new(shown, 0),
								NumberSequenceKeypoint.new(1, 0),
							})
						end,
					},
				},
			}
		end),
	}
end
