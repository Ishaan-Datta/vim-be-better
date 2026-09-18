local GameUtils = require("vim-be-better.game-utils")
local log = require("vim-be-better.log")

local gameLineCount = 5

local instructions = {
    "delete the target character using find/till motions",
    "use f/F/t/T and ; for repeated searches, then x",
}

local searchKeys = { "f", "F", "t", "T" }
local trackedKeys = { ";", "x", "h", "j", "k", "l", "w", "e", "b", "W", "E", "B", "0", "^", "$", "<Left>", "<Right>", "<Up>", "<Down>" }
local currentFindTillRound = nil

local rounds = {
    {
        description = "delete q",
        hint = "use `fq` to move onto q, then press `x`",
        line = "start q finish",
        expected = "start  finish",
        cursorCol = 0,
        steps = {
            { key = "f", char = "q" },
        },
    },
    {
        description = "delete q",
        hint = "use `Fq` to move back onto q, then press `x`",
        line = "start q finish",
        expected = "start  finish",
        cursorCol = 13,
        steps = {
            { key = "F", char = "q" },
        },
    },
    {
        description = "delete a",
        hint = "use `tq` to stop on the a before q, then press `x`",
        line = "start aq finish",
        expected = "start q finish",
        cursorCol = 0,
        steps = {
            { key = "t", char = "q" },
        },
    },
    {
        description = "delete a",
        hint = "use `Tq` to stop on the a after q, then press `x`",
        line = "start qa finish",
        expected = "start q finish",
        cursorCol = 14,
        steps = {
            { key = "T", char = "q" },
        },
    },
    {
        description = "delete the second q",
        hint = "use `fq` to find the first q, repeat with `;`, then press `x`",
        line = "a q one q two",
        expected = "a q one  two",
        cursorCol = 0,
        steps = {
            { key = "f", char = "q" },
            { key = ";" },
        },
    },
    {
        description = "delete the first q",
        hint = "use `Fq` to find the second q, repeat backward with `;`, then press `x`",
        line = "one q two q z",
        expected = "one  two q z",
        cursorCol = 12,
        steps = {
            { key = "F", char = "q" },
            { key = ";" },
        },
    },
    {
        description = "delete y",
        hint = "use `tq`, repeat with `;` to stop on y, then press `x`",
        line = "a xq one yq two",
        expected = "a xq one q two",
        cursorCol = 0,
        steps = {
            { key = "t", char = "q" },
            { key = ";" },
        },
    },
    {
        description = "delete x",
        hint = "use `Tq`, repeat backward with `;` to stop on x, then press `x`",
        line = "one qx two qy z",
        expected = "one q two qy z",
        cursorCol = 14,
        steps = {
            { key = "T", char = "q" },
            { key = ";" },
        },
    },
}

local function commandForStep(step)
    if step.char ~= nil then
        return step.key .. step.char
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

local function readSearchChar()
    local char = vim.fn.getchar()

    if type(char) == "number" then
        return vim.fn.nr2char(char)
    end

    return char
end

function _G.VimBeBetterFindTillTrackSearch(key)
    if currentFindTillRound == nil then
        return key .. readSearchChar()
    end

    return currentFindTillRound:trackSearch(key)
end

function _G.VimBeBetterFindTillTrackKey(key)
    if currentFindTillRound == nil then
        return key
    end

    return currentFindTillRound:trackKey(key)
end

local FindTill = {}

function FindTill:new(difficulty, window)
    log.info("NewFindTill", difficulty, window)
    local round = {
        window = window,
        difficulty = difficulty,
    }

    self.__index = self
    return setmetatable(round, self)
end

function FindTill:getInstructions()
    if currentFindTillRound ~= nil and currentFindTillRound.config ~= nil then
        local roundInstructions = {
            currentFindTillRound.config.description,
            "use f/F/t/T and ; for repeated searches, then x",
        }

        if currentFindTillRound.difficulty == "easy" then
            table.insert(roundInstructions, string.format("use %s", currentFindTillRound:expectedCommands()))
        end

        return roundInstructions
    end

    return instructions
end

function FindTill:getConfig()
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
    currentFindTillRound = self
    self:attachKeyMaps()

    return self.config
end

function FindTill:setEndRoundCallback(endRound)
    self.endRound = endRound
end

