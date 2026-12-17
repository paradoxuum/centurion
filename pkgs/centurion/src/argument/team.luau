local argument = require("./.")
local messages = require("../messages")
local result = require("../result")
local services = require("../services")
local types = require("../types")

local team = argument.register_type("team", {
	-- names ignore case like players' do, but an exact match wins, so two teams
	-- whose names differ only in case can both be chosen
	transform = function(value: string, _executor: Player): types.Result<Team>
		local lower = value:lower()
		local found: Team? = nil
		for _, team_obj in services.Teams:GetTeams() do
			if team_obj.Name == value then
				return result.success(team_obj)
			end
			if found == nil and team_obj.Name:lower() == lower then
				found = team_obj
			end
		end

		if found == nil then
			return messages.err("team_not_found", { text = value })
		end
		return result.success(found)
	end,
	suggestions = function(_value: string, _executor: Player): { string }
		local suggestions: { string } = {}
		for _, team_obj in services.Teams:GetTeams() do
			table.insert(suggestions, team_obj.Name)
		end
		return suggestions
	end,
})

return team
