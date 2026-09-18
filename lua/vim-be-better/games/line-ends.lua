local GameUtils = require("vim-be-better.game-utils")
local log = require("vim-be-better.log")

local gameLineCount = 5

local instructions = {
    "insert the target text at the requested line edge",
    "use I for the beginning and A for the end",
}

local trackedKeys = { "I", "A", "i", "a", "0", "^", "$", "h", "l", "w", "e", "b", "W", "E", "B", "<Home>", "<End>" }
local currentLineEndsRound = nil

local rounds = {
    { command = "I", insertText = "TODO: ", line = "review the parser output", hint = "press `I`, then type `TODO: `" },
    { command = "A", insertText = " -- done", line = "ship the cache fix", hint = "press `A`, then type ` -- done`" },
    { command = "I", insertText = "local ", line = "count = get_total()", hint = "press `I`, then type `local `" },
    { command = "A", insertText = ";", line = "return status", hint = "press `A`, then type `;`" },
    { command = "I", insertText = "# ", line = "write release notes", hint = "press `I`, then type `# `" },
    { command = "A", insertText = ".", line = "The migration is safe", hint = "press `A`, then type `.`" },
}

local function expectedLine(round)
    if round.command == "I" then
        return round.insertText .. round.line
    end

    return round.line .. round.insertText
end

function _G.VimBeBetterLineEndsTrack(key)
    if currentLineEndsRound == nil then
        return key
    end

    return currentLineEndsRound:trackKey(key)
end

local LineEnds = {}

function LineEnds:new(difficulty, window)
    log.info("NewLineEnds", difficulty, window)
    local round = {
        window = window,
        difficulty = difficulty,
    }

    self.__index = self
    return setmetatable(round, self)
end

function LineEnds:getInstructions()
    if currentLineEndsRound ~= nil and currentLineEndsRound.config ~= nil then
        return {
            string.format('type "%s" with %s', currentLineEndsRound.config.insertText, currentLineEndsRound.config.command),
            "use I for the beginning and A for the end",
        }
    end

    return instructions
end

function LineEnds:getConfig()
    local round = rounds[math.random(#rounds)]
    local cursorCol = math.random(1, #round.line - 1)

    self.config = {
        roundTime = GameUtils.difficultyToTime[self.difficulty],
        description = string.format(
            'type "%s" at the %s of the line',
            round.insertText,
            round.command == "I" and "beginning" or "end"
        ),
        hint = round.hint,
        command = round.command,
        insertText = round.insertText,
        line = round.line,
        expected = expectedLine(round),
        cursorCol = cursorCol,
        canEndRound = true,
    }
    self.usedCommand = false
    self.failed = false
    currentLineEndsRound = self
    self:attachKeyMaps()

    return self.config
end

function LineEnds:setEndRoundCallback(endRound)
    self.endRound = endRound
end

function LineEnds:attachKeyMaps()
    local bufnr = self.window.buffer.bufh

    for idx = 1, #trackedKeys do
        local key = trackedKeys[idx]
        local rhs = string.format('v:lua.VimBeBetterLineEndsTrack("%s")', key)

        vim.api.nvim_buf_set_keymap(bufnr, "n", key, rhs, { expr = true, noremap = true, silent = true })
    end
end

function LineEnds:cleanup()
    if currentLineEndsRound == self then
        currentLineEndsRound = nil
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

function LineEnds:fail(reason)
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

function LineEnds:failureReason(key)
    local command = self.config.command

    if key == command then
        return nil
    end

    if key == "I" or key == "A" then
        if command == "I" then
            return "The target belongs at the beginning of the line. Use I, not A."
        end

        return "The target belongs at the end of the line. Use A, not I."
    end

    if key == "i" or key == "a" then
        return string.format("%s inserts relative to the cursor. Use %s to jump straight to the line edge and insert.", key, command)
    end

    if key == "0" or key == "^" or key == "<Home>" then
        return string.format("Don't move to the beginning and then insert. Use %s in one keypress.", command)
    end

    if key == "$" or key == "<End>" then
        return string.format("Don't move to the end and then append. Use %s in one keypress.", command)
    end

    return string.format("Don't walk the cursor to the line edge. Use %s directly.", command)
end

function LineEnds:trackKey(key)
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

function LineEnds:isValidPartial(line)
    local baseLine = self.config.line
    local insertText = self.config.insertText

    if self.config.command == "I" then
        if string.sub(line, -#baseLine) ~= baseLine then
            return false
        end

        local typed = string.sub(line, 1, #line - #baseLine)
        return string.sub(insertText, 1, #typed) == typed
    end

    if string.sub(line, 1, #baseLine) ~= baseLine then
        return false
    end

    local typed = string.sub(line, #baseLine + 1)
    return string.sub(insertText, 1, #typed) == typed
end

function LineEnds:checkForWin()
    local lines = self.window.buffer:getGameLines()
    local trimmed = GameUtils.trimLines(lines)
    local concatenated = table.concat(GameUtils.filterEmptyLines(trimmed), "")

    if concatenated == self.config.expected then
        if not self.usedCommand then
            self:fail(string.format("Inserted the text, but not with %s.", self.config.command))
            return false
        end

        vim.cmd("stopinsert")
        return true
    end

    if concatenated ~= self.config.line then
        if not self.usedCommand then
            self:fail(string.format("Use %s before typing the target text.", self.config.command))
        elseif not self:isValidPartial(concatenated) then
            self:fail(string.format('Type exactly "%s" after pressing %s.', self.config.insertText, self.config.command))
        end
    end

    return false
end

function LineEnds:render()
    local lines = GameUtils.createEmpty(gameLineCount)
    local cursorIdx = 5

    lines[5] = self.config.line

    return lines, cursorIdx, self.config.cursorCol
end

function LineEnds:name()
    return "line-ends"
end

return LineEnds
