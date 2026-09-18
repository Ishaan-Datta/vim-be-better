local GameUtils = require("vim-be-better.game-utils")
local log = require("vim-be-better.log")

local gameLineCount = 5
local replacement = "bar"

local instructions = {
    "complete the requested bracket text-object edit efficiently",
    "change rounds replace the target with bar",
}

local operatorKeys = { "d", "c" }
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
    "%",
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
    "{",
    "}",
    "(",
    ")",
    "[",
    "]",
    "<",
    ">",
}
local currentCiRound = nil

local bracketTextObjects = {
    { object = "{", open = "{", close = "}", name = "brace" },
    { object = "}", open = "{", close = "}", name = "brace" },
    { object = "(", open = "(", close = ")", name = "parenthesis" },
    { object = ")", open = "(", close = ")", name = "parenthesis" },
    { object = "[", open = "[", close = "]", name = "bracket" },
    { object = "]", open = "[", close = "]", name = "bracket" },
    { object = "<", open = "<", close = ">", name = "angle bracket" },
    { object = ">", open = "<", close = ">", name = "angle bracket" },
}

local rounds = {}

local function lineWithText(round, text)
    if round.scope == "i" then
        return "value = " .. round.open .. text .. round.close .. ";"
    end

    return "value = " .. text .. ";"
end

local function descriptionForRound(round)
    local action = round.operator == "d" and "delete" or "change"
    local scope = round.scope == "i" and "inside" or "around"
    local description = string.format("%s %s the %s", action, scope, round.name)

    if round.operator == "c" then
        description = description .. " to " .. replacement
    end

    return description
end

for bracketIdx = 1, #bracketTextObjects do
    local bracket = bracketTextObjects[bracketIdx]

    for _, operator in ipairs({ "d", "c" }) do
        for _, scope in ipairs({ "i", "a" }) do
            local round = {
                operator = operator,
                scope = scope,
                object = bracket.object,
                open = bracket.open,
                close = bracket.close,
                name = bracket.name,
            }
            round.line = "value = " .. round.open .. "foo" .. round.close .. ";"
            round.expected = operator == "c" and lineWithText(round, replacement) or lineWithText(round, "")
            round.description = descriptionForRound(round)
            local command = round.operator .. round.scope .. round.object
            round.hint = round.operator == "c"
                and string.format("use `%s`, then type `%s`", command, replacement)
                or string.format("use `%s`", command)

            table.insert(rounds, round)
        end
    end
end

local function readKey()
    local key = vim.fn.getchar()

    if type(key) == "number" then
        return vim.fn.nr2char(key)
    end

    return key
end

function _G.VimBeBetterCiTrackOperator(operator, count)
    local scope = readKey()

    if currentCiRound == nil then
        if scope ~= "i" and scope ~= "a" then
            return operator .. scope
        end

        return operator .. scope .. readKey()
    end

    return currentCiRound:trackOperator(operator, count, scope)
end

function _G.VimBeBetterCiTrackKey(key)
    if currentCiRound == nil then
        return key
    end

    return currentCiRound:trackKey(key)
end

local CiRound = {}

function CiRound:new(difficulty, window)
    log.info("NewCi", difficulty, window)
    local round = {
        window = window,
        difficulty = difficulty,
    }

    self.__index = self
    return setmetatable(round, self)
end

function CiRound.getInstructions()
    if currentCiRound ~= nil and currentCiRound.config ~= nil then
        local roundInstructions = {
            currentCiRound.config.description,
        }

        if currentCiRound.difficulty == "easy" then
            table.insert(roundInstructions, string.format("use %s", currentCiRound:expectedCommand()))
        end

        return roundInstructions
    end

    return instructions
end

