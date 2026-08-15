-- Client/Index.lua
-- Client entry point: starts log capture and buffered forwarding.

Package.Require("Client/Buffer.lua")
Package.Require("Client/Capture.lua")

---🟧 Client
---Applies a settings sync payload from the server. Accepts a single-setting
---payload ({ name, value }) or a snapshot payload ({ settings = {...} }).
---Malformed payloads are ignored; validation lives in SetSetting. Never
---re-broadcasts (the server is the only broadcaster).
---@param payload table Payload table
function ClogsBridge.HandleSyncSetting(payload)
    if type(payload) ~= "table" then return end
    if type(payload.settings) == "table" then
        for name, value in pairs(payload.settings) do
            if ClogsBridge.IsClientSetting(name) then
                ClogsBridge.SetSetting(name, value)
            end
        end
    elseif type(payload.name) == "string" then
        ClogsBridge.SetSetting(payload.name, payload.value)
    end
end

Events.SubscribeRemote("ClogsBridge:SyncSetting", ClogsBridge.HandleSyncSetting)

ClogsBridge.StartCapture()
ClogsBridge.StartFlushTimer()
