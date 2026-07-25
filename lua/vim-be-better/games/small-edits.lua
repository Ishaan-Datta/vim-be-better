local GameUtils = require("vim-be-better.game-utils")
local log = require("vim-be-better.log")

local gameLineCount = 5

local instructions = {
    "make the requested small edit efficiently",
    "use s, x, r<char>, <C-a>, or <C-x>",
}

local replaceKeys = { "r" }
local trackedKeys = { "s", "x", "<C-a>", "<C-x>", "i", "a", "I", "A", "c", "d", "<Del>", "<BS>", "h", "j", "k", "l", "w", "e", "b", "W", "E", "B", "0", "^", "$", "<Left>", "<Right>", "<Up>", "<Down>" }
local currentSmallEditsRound = nil

local rounds = {
    {
        description = 'delete "z" with x',
        command = "x",
        line = "remove z now",
        expected = "remove  now",
        cursorCol = 7,
    },
    {
        description = 'replace "." with ";" using r;',
        command = "r",
        replaceChar = ";",
        line = "return status.",
        expected = "return status;",
        cursorCol = 13,
    },
    {
        description = 'replace "x" with "Z" using rZ',
        command = "r",
        replaceChar = "Z",
        line = "mark x done",
        expected = "mark Z done",
        cursorCol = 5,
    },
    {
        description = 'replace "x" with "total" using s',
        command = "s",
        insertText = "total",
        line = "let x = value",
        expected = "let total = value",
        cursorCol = 4,
    },
    {
        description = 'replace "?" with "done" using s',
        command = "s",
        insertText = "done",
        line = "status ? now",
        expected = "status done now",
        cursorCol = 7,
    },
    {
        description = "increment 8 with <C-a>",
        command = "<C-a>",
        line = "version 8 ready",
        expected = "version 9 ready",
        cursorCol = 0,
    },
    {
        description = "decrement 8 with <C-x>",
        command = "<C-x>",
        line = "version 8 ready",
        expected = "version 7 ready",
        cursorCol = 0,
    },
}

local function commandForRound(round)
    if round.command == "r" then
        return "r" .. round.replaceChar
    end

    return round.command
end

local function readReplaceChar()
    local char = vim.fn.getchar()

    if type(char) == "number" then
        return vim.fn.nr2char(char)
    end

    return char
end

local function replaceAt(line, cursorCol, text)
    local before = string.sub(line, 1, cursorCol)
    local after = string.sub(line, cursorCol + 2)

    return before .. text .. after
end

local function keyReturn(key)
    if key == "ctrl-a" then
        key = "<C-a>"
    elseif key == "ctrl-x" then
        key = "<C-x>"
    end

    if key == "<C-a>" or key == "<C-x>" then
        return vim.api.nvim_replace_termcodes(key, true, false, true)
    end

    return key
end

local function normalizeKey(key)
    if key == "ctrl-a" or key == "\001" then
        return "<C-a>"
    end

    if key == "ctrl-x" or key == "\024" then
        return "<C-x>"
    end

    return key
end

function _G.VimBeBetterSmallEditsTrackReplace()
    if currentSmallEditsRound == nil then
        return "r" .. readReplaceChar()
    end

    return currentSmallEditsRound:trackReplace()
end

function _G.VimBeBetterSmallEditsTrackKey(key)
    if currentSmallEditsRound == nil then
        return keyReturn(key)
    end

    return currentSmallEditsRound:trackKey(key)
end

local SmallEdits = {}

function SmallEdits:new(difficulty, window)
    log.info("NewSmallEdits", difficulty, window)
    local round = {
        window = window,
        difficulty = difficulty,
    }

    self.__index = self
    return setmetatable(round, self)
end

function SmallEdits:getInstructions()
    if currentSmallEditsRound ~= nil and currentSmallEditsRound.config ~= nil then
        local roundInstructions = {
            currentSmallEditsRound.config.description,
            "use s, x, r<char>, <C-a>, or <C-x>",
        }

        if currentSmallEditsRound.difficulty == "easy" then
            table.insert(roundInstructions, string.format("use %s", currentSmallEditsRound:expectedCommand()))
        end

        return roundInstructions
    end

    return instructions
end

