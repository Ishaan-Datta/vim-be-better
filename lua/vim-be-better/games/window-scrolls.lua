local GameUtils = require("vim-be-better.game-utils")
local log = require("vim-be-better.log")

local instructions = {
    "delete the target line using window scroll/navigation",
    "choose the efficient window movement, then delete the line",
}

local scrollAmount = 6
local motionKeys = { "<C-u>", "<C-d>", "<C-f>", "<C-b>", "H", "M", "L" }
local trackedKeys = {
    "dd",
    "x",
    "h",
    "j",
    "k",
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
local currentWindowScrollsRound = nil

local function normalizeKey(key)
    if key == "ctrl-u" or key == "\021" then
        return "<C-u>"
    end

    if key == "ctrl-d" or key == "\004" then
        return "<C-d>"
    end

    if key == "ctrl-f" or key == "\006" then
        return "<C-f>"
    end

    if key == "ctrl-b" or key == "\002" then
        return "<C-b>"
    end

    return key
end

local function keyReturn(key)
    key = normalizeKey(key)

    if key == "<C-u>" or key == "<C-d>" or key == "<C-f>" or key == "<C-b>" then
        return vim.api.nvim_replace_termcodes(key, true, false, true)
    end

    return key
end

local function mapArgForKey(key)
    if key == "<C-u>" then
        return "ctrl-u"
    end

    if key == "<C-d>" then
        return "ctrl-d"
    end

    if key == "<C-f>" then
        return "ctrl-f"
    end

    if key == "<C-b>" then
        return "ctrl-b"
    end

    return key
end

local function commandLabel(command)
    return command .. " then dd"
end

local function lineText(lineNumber)
    return string.format("line %03d", lineNumber)
end

local function makeLines(lineCount, targetLine)
    local lines = {}

    for idx = 1, lineCount do
        if idx == targetLine then
            lines[idx] = "DELETE_ME"
        else
            lines[idx] = lineText(idx)
        end
    end

    return lines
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

local function makeRound(command, cursorLine, topLine, targetLine, lineCount)
    local lines = makeLines(lineCount, targetLine)

    return {
        command = command,
        hint = string.format("press `%s`, then delete the target line with `dd`", command),
        lines = lines,
        expected = expectedLines(lines, targetLine),
        cursorLine = cursorLine,
        cursorCol = 0,
        topLine = topLine,
        targetLine = targetLine,
    }
end

local function roundFactories(height)
    local lineCount = math.max(100, height * 4)
    local topLine = 18
    local middleTarget = topLine + math.floor((height - 1) / 2)
    local bottomTarget = topLine + height - 1
    local hmlCursorOffset = math.max(1, math.min(5, height - 1))
    local pageForwardCursor = height + 10
    local pageBackwardCursor = height * 3

    return {
        function()
            local cursorLine = 30
            return makeRound("<C-u>", cursorLine, cursorLine - scrollAmount - 1, cursorLine - scrollAmount, lineCount)
        end,
        function()
            local cursorLine = 24
            return makeRound("<C-d>", cursorLine, cursorLine, cursorLine + scrollAmount, lineCount)
        end,
        function()
            return makeRound("<C-f>", pageForwardCursor, pageForwardCursor, pageForwardCursor + height - 2, lineCount)
        end,
        function()
            return makeRound(
                "<C-b>",
                pageBackwardCursor,
                pageBackwardCursor - height + 1,
                pageBackwardCursor - height + 2,
                lineCount
            )
        end,
        function()
            return makeRound("H", topLine + hmlCursorOffset, topLine, topLine, lineCount)
        end,
        function()
            local cursorLine = topLine
            if cursorLine == middleTarget then
                cursorLine = topLine + 1
            end

            return makeRound("M", cursorLine, topLine, middleTarget, lineCount)
        end,
        function()
            return makeRound("L", topLine, topLine, bottomTarget, lineCount)
        end,
    }
end

function _G.VimBeBetterWindowScrollsTrackMotion(key)
    if currentWindowScrollsRound == nil then
        return keyReturn(key)
    end

    return currentWindowScrollsRound:trackMotion(key)
end

function _G.VimBeBetterWindowScrollsTrackKey(key)
    if currentWindowScrollsRound == nil then
        return key
    end

    return currentWindowScrollsRound:trackKey(key)
end

local WindowScrolls = {}

function WindowScrolls:new(difficulty, window)
    log.info("NewWindowScrolls", difficulty, window)
    local round = {
        window = window,
        difficulty = difficulty,
    }

    self.__index = self
    return setmetatable(round, self)
end

function WindowScrolls.getInstructions()
    if currentWindowScrollsRound ~= nil and currentWindowScrollsRound.config ~= nil then
        local roundInstructions = {
            "delete the target line using window scroll/navigation",
            "choose the efficient window movement, then delete the line",
        }

        if currentWindowScrollsRound.difficulty == "easy" then
            table.insert(
                roundInstructions,
                string.format("use %s", commandLabel(currentWindowScrollsRound.config.command))
            )
        end

        return roundInstructions
    end

    return instructions
end

function WindowScrolls:getConfig()
    local height = vim.api.nvim_win_get_height(self.window.winId)
    local factories = roundFactories(height)
    local round = factories[math.random(#factories)]()

    self.config = {
        roundTime = GameUtils.difficultyToTime[self.difficulty],
        description = "delete the target line using window scroll/navigation",
        hint = round.hint,
        command = round.command,
        lines = round.lines,
        expected = round.expected,
        cursorLine = round.cursorLine,
        cursorCol = round.cursorCol,
        topLine = round.topLine,
        targetLine = round.targetLine,
        canEndRound = true,
    }
    self.usedMotion = false
    self.usedDelete = false
    self.failed = false
    currentWindowScrollsRound = self
    self:attachKeyMaps()

    return self.config
end

function WindowScrolls:setEndRoundCallback(endRound)
    self.endRound = endRound
end

function WindowScrolls:gameLineToBufferLine(line)
    return line + #self.window.buffer.instructions + 1
end

function WindowScrolls:postRender()
    self.previousWindowOptions = {
        scroll = vim.wo.scroll,
        scrolloff = vim.wo.scrolloff,
        sidescrolloff = vim.wo.sidescrolloff,
    }

    vim.wo.scroll = scrollAmount
    vim.wo.scrolloff = 0
    vim.wo.sidescrolloff = 0
    vim.fn.winrestview({
        topline = self:gameLineToBufferLine(self.config.topLine),
        lnum = self:gameLineToBufferLine(self.config.cursorLine),
        col = 0,
        curswant = 0,
    })
end

function WindowScrolls:attachKeyMaps()
    local bufnr = self.window.buffer.bufh

    for idx = 1, #motionKeys do
        local key = motionKeys[idx]
        local rhs = string.format('v:lua.VimBeBetterWindowScrollsTrackMotion("%s")', mapArgForKey(key))

        vim.api.nvim_buf_set_keymap(bufnr, "n", key, rhs, { expr = true, noremap = true, silent = true })
    end

    for idx = 1, #trackedKeys do
        local key = trackedKeys[idx]
        local rhs = string.format('v:lua.VimBeBetterWindowScrollsTrackKey("%s")', key)

        vim.api.nvim_buf_set_keymap(bufnr, "n", key, rhs, { expr = true, noremap = true, silent = true })
    end
end

function WindowScrolls:cleanup()
    if currentWindowScrollsRound == self then
        currentWindowScrollsRound = nil
    end

    if self.previousWindowOptions ~= nil then
        pcall(function()
            vim.wo.scroll = self.previousWindowOptions.scroll
            vim.wo.scrolloff = self.previousWindowOptions.scrolloff
            vim.wo.sidescrolloff = self.previousWindowOptions.sidescrolloff
        end)
    end

    pcall(function()
        vim.fn.winrestview({
            topline = 1,
            lnum = 1,
            col = 0,
            curswant = 0,
        })
    end)

    if self.window == nil or self.window.buffer == nil then
        return
    end

    local bufnr = self.window.buffer.bufh

    if bufnr == 0 or not vim.api.nvim_buf_is_valid(bufnr) then
        return
    end

    for idx = 1, #motionKeys do
        pcall(vim.api.nvim_buf_del_keymap, bufnr, "n", motionKeys[idx])
    end

    for idx = 1, #trackedKeys do
        pcall(vim.api.nvim_buf_del_keymap, bufnr, "n", trackedKeys[idx])
    end
end

function WindowScrolls:fail(reason)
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

function WindowScrolls:expectedCommands()
    return commandLabel(self.config.command)
end

function WindowScrolls:wrongMotionReason(key)
    key = normalizeKey(key)

    if key == "<C-u>" or key == "<C-d>" then
        return string.format("Use the requested half-window scroll. Needed: %s", self:expectedCommands())
    end

    if key == "<C-f>" or key == "<C-b>" then
        return string.format("Use the requested full-window scroll. Needed: %s", self:expectedCommands())
    end

    if key == "H" or key == "M" or key == "L" then
        return string.format("Use the requested visible-window position. Needed: %s", self:expectedCommands())
    end

    return string.format("Don't walk the cursor to the target. Needed: %s", self:expectedCommands())
end

function WindowScrolls:trackMotion(key)
    key = normalizeKey(key)

    if self.config == nil then
        return keyReturn(key)
    end

    if self.usedMotion then
        return self:fail(string.format("Use dd after the scroll motion. Needed: %s", self:expectedCommands()))
    end

    if key ~= self.config.command then
        return self:fail(self:wrongMotionReason(key))
    end

    self.usedMotion = true
    return keyReturn(key)
end

function WindowScrolls:trackKey(key)
    if self.config == nil then
        return key
    end

    if key == "dd" then
        if not self.usedMotion then
            return self:fail(
                string.format("Move with %s before deleting. Needed: %s", self.config.command, self:expectedCommands())
            )
        end

        self.usedDelete = true
        return key
    end

    if key == "x" then
        return self:fail(string.format("Delete the whole target line with dd. Needed: %s", self:expectedCommands()))
    end

    return self:fail(string.format("Don't walk the cursor to the target. Needed: %s", self:expectedCommands()))
end

function WindowScrolls:checkForWin()
    local lines = self.window.buffer:getGameLines()

    if linesEqual(lines, self.config.expected) then
        if not self.usedMotion or not self.usedDelete then
            self:fail(
                string.format(
                    "Deleted the target, but not with the window scroll sequence. Needed: %s",
                    self:expectedCommands()
                )
            )
            return false
        end

        vim.cmd("stopinsert")
        return true
    end

    if not linesEqual(lines, self.config.lines) and self.endRound ~= nil then
        self:fail(string.format("Deleted the wrong line. Needed: %s", self:expectedCommands()))
    end

    return false
end

function WindowScrolls:render()
    return self.config.lines, self.config.cursorLine, self.config.cursorCol
end

function WindowScrolls.name()
    return "window-scrolls"
end

return WindowScrolls
