local leventine = require("../../pkgs/centurion-ui/src/analyse/leventine")
local testkit = require("./testkit").test()

local TEST, CASE, CHECK = testkit.TEST, testkit.CASE, testkit.CHECK

TEST("has_match", function()
	CASE("matches a non-contiguous subsequence")
	CHECK(leventine.has_match("roles get", "rgt"))

	CASE("matches a contiguous substring")
	CHECK(leventine.has_match("teleport", "port"))

	CASE("matches an empty input")
	CHECK(leventine.has_match("kick", ""))

	CASE("rejects characters out of order")
	CHECK(not leventine.has_match("kick", "kci"))

	CASE("rejects a repeated character used once in the candidate")
	CHECK(not leventine.has_match("kick", "kkk"))

	CASE("rejects characters the candidate lacks")
	CHECK(not leventine.has_match("meow", "mrrp"))

	CASE("ignores case by default")
	CHECK(leventine.has_match("Teleport", "TP"))

	CASE("respects case when asked")
	CHECK(not leventine.has_match("Teleport", "tp", true))
end)

TEST("score", function()
	CASE("counts edits between short strings")
	CHECK(leventine.score("kitten", "sitting") == 3)

	CASE("counts edits when only one string is longer than 32 characters")
	CHECK(leventine.score("give", "give_all_players_the_starter_sword_x") == 32)

	CASE("counts edits when both strings are longer than 32 characters")
	local long = string.rep("abcdefgh", 9)
	CHECK(leventine.score(long, long) == 0)
	CHECK(leventine.score(long, "x" .. long:sub(1, 39) .. "y" .. long:sub(41)) == 2)

	CASE("finishes when a single character is scored against a long string")
	CHECK(leventine.score("x", string.rep("a", 33)) == 33)
end)

return nil
