local container = require("./container")
local text = require("./text")
local types = require("../types")
local vide = require("../../vide")

local changed = vide.changed
local create = vide.create
local effect = vide.effect
local indexes = vide.indexes
local source = vide.source

type SegmentedText = {
	read text: () -> string,
	read segments: () -> { types.TextSegment },
	read zindex: number?,
}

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

	return container {
		size = UDim2.fromScale(1, 1),
		zindex = props.zindex,

		{ Interactable = false },
		changed("AbsoluteSize", size),

		indexes(props.segments, function(segment: () -> types.TextSegment)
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
