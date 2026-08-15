-- Client/Tests/ReentrancyTests.lua
-- Client-side tests for the re-entrancy guard: bridge-originated console output
-- must NOT be re-captured and forwarded. The guard is driven synchronously
-- (mirroring the async LogEntry delivery within the 100 ms guard window), so
-- the tests are deterministic and safe to run nested in other collider sessions.

local Helpers = Package.Require("clogs-bridge/Client/Tests/TestHelpers.lua")

Collider.describe("ClogsBridge re-entrancy guard", function()
    Collider.it("does not capture the bridge's own warning output", function()
        -- Duplicate StartCapture -> BridgeWarn; the guard is held synchronously
        -- so the warning's LogEntry (delivered next tick, within the 100 ms
        -- guard window) is dropped by HandleLogEntry.
        ClogsBridge.StartCapture()
        Collider.expect(ClogsBridge.IsCapturing()).to.equal(true)
        local captured = Helpers.WithCapturedCallRemote(function(cap)
            ClogsBridge.HandleLogEntry("clogs: capture already started; ignoring duplicate StartCapture.", LogType.ScriptingWarn)
            ClogsBridge.FlushBuffer()
        end)
        Collider.expect(Helpers.FindCaptured(captured, "capture already started")).to_not.exist()
        -- After the guard clears, the canary is forwarded normally.
        ClogsBridge.SetCapturing(false)
        local after = Helpers.WithCapturedCallRemote(function(cap)
            ClogsBridge.HandleLogEntry("CLOGS_REENTRANCY_CANARY", LogType.Scripting)
            ClogsBridge.FlushBuffer()
        end)
        Collider.expect(Helpers.FindCaptured(after, "CLOGS_REENTRANCY_CANARY")).to.exist()
    end)

    Collider.it("does not forward logs emitted while the guard is held", function()
        ClogsBridge.SetCapturing(true)
        local captured = Helpers.WithCapturedCallRemote(function(cap)
            ClogsBridge.HandleLogEntry("CLOGS_GUARDED_MARKER", LogType.Scripting)
            ClogsBridge.FlushBuffer()
        end)
        ClogsBridge.SetCapturing(false)
        Collider.expect(Helpers.FindCaptured(captured, "CLOGS_GUARDED_MARKER")).to_not.exist()
    end)
end)
