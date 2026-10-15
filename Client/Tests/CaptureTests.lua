-- Client/Tests/CaptureTests.lua
-- Capture behavior runs on fixture-owned settings, buffers and callbacks.

local Helpers = Package.Require("clogs-bridge/Client/Tests/TestHelpers.lua")
local fixture = Helpers.NewOwnedClientFixture()
local use_initial_fixture = true

Collider.describe("ClogsBridge client capture", function()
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

    Collider.it("forwards a Scripting entry as a SubmitLog entry", function()
        fixture.capture.HandleLogEntry("CLOGS_CAPTURE_MARKER_A", LogType.Scripting)
        fixture.buffer.FlushBuffer()
        Collider.expect(#fixture.forwarded).to.equal(1)
        Collider.expect(fixture.forwarded[1].Text).to.equal("CLOGS_CAPTURE_MARKER_A")
        Collider.expect(fixture.forwarded[1].Type).to.equal("Scripting")
        Collider.expect(fixture.forwarded[1].Count).to.equal(1)
        Collider.expect(type(fixture.forwarded[1].ClientTime)).to.equal("number")
    end)

    Collider.it("forwards an Error entry as a SubmitLog entry", function()
        fixture.capture.HandleLogEntry("CLOGS_CAPTURE_MARKER_B", LogType.ScriptingError)
        fixture.buffer.FlushBuffer()
        Collider.expect(#fixture.forwarded).to.equal(1)
        Collider.expect(fixture.forwarded[1].Text).to.equal("CLOGS_CAPTURE_MARKER_B")
        Collider.expect(fixture.forwarded[1].Type).to.equal("ScriptingError")
        Collider.expect(fixture.forwarded[1].Count).to.equal(1)
    end)

    Collider.it("MinLogType Error filters display-level logs", function()
        fixture.settings.SetSetting("MinLogType", "Error")
        fixture.capture.HandleLogEntry("CLOGS_FILTERED_DISPLAY", LogType.Display)
        fixture.capture.HandleLogEntry("CLOGS_FILTERED_ERROR", LogType.Error)
        fixture.buffer.FlushBuffer()
        Collider.expect(#fixture.forwarded).to.equal(1)
        Collider.expect(fixture.forwarded[1].Text).to.equal("CLOGS_FILTERED_ERROR")
    end)

    Collider.it("Enabled=false blocks forwarding entirely", function()
        local live_enabled = ClogsBridge.GetSetting("Enabled")
        fixture.settings.SetSetting("Enabled", false)
        fixture.capture.HandleLogEntry("CLOGS_DISABLED_MARKER", LogType.Scripting)
        fixture.buffer.FlushBuffer()
        Collider.expect(#fixture.forwarded).to.equal(0)
        Collider.expect(ClogsBridge.GetSetting("Enabled")).to.equal(live_enabled)
    end)
end)
