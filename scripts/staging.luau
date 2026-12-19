--[[
	Shared by the publish scripts: parses their arguments, checks the manifests
	agree on versions and publishes from a temporary copy of the packages.
]]

local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")

export type PublishOptions = {
	name: string,
	stage: (root: string, dir: string) -> (),
	publish: (dir: string, packages: { string }, dry_run: boolean) -> (),
}

-- centurion first: centurion-ui depends on the version it publishes.
local PACKAGES = { "centurion", "centurion-ui" }

local function parse_args(args: { string }): ({ string }, boolean)
	local named = {}
	local dry_run = false
	for _, arg in args do
		if arg == "--dry-run" then
			dry_run = true
		elseif table.find(PACKAGES, arg) then
			named[arg] = true
		else
			error(`Unknown argument "{arg}". Expected --dry-run or a package: {table.concat(PACKAGES, ", ")}`, 0)
		end
	end

	if next(named) == nil then
		return PACKAGES, dry_run
	end

	-- Keeps the order of PACKAGES, whatever order they were named in.
	local packages = {}
	for _, pkg in PACKAGES do
		if named[pkg] then
			table.insert(packages, pkg)
		end
	end
	return packages, dry_run
end

local function read_manifest(root: string, pkg: string, file: string): any
	local format: "json" | "toml" = if string.match(file, "%.json$") then "json" else "toml"
	return serde.decode(format, fs.readFile(`{root}/pkgs/{pkg}/{file}`))
end

-- A published version can't be replaced, so this catches a bump that missed a
-- manifest. package.json is the reference, as releases bump it first.
local function check_versions(root: string, packages: { string })
	local problems = {}

	local function expect(label: string, actual: unknown, expected: string)
		if actual ~= expected then
			table.insert(problems, `  {label} is {actual}, expected {expected}`)
		end
	end

	for _, pkg in packages do
		local version = read_manifest(root, pkg, "package.json").version
		local wally = read_manifest(root, pkg, "wally.toml")
		expect(`pkgs/{pkg}/wally.toml version`, wally.package.version, version)
		expect(`pkgs/{pkg}/pesde.toml version`, read_manifest(root, pkg, "pesde.toml").version, version)

		-- pesde and npm fill this in from the workspace.
		if pkg == "centurion-ui" then
			local centurion = read_manifest(root, "centurion", "package.json").version
			expect(
				`pkgs/{pkg}/wally.toml centurion dependency`,
				wally.dependencies.centurion,
				`paradoxuum/centurion@{centurion}`
			)
		end
	end

	if #problems > 0 then
		error(`Versions don't match package.json:\n{table.concat(problems, "\n")}`, 0)
	end
end

local function run(program: string, args: { string }, cwd: string)
	local result = process.exec(program, args, { cwd = cwd, stdio = "inherit" })
	if not result.ok then
		error(`{program} {table.concat(args, " ")} exited with code {result.code}`, 0)
	end
end

-- Copies each package's src and the given files, with the repository's README
-- and licence, which the packages don't have copies of.
local function copy_packages(root: string, dir: string, files: { string })
	fs.writeDir(`{dir}/pkgs`)
	for _, pkg in PACKAGES do
		local from = `{root}/pkgs/{pkg}`
		local to = `{dir}/pkgs/{pkg}`
		fs.writeDir(to)
		fs.copy(`{from}/src`, `{to}/src`)
		for _, file in files do
			fs.copy(`{from}/{file}`, `{to}/{file}`)
		end
		fs.copy(`{root}/README.md`, `{to}/README.md`)
		fs.copy(`{root}/LICENSE.md`, `{to}/LICENSE.md`)
	end
	fs.removeDir(`{dir}/pkgs/centurion-ui/src/stories`)
end

local function publish_staged(options: PublishOptions)
	local root = string.gsub(process.cwd, "[/\\]$", "")
	if not fs.isFile(`{root}/pesde.toml`) or not fs.isDir(`{root}/pkgs/centurion-ui`) then
		print(`Run this from the repository root: lune run scripts/{options.name}-publish`)
		process.exit(1)
	end

	local parsed, packages, dry_run = pcall(parse_args, process.args)
	if not parsed then
		print(packages)
		process.exit(1)
	end

	local matching, mismatch = pcall(check_versions, root, packages)
	if not matching then
		print(mismatch)
		process.exit(1)
	end

	local tmp = string.gsub(process.env.TMPDIR or process.env.TEMP or "/tmp", "[/\\]$", "")
	local dir = `{tmp}/centurion-{options.name}-{os.time()}`

	local ok, err = pcall(function()
		options.stage(root, dir)
		options.publish(dir, packages, dry_run)
	end)

	if fs.isDir(dir) then
		fs.removeDir(dir)
	end

	if not ok then
		print(err)
		process.exit(1)
	end
end

return {
	run = run,
	copy_packages = copy_packages,
	publish_staged = publish_staged,
}
