-- Client/Index.lua
-- Client entry point: starts log capture and buffered forwarding.

Package.Require("Client/Buffer.lua")
Package.Require("Client/Capture.lua")
ClogsBridge.StartCapture()
ClogsBridge.StartFlushTimer()
