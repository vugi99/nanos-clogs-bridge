-- Server/Tests/StorageTests.lua
-- Native file I/O runs under a fixture-owned storage root and session.

local fixture_sequence = 0

---🟦 Server
---@class ClogsStorageTestFixture
---@field base_directory string
---@field settings table<string, any>
---@field warnings string[]
---@field cleared_intervals integer[]
---@field next_timer_id integer
---@field interval_ms integer|nil
---@field runtime ClogsStorageRuntime
---@field Dispose fun()

---🟦 Server
---Removes files and directories below one exact fixture-owned root.
---@param base_directory string Fixture-owned relative path
local function RemoveOwnedTree(base_directory)
    if not File.Exists(base_directory) then return end
    local files = File.GetFiles(base_directory, ".log", -1) or {}
    for _, file_path in ipairs(files) do
        if not file_path:match("^" .. base_directory .. "/") then
            file_path = base_directory .. "/" .. file_path
        end
        pcall(File.Remove, file_path)
    end
    local directories = File.GetDirectories(base_directory, -1) or {}
    for _, directory_path in ipairs(directories) do
        if not directory_path:match("^" .. base_directory .. "/") then
            directory_path = base_directory .. "/" .. directory_path
        end
        pcall(File.Remove, directory_path)
    end
    pcall(File.Remove, base_directory)
end

---🟦 Server
---Creates a storage runtime with an isolated path, queue, timer and session ID.
---@return ClogsStorageTestFixture fixture
local function NewStorageFixture()
    fixture_sequence = fixture_sequence + 1
    local base_directory = string.format("clogs-temp-013-%d-%d",
        Server.GetPort(), fixture_sequence)
    local fixture = {
        base_directory = base_directory,
        settings = { StoreMode = "async" },
        warnings = {},
        cleared_intervals = {},
        next_timer_id = 0,
    }
    ---@cast fixture ClogsStorageTestFixture
    local timer_api = {}
    function timer_api.SetInterval(_, interval_ms)
        fixture.next_timer_id = fixture.next_timer_id + 1
        fixture.interval_ms = interval_ms
        return fixture.next_timer_id
    end
    function timer_api.ClearInterval(timer_id)
        table.insert(fixture.cleared_intervals, timer_id)
    end

    fixture.runtime = ClogsBridge.NewStorageRuntime({
        file_api = File,
        timer_api = timer_api,
        server_api = {
            GetTime = function() return 123456 end,
            GetPort = function() return Server.GetPort() end,
        },
        console_api = {
            Warn = function(message)
                table.insert(fixture.warnings, tostring(message))
            end,
        },
        get_base_directory = function() return base_directory end,
        get_setting = function(name) return fixture.settings[name] end,
    })
    fixture.runtime.InitSession()

    ---🟦 Server
    ---Closes this fixture's queue/timer and deletes only its owned tree.
    function fixture.Dispose()
        local failures = {}
        local ok, err = pcall(fixture.runtime.ShutdownStorage)
        if not ok then table.insert(failures, tostring(err)) end
        RemoveOwnedTree(base_directory)
        if #failures > 0 then error(table.concat(failures, "; "), 0) end
    end

    return fixture
end

---🟦 Server
---Runs a callback with a fresh storage owner and disposes it on every exit.
---@param fn fun(fixture: table)
local function WithStorageFixture(fn)
    local fixture = NewStorageFixture()
    local ok, result = pcall(fn, fixture)
    local cleanup_ok, cleanup_error = pcall(fixture.Dispose)
    if not ok then error(result, 0) end
    if not cleanup_ok then error(cleanup_error, 0) end
end

---🟦 Server
---Returns whether captured warnings contain a literal substring.
---@param fixture ClogsStorageTestFixture
---@param value string
---@return boolean found
local function HasWarning(fixture, value)
    for _, warning in ipairs(fixture.warnings) do
        if warning:find(value, 1, true) then return true end
    end
    return false
end

local live_session_id = ClogsBridge.GetSessionId()
local live_output_dir = ClogsBridge.GetOutputDir()
local fixture = NewStorageFixture()
local use_initial_fixture = true

