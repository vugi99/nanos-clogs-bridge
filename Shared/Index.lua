-- Shared/Index.lua
-- Assembles the ClogsBridge namespace. Auto-loaded by the engine; do NOT require it.

---🟨 Shared
---The ClogsBridge public API namespace.
---@class ClogsBridge
ClogsBridge = {}

Package.Require("Shared/Config.lua")
Package.Require("Shared/LogType.lua")
Package.Require("Shared/Buffer.lua")

Package.Export("ClogsBridge", ClogsBridge)
