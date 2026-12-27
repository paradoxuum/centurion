--[[
	Publishes the packages to Wally from a staged copy, which adds the README
	and licence.

	Run from the repository root:
	lune run scripts/wally-publish [package...] [--dry-run]

	Publishes every package unless some are named, e.g. `centurion-ui` for a
	release of the UI alone. Versions that are already on Wally are skipped.
	--dry-run lists the files each package would contain.
]]

local fs = require("@lune/fs")
local staging = require("./staging")

staging.publish_staged({
	name = "wally",

	is_published = function(pkg, version)
		-- Wally rejects requests that don't say which version they're from.
		local metadata =
			staging.fetch(`https://api.wally.run/v1/package-metadata/paradoxuum/{pkg}`, { ["Wally-Version"] = "0.3.2" })
		for _, published in if metadata then metadata.versions else {} do
			if published.package.version == version then
				return true
			end
		end
		return false
	end,

	stage = function(root, dir)
		staging.copy_packages(root, dir, { "wally.toml", "default.project.json" })
		-- So rokit resolves wally.
		fs.copy(`{root}/rokit.toml`, `{dir}/rokit.toml`)
	end,

	publish = function(dir, pkg, _version, dry_run)
		staging.run("wally", if dry_run then { "package", "--list" } else { "publish" }, `{dir}/pkgs/{pkg}`)
	end,
})