function SmallEdits:getConfig()
    local round = rounds[math.random(#rounds)]

    self.config = {
        roundTime = GameUtils.difficultyToTime[self.difficulty],
        description = round.description,
        command = round.command,
        replaceChar = round.replaceChar,
        insertText = round.insertText,
        line = round.line,
        expected = round.expected,
        cursorCol = round.cursorCol,
        canEndRound = true,
    }
    self.usedCommand = false
    self.failed = false
    currentSmallEditsRound = self
    self:attachKeyMaps()

    return self.config
end

function SmallEdits:setEndRoundCallback(endRound)
    self.endRound = endRound
end

function SmallEdits:attachKeyMaps()
    local bufnr = self.window.buffer.bufh

    for idx = 1, #replaceKeys do
        local key = replaceKeys[idx]

        vim.api.nvim_buf_set_keymap(bufnr, "n", key, "v:lua.VimBeBetterSmallEditsTrackReplace()", { expr = true, noremap = true, silent = true })
    end

    for idx = 1, #trackedKeys do
        local key = trackedKeys[idx]
        local mapKey = key

        if key == "<C-a>" then
            mapKey = "ctrl-a"
        elseif key == "<C-x>" then
            mapKey = "ctrl-x"
        end

        local rhs = string.format('v:lua.VimBeBetterSmallEditsTrackKey("%s")', mapKey)

        vim.api.nvim_buf_set_keymap(bufnr, "n", key, rhs, { expr = true, noremap = true, silent = true })
    end
end

function SmallEdits:cleanup()
    if currentSmallEditsRound == self then
        currentSmallEditsRound = nil
    end

    if self.window == nil or self.window.buffer == nil then
        return
    end

    local bufnr = self.window.buffer.bufh

    if bufnr == 0 or not vim.api.nvim_buf_is_valid(bufnr) then
        return
    end

    for idx = 1, #replaceKeys do
        pcall(vim.api.nvim_buf_del_keymap, bufnr, "n", replaceKeys[idx])
    end

    for idx = 1, #trackedKeys do
        pcall(vim.api.nvim_buf_del_keymap, bufnr, "n", trackedKeys[idx])
    end
end

function SmallEdits:fail(reason)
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

function SmallEdits:expectedCommand()
    return commandForRound(self.config)
end

function SmallEdits:failureReason(key)
    key = normalizeKey(key)

    local expected = self.config.command
    local expectedCommand = self:expectedCommand()

    if key == expected then
        return nil
    end

    if (key == "<C-a>" or key == "<C-x>") and (expected == "<C-a>" or expected == "<C-x>") then
        return string.format("Wrong number direction. Use %s.", expectedCommand)
    end

    if key == "s" and expected == "r" then
        return string.format("Use %s for a one-character replacement; s enters insert mode.", expectedCommand)
    end

    if key == "x" and expected == "r" then
        return string.format("Use %s to replace the character in one command, not x then insert.", expectedCommand)
    end

    if key == "r" and expected == "s" then
        return string.format('Use s because the replacement is "%s", not one character.', self.config.insertText)
    end

    if key == "x" and expected == "s" then
        return string.format("Use s to substitute the character and type %s, not x then insert.", self.config.insertText)
    end

    if key == "s" and expected == "x" then
        return "Use x to delete a single character without entering insert mode."
    end

    if key == "r" and expected == "x" then
        return "Use x to delete the character, not r to replace it."
    end

    if key == "i" or key == "a" or key == "I" or key == "A" then
        return string.format("Don't enter insert mode manually. Use %s.", expectedCommand)
    end

    if key == "c" or key == "d" or key == "<Del>" or key == "<BS>" then
        return string.format("Use the small-edit command %s instead of a larger edit.", expectedCommand)
    end

    return string.format("Don't move before editing. Use %s directly from the cursor.", expectedCommand)
end

function SmallEdits:trackReplace()
    local char = readReplaceChar()

    if self.config == nil then
        return "r" .. char
    end

    if self.config.command ~= "r" then
        return self:fail(self:failureReason("r"))
    end

    if char ~= self.config.replaceChar then
        return self:fail(string.format("Replace with %s using %s, not r%s.", self.config.replaceChar, self:expectedCommand(), char))
    end

    self.usedCommand = true
    return "r" .. char
end

function SmallEdits:trackKey(key)
    key = normalizeKey(key)

    if self.config == nil then
        return keyReturn(key)
    end

    local reason = self:failureReason(key)

    if reason ~= nil then
        return self:fail(reason)
    end

    self.usedCommand = true
    return keyReturn(key)
end

function SmallEdits:isValidPartial(line)
    if self.config.command ~= "s" then
        return false
    end

    if line == self.config.line then
        return true
    end

    local baseLine = self.config.line
    local insertText = self.config.insertText
    local cursorCol = self.config.cursorCol
    local prefixLen = #line - (#baseLine - 1)

    if prefixLen < 0 or prefixLen > #insertText then
        return false
    end

    local typed = string.sub(insertText, 1, prefixLen)

    return line == replaceAt(baseLine, cursorCol, typed)
end

function SmallEdits:checkForWin()
    local lines = self.window.buffer:getGameLines()
    local trimmed = GameUtils.trimLines(lines)
    local concatenated = table.concat(GameUtils.filterEmptyLines(trimmed), "")

    if concatenated == self.config.expected then
        if not self.usedCommand then
            self:fail(string.format("Made the edit, but not with %s.", self:expectedCommand()))
            return false
        end

        vim.cmd("stopinsert")
        return true
    end

    if concatenated ~= self.config.line then
        if not self.usedCommand then
            self:fail(string.format("Use %s before changing the text.", self:expectedCommand()))
        elseif not self:isValidPartial(concatenated) then
            self:fail(string.format("Edited the wrong text. Needed: %s", self:expectedCommand()))
        end
    end

    return false
end

function SmallEdits:render()
    local lines = GameUtils.createEmpty(gameLineCount)

    lines[5] = self.config.line

    return lines, 5, self.config.cursorCol
end

function SmallEdits:name()
    return "small-edits"
end

return SmallEdits
