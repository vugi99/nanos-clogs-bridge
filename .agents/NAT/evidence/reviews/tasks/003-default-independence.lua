-- Repeat scoped server suites with a deliberately different default cap.
local original = ClogsBridge.BuildDefaultSettings
local function ChangedDefaults()
    local settings = original()
    settings.MaxLogsPerSecond = 350
    return settings
end
ClogsBridge.BuildDefaultSettings = ChangedDefaults
ClogsBridge.ResetSettings()
local ok, result = pcall(function()
    for _, name in ipairs({"RateLimitTests", "ConfigTests", "CommandTests"}) do
        Collider.RunTestFile("Packages/clogs-bridge/Server/Tests/" .. name .. ".lua")
    end
    return "DEFAULT_INDEPENDENCE_RUN_COMPLETE cap=350; inspect three Collider summaries"
end)
ClogsBridge.BuildDefaultSettings = original
ClogsBridge.RateLimitResetState()
ClogsBridge.ResetSettings()
if not ok then error(result) end
return result
