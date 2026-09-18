local GameUtils = require("vim-be-better.game-utils")
local log = require("vim-be-better.log")

local instructions = {
    "delete the target line using structural navigation",
    "use }/{, )/(, ]] / [[, or %, then dd",
}

local motionKeys = { "}", "{", ")", "(", "]]", "[[", "%" }
local trackedKeys = { "dd", "x", "h", "j", "k", "l", "w", "e", "b", "W", "E", "B", "0", "^", "$", "gg", "G", "<Left>", "<Right>", "<Up>", "<Down>" }
local currentStructuralRound = nil

local rounds = {
    {
        description = "delete the blank paragraph separator below",
        hint = "press `}` to reach the next paragraph, then delete the line with `dd`",
        lines = {
            "Intro paragraph.",
            "",
            "Next paragraph starts here.",
            "More text follows.",
        },
        expected = {
            "Intro paragraph.",
            "Next paragraph starts here.",
            "More text follows.",
        },
        cursorLine = 1,
        cursorCol = 0,
        steps = { { key = "}" } },
    },
    {
        description = "delete the blank paragraph separator above",
        hint = "press `{` to reach the previous paragraph, then delete the line with `dd`",
        lines = {
            "Previous paragraph starts here.",
            "More text follows.",
            "",
            "Current paragraph.",
        },
        expected = {
            "Previous paragraph starts here.",
            "More text follows.",
            "Current paragraph.",
        },
        cursorLine = 4,
        cursorCol = 0,
        steps = { { key = "{" } },
    },
    {
        description = "delete the next sentence line",
        hint = "press `)` to reach the next sentence, then delete the line with `dd`",
        lines = {
            "First sentence.",
            "Target sentence.",
            "Tail sentence.",
        },
        expected = {
            "First sentence.",
            "Tail sentence.",
        },
        cursorLine = 1,
        cursorCol = 0,
        steps = { { key = ")" } },
    },
    {
        description = "delete the previous sentence line",
        hint = "press `(` to reach the previous sentence, then delete the line with `dd`",
        lines = {
            "First sentence.",
            "Target sentence.",
            "Tail sentence.",
        },
        expected = {
            "First sentence.",
            "Tail sentence.",
        },
        cursorLine = 3,
        cursorCol = 0,
        steps = { { key = "(" } },
    },
    {
        description = "delete the next section header",
        hint = "press `]]` to reach the next section, then delete the line with `dd`",
        lines = {
            "preamble",
            ".SH Target Section",
            "body",
            ".SH Later Section",
        },
        expected = {
            "preamble",
            "body",
            ".SH Later Section",
        },
        cursorLine = 1,
        cursorCol = 0,
        steps = { { key = "]]" } },
    },
    {
        description = "delete the previous section header",
        hint = "press `[[` to reach the previous section, then delete the line with `dd`",
        lines = {
            ".SH Earlier Section",
            "body",
            ".SH Target Section",
            "tail",
        },
        expected = {
            ".SH Earlier Section",
            "body",
            "tail",
        },
        cursorLine = 4,
        cursorCol = 0,
        steps = { { key = "[[" } },
    },
    {
        description = "delete the matching brace line",
        hint = "press `%` to reach the matching brace, then delete the line with `dd`",
        lines = {
            "if (ready) {",
            "  return ok",
            "} DELETE_ME",
            "tail",
        },
        expected = {
            "if (ready) {",
            "  return ok",
            "tail",
        },
        cursorLine = 1,
        cursorCol = 11,
        steps = { { key = "%" } },
    },
}

local function commandForStep(step)
    return step.key
end

local function commandsForSteps(steps)
    local commands = {}

    for idx = 1, #steps do
        table.insert(commands, commandForStep(steps[idx]))
    end

    table.insert(commands, "dd")

    return table.concat(commands, " then ")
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

function _G.VimBeBetterStructuralTrackMotion(key)
    if currentStructuralRound == nil then
        return key
    end

    return currentStructuralRound:trackMotion(key)
end

function _G.VimBeBetterStructuralTrackKey(key)
    if currentStructuralRound == nil then
        return key
    end

    return currentStructuralRound:trackKey(key)
end

local Structural = {}

function Structural:new(difficulty, window)
    log.info("NewStructural", difficulty, window)
    local round = {
        window = window,
        difficulty = difficulty,
    }

    self.__index = self
    return setmetatable(round, self)
