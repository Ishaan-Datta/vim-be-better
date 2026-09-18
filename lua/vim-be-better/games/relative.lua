local GameUtils = require("vim-be-better.game-utils")
local log = require("vim-be-better.log")

local instructions = {
    "Test your ability to hop by relative line numbers",
    "jump directly to DELETE_ME with a relative count, then delete it with dd",
}

local moveKeys = { "j", "k" }
local trackedKeys = {
    "dd",
    "x",
    "h",
    "l",
    "w",
    "e",
    "b",
    "W",
    "E",
    "B",
    "0",
    "^",
    "$",
    "gg",
    "G",
    "<Left>",
    "<Right>",
    "<Up>",
    "<Down>",
}
local currentRelativeRound = nil

local function copyLines(lines)
    local copied = {}

    for idx = 1, #lines do
        copied[idx] = lines[idx]
    end

    return copied
end

local function expectedLines(lines, targetLine)
    local expected = {}

    for idx = 1, #lines do
        if idx ~= targetLine then
            table.insert(expected, lines[idx])
        end
    end

    return expected
end

local function linesEqual(left, right)
    if #left ~= #right then
        return false
    end

    for idx = 1, #left do
        if left[idx] ~= right[idx] then
            return false
        end
    end

    return true
end

function _G.VimBeBetterRelativeTrackMove(key, count)
    if currentRelativeRound == nil then
        return key
    end

    return currentRelativeRound:trackMove(key, count)
end

function _G.VimBeBetterRelativeTrackKey(key)
    if currentRelativeRound == nil then
        return key
    end

    return currentRelativeRound:trackKey(key)
end

local RelativeRound = {}
function RelativeRound:new(difficulty, window)
    log.info("New", difficulty, window)
    local round = {
        window = window,
        difficulty = difficulty,
    }

    self.__index = self
    return setmetatable(round, self)
end

function RelativeRound.getInstructions()
    if currentRelativeRound ~= nil and currentRelativeRound.config ~= nil then
        local roundInstructions = {
            "delete the line that says DELETE_ME",
            "jump directly with a relative count, then dd",
        }

        if currentRelativeRound.difficulty == "easy" then
            table.insert(roundInstructions, string.format("use %s", currentRelativeRound:expectedCommands()))
        end

        return roundInstructions
    end

    return instructions
end

function RelativeRound:getConfig()
    log.info("getConfig", self.difficulty, GameUtils.difficultyToTime[self.difficulty])
    self.config = {
        roundTime = GameUtils.difficultyToTime[self.difficulty],
        description = "delete the line that says DELETE_ME",
        hint = function()
            return string.format("jump directly with `%s`", self:expectedCommands():gsub(" then dd$", ""))
                .. ", then delete the line with `dd`"
        end,
        canEndRound = true,
    }
    self.moved = false
    self.usedDelete = false
    self.failed = false
    currentRelativeRound = self
    self:attachKeyMaps()

    return self.config
end

function RelativeRound:setEndRoundCallback(endRound)
    self.endRound = endRound
end

function RelativeRound:attachKeyMaps()
    local bufnr = self.window.buffer.bufh

    for idx = 1, #moveKeys do
        local key = moveKeys[idx]
        local rhs = string.format('v:lua.VimBeBetterRelativeTrackMove("%s", v:count1)', key)

        vim.api.nvim_buf_set_keymap(bufnr, "n", key, rhs, { expr = true, noremap = true, silent = true })
    end

    for idx = 1, #trackedKeys do
        local key = trackedKeys[idx]
        local rhs = string.format('v:lua.VimBeBetterRelativeTrackKey("%s")', key)

        vim.api.nvim_buf_set_keymap(bufnr, "n", key, rhs, { expr = true, noremap = true, silent = true })
    end
end

function RelativeRound:cleanup()
    if currentRelativeRound == self then
        currentRelativeRound = nil
    end

    if self.window == nil or self.window.buffer == nil then
        return
    end

    local bufnr = self.window.buffer.bufh

    if bufnr == 0 or not vim.api.nvim_buf_is_valid(bufnr) then
        return
    end

    for idx = 1, #moveKeys do
        pcall(vim.api.nvim_buf_del_keymap, bufnr, "n", moveKeys[idx])
    end

    for idx = 1, #trackedKeys do
        pcall(vim.api.nvim_buf_del_keymap, bufnr, "n", trackedKeys[idx])
    end
end

function RelativeRound:fail(reason)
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

function RelativeRound:expectedMove()
    local offset = self.config.targetLine - self.config.cursorLine
    local key = offset > 0 and "j" or "k"
    local count = math.abs(offset)

    return key, count
end

function RelativeRound:expectedCommands()
    local key, count = self:expectedMove()
    local move = count == 1 and key or tostring(count) .. key

    return move .. " then dd"
end

function RelativeRound:trackMove(key, count)
    if self.config == nil or self.config.targetLine == nil then
        return key
    end

    if self.moved then
        return self:fail(
            string.format("You are already on DELETE_ME. Use dd. Needed: %s", self:expectedCommands())
        )
    end

    local expectedKey, expectedCount = self:expectedMove()

    if key ~= expectedKey then
        return self:fail(
            string.format(
                "DELETE_ME is %s. Needed: %s",
                expectedKey == "j" and "below" or "above",
                self:expectedCommands()
            )
        )
    end

    if count ~= expectedCount then
        return self:fail(
            string.format("Use one relative jump with count %d. Needed: %s", expectedCount, self:expectedCommands())
        )
    end

    self.moved = true
    return key
end

function RelativeRound:trackKey(key)
    if self.config == nil then
        return key
    end

    if key == "dd" then
        if not self.moved then
            return self:fail(string.format("Jump to DELETE_ME before deleting. Needed: %s", self:expectedCommands()))
        end

        self.usedDelete = true
        return key
    end

    if key == "x" then
        return self:fail(string.format("Delete the whole line with dd. Needed: %s", self:expectedCommands()))
    end

    return self:fail(string.format("Don't move inefficiently. Needed: %s", self:expectedCommands()))
end

function RelativeRound:checkForWin()
    local lines = self.window.buffer:getGameLines()
    if linesEqual(lines, self.config.expected) then
        if not self.moved or not self.usedDelete then
            self:fail(string.format("Deleted DELETE_ME, but not with %s.", self:expectedCommands()))
            return false
        end

        return true
    end

    if self.config.lines ~= nil and not linesEqual(lines, self.config.lines) then
        self:fail(string.format("Deleted the wrong line. Needed: %s", self:expectedCommands()))
    end

    return false
end

function RelativeRound:render()
    local lines = GameUtils.createEmpty(20)
    local deleteMeIdx = math.random(1, 20)
    local goHigh = deleteMeIdx == 1 or (deleteMeIdx < 20 and math.random() > 0.5)

    local cursorIdx
    if goHigh then
        cursorIdx = math.random(deleteMeIdx + 1, 20)
    else
        cursorIdx = math.random(1, deleteMeIdx - 1)
    end

    lines[deleteMeIdx] = " DELETE_ME"

    self.config.lines = copyLines(lines)
    self.config.expected = expectedLines(lines, deleteMeIdx)
    self.config.targetLine = deleteMeIdx
    self.config.cursorLine = cursorIdx

    return lines, cursorIdx
end

function RelativeRound.name()
    return "relative"
end

return RelativeRound