function FindTill:attachKeyMaps()
    local bufnr = self.window.buffer.bufh

    for idx = 1, #searchKeys do
        local key = searchKeys[idx]
        local rhs = string.format('v:lua.VimBeBetterFindTillTrackSearch("%s")', key)

        vim.api.nvim_buf_set_keymap(bufnr, "n", key, rhs, { expr = true, noremap = true, silent = true })
    end

    for idx = 1, #trackedKeys do
        local key = trackedKeys[idx]
        local rhs = string.format('v:lua.VimBeBetterFindTillTrackKey("%s")', key)

        vim.api.nvim_buf_set_keymap(bufnr, "n", key, rhs, { expr = true, noremap = true, silent = true })
    end
end

function FindTill:cleanup()
    if currentFindTillRound == self then
        currentFindTillRound = nil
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

    for idx = 1, #trackedKeys do
        pcall(vim.api.nvim_buf_del_keymap, bufnr, "n", trackedKeys[idx])
    end
end

function FindTill:fail(reason)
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

function FindTill:expectedCommands()
    return commandsForSteps(self.config.steps)
end

function FindTill:wrongSearchReason(actual)
    local expected = self.config.steps[self.motionIdx]

    if expected == nil then
        return string.format("Use x after reaching the target. Needed: %s", self:expectedCommands())
    end

    if expected.key == ";" then
        return string.format("Use ; to repeat the previous find/till motion instead of typing %s again. Needed: %s", commandForStep(actual), self:expectedCommands())
    end

    if actual.char ~= expected.char then
        return string.format("Search for %s with %s, not %s. Needed: %s", expected.char, commandForStep(expected), commandForStep(actual), self:expectedCommands())
    end

    if (expected.key == "F" or expected.key == "T") and (actual.key == "f" or actual.key == "t") then
        return string.format("The target is behind the cursor. Use %s. Needed: %s", commandForStep(expected), self:expectedCommands())
    end

    if (expected.key == "f" or expected.key == "t") and (actual.key == "F" or actual.key == "T") then
        return string.format("The target is ahead of the cursor. Use %s. Needed: %s", commandForStep(expected), self:expectedCommands())
    end

    if (expected.key == "t" or expected.key == "T") and (actual.key == "f" or actual.key == "F") then
        return string.format("Use %s to stop before the character; %s lands on the character. Needed: %s", commandForStep(expected), commandForStep(actual), self:expectedCommands())
    end

    if (expected.key == "f" or expected.key == "F") and (actual.key == "t" or actual.key == "T") then
        return string.format("Use %s to land on the character; %s stops beside it. Needed: %s", commandForStep(expected), commandForStep(actual), self:expectedCommands())
    end

    return string.format("Inefficient motion %s. Needed: %s", commandForStep(actual), self:expectedCommands())
end

function FindTill:trackSearch(key)
    local char = readSearchChar()

    if self.config == nil then
        return key .. char
    end

    local expected = self.config.steps[self.motionIdx]
    local actual = { key = key, char = char }

    if expected == nil or expected.key ~= key or expected.char ~= char then
        return self:fail(self:wrongSearchReason(actual))
    end

    self.motionIdx = self.motionIdx + 1

    return key .. char
end

function FindTill:trackKey(key)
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

    if key == ";" then
        if expected ~= nil and expected.key == ";" then
            self.motionIdx = self.motionIdx + 1
            return key
        end

        return self:fail(string.format("Use ; only after an initial f/F/t/T search that needs repeating. Needed: %s", self:expectedCommands()))
    end

    return self:fail(string.format("Don't walk the cursor to the target. Use %s", self:expectedCommands()))
end

function FindTill:checkForWin()
    local lines = self.window.buffer:getGameLines()
    local trimmed = GameUtils.trimLines(lines)
    local concatenated = table.concat(GameUtils.filterEmptyLines(trimmed), "")

    if concatenated == self.config.expected then
        if not self.usedDelete or self.motionIdx <= #self.config.steps then
            self:fail(string.format("Deleted the target, but not with the efficient find/till sequence. Needed: %s", self:expectedCommands()))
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

function FindTill:render()
    local lines = GameUtils.createEmpty(gameLineCount)

    lines[5] = self.config.line

    return lines, 5, self.config.cursorCol
end

function FindTill:name()
    return "find-till"
end

return FindTill
