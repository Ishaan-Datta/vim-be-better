local GameUtils = require("vim-be-better.game-utils")
local log = require("vim-be-better.log")

local replacement = "bar"

local instructions = {
    "complete the requested word or paragraph text-object edit efficiently",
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
    "p",
}
local currentTextObjectsRound = nil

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

local function wordRound(scope, object, name, line, expectedDelete, expectedChange)
    local rounds = {}

    for _, operator in ipairs({ "d", "c" }) do
        local expectedLine = operator == "d" and expectedDelete or expectedChange
        local action = operator == "d" and "delete" or "change"
        local scopeName = scope == "i" and "inside" or "around"
        local description = string.format("%s %s the %s", action, scopeName, name)

        if operator == "c" then
            description = description .. " to " .. replacement
        end

        local command = operator .. scope .. object
        table.insert(rounds, {
            operator = operator,
            scope = scope,
            object = object,
            name = name,
            kind = "word",
            lines = { "", "", "", "", line },
            expected = { "", "", "", "", expectedLine },
            partials = {
                { "", "", "", "", expectedChange },
            },
            description = description,
            hint = operator == "c"
                and string.format("use `%s`, then type `%s`", command, replacement)
                or string.format("use `%s`", command),
            cursorLine = 5,
            cursorCol = 7,
        })
    end

    return rounds
end

local function paragraphRound(scope)
    local rounds = {}
    local name = "paragraph"

    for _, operator in ipairs({ "d", "c" }) do
        local action = operator == "d" and "delete" or "change"
        local scopeName = scope == "i" and "inside" or "around"
        local description = string.format("%s %s the %s", action, scopeName, name)
        local expected
        local partials

        if operator == "d" then
            expected = scope == "i" and { "", "", "tail" } or { "", "tail" }
            partials = {}
        elseif scope == "i" then
            expected = { "", replacement, "", "tail" }
            partials = { expected }
            description = description .. " to " .. replacement
        else
            expected = { "", replacement, "tail" }
            partials = { expected }
            description = description .. " to " .. replacement
        end

        local command = operator .. scope .. "p"
        table.insert(rounds, {
            operator = operator,
            scope = scope,
            object = "p",
            name = name,
            kind = "paragraph",
            lines = { "", "alpha foo", "beta gamma", "", "tail" },
            expected = expected,
            partials = partials,
            description = description,
            hint = operator == "c"
                and string.format("use `%s`, then type `%s`", command, replacement)
                or string.format("use `%s`", command),
            cursorLine = 2,
            cursorCol = 7,
        })
    end

    return rounds
end

local rounds = {}

for _, round in ipairs(wordRound("i", "w", "word", "alpha foo beta", "alpha  beta", "alpha bar beta")) do
    table.insert(rounds, round)
end

for _, round in ipairs(wordRound("a", "w", "word", "alpha foo beta", "alpha beta", "alpha barbeta")) do
    table.insert(rounds, round)
end

for _, round in ipairs(wordRound("i", "W", "WORD", "alpha foo.bar beta", "alpha  beta", "alpha bar beta")) do
    table.insert(rounds, round)
end

for _, round in ipairs(wordRound("a", "W", "WORD", "alpha foo.bar beta", "alpha beta", "alpha barbeta")) do
    table.insert(rounds, round)
end

for _, round in ipairs(paragraphRound("i")) do
    table.insert(rounds, round)
end

for _, round in ipairs(paragraphRound("a")) do
    table.insert(rounds, round)
end

local function readKey()
    local key = vim.fn.getchar()

    if type(key) == "number" then
        return vim.fn.nr2char(key)
    end

    return key
end

function _G.VimBeBetterTextObjectsTrackOperator(operator, count)
    local scope = readKey()

    if currentTextObjectsRound == nil then
        if scope ~= "i" and scope ~= "a" then
            return operator .. scope
        end

        return operator .. scope .. readKey()
    end

    return currentTextObjectsRound:trackOperator(operator, count, scope)
end

function _G.VimBeBetterTextObjectsTrackKey(key)
    if currentTextObjectsRound == nil then
        return key
    end

    return currentTextObjectsRound:trackKey(key)
end

local TextObjectsRound = {}

function TextObjectsRound:new(difficulty, window)
    log.info("NewTextObjects", difficulty, window)
    local round = {
        window = window,
        difficulty = difficulty,
    }

    self.__index = self
    return setmetatable(round, self)
end

function TextObjectsRound.getInstructions()
    if currentTextObjectsRound ~= nil and currentTextObjectsRound.config ~= nil then
        local roundInstructions = {
            currentTextObjectsRound.config.description,
        }

        if currentTextObjectsRound.difficulty == "easy" then
            table.insert(roundInstructions, string.format("use %s", currentTextObjectsRound:expectedCommand()))
        end

        return roundInstructions
    end

    return instructions
end

