local GameUtils = require("vim-be-better.game-utils")
local log = require("vim-be-better.log")

local gameLineCount = 5
local targetLine = 3

local instructions = {
    "insert the target text on a new line",
    "use o for a line below and O for a line above",
}

local trackedKeys = { "o", "O", "i", "a", "I", "A", "0", "^", "$", "h", "j", "k", "l", "w", "e", "b", "W", "E", "B", "<CR>", "<Up>", "<Down>", "<Home>", "<End>" }
local currentNewLinesRound = nil

local rounds = {
    { command = "o", insertText = "return ok", line = "if ready then", hint = "press `o`, then type `return ok`" },
    { command = "O", insertText = "local total = 0", line = "return total", hint = "press `O`, then type `local total = 0`" },
    { command = "o", insertText = "console.log(value)", line = "const value = read()", hint = "press `o`, then type `console.log(value)`" },
    { command = "O", insertText = "# TODO", line = "write migration tests", hint = "press `O`, then type `# TODO`" },
    { command = "o", insertText = "end", line = "while running do", hint = "press `o`, then type `end`" },
    { command = "O", insertText = "describe parser", line = "it handles spaces", hint = "press `O`, then type `describe parser`" },
}

local function expectedLines(round)
    if round.command == "O" then
        return { round.insertText, round.line }
    end

    return { round.line, round.insertText }
end

local function getContentLines(lines)
    return GameUtils.filterEmptyLines(GameUtils.trimLines(lines))
end

local function compareLines(actual, expected)
    if #actual ~= #expected then
        return false
    end

    for idx = 1, #expected do
        if actual[idx] ~= expected[idx] then
            return false
        end
    end

    return true
end

function _G.VimBeBetterNewLinesTrack(key)
    if currentNewLinesRound == nil then
        return key
    end

    return currentNewLinesRound:trackKey(key)
end

local NewLines = {}

function NewLines:new(difficulty, window)
    log.info("NewNewLines", difficulty, window)
    local round = {
        window = window,
        difficulty = difficulty,
    }

    self.__index = self
    return setmetatable(round, self)
end

function NewLines:getInstructions()
    if currentNewLinesRound ~= nil and currentNewLinesRound.config ~= nil then
        return {
            string.format('type "%s" with %s', currentNewLinesRound.config.insertText, currentNewLinesRound.config.command),
            "use o for a line below and O for a line above",
        }
    end

    return instructions
end

function NewLines:getConfig()
    local round = rounds[math.random(#rounds)]
    local cursorCol = math.random(1, #round.line - 1)

    self.config = {
        roundTime = GameUtils.difficultyToTime[self.difficulty],
        description = string.format(
            'type "%s" on a new line %s the current line',
            round.insertText,
            round.command == "O" and "above" or "below"
        ),
        hint = round.hint,
        command = round.command,
        insertText = round.insertText,
        line = round.line,
        expected = expectedLines(round),
        cursorCol = cursorCol,
        canEndRound = true,
    }
    self.usedCommand = false
    self.failed = false
    currentNewLinesRound = self
    self:attachKeyMaps()

    return self.config
end

function NewLines:setEndRoundCallback(endRound)
    self.endRound = endRound
end

function NewLines:attachKeyMaps()
    local bufnr = self.window.buffer.bufh

    for idx = 1, #trackedKeys do
        local key = trackedKeys[idx]
        local rhs = string.format('v:lua.VimBeBetterNewLinesTrack("%s")', key)

        vim.api.nvim_buf_set_keymap(bufnr, "n", key, rhs, { expr = true, noremap = true, silent = true })
    end
end

function NewLines:cleanup()
    if currentNewLinesRound == self then
        currentNewLinesRound = nil
    end

    if self.window == nil or self.window.buffer == nil then
        return
    end

    local bufnr = self.window.buffer.bufh

    if bufnr == 0 or not vim.api.nvim_buf_is_valid(bufnr) then
        return
    end

    for idx = 1, #trackedKeys do
        pcall(vim.api.nvim_buf_del_keymap, bufnr, "n", trackedKeys[idx])
    end
end

function NewLines:fail(reason)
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

function NewLines:failureReason(key)
    local command = self.config.command

    if key == command then
        return nil
    end

    if key == "o" or key == "O" then
        if command == "o" then
            return "The target belongs below the current line. Use o, not O."
        end

        return "The target belongs above the current line. Use O, not o."
    end

    if key == "i" or key == "a" or key == "I" or key == "A" then
        return string.format("Don't insert and press Enter manually. Use %s to open the new line in one keypress.", command)
    end

    if key == "<CR>" or key == "\r" or key == "\n" then
        return string.format("Don't use Enter to split the line. Use %s to open a clean new line.", command)
    end

    return string.format("Don't move before opening the line. Use %s directly from the cursor.", command)
end

function NewLines:trackKey(key)
    if self.config == nil then
        return key
    end

    local reason = self:failureReason(key)

    if reason ~= nil then
        return self:fail(reason)
    end

    self.usedCommand = true
    return key
end

function NewLines:isValidPartial(lines)
    if #lines == 1 then
        return lines[1] == self.config.line
    end

    if #lines ~= 2 then
        return false
    end

    local typed

    if self.config.command == "O" then
        typed = lines[1]
        if lines[2] ~= self.config.line then
            return false
        end
    else
        if lines[1] ~= self.config.line then
            return false
        end

        typed = lines[2]
    end

    return string.sub(self.config.insertText, 1, #typed) == typed
end

function NewLines:checkForWin()
    local lines = getContentLines(self.window.buffer:getGameLines())

    if compareLines(lines, self.config.expected) then
        if not self.usedCommand then
            self:fail(string.format("Inserted the line, but not with %s.", self.config.command))
            return false
        end

        vim.cmd("stopinsert")
        return true
    end

    if not compareLines(lines, { self.config.line }) then
        if not self.usedCommand then
            self:fail(string.format("Use %s before typing the target text.", self.config.command))
        elseif not self:isValidPartial(lines) then
            self:fail(string.format('Type exactly "%s" after pressing %s.', self.config.insertText, self.config.command))
        end
    end

    return false
end

function NewLines:render()
    local lines = GameUtils.createEmpty(gameLineCount)

    lines[targetLine] = self.config.line

    return lines, targetLine, self.config.cursorCol
end

function NewLines:name()
    return "new-lines"
end

return NewLines
