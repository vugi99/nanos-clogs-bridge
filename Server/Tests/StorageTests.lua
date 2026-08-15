-- Tests/Server/StorageTests.lua
-- Server-side collider tests for session management and file storage.
-- NOTE: no before/after hooks (lust hooks leak across describe blocks when a
-- hook errors); each test does its own setup and cleanup inline.

local function SetupTempBase()
    ClogsBridge.SetSetting("BaseDirectory", "clogs-temp")
    ClogsBridge.InitSession()
end

local function CleanupTempBase()
    ClogsBridge.ShutdownStorage()
    ClogsBridge.SetSetting("BaseDirectory", "clogs")
    -- Re-init a fresh real session so live traffic (connected clients forwarding
    -- during the test run) keeps a valid folder; the temp session id would
    -- otherwise be stale after its folder is removed below.
    ClogsBridge.InitSession()
    if not File.Exists("clogs-temp") then return end

    local files = File.GetFiles("clogs-temp", ".log", -1) or {}
    for _, file_path in ipairs(files) do
        if not file_path:match("^clogs%-temp/") then
            file_path = "clogs-temp/" .. file_path
        end
        pcall(File.Remove, file_path)
    end

    local dirs = File.GetDirectories("clogs-temp", -1) or {}
    for _, dir_path in ipairs(dirs) do
        if not dir_path:match("^clogs%-temp/") then
            dir_path = "clogs-temp/" .. dir_path
        end
        pcall(File.Remove, dir_path)
    end
    pcall(File.Remove, "clogs-temp")
end

---Runs fn with Console.Warn captured; restores it in all paths.
---@param fn fun()
---@return string[] lines Captured warning messages
local function CaptureWarns(fn)
    local lines = {}
    local saved_warn = Console.Warn
    Console.Warn = function(msg) table.insert(lines, tostring(msg)) end
    local ok, err = pcall(fn)
    Console.Warn = saved_warn
    if not ok then error(err, 2) end
    return lines
end

---Returns the first captured line containing pattern (membership assertion).
---@param lines string[] Captured warning messages
---@param pattern string Plain-text substring
---@return string|nil line
local function FindLine(lines, pattern)
    for _, line in ipairs(lines) do
        if line:find(pattern, 1, true) then return line end
    end
    return nil
end

Collider.describe("ClogsBridge storage", function()
    Collider.it("session id contains a timestamp and port", function()
        SetupTempBase()
        local id = ClogsBridge.GetSessionId()
        Collider.expect(id).to.match("^%d+%-%d+%-%d+%-%d+%-%d+$")
        CleanupTempBase()
    end)

    Collider.it("a new InitSession produces a distinct session id", function()
        SetupTempBase()
        local first = ClogsBridge.GetSessionId()
        ClogsBridge.InitSession()
        local second = ClogsBridge.GetSessionId()
        Collider.expect(second).to_not.equal(first)
        CleanupTempBase()
    end)

    Collider.it("builds a sanitized file path with player id token", function()
        SetupTempBase()
        local identity = { ID = 7, SteamID = "76561198000000000", Name = "A/../lex" }
        local path = ClogsBridge.GetLogFilePath(identity)
        Collider.expect(path).to.match("clogs%-temp/")
        Collider.expect(path).to.match("76561198000000000_7_A___lex%.log")
        Collider.expect(path).to_not.match("/A/")
        Collider.expect(path).to_not.match("%.%.")
        CleanupTempBase()
    end)

    Collider.it("distinct player ids produce distinct file paths", function()
        SetupTempBase()
        local identity_one = { ID = 1, SteamID = "s", Name = "n" }
        local identity_two = { ID = 2, SteamID = "s", Name = "n" }
        local path_one = ClogsBridge.GetLogFilePath(identity_one)
        local path_two = ClogsBridge.GetLogFilePath(identity_two)
        Collider.expect(path_one).to_not.equal(path_two)
        CleanupTempBase()
    end)

    Collider.it("sync StoreLog writes a formatted line with header", function()
        SetupTempBase()
        ClogsBridge.SetSetting("StoreMode", "sync")
        local identity = { ID = 1, SteamID = "s1", Name = "n" }
        ClogsBridge.StoreLog(identity, { Text = "hello", Type = "Display", ClientTime = 1723545598000, Count = 1 })

        local path = ClogsBridge.GetLogFilePath(identity)
        Collider.expect(File.Exists(path)).to.equal(true)
        local file = File(path)
        local content = file:Read()
        file:Close()
        Collider.expect(content).to.match("# clogs%-bridge session=")
        Collider.expect(content).to.match("hello")
        Collider.expect(content).to.match("\n$")
        CleanupTempBase()
    end)

    Collider.it("async StoreLog queues and flushes lines", function()
        SetupTempBase()
        ClogsBridge.SetSetting("StoreMode", "async")
        local identity = { ID = 1, SteamID = "s2", Name = "n" }
        ClogsBridge.StoreLog(identity, { Text = "queued", Type = "Display", ClientTime = 1723545598000, Count = 1 })
        ClogsBridge.StoreLog(identity, { Text = "queued2", Type = "Display", ClientTime = 1723545598001, Count = 1 })
        ClogsBridge.FlushWriteQueue()

        local path = ClogsBridge.GetLogFilePath(identity)
        local file = File(path)
        local content = file:Read()
        file:Close()
        Collider.expect(content).to.match("queued")
        Collider.expect(content).to.match("queued2")
        CleanupTempBase()
    end)

    Collider.it("sync StoreLog tolerates a removed session folder", function()
        SetupTempBase()
        ClogsBridge.SetSetting("StoreMode", "sync")
        local identity = { ID = 1, SteamID = "s3", Name = "n" }
        ClogsBridge.StoreLog(identity, { Text = "pre", Type = "Display", ClientTime = 1, Count = 1 })

        -- Simulate the removed clogs/ folder: delete the written file, then the
        -- (now empty) session folder. Never touches the real clogs/ folder.
        pcall(File.Remove, ClogsBridge.GetLogFilePath(identity))
        pcall(File.Remove, string.format("clogs-temp/%s", ClogsBridge.GetSessionId()))

        -- The File constructor raises when the parent directory is missing;
        -- OpenAppend guards it. Occurrence, not exact count: the guarded-open
        -- path warns instead of crashing.
        local lines = CaptureWarns(function()
            ClogsBridge.StoreLog(identity, { Text = "post", Type = "Display", ClientTime = 2, Count = 1 })
        end)
        Collider.expect(FindLine(lines, "failed to open")).to.exist()
        CleanupTempBase()
    end)

    Collider.it("async flush tolerates a removed session folder", function()
        SetupTempBase()
        ClogsBridge.SetSetting("StoreMode", "async")
        local identity = { ID = 1, SteamID = "s4", Name = "n" }
        ClogsBridge.StoreLog(identity, { Text = "queued", Type = "Display", ClientTime = 1, Count = 1 })

        -- Nothing flushed yet, so the session folder is empty and removable.
        pcall(File.Remove, string.format("clogs-temp/%s", ClogsBridge.GetSessionId()))

        local lines = CaptureWarns(function()
            ClogsBridge.FlushWriteQueue()
        end)
        Collider.expect(FindLine(lines, "failed to open")).to.exist()
        CleanupTempBase()
    end)

    Collider.it("shutdown storage is idempotent", function()
        SetupTempBase()
        ClogsBridge.ShutdownStorage()
        ClogsBridge.ShutdownStorage()
        CleanupTempBase()
    end)
end)
