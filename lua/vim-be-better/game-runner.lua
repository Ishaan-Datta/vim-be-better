local bind = require("vim-be-better.bind");
local types = require("vim-be-better.types");
local GameUtils = require("vim-be-better.game-utils");
local RelativeRound = require("vim-be-better.games.relative");
local WordRound = require("vim-be-better.games.words");
local CiRound = require("vim-be-better.games.ci");
local QuotesRound = require("vim-be-better.games.quotes");
local TextObjectsRound = require("vim-be-better.games.text-objects");
local HjklRound = require("vim-be-better.games.hjkl");
local WhackAMoleRound = require("vim-be-better.games.whackamole");
local LineEndsRound = require("vim-be-better.games.line-ends");
local NewLinesRound = require("vim-be-better.games.new-lines");
local FindTillRound = require("vim-be-better.games.find-till");
local SearchRound = require("vim-be-better.games.search");
local SmallEditsRound = require("vim-be-better.games.small-edits");
local StructuralRound = require("vim-be-better.games.structural");
local WindowScrollsRound = require("vim-be-better.games.window-scrolls");
local HybridMotionsRound = require("vim-be-better.games.hybrid-motions");
local log = require("vim-be-better.log");
local statistics = require("vim-be-better.statistics");

Stats = statistics:new()

local endStates = {
    menu = "Menu",
    replay = "Replay",
    quit = "Quit (or just ZZ like a real man)",
}

local states = {
    playing = 1,
    gameEnd = 2,
}

local games = {
    ["ci{"] = function(difficulty, window)
        return CiRound:new(difficulty, window)
    end,

    ["ci\""] = function(difficulty, window)
        return QuotesRound:new(difficulty, window)
    end,

    ["text-objects"] = function(difficulty, window)
        return TextObjectsRound:new(difficulty, window)
    end,

    relative = function(difficulty, window)
        return RelativeRound:new(difficulty, window)
    end,

    words = function(difficulty, window)
        return WordRound:new(difficulty, window)
    end,

    hjkl = function(difficulty, window)
        return HjklRound:new(difficulty, window)
    end,

    whackamole = function(difficulty, window)
        return WhackAMoleRound:new(difficulty, window)
    end,

    ["line-ends"] = function(difficulty, window)
        return LineEndsRound:new(difficulty, window)
    end,

    ["new-lines"] = function(difficulty, window)
        return NewLinesRound:new(difficulty, window)
    end,

    ["find-till"] = function(difficulty, window)
        return FindTillRound:new(difficulty, window)
    end,

    search = function(difficulty, window)
        return SearchRound:new(difficulty, window)
    end,

    ["small-edits"] = function(difficulty, window)
        return SmallEditsRound:new(difficulty, window)
    end,

    structural = function(difficulty, window)
        return StructuralRound:new(difficulty, window)
    end,

    ["window-scrolls"] = function(difficulty, window)
        return WindowScrollsRound:new(difficulty, window)
    end,

    ["hybrid-motions"] = function(difficulty, window)
        return HybridMotionsRound:new(difficulty, window)
    end,
}

local runningId = 0
local runnerId = 0
local failureContinueRunner = nil

local GameRunner = {}

function _G.VimBeBetterContinueAfterFailure()
    if failureContinueRunner == nil then
        return ""
    end

    return failureContinueRunner:continueAfterFailure()
end

local function stopInsertMode()
    pcall(vim.cmd, "stopinsert")
end

local function getGame(game, difficulty, window)
    log.info("getGame", game, difficulty, window)
    return games[game](difficulty, window)
end

-- games table, difficulty string
function GameRunner:new(selectedGames, difficulty, window, onFinished)
    log.info("New", difficulty)
    local dailyPractice = selectedGames[1] == "daily practice"
    local config = {
        difficulty = difficulty,
        roundCount = GameUtils.getRoundCount(difficulty),
    }

    local rounds = {}
    log.info("GameRunner:new", vim.inspect(selectedGames))

    if dailyPractice or selectedGames[1] == "random" then
        selectedGames = {}
        for idx = 1, #types.practiceGames do
            table.insert(selectedGames, types.practiceGames[idx])
        end
    end

    if dailyPractice then
        config.roundCount = #selectedGames * 5
        config.roundsPerGame = 5
        log.info("GameRunner:new - daily practice selected", vim.inspect(selectedGames))
    end

    for idx = 1, #selectedGames do
        table.insert(rounds, getGame(selectedGames[idx], difficulty, window))
    end

    runnerId = runnerId + 1
    local gameRunner = {
        currentRound = 1,
        rounds = rounds,
        config = config,
        window = window,
        onFinished = onFinished,
        results = {
            successes = 0,
            failures = 0,
            timings = {},
            games = {},
        },
        state = states.playing,
        hintNamespace = vim.api.nvim_create_namespace("vim-be-better-hint-" .. runnerId),
    }

    self.__index = self
    local game = setmetatable(gameRunner, self)

    local function onChange()
        if hasEverythingEnded then
            if not self.ended then
                self:close()
            end
            return
        end

        log.info("onChange", game.state, states.playing)

        if game.state == states.playing then
            game:checkForWin()
        else
            game:checkForNext()
        end
    end

    game.onChange = onChange
    window.buffer:onChange(onChange)
    return game
