--[[
	Publishes the packages to Wally from a staged copy, which adds the README
	and licence.

	Run from the repository root:
	lune run scripts/wally-publish [package...] [--dry-run]

	Publishes every package unless some are named, e.g. `centurion-ui` for a
	release of the UI alone. Wally rejects versions that already exist.
	--dry-run lists the files each package would contain.
]]

local fs = require("@lune/fs")
local staging = require("./staging")

staging.publish_staged({
	name = "wally",

	stage = function(root, dir)
		staging.copy_packages(root, dir, { "wally.toml", "default.project.json" })
		-- So rokit resolves wally.
		fs.copy(`{root}/rokit.toml`, `{dir}/rokit.toml`)
	end,

	publish = function(dir, packages, dry_run)
		for _, pkg in packages do
			print(`{if dry_run then "Listing" else "Publishing"} {pkg}`)
			staging.run("wally", if dry_run then { "package", "--list" } else { "publish" }, `{dir}/pkgs/{pkg}`)
		end
	end,
})
