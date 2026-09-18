local GameUtils = require("vim-be-better.game-utils")
local log = require("vim-be-better.log")

local replacement = "bar"

local instructions = {
    "complete the requested operator-pending or visual hybrid motion",
    "change rounds replace the target with bar",
}

local operatorKeys = { "d", "c", "y" }
local trackedKeys = {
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
    "f",
    "F",
    "t",
    "T",
    "x",
    "s",
    "r",
    "i",
    "a",
    "I",
    "A",
    "D",
    "C",
    "o",
    "O",
    "<Del>",
    "<BS>",
    "<Left>",
    "<Right>",
    "<Up>",
    "<Down>",
}
local visualTextObjectKeys = { "i", "a" }
local currentHybridMotionsRound = nil

local rounds = {
    {
        description = "change through the word, then type bar",
        hint = "use `cw`, then type `bar`",
        command = "cw",
        operator = "c",
        motion = "w",
        line = "alpha foo beta",
        expected = "alpha bar beta",
        cursorCol = 6,
        kind = "change",
    },
    {
        description = "delete through the next (",
        hint = "use `df(` to include the parenthesis in the deletion",
        command = "df(",
        operator = "d",
        motion = "f",
        char = "(",
        line = "call alpha(beta)",
        expected = "beta)",
        cursorCol = 0,
        kind = "edit",
    },
    {
        description = "delete until before the next (",
        hint = "use `dt(` to stop before the parenthesis",
        command = "dt(",
        operator = "d",
        motion = "t",
        char = "(",
        line = "call alpha(beta)",
        expected = "(beta)",
        cursorCol = 0,
        kind = "edit",
    },
    {
        description = "delete back through the previous (",
        hint = "use `dF(` to delete backward through the parenthesis",
        command = "dF(",
        operator = "d",
        motion = "F",
        char = "(",
        line = "alpha (beta) tail",
        expected = "alpha tail",
        cursorCol = 13,
        kind = "edit",
    },
    {
        description = "delete back until after the previous (",
        hint = "use `dT(` to delete backward without deleting the parenthesis",
        command = "dT(",
        operator = "d",
        motion = "T",
        char = "(",
        line = "alpha (beta) tail",
        expected = "alpha (tail",
        cursorCol = 13,
        kind = "edit",
    },
    {
        description = "yank until before the next (",
        hint = "use `yt(` to yank up to, but not including, the parenthesis",
        command = "yt(",
        operator = "y",
        motion = "t",
        char = "(",
        line = "call alpha(beta)",
        expected = "call alpha(beta)",
        cursorCol = 5,
        kind = "yank",
    },
    {
        description = "visually select inside braces",
        hint = "use `vi}` to select the text inside the braces",
        command = "vi}",
        visualScope = "i",
        visualObject = "}",
        lines = { "", "value = {alpha beta};", "", "", "" },
        expected = { "", "value = {alpha beta};", "", "", "" },
        cursorLine = 2,
        cursorCol = 10,
        kind = "visual",
    },
}

local function copyLines(lines)
    local copied = {}

    for idx = 1, #lines do
        copied[idx] = lines[idx]
    end

    return copied
end

local function linesEqual(a, b)
    if #a ~= #b then
        return false
    end

    for idx = 1, #a do
        if a[idx] ~= b[idx] then
            return false
        end
    end

    return true
end

local function readKey()
    local key = vim.fn.getchar()

    if type(key) == "number" then
        return vim.fn.nr2char(key)
    end

    return key
end

local function commandForActual(actual)
    local command = actual.operator .. actual.motion

    if actual.char ~= nil then
        command = command .. actual.char
    end

    return command
end

function _G.VimBeBetterHybridMotionsTrackOperator(operator, count)
    local motion = readKey()
    local char = nil

    if motion == "f" or motion == "F" or motion == "t" or motion == "T" then
        char = readKey()
    end

    if currentHybridMotionsRound == nil then
        return operator .. motion .. (char or "")
    end

    return currentHybridMotionsRound:trackOperator(operator, count, motion, char)
end

function _G.VimBeBetterHybridMotionsTrackVisualStart()
    if currentHybridMotionsRound == nil then
        return "v"
    end

    return currentHybridMotionsRound:trackVisualStart()
end

function _G.VimBeBetterHybridMotionsTrackVisualTextObject(scope)
    local object = readKey()

    if currentHybridMotionsRound == nil then
        return scope .. object
    end

    return currentHybridMotionsRound:trackVisualTextObject(scope, object)
end

function _G.VimBeBetterHybridMotionsTrackKey(key)
    if currentHybridMotionsRound == nil then
        return key
    end

    return currentHybridMotionsRound:trackKey(key)
end

local HybridMotions = {}

function HybridMotions:new(difficulty, window)
    log.info("NewHybridMotions", difficulty, window)
    local round = {
        window = window,
        difficulty = difficulty,
    }

    self.__index = self
    return setmetatable(round, self)
end