Collider.describe("ClogsBridge storage", function()
    Collider.before(function()
        if use_initial_fixture then
            use_initial_fixture = false
        else
            fixture = NewStorageFixture()
        end
    end)
    Collider.after(function()
        fixture.Dispose()
    end)

    Collider.it("session id contains a timestamp and port", function()
        Collider.expect(fixture.runtime.GetSessionId()).to.match("^%d+%-%d+%-%d+%-%d+%-%d+$")
    end)

    Collider.it("a new InitSession produces a distinct same-second session id", function()
        local first = fixture.runtime.GetSessionId()
        fixture.runtime.InitSession()
        local second = fixture.runtime.GetSessionId()
        Collider.expect(second).to_not.equal(first)
    end)

    Collider.it("builds a sanitized path with a player id token", function()
        local identity = { ID = 7, SteamID = "76561198000000000", Name = "A/../lex" }
        local path = fixture.runtime.GetLogFilePath(identity)
        local output_dir = fixture.runtime.GetOutputDir()
        Collider.expect(path:sub(1, #output_dir + 1)).to.equal(output_dir .. "/")
        Collider.expect(path).to.match("76561198000000000_7_A___lex%.log")
        Collider.expect(path).to_not.match("/A/")
        Collider.expect(path).to_not.match("%.%.")
    end)

    Collider.it("distinct player ids produce distinct file paths", function()
        local identity_one = { ID = 1, SteamID = "s", Name = "n" }
        local identity_two = { ID = 2, SteamID = "s", Name = "n" }
        Collider.expect(fixture.runtime.GetLogFilePath(identity_one))
            .to_not.equal(fixture.runtime.GetLogFilePath(identity_two))
    end)

    Collider.it("sync StoreLog writes a formatted line with header", function()
        fixture.settings.StoreMode = "sync"
        local identity = { ID = 1, SteamID = "s1", Name = "n" }
        fixture.runtime.StoreLog(identity, {
            Text = "hello", Type = "Display", ClientTime = 1723545598000, Count = 1,
        })

        local path = fixture.runtime.GetLogFilePath(identity)
        Collider.expect(File.Exists(path)).to.equal(true)
        local file = File(path)
        local content = file:Read()
        file:Close()
        Collider.expect(content).to.match("# clogs%-bridge session=")
        Collider.expect(content).to.match("hello")
        Collider.expect(content).to.match("\n$")
    end)

    Collider.it("async StoreLog queues and flushes only owned lines", function()
        local identity = { ID = 1, SteamID = "s2", Name = "n" }
        fixture.runtime.StoreLog(identity, {
            Text = "queued", Type = "Display", ClientTime = 1723545598000, Count = 1,
        })
        fixture.runtime.StoreLog(identity, {
            Text = "queued2", Type = "Display", ClientTime = 1723545598001, Count = 1,
        })
        Collider.expect(fixture.runtime.GetQueuedWriteCount()).to.equal(2)
        fixture.runtime.FlushWriteQueue()
        Collider.expect(fixture.runtime.GetQueuedWriteCount()).to.equal(0)

        local file = File(fixture.runtime.GetLogFilePath(identity))
        local content = file:Read()
        file:Close()
        Collider.expect(content).to.match("queued")
        Collider.expect(content).to.match("queued2")
    end)

    Collider.it("sync StoreLog tolerates a removed owned session folder", function()
        fixture.settings.StoreMode = "sync"
        local identity = { ID = 1, SteamID = "s3", Name = "n" }
        fixture.runtime.StoreLog(identity, {
            Text = "pre", Type = "Display", ClientTime = 1, Count = 1,
        })
        pcall(File.Remove, fixture.runtime.GetLogFilePath(identity))
        pcall(File.Remove, fixture.runtime.GetOutputDir())

        fixture.runtime.StoreLog(identity, {
            Text = "post", Type = "Display", ClientTime = 2, Count = 1,
        })
        Collider.expect(HasWarning(fixture, "failed to open")).to.equal(true)
    end)

    Collider.it("async flush tolerates a removed owned session folder", function()
        local identity = { ID = 1, SteamID = "s4", Name = "n" }
        fixture.runtime.StoreLog(identity, {
            Text = "queued", Type = "Display", ClientTime = 1, Count = 1,
        })
        pcall(File.Remove, fixture.runtime.GetOutputDir())

        fixture.runtime.FlushWriteQueue()
        Collider.expect(HasWarning(fixture, "failed to open")).to.equal(true)
    end)

    Collider.it("shutdown is idempotent and does not touch the live session", function()
        fixture.runtime.ShutdownStorage()
        fixture.runtime.ShutdownStorage()
        Collider.expect(ClogsBridge.GetSessionId()).to.equal(live_session_id)
        Collider.expect(ClogsBridge.GetOutputDir()).to.equal(live_output_dir)
    end)

    Collider.it("assertion failure still disposes an owned storage tree", function()
        local base_directory = ""
        local ok = pcall(function()
            WithStorageFixture(function(owned)
                base_directory = owned.base_directory
                owned.runtime.StoreLog({ ID = 9, SteamID = "owned", Name = "failure" }, {
                    Text = "pending", Type = "Display", ClientTime = 1, Count = 1,
                })
                Collider.expect(false).to.equal(true)
            end)
        end)
        Collider.expect(ok).to.equal(false)
        Collider.expect(File.Exists(base_directory)).to.equal(false)
        Collider.expect(ClogsBridge.GetSessionId()).to.equal(live_session_id)
    end)

    Collider.it("skip exits preserve the sentinel and dispose an owned storage tree", function()
        local base_directory = ""
        local ok, result = pcall(function()
            WithStorageFixture(function(owned)
                base_directory = owned.base_directory
                owned.runtime.StoreLog({ ID = 9, SteamID = "owned", Name = "skip" }, {
                    Text = "pending", Type = "Display", ClientTime = 1, Count = 1,
                })
                Collider.skip("storage cleanup regression")
            end)
        end)
        Collider.expect(ok).to.equal(false)
        Collider.expect(type(result)).to.equal("table")
        local skip = assert(result)
        Collider.expect(skip.__collider_skip).to.equal(true)
        Collider.expect(File.Exists(base_directory)).to.equal(false)
    end)
end)
