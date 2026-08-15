-- Tests/Server/CommandTests.lua
-- Server-side collider tests for the clogs console command family.

Collider.describe("ClogsBridge commands", function()
    Collider.it("start and stop toggle Enabled", function()
        ClogsBridge.OnClogsCommand("stop")
        Collider.expect(ClogsBridge.IsEnabled()).to.equal(false)
        ClogsBridge.OnClogsCommand("start")
        Collider.expect(ClogsBridge.IsEnabled()).to.equal(true)
    end)

    Collider.it("set parses booleans", function()
        ClogsBridge.OnClogsCommand("set", "Enabled", "false")
        Collider.expect(ClogsBridge.IsEnabled()).to.equal(false)
        ClogsBridge.OnClogsCommand("set", "Enabled", "true")
        Collider.expect(ClogsBridge.IsEnabled()).to.equal(true)
    end)

    Collider.it("set applies string settings", function()
        ClogsBridge.OnClogsCommand("set", "BaseDirectory", "logs")
        Collider.expect(ClogsBridge.GetSetting("BaseDirectory")).to.equal("logs")
        ClogsBridge.OnClogsCommand("set", "BaseDirectory", "clogs")
    end)

    Collider.it("set parses comma-separated LogTypes", function()
        ClogsBridge.OnClogsCommand("set", "LogTypes", "Error,Warning")
        local log_types = ClogsBridge.GetSetting("LogTypes")
        Collider.expect(#log_types).to.equal(2)
        Collider.expect(log_types[1]).to.equal("Error")
        Collider.expect(log_types[2]).to.equal("Warning")
        Collider.expect(ClogsBridge.ServerShouldAccept({ Type = "Error" })).to.equal(true)
        Collider.expect(ClogsBridge.ServerShouldAccept({ Type = "Chat" })).to.equal(false)
        ClogsBridge.SetSetting("LogTypes", nil)
    end)

    Collider.it("set rejects empty LogTypes without crashing", function()
        ClogsBridge.OnClogsCommand("set", "LogTypes", "")
    end)

    Collider.it("set rejects unknown setting without crashing", function()
        ClogsBridge.OnClogsCommand("set", "Bogus", "x")
    end)

    Collider.it("set rejects invalid boolean value without crashing", function()
        ClogsBridge.OnClogsCommand("set", "Enabled", "maybe")
    end)

    Collider.it("set without value prints usage without crashing", function()
        ClogsBridge.OnClogsCommand("set", "Enabled")
    end)

    Collider.it("status prints settings without crashing", function()
        ClogsBridge.OnClogsCommand("status")
    end)

    Collider.it("no-arg command prints help without crashing", function()
        ClogsBridge.OnClogsCommand()
    end)

    Collider.it("unknown subcommand prints help without crashing", function()
        ClogsBridge.OnClogsCommand("frobnicate")
    end)
end)