function HybridMotions.getInstructions()
    if currentHybridMotionsRound ~= nil and currentHybridMotionsRound.config ~= nil then
        local roundInstructions = {
            currentHybridMotionsRound.config.description,
        }

        if currentHybridMotionsRound.difficulty == "easy" then
            table.insert(roundInstructions, string.format("use %s", currentHybridMotionsRound.config.command))
        end

        return roundInstructions
    end

    return instructions
end

function HybridMotions:getConfig()
    local round = rounds[math.random(#rounds)]
    local lines = round.lines or { "", "", "", "", round.line }
    local expected = round.expected

    if type(expected) == "string" then
        expected = { "", "", "", "", expected }
    end

    self.config = {
        roundTime = GameUtils.difficultyToTime[self.difficulty],
        description = round.description,
        hint = round.hint,
        command = round.command,
        operator = round.operator,
        motion = round.motion,
        char = round.char,
        visualScope = round.visualScope,
        visualObject = round.visualObject,
        kind = round.kind,
        lines = copyLines(lines),
        expected = copyLines(expected),
        cursorLine = round.cursorLine or 5,
        cursorCol = round.cursorCol,
        canEndRound = true,
    }
    self.usedCommand = false
    self.failed = false
    currentHybridMotionsRound = self
    self:attachKeyMaps()

    return self.config
end

function HybridMotions:setEndRoundCallback(endRound)
    self.endRound = endRound
end

function HybridMotions:attachKeyMaps()
    local bufnr = self.window.buffer.bufh

    for idx = 1, #operatorKeys do
        local key = operatorKeys[idx]
        local rhs = string.format('v:lua.VimBeBetterHybridMotionsTrackOperator("%s", v:count)', key)

        vim.api.nvim_buf_set_keymap(bufnr, "n", key, rhs, { expr = true, noremap = true, silent = true })
    end

    vim.api.nvim_buf_set_keymap(
        bufnr,
        "n",
        "v",
        "v:lua.VimBeBetterHybridMotionsTrackVisualStart()",
        { expr = true, noremap = true, silent = true }
    )

    for idx = 1, #visualTextObjectKeys do
        local key = visualTextObjectKeys[idx]
        local rhs = string.format('v:lua.VimBeBetterHybridMotionsTrackVisualTextObject("%s")', key)

        vim.api.nvim_buf_set_keymap(bufnr, "x", key, rhs, { expr = true, noremap = true, silent = true })
    end

    for idx = 1, #trackedKeys do
        local key = trackedKeys[idx]
        local rhs = string.format('v:lua.VimBeBetterHybridMotionsTrackKey("%s")', key)

        vim.api.nvim_buf_set_keymap(bufnr, "n", key, rhs, { expr = true, noremap = true, silent = true })
    end
end

function HybridMotions:cleanup()
    if currentHybridMotionsRound == self then
        currentHybridMotionsRound = nil
    end

    if self.window == nil or self.window.buffer == nil then
        return
    end

    local bufnr = self.window.buffer.bufh

    if bufnr == 0 or not vim.api.nvim_buf_is_valid(bufnr) then
        return
    end

    for idx = 1, #operatorKeys do
        pcall(vim.api.nvim_buf_del_keymap, bufnr, "n", operatorKeys[idx])
    end

    pcall(vim.api.nvim_buf_del_keymap, bufnr, "n", "v")

    for idx = 1, #visualTextObjectKeys do
        pcall(vim.api.nvim_buf_del_keymap, bufnr, "x", visualTextObjectKeys[idx])
    end

    for idx = 1, #trackedKeys do
        pcall(vim.api.nvim_buf_del_keymap, bufnr, "n", trackedKeys[idx])
    end
end

function HybridMotions:fail(reason)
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

function HybridMotions:succeed()
    if self.endRound ~= nil then
        vim.schedule(function()
            if self.endRound ~= nil then
                if self.config ~= nil and self.config.kind == "visual" then
                    local esc = vim.api.nvim_replace_termcodes("<Esc>", true, false, true)
                    vim.api.nvim_feedkeys(esc, "n", false)
                end

                self.endRound(true)
            end
        end)
    end
end

function HybridMotions:wrongOperatorReason(actual)
    local expectedCommand = self.config.command
    local actualCommand = commandForActual(actual)

    if self.config.kind == "visual" then
        return string.format(
            "Use visual selection %s, not %s. Needed: %s",
            expectedCommand,
            actualCommand,
            expectedCommand
        )
    end

    if actual.operator ~= self.config.operator then
        if self.config.operator == "c" then
            return string.format(
                "Use c to change and type %s, not %s. Needed: %s",
                replacement,
                actual.operator,
                expectedCommand
            )
        end

        if self.config.operator == "y" then
            return string.format(
                "Use y to yank without changing the text, not %s. Needed: %s",
                actual.operator,
                expectedCommand
            )
        end

        return string.format("Use d to delete, not %s. Needed: %s", actual.operator, expectedCommand)
    end

    if actual.motion ~= self.config.motion then
        if
            (self.config.motion == "f" or self.config.motion == "F")
            and (actual.motion == "t" or actual.motion == "T")
        then
            return string.format(
                "Use %s to include the searched character. Needed: %s",
                self.config.motion,
                expectedCommand
            )
        end

        if
            (self.config.motion == "t" or self.config.motion == "T")
            and (actual.motion == "f" or actual.motion == "F")
        then
            return string.format(
                "Use %s to stop before the searched character. Needed: %s",
                self.config.motion,
                expectedCommand
            )
        end

        if
            (self.config.motion == "F" or self.config.motion == "T")
            and (actual.motion == "f" or actual.motion == "t")
        then
            return string.format("The target is behind the cursor. Needed: %s", expectedCommand)
        end

        if self.config.motion == "w" and (actual.motion == "b" or actual.motion == "e") then
            return string.format("Use w with c for this change. Needed: %s", expectedCommand)
        end

        return string.format("Wrong motion %s. Needed: %s", actualCommand, expectedCommand)
    end

    if actual.char ~= self.config.char then
        return string.format(
            "Search for %s, not %s. Needed: %s",
            self.config.char,
            actual.char or actual.motion,
            expectedCommand
        )
    end

    return string.format("Use %s directly.", expectedCommand)
end

function HybridMotions:trackOperator(operator, count, motion, char)
    if self.config == nil then
        return operator .. motion .. (char or "")
    end

    if count ~= nil and count > 0 then
        return self:fail(string.format("Don't use counts for this round. Needed: %s", self.config.command))
    end

    local actual = {
        operator = operator,
        motion = motion,
        char = char,
    }

    if
        self.config.kind == "visual"
        or actual.operator ~= self.config.operator
        or actual.motion ~= self.config.motion
        or actual.char ~= self.config.char
    then
        return self:fail(self:wrongOperatorReason(actual))
    end

    self.usedCommand = true

    if self.config.kind == "yank" then
        self:succeed()
    end

    return operator .. motion .. (char or "")
end

function HybridMotions:trackVisualStart()
    if self.config == nil then
        return "v"
    end

    if self.config.kind ~= "visual" then
        return self:fail(string.format("Use %s, not visual mode.", self.config.command))
    end

    self.startedVisual = true
    return "v"
end

function HybridMotions:trackVisualTextObject(scope, object)
    if self.config == nil then
        return scope .. object
    end

    if self.config.kind ~= "visual" then
        return self:fail(string.format("Use %s, not a visual text object.", self.config.command))
    end

    if not self.startedVisual then
        return self:fail(string.format("Start visual mode first. Needed: %s", self.config.command))
    end

    if scope ~= self.config.visualScope or object ~= self.config.visualObject then
        return self:fail(
            string.format("Wrong visual text object v%s%s. Needed: %s", scope, object, self.config.command)
        )
    end

    self.usedCommand = true
    self:succeed()
    return scope .. object
end

function HybridMotions:trackKey(key)
    if self.config == nil then
        return key
    end

    if key == "i" or key == "a" or key == "I" or key == "A" or key == "o" or key == "O" then
        return self:fail(string.format("Don't enter insert mode manually. Use %s.", self.config.command))
    end

    if key == "x" or key == "s" or key == "r" or key == "D" or key == "C" or key == "<Del>" or key == "<BS>" then
        return self:fail(string.format("Use the hybrid command %s instead of editing manually.", self.config.command))
    end

    return self:fail(
        string.format("Don't move before the command. Use %s directly from the cursor.", self.config.command)
    )
end

function HybridMotions:isValidPartial(lines)
    if self.config.kind ~= "change" then
        return false
    end

    for idx = 0, #replacement do
        local candidate = copyLines(self.config.expected)
        candidate[5] = candidate[5]:gsub(replacement, string.sub(replacement, 1, idx), 1)

        if linesEqual(lines, candidate) then
            return true
        end
    end

    return false
end

function HybridMotions:checkForWin()
    local lines = self.window.buffer:getGameLines()

    log.info("HybridMotions:checkForWin", vim.inspect(lines))

    if linesEqual(lines, self.config.expected) then
        if not self.usedCommand then
            self:fail(string.format("Made the edit, but not with %s.", self.config.command))
            return false
        end

        vim.cmd("stopinsert")
        return self.config.kind ~= "yank" and self.config.kind ~= "visual"
    end

    if not linesEqual(lines, self.config.lines) then
        if not self.usedCommand then
            self:fail(string.format("Use %s before changing the text.", self.config.command))
        elseif not self:isValidPartial(lines) then
            self:fail(string.format("Edited the wrong text. Needed: %s", self.config.command))
        end
    end

    return false
end

function HybridMotions:render()
    return copyLines(self.config.lines), self.config.cursorLine, self.config.cursorCol
end

function HybridMotions.name()
    return "hybrid-motions"
end

return HybridMotions
