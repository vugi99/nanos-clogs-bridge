-- Tests/Server/EntryTests.lua
-- Server-side collider tests for canonical entry type naming.

Collider.describe("ClogsBridge entry naming", function()
    Collider.it("LogTypeName covers all enum values", function()
        Collider.expect(ClogsBridge.LogTypeName(LogType.Display)).to.equal("Display")
        Collider.expect(ClogsBridge.LogTypeName(LogType.Warning)).to.equal("Warning")
        Collider.expect(ClogsBridge.LogTypeName(LogType.Error)).to.equal("Error")
        Collider.expect(ClogsBridge.LogTypeName(LogType.Debug)).to.equal("Debug")
        Collider.expect(ClogsBridge.LogTypeName(LogType.Verbose)).to.equal("Verbose")
        Collider.expect(ClogsBridge.LogTypeName(LogType.Scripting)).to.equal("Scripting")
        Collider.expect(ClogsBridge.LogTypeName(LogType.ScriptingWarn)).to.equal("ScriptingWarn")
        Collider.expect(ClogsBridge.LogTypeName(LogType.ScriptingError)).to.equal("ScriptingError")
        Collider.expect(ClogsBridge.LogTypeName(LogType.Chat)).to.equal("Chat")
        Collider.expect(ClogsBridge.LogTypeName(LogType.WebUI)).to.equal("WebUI")
        Collider.expect(ClogsBridge.LogTypeName(LogType.Success)).to.equal("Success")
        Collider.expect(ClogsBridge.LogTypeName(LogType.Fatal)).to.equal("Fatal")
    end)
end)
