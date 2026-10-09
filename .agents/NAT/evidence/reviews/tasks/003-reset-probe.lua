-- Independent synchronous settings/timer lifecycle probe for task 012.
-- Patch the target package realm, since native static tables are package scoped.
local target_env = Collider.GetPackageEnvironment("clogs-bridge")
local Timer = target_env.Timer
local Events = target_env.Events
local ClogsBridge = target_env.ClogsBridge
local original_set = Timer.SetInterval
local original_clear = Timer.ClearInterval
local original_remote = Events.CallRemote
local created, cleared, active, remotes = {}, {}, {}, 0
local next_id = 900000
local function EqualDefaults()
    local expected = ClogsBridge.BuildDefaultSettings()
    local current = ClogsBridge.GetSettings()
    for k,v in pairs(expected) do assert(current[k] == v, k) end
    for k,v in pairs(current) do assert(expected[k] == v, k) end
    assert(current.LogTypes == nil and current.MinLogType == nil and current.GlobalMaxLogsPerSecond == nil)
end
local function ActiveCount()
    local count = 0
    for _ in pairs(active) do count = count + 1 end
    return count
end
local ok, result = pcall(function()
    Events.CallRemote = function(...) remotes = remotes + 1 end
    ClogsBridge.StopFlushTimer()
    ClogsBridge.ResetSettings()
    Timer.SetInterval = function(callback, ms)
        next_id = next_id + 1
        active[next_id] = ms
        table.insert(created, ms)
        return next_id
    end
    Timer.ClearInterval = function(id)
        active[id] = nil
        table.insert(cleared, id)
    end
    ClogsBridge.SetSetting("LogTypes", {"Error"})
    ClogsBridge.SetSetting("MinLogType", "Warning")
    ClogsBridge.SetSetting("GlobalMaxLogsPerSecond", 12)
    ClogsBridge.SetSetting("Enabled", false)
    ClogsBridge.SetSetting("FlushIntervalMs", 731)
    local snapshot = ClogsBridge.ResetSettings()
    EqualDefaults()
    snapshot.Enabled = false
    assert(ClogsBridge.IsEnabled())
    assert(#created == 0, "stopped timer started by reset")
    ClogsBridge.StartFlushTimer()
    ClogsBridge.SetSetting("FlushIntervalMs", 731)
    local before = #created
    ClogsBridge.ResetSettings()
    assert(#created == before + 1 and ActiveCount() == 1, "timer creations=" .. #created .. " before=" .. before .. " active=" .. ActiveCount())
    assert(created[#created] == ClogsBridge.BuildDefaultSettings().FlushIntervalMs)
    before = #created
    ClogsBridge.ResetSettings()
    assert(#created == before and ActiveCount() == 1, "repeated reset duplicates interval")
    ClogsBridge.SetSetting("BufferEnabled", false)
    assert(ActiveCount() == 0)
    ClogsBridge.SetSetting("FlushIntervalMs", 731)
    before = #created
    ClogsBridge.ResetSettings()
    assert(#created == before + 1 and ActiveCount() == 1, "timer creations=" .. #created .. " before=" .. before .. " active=" .. ActiveCount())
    assert(created[#created] == ClogsBridge.BuildDefaultSettings().FlushIntervalMs)
    EqualDefaults()
    assert(remotes == 0, "reset emitted remote")
    return "RESET_PROBE_PASS full defaults/nil clearing/snapshot isolation/stopped timer/active restart/repeated reset/disabled-to-enabled/final interval/local scope"
end)
ClogsBridge.StopFlushTimer()
Timer.SetInterval = original_set
Timer.ClearInterval = original_clear
ClogsBridge.ResetSettings()
ClogsBridge.StartFlushTimer()
Events.CallRemote = original_remote
if not ok then error(result) end
return result
