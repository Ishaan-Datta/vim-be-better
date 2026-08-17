local difficulty = {
    "easy",
    "medium",
    "hard",
}

local practiceGames = {
    "words",
    "ci{",
    "ci\"",
    "text-objects",
    "relative",
    "hjkl",
    "whackamole",
    "line-ends",
    "new-lines",
    "find-till",
    "search",
    "small-edits",
    "structural",
    "window-scrolls",
    "hybrid-motions",
}

local games = { "daily practice" }
for _, game in ipairs(practiceGames) do
    table.insert(games, game)
end
table.insert(games, "random")

return {
    difficulty = difficulty,
    games = games,
    practiceGames = practiceGames,
}
