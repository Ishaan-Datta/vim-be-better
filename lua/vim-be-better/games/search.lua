local GameUtils = require("vim-be-better.game-utils")
local log = require("vim-be-better.log")

local gameLineCount = 5

local instructions = {
    "delete the target character using search motions",
    "use /, ?, *, # to search, n/N to repeat, then x",
}

local searchKeys = { "/", "?" }
local quickSearchKeys = { "*", "#" }
local trackedKeys = { "n", "N", "x", "h", "j", "k", "l", "w", "e", "b", "W", "E", "B", "0", "^", "$", "f", "F", "t", "T", "<Left>", "<Right>", "<Up>", "<Down>" }
local currentSearchRound = nil

local rounds = {
    {
        description = "delete q",
        hint = "search with `/q<CR>`, then press `x`",
        line = "alpha q beta",
        expected = "alpha  beta",
        cursorCol = 0,
        steps = {
            { key = "/", pattern = "q" },
        },
    },
    {
        description = "delete q",
        hint = "search backward with `?q<CR>`, then press `x`",
        line = "alpha q beta",
        expected = "alpha  beta",
        cursorCol = 11,
        steps = {
            { key = "?", pattern = "q" },
        },
    },
    {
        description = "delete the second q",
        hint = "search with `/q<CR>`, press `n`, then press `x`",
        line = "a q one q two",
        expected = "a q one  two",
        cursorCol = 0,
        steps = {
            { key = "/", pattern = "q" },
            { key = "n" },
        },
    },
    {
        description = "delete the first q",
        hint = "search backward with `?q<CR>`, press `n`, then press `x`",
        line = "one q two q z",
        expected = "one  two q z",
        cursorCol = 12,
        steps = {
            { key = "?", pattern = "q" },
            { key = "n" },
        },
    },
    {
        description = "delete the first q",
        hint = "search with `/q<CR>`, press `N` to go back, then press `x`",
        line = "q one q two",
        expected = "one q two",
        cursorCol = 5,
        steps = {
            { key = "/", pattern = "q" },
            { key = "N" },
        },
    },
    {
        description = "delete the second q",
        hint = "search backward with `?q<CR>`, press `N` to go forward, then press `x`",
        line = "q one q two",
        expected = "q one  two",
        cursorCol = 5,
        steps = {
            { key = "?", pattern = "q" },
            { key = "N" },
        },
    },
    {
        description = "delete the next foo",
        hint = "press `*` on foo to find the next match, then press `x`",
        line = "foo alpha foo beta",
        expected = "foo alpha oo beta",
        cursorCol = 0,
        steps = {
            { key = "*", word = "foo" },
        },
    },
    {
        description = "delete the previous foo",
        hint = "press `#` on foo to find the previous match, then press `x`",
        line = "foo alpha foo beta",
        expected = "oo alpha foo beta",
        cursorCol = 10,
        steps = {
            { key = "#", word = "foo" },
        },
    },
    {
        description = "delete the third foo",
        hint = "press `*`, repeat with `n`, then press `x`",
        line = "foo one foo two foo",
        expected = "foo one foo two oo",
        cursorCol = 0,
        steps = {
            { key = "*", word = "foo" },
            { key = "n" },
        },
    },
    {
        description = "delete the first foo",
        hint = "press `#`, repeat backward with `n`, then press `x`",
        line = "foo one foo two foo",
        expected = "oo one foo two foo",
        cursorCol = 16,
        steps = {
            { key = "#", word = "foo" },
            { key = "n" },
        },
    },
    {
        description = "delete the middle foo",
        hint = "press `*`, go to the previous match with `N`, then press `x`",
        line = "foo one foo two foo",
        expected = "foo one oo two foo",
        cursorCol = 8,
        steps = {
            { key = "*", word = "foo" },
            { key = "N" },
        },
    },
    {
        description = "delete the middle foo",
        hint = "press `#`, go to the next match with `N`, then press `x`",
        line = "foo one foo two foo",
        expected = "foo one oo two foo",
        cursorCol = 8,
        steps = {
            { key = "#", word = "foo" },
            { key = "N" },
        },
    },
}

local function commandForStep(step)
    if step.pattern ~= nil then
        return step.key .. step.pattern
    end

    return step.key
end

local function commandsForSteps(steps)
    local commands = {}

    for idx = 1, #steps do
        table.insert(commands, commandForStep(steps[idx]))
    end

    table.insert(commands, "x")

    return table.concat(commands, " then ")
end

local function readSearchPattern()
    local pattern = ""

    while true do
        local char = vim.fn.getchar()

        if type(char) == "number" then
            if char == 13 or char == 10 then
                return pattern
            end

            char = vim.fn.nr2char(char)
        end

        if char == "\r" or char == "\n" then
            return pattern
        end

        pattern = pattern .. char
    end
