-- Observe actual native callbacks before and after ResetSettings.
local env = Collider.GetPackageEnvironment("clogs-bridge")
local bridge, timer, events = env.ClogsBridge, env.Timer, env.Events
local original_set, original_clear, original_remote = timer.SetInterval, timer.ClearInterval, events.CallRemote
local ids, dispatches, ticks, phase = {}, {}, 0, 0
local function CapturedRemote(name, reliability, entry, ...)
    if name == "ClogsBridge:SubmitLog" and type(entry) == "table" then
        local text = tostring(entry.Text)
        if text:find("TASK012_NATIVE_", 1, true) then
            dispatches[text] = (dispatches[text] or 0) + 1
        end
        return
    end
    return original_remote(name, reliability, entry, ...)
end
local function ObservedInterval(callback, ms, ...)
    local function Tick(...)
        ticks = ticks + 1
        local result = callback(...)
        if phase == 0 then
            phase = 1
            bridge.ResetSettings()
            bridge.BufferLog({Text="TASK012_NATIVE_SECOND", Type="Display", ClientTime=2, Count=1})
            bridge.ResetSettings()
        end
        return result
    end
    local id = original_set(Tick, ms, ...)
    table.insert(ids, {id=id, ms=ms})
    return id
end
local function Finish()
    local ok, err = pcall(function()
        assert(phase == 1 and ticks >= 2, "native callbacks did not run")
        assert(#ids == 2, "unexpected interval registrations " .. #ids)
        assert(not timer.IsValid(ids[1].id) and timer.IsValid(ids[2].id), "invalid timer lifetime")
        assert(ids[2].ms == bridge.BuildDefaultSettings().FlushIntervalMs, "wrong reset interval")
        assert(dispatches.TASK012_NATIVE_FIRST == 1 and dispatches.TASK012_NATIVE_SECOND == 1, "lost or duplicate marker")
    end)
    bridge.StopFlushTimer()
    timer.SetInterval, timer.ClearInterval = original_set, original_clear
    bridge.ResetSettings()
    bridge.StartFlushTimer()
    events.CallRemote = original_remote
    Console.Log("TASK012_NATIVE_RESULT " .. (ok and "PASS" or tostring(err)) .. " ticks=" .. ticks .. " registrations=" .. #ids .. " first=" .. tostring(dispatches.TASK012_NATIVE_FIRST) .. " second=" .. tostring(dispatches.TASK012_NATIVE_SECOND))
end
bridge.StopFlushTimer()
bridge.ResetSettings()
events.CallRemote = CapturedRemote
timer.SetInterval = ObservedInterval
bridge.SetSetting("FlushIntervalMs", 80)
bridge.StartFlushTimer()
bridge.BufferLog({Text="TASK012_NATIVE_FIRST", Type="Display", ClientTime=1, Count=1})
-- A bounded observation window spans several default-interval callbacks.
timer.SetTimeout(Finish, 1100)
return "TASK012_NATIVE_STARTED"
