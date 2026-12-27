--[[
	Publishes the packages to npm. pnpm fills in the UI's centurion dependency
	from the workspace, so this needs `pnpm install` and the vide submodule.

	Run from the repository root:
	lune run scripts/npm-publish [package...] [--dry-run]

	Publishes every package unless some are named, e.g. `centurion-ui` for a
	release of the UI alone. Versions that are already on npm are skipped.
	Prereleases are tagged `next` and anything else `latest`, which is what npm
	installs by default.
]]

local fs = require("@lune/fs")
local staging = require("./staging")

staging.publish_staged({
	name = "npm",

	is_published = function(pkg, version)
		return staging.fetch(`https://registry.npmjs.org/@rbxts%2f{pkg}/{version}`) ~= nil
	end,

	publish = function(dir, pkg, version, dry_run)
		-- An empty submodule wouldn't fail to publish, but the UI would be broken.
		if pkg == "centurion-ui" and not fs.isFile(`{dir}/pkgs/centurion-ui/vide/src/init.luau`) then
			error("The vide submodule is missing. Run: git submodule update --init", 0)
		end

		local tag = if string.find(version, "-", 1, true) then "next" else "latest"
		local args = { "publish", "--no-git-checks", "--tag", tag }
		if dry_run then
			table.insert(args, "--dry-run")
		end
		staging.run("pnpm", args, `{dir}/pkgs/{pkg}`)
	end,
})
