--[[
	Publishes the workspace to pesde from a staged copy.

	centurion-ui requires its dependencies as siblings of src (`./centurion`,
	`../vide`), which is where Wally and npm put them. pesde links them into a
	roblox_packages folder inside the package instead, so the staged copy gets
	centurion.luau and vide.luau shims that forward there. They can't live in
	pkgs/centurion-ui: centurion.luau is the roblox-ts shim and vide/ is the
	submodule npm ships.

	Run from the repository root:
	lune run scripts/pesde-publish [package...] [--dry-run]

	Publishes every package unless some are named, e.g. `centurion-ui` for a
	release of the UI alone. Versions that are already on pesde are skipped.
]]

local fs = require("@lune/fs")
local staging = require("./staging")

local CENTURION_SHIM = [[
local centurion = require("./roblox_packages/centurion")

export type Argument = centurion.Argument
export type ArgumentRange = centurion.ArgumentRange
export type Command<T...> = centurion.Command<T...>
export type ErrorParams = centurion.ErrorParams
export type Response = centurion.Response
export type Result<T = unknown> = centurion.Result<T>
export type Suggestion = centurion.Suggestion
export type SuggestionData = centurion.SuggestionData
export type SuggestionList = centurion.SuggestionList
export type Token = centurion.Token

return centurion
]]

local VIDE_SHIM = [[
local vide = require("./roblox_packages/vide")

export type source<T> = vide.source<T>
export type Source<T> = vide.Source<T>
export type context<T> = vide.context<T>
export type Context<T> = vide.Context<T>

return vide
]]

staging.publish_staged({
	name = "pesde",

	is_published = function(pkg, version)
		-- pesde names can't have dashes.
		local name = string.gsub(pkg, "-", "_")
		local metadata = staging.fetch(`https://registry.pesde.daimond113.com/v1/packages/paradoxuum%2F{name}`)
		return metadata ~= nil and metadata.versions[version] ~= nil
	end,

	stage = function(root, dir)
		staging.copy_packages(root, dir, { "pesde.toml" })
		fs.copy(`{root}/pesde.toml`, `{dir}/pesde.toml`)
		-- So rokit resolves lune when pesde checks its version.
		fs.copy(`{root}/rokit.toml`, `{dir}/rokit.toml`)

		local ui = `{dir}/pkgs/centurion-ui`
		fs.writeFile(`{ui}/centurion.luau`, CENTURION_SHIM)
		fs.writeFile(`{ui}/vide.luau`, VIDE_SHIM)

		staging.run("pesde", { "install" }, dir)
	end,

	publish = function(dir, pkg, _version, dry_run)
		local args = { "publish", "-y" }
		if dry_run then
			table.insert(args, "--dry-run")
		end
		staging.run("pesde", args, `{dir}/pkgs/{pkg}`)
	end,
})