end

function Structural:getInstructions()
    if currentStructuralRound ~= nil and currentStructuralRound.config ~= nil then
        local roundInstructions = {
            currentStructuralRound.config.description,
            "use }/{, )/(, ]] / [[, or %, then dd",
        }

        if currentStructuralRound.difficulty == "easy" then
            table.insert(roundInstructions, string.format("use %s", currentStructuralRound:expectedCommands()))
        end

        return roundInstructions
    end

    return instructions
end

function Structural:getConfig()
    local round = rounds[math.random(#rounds)]

    self.config = {
        roundTime = GameUtils.difficultyToTime[self.difficulty],
        description = round.description,
        hint = round.hint,
        lines = round.lines,
        expected = round.expected,
        cursorLine = round.cursorLine,
        cursorCol = round.cursorCol,
        steps = round.steps,
        canEndRound = true,
    }
    self.motionIdx = 1
    self.usedDelete = false
    self.failed = false
    currentStructuralRound = self
    self:attachKeyMaps()

    return self.config
end

function Structural:setEndRoundCallback(endRound)
    self.endRound = endRound
end

function Structural:attachKeyMaps()
    local bufnr = self.window.buffer.bufh

    for idx = 1, #motionKeys do
        local key = motionKeys[idx]
        local rhs = string.format('v:lua.VimBeBetterStructuralTrackMotion("%s")', key)

        vim.api.nvim_buf_set_keymap(bufnr, "n", key, rhs, { expr = true, noremap = true, silent = true })
    end

    for idx = 1, #trackedKeys do
        local key = trackedKeys[idx]
        local rhs = string.format('v:lua.VimBeBetterStructuralTrackKey("%s")', key)

        vim.api.nvim_buf_set_keymap(bufnr, "n", key, rhs, { expr = true, noremap = true, silent = true })
    end
end

function Structural:cleanup()
    if currentStructuralRound == self then
        currentStructuralRound = nil
    end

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

function Structural:fail(reason)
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

function Structural:expectedCommands()
    return commandsForSteps(self.config.steps)
end

function Structural:wrongMotionReason(key)
    local expected = self.config.steps[self.motionIdx]

    if expected == nil then
        return string.format("Use dd after reaching the target. Needed: %s", self:expectedCommands())
    end

    if (expected.key == "}" and key == "{") or (expected.key == "{" and key == "}") then
        return string.format("The target is in the other paragraph direction. Needed: %s", self:expectedCommands())
    end

    if (expected.key == ")" and key == "(") or (expected.key == "(" and key == ")") then
        return string.format("The target is in the other sentence direction. Needed: %s", self:expectedCommands())
    end

    if (expected.key == "]]" and key == "[[") or (expected.key == "[[" and key == "]]") then
        return string.format("The target is in the other section direction. Needed: %s", self:expectedCommands())
    end

    if key == "%" then
        return string.format("This target is not the matching delimiter. Needed: %s", self:expectedCommands())
    end

    return string.format("Use structural motion %s here. Needed: %s", commandForStep(expected), self:expectedCommands())
end

function Structural:trackMotion(key)
    if self.config == nil then
        return key
    end

    local expected = self.config.steps[self.motionIdx]

    if expected == nil or expected.key ~= key then
        return self:fail(self:wrongMotionReason(key))
    end

    self.motionIdx = self.motionIdx + 1
    return key
end

function Structural:trackKey(key)
    if self.config == nil then
        return key
    end

    if key == "dd" then
        if self.motionIdx <= #self.config.steps then
            return self:fail(string.format("Move to the target before deleting. Needed: %s", self:expectedCommands()))
        end

        self.usedDelete = true
        return key
    end

    if key == "x" then
        return self:fail(string.format("Delete the whole target line with dd. Needed: %s", self:expectedCommands()))
    end

    return self:fail(string.format("Don't walk the cursor to the target. Needed: %s", self:expectedCommands()))
end

function Structural:checkForWin()
    local lines = self.window.buffer:getGameLines()

    if linesEqual(lines, self.config.expected) then
        if not self.usedDelete or self.motionIdx <= #self.config.steps then
            self:fail(string.format("Deleted the target, but not with the structural sequence. Needed: %s", self:expectedCommands()))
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

function Structural:render()
    return self.config.lines, self.config.cursorLine, self.config.cursorCol
end

function Structural:name()
    return "structural"
end

return Structural
