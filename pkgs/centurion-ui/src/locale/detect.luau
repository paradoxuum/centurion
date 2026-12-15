local LocalizationService = game:GetService("LocalizationService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

-- what a translator reports when it has nothing better to go by
local DEFAULT_LOCALE = "en-us"

-- calls `callback` with the player's locale, and again whenever it changes
local function detect(callback: (locale: string) -> ())
	-- studio's player emulator only changes the locale of roblox's own interface,
	-- and not the player's
	if RunService:IsStudio() then
		callback(LocalizationService.RobloxLocaleId)
		LocalizationService:GetPropertyChangedSignal("RobloxLocaleId"):Connect(function()
			callback(LocalizationService.RobloxLocaleId)
		end)
		return
	end

	local player = Players.LocalPlayer

	-- the language of the player's account, which is known straight away
	callback(player.LocaleId)

	-- players can also pick a language for just this experience, which only the
	-- translator knows about. getting it yields, and fails in unpublished places
	task.spawn(function()
		local ok, translator = pcall(function()
			return LocalizationService:GetTranslatorForPlayerAsync(player)
		end)
		if not ok then
			return
		end

		-- the default could also mean that the experience isn't localized, which
		-- says nothing about the player, so it doesn't replace their account's
		if translator.LocaleId ~= DEFAULT_LOCALE then
			callback(translator.LocaleId)
		end
		translator:GetPropertyChangedSignal("LocaleId"):Connect(function()
			callback(translator.LocaleId)
		end)
	end)
end

return detect
