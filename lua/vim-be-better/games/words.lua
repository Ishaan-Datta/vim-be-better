local GameUtils = require("vim-be-better.game-utils")
local log = require("vim-be-better.log")
local gameLineCount = 5

local instructions = {
    "delete the target using efficient word motions",
    "use w/e/b for words and W/E/B for WORDS with punctuation",
}

local motionKeys = { "w", "e", "b", "W", "E", "B" }

local currentWordsRound = nil

local function commandForStep(step)
    local count = step.count or 1
    local prefix = ""

    if step.mode == "operator" then
        prefix = "d"
    end

    if count > 1 then
        prefix = prefix .. count
    end

    return prefix .. step.key
end

local function commandsForSteps(steps)
    local commands = {}

    for idx = 1, #steps do
        table.insert(commands, commandForStep(steps[idx]))
    end

    return table.concat(commands, " then ")
end

local function sentenceRound(line, expected, target, steps, hint)
    return {
        line = line,
        expected = expected,
        target = target,
        cursorCol = string.find(line, target, 1, true) - 1,
        steps = steps,
        hint = hint,
    }
end

local function findCol(line, text)
    return string.find(line, text, 1, true) - 1
end

local rounds = {
    {
        line = "aar bar car dar ear",
        expected = "aar bar car ear",
        target = "dar",
        hint = "move three words with `3w`, then delete through the word with `dw`",
        cursorCol = 0,
        steps = {
            { mode = "normal", key = "w", count = 3 },
            { mode = "operator", key = "w" },
        },
    },
    sentenceRound("alpha beta gamma delta", "alpha  gamma delta", "beta", {
        { mode = "operator", key = "e" },
    }, "delete to the end of the word with `de`"),
    {
        line = "red blue green gold",
        expected = "red green gold",
        target = "blue",
        hint = "delete backward to the start of blue with `db`",
        cursorCol = findCol("red blue green gold", "green"),
        steps = {
            { mode = "operator", key = "b" },
        },
    },
    {
        line = "Read docs quickly. Fix api.v1.handlers today.",
        expected = "Read docs quickly. Fix today.",
        target = "api.v1.handlers",
        hint = "move by four WORDS with `4W`, then delete the WORD with `dW`",
        cursorCol = 0,
        steps = {
            { mode = "normal", key = "W", count = 4 },
            { mode = "operator", key = "W" },
        },
    },
    sentenceRound("Patch config.loader.now before lunch.", "Patch  before lunch.", "config.loader.now", {
        { mode = "operator", key = "E" },
    }, "delete to the end of the WORD with `dE`"),
    {
        line = "Ship the search.index.v2 change now.",
        expected = "Ship the change now.",
        target = "search.index.v2",
        hint = "delete backward to the start of the WORD with `dB`",
        cursorCol = findCol("Ship the search.index.v2 change now.", "change"),
        steps = {
            { mode = "operator", key = "B" },
        },
    },
    {
        line = "one two three four five",
        expected = "one two four five",
        target = "three",
        hint = "delete backward to the start of three with `db`",
        cursorCol = findCol("one two three four five", "four"),
        steps = {
            { mode = "operator", key = "b" },
        },
    },
    {
        line = "Open main.test.case when ready.",
        expected = "Open when ready.",
        target = "main.test.case",
        hint = "delete backward to the start of the WORD with `dB`",
        cursorCol = findCol("Open main.test.case when ready.", "when"),
        steps = {
            { mode = "operator", key = "B" },
        },
    },
    {
        line = "tiny medium gigantic small",
        expected = "tiny medium  small",
        target = "gigantic",
        hint = "delete to the end of gigantic with `de`",
        cursorCol = findCol("tiny medium gigantic small", "gigantic"),
        steps = {
            { mode = "operator", key = "e" },
        },
    },
    {
        line = "Review cache.key.miss after deploy.",
        expected = "Review  after deploy.",
        target = "cache.key.miss",
        hint = "delete to the end of the WORD with `dE`",
        cursorCol = findCol("Review cache.key.miss after deploy.", "cache.key.miss"),
        steps = {
            { mode = "operator", key = "E" },
        },
    },
}

function _G.VimBeBetterWordsTrack(mode, key, count)
    if currentWordsRound == nil then
        return key
    end

    return currentWordsRound:trackMotion(mode, key, count)
end

local Words = {}
function Words:new(difficulty, window)
    log.info("NewWords", difficulty, window)
    local round = {
        window = window,
        difficulty = difficulty,
    }

    self.__index = self
    return setmetatable(round, self)
end

function Words:getInstructions()
    if currentWordsRound ~= nil and currentWordsRound.config ~= nil then
        local roundInstructions = {
            string.format('delete target: "%s"', currentWordsRound.config.target),
            "use w/e/b for words and W/E/B for WORDS with punctuation",
        }

        if currentWordsRound.difficulty == "easy" then
            table.insert(roundInstructions, string.format("use %s", commandsForSteps(currentWordsRound.config.steps)))
        end

        return roundInstructions
    end

    return instructions
end