end

function GameRunner:stopHintInputTracking()
    if self.hintNamespace ~= nil then
        vim.on_key(nil, self.hintNamespace)
    end
end

function GameRunner:startHintInputTracking()
    self.receivedRoundInput = false
    local bufnr = self.window.buffer.bufh

    vim.on_key(function()
        if self.running and vim.api.nvim_get_current_buf() == bufnr then
            self.receivedRoundInput = true
        end
    end, self.hintNamespace)
end

function GameRunner:countdown(count, cb)
    local self = self
    ok, msg = pcall(function()
        if count > 0 then
            local str = string.format("Game Starts in %d", count)

            self.window.buffer:debugLine(str)
            self.window.buffer:render({})

            vim.defer_fn(function()
                self:countdown(count - 1, cb)
            end, 1000)
        else
            cb()
        end
    end)

    if not ok then
        log.info("Error: GameRunner#countdown", msg)
    end
end

function GameRunner:init()
    local self = self

    vim.schedule(function()
        self.window.buffer:setInstructions({})
        self.window.buffer:clear()
        self:countdown(3, function() self:run() end)
    end)
end

function GameRunner:checkForNext()
    log.info("GameRunner:checkForNext")

    local lines = self.window.buffer:getGameLines()
    local expectedLines, optionLine = self:renderEndGame()
    local idx = 0
    local found = false

    repeat
        idx = idx + 1
        found = lines[idx] ~= expectedLines[idx]
    until idx == #lines or found

    if found == false then
        return
    end

    local item = expectedLines[idx]

    log.info("GameRunner:checkForNext: compared", vim.inspect(lines), vim.inspect(expectedLines))
    log.info("GameRunner:checkForNext: deleted line is", item,
        item == endStates.menu,
        item == endStates.replay,
        item == endStates.quit)

    local foundKey = nil
    for k, v in pairs(endStates) do
        log.info("pairs", k, v, item)
        if item == v then
            foundKey = k
        end
    end

    -- todo implement this correctly....
    if foundKey then
       self.onFinished(self, foundKey)
    else
        log.info("GameRunner:checkForNext Some line was changed that is insignificant, rerendering")
        self.window.buffer:render(expectedLines)
    end
end

function GameRunner:checkForWin()
    log.info("GameRunner:checkForWin", self.round, self.running)
    if not self.round then
        return
    end

    if not self.running then
        return
    end

    if not self.round:checkForWin() then
        return
    end

    self:endRound(true)
end

function GameRunner:endRound(success, reason)
    success = success or false

    stopInsertMode()

    self.running = false
    self:stopHintInputTracking()
    runningId = runningId + 1

    if self.round.cleanup then
        self.round:cleanup()
    end

    if success then
        self.results.successes = self.results.successes + 1
    else
        self.results.failures = self.results.failures + 1
    end

    local endTime = GameUtils.getTime()
    local totalTime = endTime - self.startTime
    table.insert(self.results.timings, totalTime)
    table.insert(self.results.games, self.round:name())

    local result = {
        timestamp = vim.fn.localtime(),
        roundNum = self.currentRound,
        difficulty = self.round.difficulty,
        roundName = self.round:name(),
        success = success,
        time = totalTime,
    }
    Stats:logResult(result)
    self.currentRound = self.results.successes + 1

    log.info("endRound", self.currentRound, self.config.roundCount)
    if self.results.successes >= self.config.roundCount then
        self:endGame()
        return
    end

    if not self.window:isValid() then
        return
    end

    if not success then
        self.window.buffer:setInstructions({})
        self.window.buffer:render({
            string.format("Round failed: %s", reason or "time expired"),
            "Press Enter for the next round",
        })

        self:waitForFailureContinue()
        return
    end

    vim.schedule_wrap(function() self:run() end)()
end

function GameRunner:clearFailureContinueMap()
    if failureContinueRunner == self then
        failureContinueRunner = nil
    end

    self.awaitingFailureContinue = false

    if self.window == nil or self.window.buffer == nil then
        return
    end

    local bufnr = self.window.buffer.bufh

    if bufnr == 0 or not vim.api.nvim_buf_is_valid(bufnr) then
        return
    end

    pcall(vim.api.nvim_buf_del_keymap, bufnr, "n", "<CR>")
