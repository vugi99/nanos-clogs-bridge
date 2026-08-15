-- Client/Tests/CaptureTests.lua
-- Client-side tests for the capture -> filter -> forward path, using a
-- captured Events.CallRemote test double. The bridge's own LogEntry handler is
-- driven synchronously (no engine-tick waits), keeping the tests deterministic
-- and safe to run nested inside other collider sessions.

local Helpers = Package.Require("clogs-bridge/Client/Tests/TestHelpers.lua")

Collider.describe("ClogsBridge client capture", function()
    Collider.it("forwards a Scripting entry as a SubmitLog entry", function()
        local captured = Helpers.WithCapturedCallRemote(function(cap)
            ClogsBridge.HandleLogEntry("CLOGS_CAPTURE_MARKER_A", LogType.Scripting)
            ClogsBridge.FlushBuffer()
        end)
        local entry = Helpers.FindCaptured(captured, "CLOGS_CAPTURE_MARKER_A")
        Collider.expect(entry).to.exist()
        Collider.expect(entry.Type).to.equal("Scripting")
        Collider.expect(entry.Count).to.equal(1)
        Collider.expect(type(entry.ClientTime)).to.equal("number")
    end)

    Collider.it("forwards an Error entry as a SubmitLog entry", function()
        local captured = Helpers.WithCapturedCallRemote(function(cap)
            ClogsBridge.HandleLogEntry("CLOGS_CAPTURE_MARKER_B", LogType.ScriptingError)
            ClogsBridge.FlushBuffer()
        end)
        local entry = Helpers.FindCaptured(captured, "CLOGS_CAPTURE_MARKER_B")
        Collider.expect(entry).to.exist()
        Collider.expect(entry.Type).to.equal("ScriptingError")
        Collider.expect(entry.Count).to.equal(1)
    end)

    Collider.it("MinLogType Error filters out display-level logs", function()
        ClogsBridge.SetSetting("MinLogType", "Error")
        local captured = Helpers.WithCapturedCallRemote(function(cap)
            ClogsBridge.HandleLogEntry("CLOGS_FILTERED_DISPLAY", LogType.Display)
            ClogsBridge.HandleLogEntry("CLOGS_FILTERED_ERROR", LogType.Error)
            ClogsBridge.FlushBuffer()
        end)
        ClogsBridge.SetSetting("MinLogType", nil)
        Collider.expect(Helpers.FindCaptured(captured, "CLOGS_FILTERED_ERROR")).to.exist()
        Collider.expect(Helpers.FindCaptured(captured, "CLOGS_FILTERED_DISPLAY")).to_not.exist()
    end)

    Collider.it("Enabled=false blocks forwarding entirely", function()
        ClogsBridge.SetSetting("Enabled", false)
        local captured = Helpers.WithCapturedCallRemote(function(cap)
            ClogsBridge.HandleLogEntry("CLOGS_DISABLED_MARKER", LogType.Scripting)
            ClogsBridge.FlushBuffer()
        end)
        ClogsBridge.SetSetting("Enabled", true)
        Collider.expect(Helpers.FindCaptured(captured, "CLOGS_DISABLED_MARKER")).to_not.exist()
    end)
end)
