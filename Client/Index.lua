-- Client/Index.lua
-- Client entry point: starts log capture and buffered forwarding.

Package.Require("Client/Buffer.lua")
Package.Require("Client/Capture.lua")

---🟧 Client
---Applies a settings sync payload from the server. Accepts a single-setting
---payload ({ name, value }) or a snapshot payload ({ settings = {...} }).
---Malformed payloads are ignored; validation lives in SetSetting. Never
---re-broadcasts (the server is the only broadcaster). The optional settings
---runtime serves fixture-owned models; the network boundary passes the payload
---only, so a received argument can never substitute it.
---@param payload any Payload table
---@param settings_runtime? table Optional owned settings model
function ClogsBridge.HandleSyncSetting(payload, settings_runtime)
    if type(payload) ~= "table" then return end
    settings_runtime = settings_runtime or ClogsBridge
    if type(payload.settings) == "table" then
        for name, value in pairs(payload.settings) do
            if ClogsBridge.IsClientSetting(name) then
                settings_runtime.SetSetting(name, value)
            end
        end
    elseif type(payload.name) == "string" then
        settings_runtime.SetSetting(payload.name, payload.value)
    end
end

---🟧 Client
---Network entry point for `ClogsBridge:SyncSetting`.
---The engine forwards every remaining server argument to a subscribed callback,
---so this boundary accepts the payload only and never a fixture settings model.
---@param payload any Payload table
local function HandleSyncSettingRemote(payload)
    ClogsBridge.HandleSyncSetting(payload)
end

Events.SubscribeRemote("ClogsBridge:SyncSetting", HandleSyncSettingRemote)

ClogsBridge.StartCapture()
ClogsBridge.StartFlushTimer()