end

function GameRunner:waitForFailureContinue()
    self:clearFailureContinueMap()
    self.awaitingFailureContinue = true
    failureContinueRunner = self

    local bufnr = self.window.buffer.bufh
    vim.api.nvim_buf_set_keymap(bufnr, "n", "<CR>", "v:lua.VimBeBetterContinueAfterFailure()", { expr = true, noremap = true, silent = true })
end

function GameRunner:continueAfterFailure()
    if not self.awaitingFailureContinue then
        return ""
    end

    self:clearFailureContinueMap()

    vim.schedule(function()
        if self.state ~= states.gameEnd and self.window:isValid() then
            self:run()
        end
    end)

    return ""
end

function GameRunner:close()
    log.info("GameRunner:close()", debug.traceback())
    self:clearFailureContinueMap()
    self:stopHintInputTracking()
    self.running = false
    runningId = runningId + 1

    if self.round and self.round.cleanup then
        self.round:cleanup()
    end

    self.window.buffer:removeListener(self.onChange)
    self.ended = true
end

function GameRunner:renderEndGame()
    self.window.buffer:debugLine(string.format(
        "Round %d / %d", math.min(self.currentRound, self.config.roundCount), self.config.roundCount))

    local lines = {}
    local sum = 0

    for idx = 1, #self.results.timings do
        sum = sum + self.results.timings[idx]
    end

    self.ended = true

    -- TODO: Make this a bit better especially with random.
    table.insert(lines, string.format("%d / %d completed successfully", self.results.successes, self.config.roundCount))
    table.insert(lines, string.format("Average %.2f", sum / self.config.roundCount))
    table.insert(lines, string.format("Game Type %s", self.results.games[1]))

    for idx = 1, 3 do
        table.insert(lines, "")
    end

    table.insert(lines, "Where do you want to go next? (Delete Line)")
    local optionLine = #lines + 1

    table.insert(lines, "Menu")
    table.insert(lines, "Replay")
    table.insert(lines, "Quit (or just ZZ like a real man)")

    return lines, optionLine
end

function GameRunner:endGame()
    self:clearFailureContinueMap()
    self:stopHintInputTracking()

    local lines = self:renderEndGame()
    self.state = states.gameEnd
    self.window.buffer:setInstructions({})
    self.window.buffer:render(lines)
end

function GameRunner:run()
    self:clearFailureContinueMap()

    local idx
    if self.config.roundsPerGame then
        idx = math.floor((self.currentRound - 1) / self.config.roundsPerGame) + 1
    else
        idx = math.random(1, #self.rounds)
    end
    self.round = self.rounds[idx]

    local roundConfig = self.round:getConfig()
    log.info("RoundName:", self.round:name())

    self.window.buffer:debugLine(string.format(
        "Round %d / %d", self.currentRound, self.config.roundCount))

    if roundConfig.canEndRound then
        self.round:setEndRoundCallback(function(success, reason)
            if type(success) == "boolean" then
                self:endRound(success, reason)
                return
            end

            self:endRound(false, success or "mis-input")
        end)
    end
    self.window.buffer:setInstructions({ roundConfig.description, "" })
    local lines, cursorLine, cursorCol = self.round:render()
    self.window.buffer:render(lines)

    cursorLine = cursorLine or 0
    cursorCol = cursorCol or 0

    local instructionLen = #self.window.buffer.instructions
    local curRoundLineLen = 1
    cursorLine = cursorLine + curRoundLineLen + instructionLen

    log.info("Setting current line to", cursorLine, cursorCol)
    if cursorLine > 0 and not roundConfig.noCursor then
         vim.api.nvim_win_set_cursor(0, {cursorLine, cursorCol})
    end

    if self.round.postRender then
        self.round:postRender()
    end

    self.startTime = GameUtils.getTime()

    runningId = runningId + 1
    local currentId = runningId
    self.running = true
    self:startHintInputTracking()

    vim.defer_fn(function()
        if currentId ~= runningId or not self.running or self.receivedRoundInput then
            return
        end

        if self.state == states.gameEnd or not self.window:isValid() then
            return
        end

        local hint = roundConfig.hint
        if type(hint) == "function" then
            hint = hint()
        end

        if hint ~= nil and hint ~= "" then
            self.window.buffer:updateInstruction(2, "Hint: " .. hint)
        end
    end, roundConfig.roundTime / 2)

    log.info("defer_fn", roundConfig.roundTime)
    vim.defer_fn(function()
        if self.state == states.gameEnd then
            return
        end
        log.info("Deferred?", currentId, runningId)
        if currentId < runningId then
            return
        end

        self:endRound(false, "time expired")
    end, roundConfig.roundTime)

end

return GameRunner