function Words:getConfig()
    log.info("getConfig", self.difficulty, GameUtils.difficultyToTime[self.difficulty])

    local round = rounds[math.random(#rounds)]

    self.config = {
        roundTime = GameUtils.difficultyToTime[self.difficulty],
        description = string.format('delete target: "%s"', round.target),
        hint = round.hint,
        line = round.line,
        expected = round.expected,
        target = round.target,
        cursorCol = round.cursorCol,
        steps = round.steps,
        canEndRound = true,
    }
    self.motionIdx = 1
    self.failed = false
    currentWordsRound = self
    self:attachMotionMaps()

    return self.config
end

function Words:setEndRoundCallback(endRound)
    self.endRound = endRound
end

function Words:attachMotionMaps()
    local bufnr = self.window.buffer.bufh

    for idx = 1, #motionKeys do
        local key = motionKeys[idx]
        local normalRhs = string.format('v:lua.VimBeBetterWordsTrack("normal", "%s", v:count1)', key)
        local operatorRhs = string.format('v:lua.VimBeBetterWordsTrack("operator", "%s", v:count1)', key)

        vim.api.nvim_buf_set_keymap(bufnr, "n", key, normalRhs, { expr = true, noremap = true, silent = true })
        vim.api.nvim_buf_set_keymap(bufnr, "o", key, operatorRhs, { expr = true, noremap = true, silent = true })
    end
end

function Words:cleanup()
    if currentWordsRound == self then
        currentWordsRound = nil
    end

    if self.window == nil or self.window.buffer == nil then
        return
    end

    local bufnr = self.window.buffer.bufh

    if bufnr == 0 or not vim.api.nvim_buf_is_valid(bufnr) then
        return
    end

    for idx = 1, #motionKeys do
        local key = motionKeys[idx]

        pcall(vim.api.nvim_buf_del_keymap, bufnr, "n", key)
        pcall(vim.api.nvim_buf_del_keymap, bufnr, "o", key)
    end
end

function Words:fail(reason)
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

function Words:failureReason(actual, expected)
    local actualCommand = commandForStep(actual)
    local expectedCommand = commandForStep(expected)
    local allCommands = commandsForSteps(self.config.steps)

    if actual.key:lower() == expected.key:lower() and actual.key ~= expected.key then
        if expected.key == expected.key:upper() then
            return string.format("%s is inefficient here. Use %s because WORD motions skip punctuation like periods. Needed: %s", actualCommand, expectedCommand, allCommands)
        end

        return string.format("%s skips too much here. Use %s for regular word movement. Needed: %s", actualCommand, expectedCommand, allCommands)
    end

    if actual.key == expected.key and actual.mode == expected.mode and actual.count ~= expected.count then
        return string.format("Use %s instead of repeating %s. Counts are more efficient. Needed: %s", expectedCommand, actual.key, allCommands)
    end

    if (expected.key == "b" or expected.key == "B") and (actual.key == "w" or actual.key == "W" or actual.key == "e" or actual.key == "E") then
        return string.format("The target is behind the cursor. Use %s to move backward. Needed: %s", expectedCommand, allCommands)
    end

    if (expected.key == "w" or expected.key == "W") and (actual.key == "b" or actual.key == "B") then
        return string.format("The target is ahead of the cursor. Use %s to move forward. Needed: %s", expectedCommand, allCommands)
    end

    if (expected.key == "e" or expected.key == "E") and (actual.key == "w" or actual.key == "W") then
        return string.format("Use %s to delete through the end of the word; %s moves to the next word start. Needed: %s", expectedCommand, actualCommand, allCommands)
    end

    if (expected.key == "w" or expected.key == "W") and (actual.key == "e" or actual.key == "E") then
        return string.format("Use %s to land on the word start before deleting; %s lands on a word end. Needed: %s", expectedCommand, actualCommand, allCommands)
    end

    if actual.mode ~= expected.mode then
        return string.format("Use %s at this point, not %s. Needed: %s", expectedCommand, actualCommand, allCommands)
    end

    return string.format("Inefficient motion %s. Needed: %s", actualCommand, allCommands)
end

function Words:trackMotion(mode, key, count)
    if self.config == nil or self.config.steps == nil then
        return key
    end

    local expected = self.config.steps[self.motionIdx]

    if expected == nil then
        return self:fail(string.format("Extra motion %s after reaching the target. Delete it with %s", key, commandsForSteps(self.config.steps)))
    end

    local actual = {
        mode = mode,
        key = key,
        count = count or 1,
    }

    expected.count = expected.count or 1

    if actual.mode ~= expected.mode or actual.key ~= expected.key or actual.count ~= expected.count then
        return self:fail(self:failureReason(actual, expected))
    end

    self.motionIdx = self.motionIdx + 1

    return key
end

function Words:checkForWin()
    local lines = self.window.buffer:getGameLines()
    local trimmed = GameUtils.trimLines(lines)
    local concatenated = table.concat(GameUtils.filterEmptyLines(trimmed), "")

    local winner = concatenated == self.config.expected

    if winner then
        if self.motionIdx <= #self.config.steps then
            self:fail(string.format("Deleted the target, but not with the efficient word motion. Needed: %s", commandsForSteps(self.config.steps)))
            return false
        end

        vim.cmd("stopinsert")
        return true
    end

    if concatenated ~= self.config.line and self.endRound ~= nil then
        self:fail(string.format("Deleted the wrong text. Needed: %s", commandsForSteps(self.config.steps)))
    end

    return false
end

function Words:render()
    local lines = GameUtils.createEmpty(gameLineCount)
    local cursorIdx = 5

    lines[5] = self.config.line

    return lines, cursorIdx, self.config.cursorCol
end

function Words:name()
    return "words"
end

return Words
