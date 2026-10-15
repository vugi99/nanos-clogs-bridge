-- Client/Tests/ReentrancyTests.lua
-- Each case owns its capture guard, warning timer and forwarding buffer.

local Helpers = Package.Require("clogs-bridge/Client/Tests/TestHelpers.lua")
local fixture = Helpers.NewOwnedClientFixture()
local use_initial_fixture = true

Collider.describe("ClogsBridge re-entrancy guard", function()
    Collider.before(function()
        if use_initial_fixture then
            use_initial_fixture = false
        else
            fixture = Helpers.NewOwnedClientFixture()
        end
    end)
    Collider.after(function()
        fixture.Dispose()
    end)

    Collider.it("does not capture the bridge's own warning output", function()
        fixture.capture.StartCapture()
        Collider.expect(fixture.capture.IsCapturing()).to.equal(true)
        fixture.capture.HandleLogEntry("CLOGS_OTHER_WHILE_GUARDED", LogType.Scripting)
        fixture.buffer.FlushBuffer()
        Collider.expect(#fixture.forwarded).to.equal(0)
        Collider.expect(#fixture.warnings).to.equal(1)
    end)

    Collider.it("does not forward logs emitted while the guard is held", function()
        fixture.capture.SetCapturing(true)
        fixture.capture.HandleLogEntry("CLOGS_GUARDED_MARKER", LogType.Scripting)
        fixture.capture.SetCapturing(false)
        fixture.capture.HandleLogEntry("CLOGS_CANARY_AFTER_GUARD", LogType.Scripting)
        fixture.buffer.FlushBuffer()

        Collider.expect(#fixture.forwarded).to.equal(1)
        Collider.expect(fixture.forwarded[1].Text).to.equal("CLOGS_CANARY_AFTER_GUARD")
    end)

    Collider.it("guard releases exactly when the awaited message arrives", function()
        fixture.capture.StartCapture()
        Collider.expect(fixture.capture.IsCapturing()).to.equal(true)
        fixture.capture.HandleLogEntry(
            "clogs: capture already started; ignoring duplicate StartCapture.",
            LogType.ScriptingWarn)

        Collider.expect(fixture.capture.IsCapturing()).to.equal(false)
        Collider.expect(#fixture.forwarded).to.equal(0)
    end)

    Collider.it("guard stays held on an unrelated message", function()
        fixture.capture.StartCapture()
        fixture.capture.HandleLogEntry("CLOGS_UNRELATED_WHILE_GUARDED", LogType.Scripting)
        fixture.buffer.FlushBuffer()
        Collider.expect(fixture.capture.IsCapturing()).to.equal(true)
        Collider.expect(#fixture.forwarded).to.equal(0)

        fixture.capture.SetCapturing(false)
        fixture.capture.HandleLogEntry(
            "clogs: capture already started; ignoring duplicate StartCapture.",
            LogType.ScriptingWarn)
        Collider.expect(fixture.capture.IsCapturing()).to.equal(false)
    end)

    Collider.it("delayed matching entry is dropped after the guard is force-cleared", function()
        fixture.capture.StartCapture()
        fixture.capture.SetCapturing(false)
        fixture.capture.HandleLogEntry(
            "clogs: capture already started; ignoring duplicate StartCapture.",
            LogType.ScriptingWarn)
        fixture.buffer.FlushBuffer()

        Collider.expect(#fixture.forwarded).to.equal(0)
    end)

    Collider.it("guard backstop releases the guard after its timeout", function()
        fixture.capture.StartCapture()
        Collider.expect(fixture.capture.IsCapturing()).to.equal(true)
        Collider.expect(fixture.timers[1].delay).to.equal(2000)

        fixture.timers[1].callback()

        Collider.expect(fixture.capture.IsCapturing()).to.equal(false)
    end)

    Collider.it("StopCapture cancels and fences its pending backstop", function()
        fixture.capture.StartCapture()
        local timer = fixture.timers[1]
        fixture.capture.StopCapture()

        Collider.expect(fixture.cleared_timers[1]).to.equal(timer.id)
        timer.callback()
        Collider.expect(fixture.capture.IsCapturing()).to.equal(false)
    end)
end)
