--!nonstrict
-- minimal stand-ins for the roblox services the core uses. requiring this
-- installs them into `services`, so require it before exercising anything that
-- reaches for Players, RunService or Teams.

local services = require("../../pkgs/centurion/src/services")

local function signal()
	local callbacks = {}

	return {
		Connect = function(_self, callback)
			table.insert(callbacks, callback)
			return {
				Disconnect = function()
					local index = table.find(callbacks, callback)
					if index then
						table.remove(callbacks, index)
					end
				end,
			}
		end,
		Fire = function(_self, ...)
			for _, callback in table.clone(callbacks) do
				callback(...)
			end
		end,
	}
end

local player_list = {}

local Players = {
	PlayerAdded = signal(),
	PlayerRemoving = signal(),
}

function Players:GetPlayers()
	return table.clone(player_list)
end

function Players:FindFirstChild(name)
	for _, player in player_list do
		if player.Name == name then
			return player
		end
	end
	return nil
end

function Players:GetPlayerByUserId(id)
	for _, player in player_list do
		if player.UserId == id then
			return player
		end
	end
	return nil
end

-- accounts the fake web lookups know about besides players in the game, as
-- { id, name, previous }
local accounts = {}
local lookups = 0

local function find_account(predicate)
	for _, player in player_list do
		if predicate({ id = player.UserId, name = player.Name, previous = {} }) then
			return player.UserId, player.Name
		end
	end
	for _, account in accounts do
		if predicate(account) then
			return account.id, account.name
		end
	end
	return nil
end

function Players:GetUserIdFromNameAsync(name)
	lookups += 1
	local lower = name:lower()
	local id = find_account(function(account)
		if account.name:lower() == lower then
			return true
		end
		for _, previous in account.previous do
			if previous:lower() == lower then
				return true
			end
		end
		return false
	end)
	if not id then
		error("HTTP 400 (Bad Request)")
	end
	return id
end

function Players:GetNameFromUserIdAsync(id)
	lookups += 1
	local _, name = find_account(function(account)
		return account.id == id
	end)
	if not name then
		error("HTTP 400 (Bad Request)")
	end
	return name
end

local RunService = {
	Heartbeat = signal(),
}

function RunService:IsRunning()
	return true
end

local is_server = true

function RunService:IsServer()
	return is_server
end

local team_list = {}

local Teams = {}

function Teams:GetChildren()
	return table.clone(team_list)
end

function Teams:GetTeams()
	local teams = {}
	for _, child in team_list do
		if child.ClassName == "Team" then
			table.insert(teams, child)
		end
	end
	return teams
end

function Teams:FindFirstChild(name)
	for _, team in team_list do
		if team.Name == name then
			return team
		end
	end
	return nil
end

services.Players = Players
services.RunService = RunService
services.Teams = Teams

local next_user_id = 1

-- adds a player to the game, firing PlayerAdded. the display name defaults to
-- the username, as it does on roblox
local function add_player(name: string, display_name: string?)
	local player = {
		Name = name,
		DisplayName = display_name or name,
		UserId = next_user_id,
		Parent = Players,
	}
	next_user_id += 1

	table.insert(player_list, player)
	Players.PlayerAdded:Fire(player)
	return player :: any
end

-- adds an account that isn't in the game, which can still be looked up
local function add_user(name: string, previous: { string }?): number
	local id = next_user_id
	next_user_id += 1
	table.insert(accounts, { id = id, name = name, previous = previous or {} })
	return id
end

-- how many web lookups have been made
local function lookup_count(): number
	return lookups
end

-- removes a player from the game, firing PlayerRemoving first like roblox does
local function remove_player(player)
	Players.PlayerRemoving:Fire(player)
	table.remove(player_list, table.find(player_list, player))
	player.Parent = nil
end

-- switches the fake RunService between server and client
local function set_server(server: boolean)
	is_server = server
end

-- `class_name` adds another kind of child to Teams, which isn't a team
local function add_team(name: string, class_name: string?)
	local team = {
		Name = name,
		ClassName = class_name or "Team",
	}
	table.insert(team_list, team)
	return team :: any
end

return {
	add_player = add_player,
	remove_player = remove_player,
	add_user = add_user,
	lookup_count = lookup_count,
	add_team = add_team,
	set_server = set_server,
}
