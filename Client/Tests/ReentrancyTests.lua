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
        -- warning's own LogEntry, delivered next tick) is dropped. Console.Warn
        -- is captured so the real LogEntry never fires into the live session.
        Helpers.WithCapturedWarns(function()
            ClogsBridge.StartCapture()
            Collider.expect(ClogsBridge.IsCapturing()).to.equal(true)
            local captured = Helpers.WithCapturedCallRemote(function(cap)
                ClogsBridge.HandleLogEntry("CLOGS_OTHER_WHILE_GUARDED", LogType.Scripting)
                ClogsBridge.FlushBuffer()
            end)
            Collider.expect(Helpers.FindCaptured(captured, "capture already started")).to_not.exist()
            Collider.expect(Helpers.FindCaptured(captured, "CLOGS_OTHER_WHILE_GUARDED")).to_not.exist()
        end)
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

    Collider.it("guard releases exactly when the awaited message arrives", function()
        -- Duplicate StartCapture -> BridgeWarn: the guard is held with the
        -- awaited message text recorded as pending_message. Console.Warn is
        -- captured so the real LogEntry never fires into the live session.
        Helpers.WithCapturedWarns(function()
            ClogsBridge.StartCapture()
            Collider.expect(ClogsBridge.IsCapturing()).to.equal(true)
            local captured = Helpers.WithCapturedCallRemote(function(cap)
                ClogsBridge.HandleLogEntry(
                    "clogs: capture already started; ignoring duplicate StartCapture.",
                    LogType.ScriptingWarn)
            end)
            -- The awaited warning itself releases the guard and is not forwarded.
            Collider.expect(ClogsBridge.IsCapturing()).to.equal(false)
            Collider.expect(Helpers.FindCaptured(captured, "capture already started")).to_not.exist()
        end)
        ClogsBridge.SetCapturing(false)
    end)

    Collider.it("guard stays held on an unrelated message", function()
        Helpers.WithCapturedWarns(function()
            ClogsBridge.StartCapture()
            Collider.expect(ClogsBridge.IsCapturing()).to.equal(true)
            local captured = Helpers.WithCapturedCallRemote(function(cap)
                ClogsBridge.HandleLogEntry("CLOGS_UNRELATED_WHILE_GUARDED", LogType.Scripting)
                ClogsBridge.FlushBuffer()
            end)
            Collider.expect(ClogsBridge.IsCapturing()).to.equal(true)
            Collider.expect(Helpers.FindCaptured(captured, "CLOGS_UNRELATED_WHILE_GUARDED")).to_not.exist()
            -- Cleanup: release the guard and consume the pending_message so later
            -- tests (and live capture) start from a clean state.
            ClogsBridge.SetCapturing(false)
            ClogsBridge.HandleLogEntry(
                "clogs: capture already started; ignoring duplicate StartCapture.",
                LogType.ScriptingWarn)
        end)
    end)

    Collider.it("delayed matching entry is dropped after the guard was force-cleared", function()
        -- pending_message survives the guard window: even after the guard is
        -- force-cleared, a late matching LogEntry is still dropped by text
        -- match instead of being forwarded.
        Helpers.WithCapturedWarns(function()
            ClogsBridge.StartCapture()
            ClogsBridge.SetCapturing(false)
            local captured = Helpers.WithCapturedCallRemote(function(cap)
                ClogsBridge.HandleLogEntry(
                    "clogs: capture already started; ignoring duplicate StartCapture.",
                    LogType.ScriptingWarn)
                ClogsBridge.FlushBuffer()
            end)
            Collider.expect(Helpers.FindCaptured(captured, "capture already started")).to_not.exist()
        end)
        ClogsBridge.SetCapturing(false)
    end)
end)
