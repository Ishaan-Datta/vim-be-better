local GameUtils = require("vim-be-better.game-utils")
local log = require("vim-be-better.log")

local gameLineCount = 5
local replacement = "bar"

local instructions = {
    "complete the requested quote text-object edit efficiently",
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
    "'",
    '"',
}
local currentQuotesRound = nil

local quoteTextObjects = {
    { object = '"', name = "double quote" },
    { object = "'", name = "single quote" },
}

local rounds = {}

local function lineWithText(round, text)
    if round.scope == "i" then
        return "value = " .. round.object .. text .. round.object .. ";"
    end

    return "value =" .. text .. ";"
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

for quoteIdx = 1, #quoteTextObjects do
    local quote = quoteTextObjects[quoteIdx]

    for _, operator in ipairs({ "d", "c" }) do
        for _, scope in ipairs({ "i", "a" }) do
            local round = {
                operator = operator,
                scope = scope,
                object = quote.object,
                name = quote.name,
            }
            round.line = "value = " .. round.object .. "foo" .. round.object .. ";"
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

function _G.VimBeBetterQuotesTrackOperator(operator, count)
    local scope = readKey()

    if currentQuotesRound == nil then
        if scope ~= "i" and scope ~= "a" then
            return operator .. scope
        end

        return operator .. scope .. readKey()
    end

    return currentQuotesRound:trackOperator(operator, count, scope)
end

function _G.VimBeBetterQuotesTrackKey(key)
    if currentQuotesRound == nil then
        return key
    end

    return currentQuotesRound:trackKey(key)
end

local QuotesRound = {}

function QuotesRound:new(difficulty, window)
    log.info("NewQuotes", difficulty, window)
    local round = {
        window = window,
        difficulty = difficulty,
    }

    self.__index = self
    return setmetatable(round, self)
end

function QuotesRound.getInstructions()
    if currentQuotesRound ~= nil and currentQuotesRound.config ~= nil then
        local roundInstructions = {
            currentQuotesRound.config.description,
        }

        if currentQuotesRound.difficulty == "easy" then
            table.insert(roundInstructions, string.format("use %s", currentQuotesRound:expectedCommand()))
        end

        return roundInstructions
    end

    return instructions
end

function QuotesRound:getConfig()
    local round = rounds[math.random(#rounds)]

    self.config = {
        roundTime = GameUtils.difficultyToTime[self.difficulty],
        description = round.description,
        hint = round.hint,
        operator = round.operator,
        scope = round.scope,
        object = round.object,
        name = round.name,
        line = round.line,
        expected = round.expected,
        cursorCol = 9,
        canEndRound = true,
    }
    self.usedCommand = false
    self.failed = false
    currentQuotesRound = self
    self:attachKeyMaps()

    return self.config
end

function QuotesRound:setEndRoundCallback(endRound)
    self.endRound = endRound
end

function QuotesRound:attachKeyMaps()
    local bufnr = self.window.buffer.bufh

    for idx = 1, #operatorKeys do
        local key = operatorKeys[idx]
        local rhs = string.format('v:lua.VimBeBetterQuotesTrackOperator("%s", v:count)', key)

        vim.api.nvim_buf_set_keymap(bufnr, "n", key, rhs, { expr = true, noremap = true, silent = true })
    end

    for idx = 1, #trackedKeys do
        local key = trackedKeys[idx]
        local rhs = "v:lua.VimBeBetterQuotesTrackKey(" .. string.format("%q", key) .. ")"

        vim.api.nvim_buf_set_keymap(bufnr, "n", key, rhs, { expr = true, noremap = true, silent = true })
    end
end

function QuotesRound:cleanup()
    if currentQuotesRound == self then
        currentQuotesRound = nil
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

function QuotesRound:fail(reason)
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

function QuotesRound:expectedCommand()
    return self.config.operator .. self.config.scope .. self.config.object
end

function QuotesRound:wrongTextObjectReason(actual)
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
        return string.format("Use a quote text object after %s. Needed: %s", actual.operator, expectedCommand)
    end

    if actual.scope ~= self.config.scope then
        if self.config.scope == "i" then
            return string.format(
                "Use i%s to keep the surrounding quotes. Needed: %s",
                self.config.object,
                expectedCommand
            )
        end

        return string.format(
            "Use a%s to include the surrounding quotes. Needed: %s",
            self.config.object,
            expectedCommand
        )
    end

    if actual.object ~= self.config.object then
        return string.format(
            "Wrong quote text object %s. Needed: %s",
            actual.operator .. actual.scope .. actual.object,
            expectedCommand
        )
    end

    return string.format("Use %s directly.", expectedCommand)
end

function QuotesRound:trackOperator(operator, count, scope)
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

function QuotesRound:trackKey(key)
    if self.config == nil then
        return key
    end

    if key == "i" or key == "a" or key == "I" or key == "A" or key == "o" or key == "O" then
        return self:fail(string.format("Don't enter insert mode manually. Use %s.", self:expectedCommand()))
    end

    if key == "x" or key == "s" or key == "r" or key == "D" or key == "C" or key == "<Del>" or key == "<BS>" then
        return self:fail(
            string.format("Use the quote text object %s instead of editing manually.", self:expectedCommand())
        )
    end

    if key == "%" then
        return self:fail(string.format("Don't jump before editing. Needed: %s", self:expectedCommand()))
    end

    return self:fail(
        string.format("Don't move before editing. Use %s directly from the cursor.", self:expectedCommand())
    )
end

function QuotesRound:lineForReplacement(text)
    if self.config.scope == "i" then
        return "value = " .. self.config.object .. text .. self.config.object .. ";"
    end

    return "value =" .. text .. ";"
end

function QuotesRound:isValidPartial(line)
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

function QuotesRound:checkForWin()
    local lines = self.window.buffer:getGameLines()
    local trimmed = GameUtils.trimLines(lines)
    local concatenated = table.concat(GameUtils.filterEmptyLines(trimmed), "")

    log.info("QuotesRound:checkForWin", vim.inspect(concatenated))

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

function QuotesRound:render()
    local lines = GameUtils.createEmpty(gameLineCount)

    lines[5] = self.config.line

    return lines, 5, self.config.cursorCol
end

function QuotesRound.name()
    return "ci\""
end

return QuotesRound
