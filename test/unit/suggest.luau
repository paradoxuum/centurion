local suggest = require("../../pkgs/centurion-ui/src/analyse/suggest")
local testkit = require("./testkit").test()

local TEST, CASE, CHECK = testkit.TEST, testkit.CASE, testkit.CHECK

type Item = { text: string, aliases: { string } }

local function keys(item: Item): { string }
	local list = { item.text }
	for _, alias in item.aliases do
		table.insert(list, alias)
	end
	return list
end

TEST("suggest", function()
	CASE("strings are matched by themselves")
	local matches, total = suggest("te", { "zzz", "test", "teleport" })
	CHECK(total == 3 and matches[1] == "test" and matches[2] == "teleport")

	CASE("empty input keeps the original order")
	matches = suggest("", { "b", "a" })
	CHECK(matches[1] == "b" and matches[2] == "a")

	CASE("a prefix match is ranked by the word being typed, not the whole text")
	matches = suggest("s", { "shutdown", "server mod", "shift start", "shift end" })
	CHECK(matches[1] == "shift end" and matches[2] == "shift start")
	CHECK(matches[3] == "server mod" and matches[4] == "shutdown")

	CASE("an exact match ranks above longer text that starts with it")
	matches = suggest("red", { "red team", "red" })
	CHECK(matches[1] == "red" and matches[2] == "red team")

	CASE("equal scores keep the candidates' order")
	matches = suggest("b", { "bc", "ba" })
	CHECK(matches[1] == "bc" and matches[2] == "ba")

	CASE("results are limited, but the total counts everything")
	matches, total = suggest("t", { "test", "tea", "toast" }, 2)
	CHECK(#matches == 2 and total == 3)

	local zed: Item = { text = "Zed", aliases = { "Kenji" } }
	local kestrel: Item = { text = "Kestrel", aliases = {} }
	local items = { kestrel, zed }

	CASE("a candidate is ranked by its best key")
	matches = suggest("kenj", items, nil, keys)
	CHECK(matches[1] == zed)

	CASE("candidates are returned as-is, not as their keys")
	matches = suggest("zed", items, nil, keys)
	CHECK(matches[1] == zed)
end)

return nil
