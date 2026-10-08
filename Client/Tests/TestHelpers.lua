-- Client/Tests/TestHelpers.lua
-- Shared helpers for clogs-bridge client-side tests: a captured test double
-- for Events.CallRemote and marker-based lookups. Loaded via
-- Package.Require("clogs-bridge/Client/Tests/TestHelpers.lua") (test files run
-- in the collider sandbox, where the "current package" for require resolution
-- is collider). All helpers are synchronous - no engine-tick waits.

---Runs fn with Events.CallRemote patched to capture every call into a table.
---The original is always restored (pcall pattern), even on assertion failure.
---@param fn fun(captured: table[]) Callback receiving the captured calls
---@return table[] captured List of { ... } vararg captures
local function WithCapturedCallRemote(fn)
    local captured = {}
    local original = Events.CallRemote
    ---@diagnostic disable-next-line: duplicate-set-field
    Events.CallRemote = function(...)
        table.insert(captured, { n = select("#", ...), ... })
    end
    local ok, err = pcall(fn, captured)
    Events.CallRemote = original
    if not ok then error(err, 2) end
    return captured
end

---Returns the first captured SubmitLog entry whose Text contains marker.
---@param captured table[] Captured Events.CallRemote calls
---@param marker string Unique text marker
---@return ClogsLogEntry|nil entry
local function FindCaptured(captured, marker)
    for _, call in ipairs(captured) do
        if call[1] == "ClogsBridge:SubmitLog" and type(call[3]) == "table"
            and tostring(call[3].Text):find(marker, 1, true) then
            return call[3]
        end
    end
    return nil
end

---Counts captured SubmitLog calls whose Text contains marker.
---@param captured table[] Captured Events.CallRemote calls
---@param marker string Unique text marker
---@return integer count
local function CountCaptured(captured, marker)
    local count = 0
    for _, call in ipairs(captured) do
        if call[1] == "ClogsBridge:SubmitLog" and type(call[3]) == "table"
            and tostring(call[3].Text):find(marker, 1, true) then
            count = count + 1
        end
    end
    return count
end

---Runs fn with Console.Warn patched to capture instead of reaching the engine.
---Bridge-originated warnings (e.g. duplicate StartCapture) would otherwise fire
---a real LogEntry asynchronously after the test ends, leaking into the live
---session file; capturing keeps the tests hermetic. Restored in all paths.
---@param fn fun(lines: string[]) Callback receiving the captured warnings
---@return string[] lines Captured warning messages
local function WithCapturedWarns(fn)
    local lines = {}
    local original = Console.Warn
    ---@diagnostic disable-next-line: duplicate-set-field
    Console.Warn = function(msg) table.insert(lines, tostring(msg)) end
    local ok, err = pcall(fn, lines)
    Console.Warn = original
    if not ok then error(err, 2) end
    return lines
end

return {
    WithCapturedCallRemote = WithCapturedCallRemote,
    FindCaptured = FindCaptured,
    CountCaptured = CountCaptured,
    WithCapturedWarns = WithCapturedWarns,
}
