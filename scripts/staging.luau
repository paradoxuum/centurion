--[[
	Shared by the publish scripts: parses their arguments, checks the manifests
	agree on versions, skips versions the registry already has and publishes the
	rest, from a temporary copy of the packages if the registry needs one.
]]

local fs = require("@lune/fs")
local net = require("@lune/net")
local process = require("@lune/process")
local serde = require("@lune/serde")

export type PublishOptions = {
	name: string,
	is_published: (pkg: string, version: string) -> boolean,
	-- Fills `dir` with what to publish. Without it, packages are published from
	-- the repository.
	stage: ((root: string, dir: string) -> ())?,
	publish: (dir: string, pkg: string, version: string, dry_run: boolean) -> (),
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

-- The JSON a registry responds with, or nil if it has nothing at the url. A
-- registry that can't be reached is treated the same, as it rejects versions
-- that already exist anyway.
local function fetch(url: string, headers: { [string]: string }?): any
	local ok, response = pcall(net.request, { url = url, headers = headers })
	if not ok or not response.ok then
		return nil
	end
	return serde.decode("json", response.body)
end

-- Lets the release workflow tag what was published. `released` is every package
-- published so far, since a later value for an output replaces the last one.
local function write_output(released: { string })
	local path = process.env.GITHUB_OUTPUT
	if path == nil then
		return
	end
	local existing = if fs.isFile(path) then fs.readFile(path) else ""
	fs.writeFile(path, `{existing}released={table.concat(released, " ")}\n`)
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

	local pending: { { pkg: string, version: string } } = {}
	for _, pkg in packages do
		local version = read_manifest(root, pkg, "package.json").version
		if not options.is_published(pkg, version) then
			table.insert(pending, { pkg = pkg, version = version })
		elseif dry_run then
			print(`{pkg} {version} is already on {options.name}, so it would be skipped`)
			table.insert(pending, { pkg = pkg, version = version })
		else
			print(`Skipping {pkg} {version}, which is already on {options.name}`)
		end
	end
	if #pending == 0 then
		return
	end

	local tmp = string.gsub(process.env.TMPDIR or process.env.TEMP or "/tmp", "[/\\]$", "")
	local staged = `{tmp}/centurion-{options.name}-{os.time()}`

	local ok, err = pcall(function()
		if options.stage then
			options.stage(root, staged)
		end

		local released = {}
		for _, item in pending do
			print(`{if dry_run then "Checking" else "Publishing"} {item.pkg} {item.version}`)
			options.publish(if options.stage then staged else root, item.pkg, item.version, dry_run)
			if not dry_run then
				table.insert(released, `{item.pkg}-v{item.version}`)
				write_output(released)
			end
		end
	end)

	if fs.isDir(staged) then
		fs.removeDir(staged)
	end

	if not ok then
		print(err)
		process.exit(1)
	end
end

return {
	run = run,
	fetch = fetch,
	copy_packages = copy_packages,
	publish_staged = publish_staged,
}
