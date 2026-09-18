local GameUtils = require("vim-be-better.game-utils")
local log = require("vim-be-better.log")

local boardSizeOptions = {
    easy = 3,
    medium = 7,
    hard = 10,
}

local instructions = {
    "Remove the x using only h, j, k, l, and x.",
    "Use counts to move directly to x before deleting it.",
    "",
}

local moveKeys = { "h", "j", "k", "l" }
local trackedKeys = {
    "x",
    "dd",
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
local currentHjklRound = nil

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

function _G.VimBeBetterHjklTrackMove(key, count)
    if currentHjklRound == nil then
        return key
    end

    return currentHjklRound:trackMove(key, count)
end

function _G.VimBeBetterHjklTrackKey(key)
    if currentHjklRound == nil then
        return key
    end

    return currentHjklRound:trackKey(key)
end

local HjklRound = {}
function HjklRound:new(difficulty, window)
    log.info("New", difficulty, window)
    local round = {
        window = window,
        difficulty = difficulty,
    }

    self.__index = self
    return setmetatable(round, self)
end

function HjklRound.getInstructions()
    if currentHjklRound ~= nil and currentHjklRound.config ~= nil then
        local roundInstructions = {
            "remove x using h, j, k, l, and x",
            "use counts to move directly to x",
        }

        if currentHjklRound.difficulty == "easy" then
            table.insert(roundInstructions, string.format("use %s", currentHjklRound:expectedCommands()))
        end

        return roundInstructions
    end

    return instructions
end

function HjklRound:getConfig()
    log.info("getConfig", self.difficulty, GameUtils.difficultyToTime[self.difficulty])
    self.config = {
        roundTime = GameUtils.difficultyToTime[self.difficulty],
        description = "remove the x",
        hint = function()
            local commands = self:movementCommands()

            if #commands == 2 then
                return string.format(
                    "move with `%s` and `%s` in either order, then delete x with `x`",
                    commands[1],
                    commands[2]
                )
            end

            return string.format("move directly to x with `%s`, then delete it with `x`", commands[1])
        end,
        canEndRound = true,
    }
    self.remainingVertical = nil
    self.remainingHorizontal = nil
    self.usedDelete = false
    self.failed = false
    currentHjklRound = self
    self:attachKeyMaps()

    return self.config
end

function HjklRound:setEndRoundCallback(endRound)
    self.endRound = endRound
end

function HjklRound:attachKeyMaps()
    local bufnr = self.window.buffer.bufh

    for idx = 1, #moveKeys do
        local key = moveKeys[idx]
        local rhs = string.format('v:lua.VimBeBetterHjklTrackMove("%s", v:count1)', key)

        vim.api.nvim_buf_set_keymap(bufnr, "n", key, rhs, { expr = true, noremap = true, silent = true })
    end

    for idx = 1, #trackedKeys do
        local key = trackedKeys[idx]
        local rhs = string.format('v:lua.VimBeBetterHjklTrackKey("%s")', key)

        vim.api.nvim_buf_set_keymap(bufnr, "n", key, rhs, { expr = true, noremap = true, silent = true })
    end
end

function HjklRound:cleanup()
    if currentHjklRound == self then
        currentHjklRound = nil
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

function HjklRound:fail(reason)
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

function HjklRound:movementCommands()
    local commands = {}

    if self.config.verticalKey ~= nil then
        local vertical = self.config.verticalCount == 1 and self.config.verticalKey
            or tostring(self.config.verticalCount) .. self.config.verticalKey
        table.insert(commands, vertical)
    end

    if self.config.horizontalKey ~= nil then
        local horizontal = self.config.horizontalCount == 1 and self.config.horizontalKey
            or tostring(self.config.horizontalCount) .. self.config.horizontalKey
        table.insert(commands, horizontal)
    end

    return commands
end

function HjklRound:expectedCommands()
    local commands = self:movementCommands()

    if #commands == 2 then
        return string.format(
            "%s then %s then x or %s then %s then x",
            commands[1],
            commands[2],
            commands[2],
            commands[1]
        )
    end

    table.insert(commands, "x")
    return table.concat(commands, " then ")
end

function HjklRound:trackMove(key, count)
    if self.config == nil or self.config.xLine == nil then
        return key
    end

    if key == self.config.verticalKey then
        if self.remainingVertical == 0 then
            return self:fail(
                string.format("You already handled vertical movement. Needed: %s", self:expectedCommands())
            )
        end

        if count ~= self.config.verticalCount then
            return self:fail(
                string.format(
                    "Use count %d with %s. Needed: %s",
                    self.config.verticalCount,
                    key,
                    self:expectedCommands()
                )
            )
        end

        self.remainingVertical = 0
        return key
    end

    if key == self.config.horizontalKey then
        if self.remainingHorizontal == 0 then
            return self:fail(
                string.format("You already handled horizontal movement. Needed: %s", self:expectedCommands())
            )
        end

        if count ~= self.config.horizontalCount then
            return self:fail(
                string.format(
                    "Use count %d with %s. Needed: %s",
                    self.config.horizontalCount,
                    key,
                    self:expectedCommands()
                )
            )
        end

        self.remainingHorizontal = 0
        return key
    end

    if key == "j" or key == "k" then
        return self:fail(string.format("Wrong vertical direction. Needed: %s", self:expectedCommands()))
    end

    return self:fail(string.format("Wrong horizontal direction. Needed: %s", self:expectedCommands()))
end

function HjklRound:trackKey(key)
    if self.config == nil then
        return key
    end

    if key == "x" then
        if self.remainingVertical ~= 0 or self.remainingHorizontal ~= 0 then
            return self:fail(string.format("Move directly to x before deleting. Needed: %s", self:expectedCommands()))
        end

        self.usedDelete = true
        return key
    end

    if key == "dd" then
        return self:fail(string.format("Delete only the x with x. Needed: %s", self:expectedCommands()))
    end

    return self:fail(string.format("Use only efficient h/j/k/l movement. Needed: %s", self:expectedCommands()))
end

function HjklRound:checkForWin()
    local lines = self.window.buffer:getGameLines()
    if linesEqual(lines, self.config.expected) then
        if not self.usedDelete or self.remainingVertical ~= 0 or self.remainingHorizontal ~= 0 then
            self:fail(string.format("Removed x, but not with %s.", self:expectedCommands()))
            return false
        end

        return true
    end

    if self.config.lines ~= nil and not linesEqual(lines, self.config.lines) then
        self:fail(string.format("Edited the wrong cell. Needed: %s", self:expectedCommands()))
    end

    return false
end

function HjklRound:render()
    local boardSize = boardSizeOptions[self.difficulty]
    log.info("HjklRound:render: " .. boardSize)
    local lines = GameUtils.createEmpty(boardSize)

    local xCol = 1
    local xLine = 1
    local cursorCol = 1
    local cursorLine = 1

    while (xLine == cursorLine or xCol == cursorCol ) do
        xCol = math.random(1, boardSize)
        xLine = math.random(1, boardSize)
        cursorCol = math.random(1, boardSize)
        cursorLine = math.random(1, boardSize)
    end
    log.info("HjklRound:render      xLine: ", xLine,      "      xCol: ", xCol)
    log.info("HjklRound:render cursorLine: ", cursorLine, " cursorCol: ", cursorCol)

    local idx = 1
    while idx <= #lines do
        local line = lines[idx]
        for i = 1, boardSize,1
        do
            if xLine == idx and xCol == i then
                line = line .. "x"
            else
                line = line .. " "
            end
        end
        lines[idx] = line
        idx = idx + 1
    end

    self.config.lines = lines
    self.config.expected = {}
    for lineIdx = 1, #lines do
        self.config.expected[lineIdx] = string.gsub(lines[lineIdx], "x", " ")
    end
    self.config.xLine = xLine
    self.config.xCol = xCol
    self.config.cursorLine = cursorLine
    self.config.cursorCol = cursorCol
    self.config.verticalKey = xLine > cursorLine and "j" or "k"
    self.config.verticalCount = math.abs(xLine - cursorLine)
    self.config.horizontalKey = xCol > cursorCol and "l" or "h"
    self.config.horizontalCount = math.abs(xCol - cursorCol)
    self.remainingVertical = self.config.verticalCount
    self.remainingHorizontal = self.config.horizontalCount

    return lines, cursorLine, cursorCol - 1
end

function HjklRound.name()
    return "hjkl"
end

return HjklRound