function CiRound:getConfig()
    local round = rounds[math.random(#rounds)]

    self.config = {
        roundTime = GameUtils.difficultyToTime[self.difficulty],
        description = round.description,
        hint = round.hint,
        operator = round.operator,
        scope = round.scope,
        object = round.object,
        open = round.open,
        close = round.close,
        name = round.name,
        line = round.line,
        expected = round.expected,
        cursorCol = 9,
        canEndRound = true,
    }
    self.usedCommand = false
    self.failed = false
    currentCiRound = self
    self:attachKeyMaps()

    return self.config
end

function CiRound:setEndRoundCallback(endRound)
    self.endRound = endRound
end

function CiRound:attachKeyMaps()
    local bufnr = self.window.buffer.bufh

    for idx = 1, #operatorKeys do
        local key = operatorKeys[idx]
        local rhs = string.format('v:lua.VimBeBetterCiTrackOperator("%s", v:count)', key)

        vim.api.nvim_buf_set_keymap(bufnr, "n", key, rhs, { expr = true, noremap = true, silent = true })
    end

    for idx = 1, #trackedKeys do
        local key = trackedKeys[idx]
        local rhs = string.format('v:lua.VimBeBetterCiTrackKey("%s")', key)

        vim.api.nvim_buf_set_keymap(bufnr, "n", key, rhs, { expr = true, noremap = true, silent = true })
    end
end

function CiRound:cleanup()
    if currentCiRound == self then
        currentCiRound = nil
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

    for idx = 1, #trackedKeys do
        pcall(vim.api.nvim_buf_del_keymap, bufnr, "n", trackedKeys[idx])
    end
end

function CiRound:fail(reason)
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

function CiRound:expectedCommand()
    return self.config.operator .. self.config.scope .. self.config.object
end

function CiRound:wrongTextObjectReason(actual)
    local expectedCommand = self:expectedCommand()

    if actual.operator ~= self.config.operator then
        if self.config.operator == "d" then
            return string.format(
                "Use %s to delete without entering insert mode, not %s. Needed: %s",
                self.config.operator,
                actual.operator,
                expectedCommand
            )
        end

        return string.format(
            "Use %s to change the text object and type %s, not %s. Needed: %s",
            self.config.operator,
            replacement,
            actual.operator,
            expectedCommand
        )
    end

    if actual.scope ~= "i" and actual.scope ~= "a" then
        return string.format("Use a bracket text object after %s. Needed: %s", actual.operator, expectedCommand)
    end

    if actual.scope ~= self.config.scope then
        if self.config.scope == "i" then
            return string.format(
                "Use i%s to keep the surrounding brackets. Needed: %s",
                self.config.object,
                expectedCommand
            )
        end

        return string.format(
            "Use a%s to include the surrounding brackets. Needed: %s",
            self.config.object,
            expectedCommand
        )
    end

    if actual.object ~= self.config.object then
        return string.format(
            "Wrong bracket text object %s. Needed: %s",
            actual.operator .. actual.scope .. actual.object,
            expectedCommand
        )
    end

    return string.format("Use %s directly.", expectedCommand)
end

function CiRound:trackOperator(operator, count, scope)
    if self.config == nil then
        if scope ~= "i" and scope ~= "a" then
            return operator .. scope
        end

        return operator .. scope .. readKey()
    end

    if count ~= nil and count > 0 then
        return self:fail(string.format("Don't use counts for this text object. Needed: %s", self:expectedCommand()))
    end

    local actual = {
        operator = operator,
        scope = scope,
    }

    if scope ~= "i" and scope ~= "a" then
        return self:fail(self:wrongTextObjectReason(actual))
    end

    actual.object = readKey()

    if
        actual.operator ~= self.config.operator
        or actual.scope ~= self.config.scope
        or actual.object ~= self.config.object
    then
        return self:fail(self:wrongTextObjectReason(actual))
    end

    self.usedCommand = true
    return operator .. scope .. actual.object
end

function CiRound:trackKey(key)
    if self.config == nil then
        return key
    end

    if key == "i" or key == "a" or key == "I" or key == "A" or key == "o" or key == "O" then
        return self:fail(string.format("Don't enter insert mode manually. Use %s.", self:expectedCommand()))
    end

    if key == "x" or key == "s" or key == "r" or key == "D" or key == "C" or key == "<Del>" or key == "<BS>" then
        return self:fail(
            string.format("Use the bracket text object %s instead of editing manually.", self:expectedCommand())
        )
    end

    if key == "%" then
        return self:fail(
            string.format(
                "Don't jump between brackets first. Text objects work from inside the pair. Needed: %s",
                self:expectedCommand()
            )
        )
    end

    return self:fail(
        string.format("Don't move before editing. Use %s directly from the cursor.", self:expectedCommand())
    )
end

function CiRound:lineForReplacement(text)
    if self.config.scope == "i" then
        return "value = " .. self.config.open .. text .. self.config.close .. ";"
    end

    return "value = " .. text .. ";"
end

function CiRound:isValidPartial(line)
    if self.config.operator ~= "c" then
        return false
    end

    for idx = 0, #replacement do
        if line == self:lineForReplacement(string.sub(replacement, 1, idx)) then
            return true
        end
    end

    return false
end

function CiRound:checkForWin()
    local lines = self.window.buffer:getGameLines()
    local trimmed = GameUtils.trimLines(lines)
    local concatenated = table.concat(GameUtils.filterEmptyLines(trimmed), "")

    log.info("CiRound:checkForWin", vim.inspect(concatenated))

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

function CiRound:render()
    local lines = GameUtils.createEmpty(gameLineCount)

    lines[5] = self.config.line

    return lines, 5, self.config.cursorCol
end

function CiRound.name()
    return "ci{"
end

return CiRound
