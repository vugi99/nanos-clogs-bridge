-- Client/Index.lua
-- Client entry point: starts log capture and forwarding.

Package.Require("Client/Capture.lua")
ClogsBridge.StartCapture()