function TextObjectsRound:getConfig()
    local round = rounds[math.random(#rounds)]

    self.config = {
        roundTime = GameUtils.difficultyToTime[self.difficulty],
        description = round.description,
        hint = round.hint,
        operator = round.operator,
        scope = round.scope,
        object = round.object,
        name = round.name,
        kind = round.kind,
        lines = copyLines(round.lines),
        expected = copyLines(round.expected),
        partials = round.partials,
        cursorLine = round.cursorLine,
        cursorCol = round.cursorCol,
        canEndRound = true,
    }
    self.usedCommand = false
    self.failed = false
    currentTextObjectsRound = self
    self:attachKeyMaps()

    return self.config
end

function TextObjectsRound:setEndRoundCallback(endRound)
    self.endRound = endRound
end

function TextObjectsRound:attachKeyMaps()
    local bufnr = self.window.buffer.bufh

    for idx = 1, #operatorKeys do
        local key = operatorKeys[idx]
        local rhs = string.format('v:lua.VimBeBetterTextObjectsTrackOperator("%s", v:count)', key)

        vim.api.nvim_buf_set_keymap(bufnr, "n", key, rhs, { expr = true, noremap = true, silent = true })
    end

    for idx = 1, #trackedKeys do
        local key = trackedKeys[idx]
        local rhs = string.format('v:lua.VimBeBetterTextObjectsTrackKey("%s")', key)

        vim.api.nvim_buf_set_keymap(bufnr, "n", key, rhs, { expr = true, noremap = true, silent = true })
    end
end

function TextObjectsRound:cleanup()
    if currentTextObjectsRound == self then
        currentTextObjectsRound = nil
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

function TextObjectsRound:fail(reason)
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

function TextObjectsRound:expectedCommand()
    return self.config.operator .. self.config.scope .. self.config.object
end

function TextObjectsRound:wrongTextObjectReason(actual)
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
        return string.format("Use a text object after %s. Needed: %s", actual.operator, expectedCommand)
    end

    if actual.scope ~= self.config.scope then
        if self.config.scope == "i" then
            return string.format("Use i%s to edit only inside the %s. Needed: %s", self.config.object, self.config.name, expectedCommand)
        end

        return string.format("Use a%s to include the %s boundaries. Needed: %s", self.config.object, self.config.name, expectedCommand)
    end

    if actual.object ~= self.config.object then
        if actual.object ~= nil and actual.object:lower() == self.config.object:lower() and actual.object ~= self.config.object then
            if self.config.object == "W" then
                return string.format("Use %s for a WORD that includes punctuation. Needed: %s", self.config.object, expectedCommand)
            end

            return string.format("Use %s for a regular word. Needed: %s", self.config.object, expectedCommand)
        end

        return string.format(
            "Wrong text object %s. Needed: %s",
            actual.operator .. actual.scope .. (actual.object or ""),
            expectedCommand
        )
    end

    return string.format("Use %s directly.", expectedCommand)
end

function TextObjectsRound:trackOperator(operator, count, scope)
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

function TextObjectsRound:trackKey(key)
    if self.config == nil then
        return key
    end

    if key == "i" or key == "a" or key == "I" or key == "A" or key == "o" or key == "O" then
        return self:fail(string.format("Don't enter insert mode manually. Use %s.", self:expectedCommand()))
    end

    if key == "x" or key == "s" or key == "r" or key == "D" or key == "C" or key == "<Del>" or key == "<BS>" then
        return self:fail(
            string.format("Use the text object %s instead of editing manually.", self:expectedCommand())
        )
    end

    return self:fail(
        string.format("Don't move before editing. Use %s directly from the cursor.", self:expectedCommand())
    )
end

function TextObjectsRound:isValidPartial(lines)
    if self.config.operator ~= "c" then
        return false
    end

    for partialIdx = 1, #self.config.partials do
        local partial = self.config.partials[partialIdx]

        for idx = 0, #replacement do
            local candidate = copyLines(partial)
            for lineIdx = 1, #candidate do
                candidate[lineIdx] = candidate[lineIdx]:gsub(replacement, string.sub(replacement, 1, idx), 1)
            end

            if linesEqual(lines, candidate) then
                return true
            end
        end
    end

    return false
end

function TextObjectsRound:checkForWin()
    local lines = self.window.buffer:getGameLines()

    log.info("TextObjectsRound:checkForWin", vim.inspect(lines))

    if linesEqual(lines, self.config.expected) then
        if not self.usedCommand then
            self:fail(string.format("Made the edit, but not with %s.", self:expectedCommand()))
            return false
        end

        vim.cmd("stopinsert")
        return true
    end

    if not linesEqual(lines, self.config.lines) then
        if not self.usedCommand then
            self:fail(string.format("Use %s before changing the text.", self:expectedCommand()))
        elseif not self:isValidPartial(lines) then
            self:fail(string.format("Edited the wrong text. Needed: %s", self:expectedCommand()))
        end
    end

    return false
end

function TextObjectsRound:render()
    return copyLines(self.config.lines), self.config.cursorLine, self.config.cursorCol
end

function TextObjectsRound.name()
    return "text-objects"
end

return TextObjectsRound