end

function _G.VimBeBetterSearchTrackSearch(key)
    if currentSearchRound == nil then
        return key .. readSearchPattern() .. "\r"
    end

    return currentSearchRound:trackSearch(key)
end

function _G.VimBeBetterSearchTrackQuickSearch(key)
    if currentSearchRound == nil then
        return key
    end

    return currentSearchRound:trackQuickSearch(key)
end

function _G.VimBeBetterSearchTrackKey(key)
    if currentSearchRound == nil then
        return key
    end

    return currentSearchRound:trackKey(key)
end

local Search = {}

function Search:new(difficulty, window)
    log.info("NewSearch", difficulty, window)
    local round = {
        window = window,
        difficulty = difficulty,
    }

    self.__index = self
    return setmetatable(round, self)
end

function Search:getInstructions()
    if currentSearchRound ~= nil and currentSearchRound.config ~= nil then
        local roundInstructions = {
            currentSearchRound.config.description,
            "use /, ?, *, # to search, n/N to repeat, then x",
        }

        if currentSearchRound.difficulty == "easy" then
            table.insert(roundInstructions, string.format("use %s", currentSearchRound:expectedCommands()))
        end

        return roundInstructions
    end

    return instructions
end

function Search:getConfig()
    local round = rounds[math.random(#rounds)]

    self.config = {
        roundTime = GameUtils.difficultyToTime[self.difficulty],
        description = round.description,
        hint = round.hint,
        line = round.line,
        expected = round.expected,
        cursorCol = round.cursorCol,
        steps = round.steps,
        canEndRound = true,
    }
    self.motionIdx = 1
    self.usedDelete = false
    self.failed = false
    currentSearchRound = self
    self:attachKeyMaps()

    return self.config
end

function Search:setEndRoundCallback(endRound)
    self.endRound = endRound
end

function Search:attachKeyMaps()
    local bufnr = self.window.buffer.bufh

    for idx = 1, #searchKeys do
        local key = searchKeys[idx]
        local rhs = string.format('v:lua.VimBeBetterSearchTrackSearch("%s")', key)

        vim.api.nvim_buf_set_keymap(bufnr, "n", key, rhs, { expr = true, noremap = true, silent = true })
    end

    for idx = 1, #quickSearchKeys do
        local key = quickSearchKeys[idx]
        local rhs = string.format('v:lua.VimBeBetterSearchTrackQuickSearch("%s")', key)

        vim.api.nvim_buf_set_keymap(bufnr, "n", key, rhs, { expr = true, noremap = true, silent = true })
    end

    for idx = 1, #trackedKeys do
        local key = trackedKeys[idx]
        local rhs = string.format('v:lua.VimBeBetterSearchTrackKey("%s")', key)

        vim.api.nvim_buf_set_keymap(bufnr, "n", key, rhs, { expr = true, noremap = true, silent = true })
    end
end

function Search:cleanup()
    if currentSearchRound == self then
        currentSearchRound = nil
    end

    if self.window == nil or self.window.buffer == nil then
        return
    end

    local bufnr = self.window.buffer.bufh

    if bufnr == 0 or not vim.api.nvim_buf_is_valid(bufnr) then
        return
    end

    for idx = 1, #searchKeys do
        pcall(vim.api.nvim_buf_del_keymap, bufnr, "n", searchKeys[idx])
    end

    for idx = 1, #quickSearchKeys do
        pcall(vim.api.nvim_buf_del_keymap, bufnr, "n", quickSearchKeys[idx])
    end

    for idx = 1, #trackedKeys do
        pcall(vim.api.nvim_buf_del_keymap, bufnr, "n", trackedKeys[idx])
    end
end

function Search:fail(reason)
    if self.failed then
        return ""
    end

    self.failed = true

    if self.endRound ~= nil then
        vim.schedule(function()
            if self.endRound ~= nil then
                self.endRound(reason)
            end
        end)
    end

    return ""
end

function Search:expectedCommands()
    return commandsForSteps(self.config.steps)
end

function Search:wrongSearchReason(actual)
    local expected = self.config.steps[self.motionIdx]

    if expected == nil then
        return string.format("Use x after reaching the target. Needed: %s", self:expectedCommands())
    end

    if expected.key == "n" or expected.key == "N" then
        return string.format("Use %s to repeat the previous search instead of typing %s again. Needed: %s", expected.key, commandForStep(actual), self:expectedCommands())
    end

    if expected.key == "*" or expected.key == "#" then
        if actual.pattern == expected.word then
            return string.format("Use %s to search for the word under the cursor instead of typing %s. Needed: %s", expected.key, commandForStep(actual), self:expectedCommands())
        end

        return string.format("Use %s to search for %s under the cursor, not %s. Needed: %s", expected.key, expected.word, commandForStep(actual), self:expectedCommands())
    end

    if actual.pattern ~= expected.pattern then
        return string.format("Search for %s with %s, not %s. Needed: %s", expected.pattern, commandForStep(expected), commandForStep(actual), self:expectedCommands())
    end

    if expected.key == "/" and actual.key == "?" then
        return string.format("The target is ahead of the cursor. Use %s. Needed: %s", commandForStep(expected), self:expectedCommands())
    end

    if expected.key == "?" and actual.key == "/" then
        return string.format("The target is behind the cursor. Use %s. Needed: %s", commandForStep(expected), self:expectedCommands())
    end

    return string.format("Inefficient search %s. Needed: %s", commandForStep(actual), self:expectedCommands())
end

function Search:trackSearch(key)
    local pattern = readSearchPattern()

    if self.config == nil then
        return key .. pattern .. "\r"
    end

    local expected = self.config.steps[self.motionIdx]
    local actual = { key = key, pattern = pattern }

    if expected == nil or expected.key ~= key or expected.pattern ~= pattern then
        return self:fail(self:wrongSearchReason(actual))
    end

    self.motionIdx = self.motionIdx + 1

    return key .. pattern .. "\r"
end

function Search:wrongQuickSearchReason(actual)
    local expected = self.config.steps[self.motionIdx]

    if expected == nil then
        return string.format("Use x after reaching the target. Needed: %s", self:expectedCommands())
    end

    if expected.key == "n" or expected.key == "N" then
        return string.format("Use %s to repeat the previous search instead of typing %s again. Needed: %s", expected.key, actual.key, self:expectedCommands())
    end

    if expected.key == "/" or expected.key == "?" then
        return string.format("Use %s here, not quick word search %s. Needed: %s", commandForStep(expected), actual.key, self:expectedCommands())
    end

    if expected.key == "*" and actual.key == "#" then
        return string.format("The target word is ahead of the cursor. Use *. Needed: %s", self:expectedCommands())
    end

    if expected.key == "#" and actual.key == "*" then
        return string.format("The target word is behind the cursor. Use #. Needed: %s", self:expectedCommands())
    end

    return string.format("Inefficient search %s. Needed: %s", actual.key, self:expectedCommands())
end

function Search:trackQuickSearch(key)
    if self.config == nil then
        return key
    end

    local expected = self.config.steps[self.motionIdx]
    local actual = { key = key }

    if expected == nil or expected.key ~= key then
        return self:fail(self:wrongQuickSearchReason(actual))
    end

    self.motionIdx = self.motionIdx + 1

    return key
end

function Search:trackKey(key)
    if self.config == nil then
        return key
    end

    if key == "x" then
        if self.motionIdx <= #self.config.steps then
            return self:fail(string.format("Move to the target before deleting. Needed: %s", self:expectedCommands()))
        end

        self.usedDelete = true
        return "x"
    end

    local expected = self.config.steps[self.motionIdx]

    if key == "n" or key == "N" then
        if expected ~= nil and expected.key == key then
            self.motionIdx = self.motionIdx + 1
            return key
        end

        if expected ~= nil and (expected.key == "n" or expected.key == "N") then
            return self:fail(string.format("Use %s here, not %s. Needed: %s", expected.key, key, self:expectedCommands()))
        end

        return self:fail(string.format("Use %s only after an initial / or ? search that needs repeating. Needed: %s", key, self:expectedCommands()))
    end

    if key == "f" or key == "F" or key == "t" or key == "T" then
        return self:fail(string.format("Use search motions for this round, not %s. Needed: %s", key, self:expectedCommands()))
    end

    return self:fail(string.format("Don't walk the cursor to the target. Use %s", self:expectedCommands()))
end

function Search:checkForWin()
    local lines = self.window.buffer:getGameLines()
    local trimmed = GameUtils.trimLines(lines)
    local concatenated = table.concat(GameUtils.filterEmptyLines(trimmed), "")

    if concatenated == self.config.expected then
        if not self.usedDelete or self.motionIdx <= #self.config.steps then
            self:fail(string.format("Deleted the target, but not with the efficient search sequence. Needed: %s", self:expectedCommands()))
            return false
        end

        vim.cmd("stopinsert")
        return true
    end

    if concatenated ~= self.config.line and self.endRound ~= nil then
        self:fail(string.format("Deleted the wrong character. Needed: %s", self:expectedCommands()))
    end

    return false
end

function Search:render()
    local lines = GameUtils.createEmpty(gameLineCount)

    lines[5] = self.config.line

    return lines, 5, self.config.cursorCol
end

function Search:name()
    return "search"
end

return Search
