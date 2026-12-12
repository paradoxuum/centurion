local UserInputService = game:GetService("UserInputService")

local vide = require("../vide")

local cleanup = vide.cleanup
local source = vide.source

-- name of a gamepad button for the connected controller, e.g. "A" on Xbox
-- and "Cross" on PlayStation
local function name(key: Enum.KeyCode): string
	local value = UserInputService:GetStringForKeyCode(key)
	if value == "" then
		value = key.Name
	end
	return (value:gsub("^Button", ""))
end

-- looks up the icon of a gamepad button for the connected controller, e.g.
-- a cross on PlayStation. Roblox doesn't say when a different controller
-- starts being used, so it's looked up again whenever one could have.
-- "" for controllers Roblox has no icons for
local function images(): (key: Enum.KeyCode) -> string
	local changes = source(0)
	local function changed()
		changes(changes() + 1)
	end

	cleanup(UserInputService.GamepadConnected:Connect(changed))
	cleanup(UserInputService.GamepadDisconnected:Connect(changed))
	cleanup(UserInputService.LastInputTypeChanged:Connect(changed))

	return function(key)
		changes()
		return UserInputService:GetImageForKeyCode(key)
	end
end

return {
	name = name,
	images = images,
}
