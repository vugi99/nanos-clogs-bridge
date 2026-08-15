-- Client/Tests/ReentrancyTests.lua
-- Client-side tests for the re-entrancy guard: bridge-originated console output
-- must NOT be re-captured and forwarded. The guard is driven synchronously
-- (mirroring the async LogEntry delivery within the guard window), so the tests
-- are deterministic and safe to run nested in other collider sessions.

local Helpers = Package.Require("clogs-bridge/Client/Tests/TestHelpers.lua")

Collider.describe("ClogsBridge re-entrancy guard", function()
    Collider.it("does not capture the bridge's own warning output", function()
        -- Duplicate StartCapture -> BridgeWarn; the guard is held synchronously
        -- so any entry delivered within the guard window (including the
        -- warning's own LogEntry, delivered next tick) is dropped.
        ClogsBridge.StartCapture()
        Collider.expect(ClogsBridge.IsCapturing()).to.equal(true)
        local captured = Helpers.WithCapturedCallRemote(function(cap)
            ClogsBridge.HandleLogEntry("CLOGS_OTHER_WHILE_GUARDED", LogType.Scripting)
            ClogsBridge.FlushBuffer()
        end)
        Collider.expect(Helpers.FindCaptured(captured, "capture already started")).to_not.exist()
        Collider.expect(Helpers.FindCaptured(captured, "CLOGS_OTHER_WHILE_GUARDED")).to_not.exist()
    end)

    Collider.it("does not forward logs emitted while the guard is held", function()
        ClogsBridge.SetCapturing(true)
        local captured = Helpers.WithCapturedCallRemote(function(cap)
            ClogsBridge.HandleLogEntry("CLOGS_GUARDED_MARKER", LogType.Scripting)
            ClogsBridge.FlushBuffer()
        end)
        ClogsBridge.SetCapturing(false)
        Collider.expect(Helpers.FindCaptured(captured, "CLOGS_GUARDED_MARKER")).to_not.exist()
        -- Once the guard clears, capture resumes normally.
        local after = Helpers.WithCapturedCallRemote(function(cap)
            ClogsBridge.HandleLogEntry("CLOGS_CANARY_AFTER_GUARD", LogType.Scripting)
            ClogsBridge.FlushBuffer()
        end)
        Collider.expect(Helpers.FindCaptured(after, "CLOGS_CANARY_AFTER_GUARD")).to.exist()
    end)
end)
