-- Server/Storage.lua
-- Session folder and per-client log file storage for ClogsBridge.

---🟦 Server
---Creates an owned storage runtime with an independent session and write queue.
---@class ClogsStorageRuntime
---@field InitSession fun()
---@field GetSessionId fun(): string|nil
---@field GetOutputDir fun(): string
---@field GetLogFilePath fun(identity: table): string
---@field FlushWriteQueue fun()
---@field StoreLog fun(identity: table, entry: ClogsLogEntry)
---@field ShutdownStorage fun()
---@field GetQueuedWriteCount fun(): integer
---@param dependencies? table Storage path, file, timer and server providers
---@return ClogsStorageRuntime runtime Owned storage operations
function ClogsBridge.NewStorageRuntime(dependencies)
    dependencies = dependencies or {}
    local file_api = dependencies.file_api or File
    local timer_api = dependencies.timer_api or Timer
    local server_api = dependencies.server_api or Server
    local console_api = dependencies.console_api or Console
    local get_setting = dependencies.get_setting or ClogsBridge.GetSetting
    local get_base_directory = dependencies.get_base_directory
        or function() return ClogsBridge.GetSetting("BaseDirectory") end
    local session_id = nil
    local write_queue = {}
    local flush_timer_id = nil
    local init_count = 0
    local async_flush_ms = 250
    local runtime = {}

    ---🟦 Server
    ---Sanitizes a token for safe use in a file name.
    ---@param token string
    ---@return string sanitized
    local function Sanitize(token)
        token = token:gsub("[/\\]", "_")
        token = token:gsub("%.%.", "_")
        return (token:gsub("[^%w_-]", "_"))
    end

    ---🟦 Server
    ---Returns this runtime's output directory.
    ---@return string dir
    function runtime.GetOutputDir()
        return string.format("%s/%s", get_base_directory(), session_id)
    end

    ---🟦 Server
    ---Initializes this runtime's session folder and owned flush interval.
    function runtime.InitSession()
        init_count = init_count + 1
        session_id = string.format("%s-%03d-%d-%d",
            os.date("%Y%m%d-%H%M%S"), server_api.GetTime() % 1000,
            server_api.GetPort(), init_count)
        file_api.CreateDirectory(runtime.GetOutputDir())
        if not flush_timer_id then
            flush_timer_id = timer_api.SetInterval(runtime.FlushWriteQueue, async_flush_ms)
        end
    end

    ---🟦 Server
    ---Returns this runtime's current session identifier.
    ---@return string|nil session_id
    function runtime.GetSessionId()
        return session_id
    end

    ---🟦 Server
    ---Builds an owned per-client log path using a sanitized identity.
    ---@param identity table Player identity
    ---@return string path
    function runtime.GetLogFilePath(identity)
        local file_name = string.format("%s_%d_%s.log",
            Sanitize(identity.SteamID), identity.ID, Sanitize(identity.Name))
        return string.format("%s/%s", runtime.GetOutputDir(), file_name)
    end

    ---🟦 Server
    ---Writes the header into a newly created log file.
    ---@param file File Open file handle
    ---@param identity table Player identity
    local function WriteHeaderIfNew(file, identity)
        if file:Size() > 0 then return end
        file:Write(string.format("# clogs-bridge session=%s player=%s id=%d steamid=%s\n",
            session_id, identity.Name, identity.ID, identity.SteamID))
    end

    ---🟦 Server
    ---Opens a file for append without raising when its parent is absent.
    ---@param path string File path
    ---@return File|nil file
    local function OpenAppend(path)
        local ok, file = pcall(function() return file_api(path, false) end)
        if not ok or not file or not file:IsGood() then return nil end
        return file
    end

    ---🟦 Server
    ---Runs one write operation and closes its file handle on every exit.
    ---@param file File Open file handle
    ---@param fn fun()
    local function WithClosedFile(file, fn)
        local ok, result = pcall(fn)
        local close_ok, close_error = pcall(function() file:Close() end)
        if not ok then error(result, 0) end
        if not close_ok then error(close_error, 0) end
    end

    ---🟦 Server
    ---Appends one formatted line and closes its owned file handle.
    ---@param path string File path
    ---@param identity table Player identity
    ---@param line string Formatted line
    local function AppendLine(path, identity, line)
        local file = OpenAppend(path)
        if not file then
            console_api.Warn(string.format("clogs: failed to open %s", path))
            return
        end
        WithClosedFile(file, function()
            WriteHeaderIfNew(file, identity)
            file:Seek(file:Size())
            file:Write(line .. "\n")
            file:Flush()
        end)
    end

    ---🟦 Server
    ---Flushes this runtime's queued writes, grouping entries by file path.
    function runtime.FlushWriteQueue()
        if #write_queue == 0 then return end

        local by_path = {}
        for _, item in ipairs(write_queue) do
            by_path[item.path] = by_path[item.path] or { identity = item.identity, lines = {} }
            table.insert(by_path[item.path].lines, item.line)
        end
        write_queue = {}

        for path, group in pairs(by_path) do
            local file = OpenAppend(path)
            if file then
                WithClosedFile(file, function()
                    WriteHeaderIfNew(file, group.identity)
                    file:Seek(file:Size())
                    for _, line in ipairs(group.lines) do
                        file:Write(line .. "\n")
                    end
                    file:Flush()
                end)
            else
                console_api.Warn(string.format("clogs: failed to open %s", path))
            end
        end
    end

    ---🟦 Server
    ---Stores one formatted line under this runtime's session path.
    ---@param identity table Player identity
    ---@param entry ClogsLogEntry Forwarded entry
    function runtime.StoreLog(identity, entry)
        local line = ClogsBridge.FormatLogLine(identity, entry)
        local path = runtime.GetLogFilePath(identity)
        if get_setting("StoreMode") == "sync" then
            AppendLine(path, identity, line)
        else
            table.insert(write_queue, { path = path, identity = identity, line = line })
        end
    end

    ---🟦 Server
    ---Flushes this runtime's writes and stops its owned interval.
    function runtime.ShutdownStorage()
        local failures = {}
        if flush_timer_id then
            local ok, err = pcall(timer_api.ClearInterval, flush_timer_id)
            if not ok then table.insert(failures, tostring(err)) end
            flush_timer_id = nil
        end
        local flush_ok, flush_error = pcall(runtime.FlushWriteQueue)
        if not flush_ok then table.insert(failures, tostring(flush_error)) end
        if #failures > 0 then error(table.concat(failures, "; "), 0) end
    end

    ---🟦 Server
    ---Returns the number of this runtime's queued writes.
    ---@return integer count
    function runtime.GetQueuedWriteCount()
        return #write_queue
    end

    return runtime
end

local storage_runtime = ClogsBridge.NewStorageRuntime()

---🟦 Server
---Initializes the live session folder and asynchronous flush timer.
function ClogsBridge.InitSession()
    return storage_runtime.InitSession()
end

---🟦 Server
---Returns the live storage session identifier.
---@return string|nil session_id
function ClogsBridge.GetSessionId()
    return storage_runtime.GetSessionId()
end

---🟦 Server
---Returns the live storage session output directory.
---@return string dir
function ClogsBridge.GetOutputDir()
    return storage_runtime.GetOutputDir()
end

---🟦 Server
---Builds the live storage path for a player identity.
---@param identity table Player identity
---@return string path
function ClogsBridge.GetLogFilePath(identity)
    return storage_runtime.GetLogFilePath(identity)
end

---🟦 Server
---Flushes the live write queue.
function ClogsBridge.FlushWriteQueue()
    return storage_runtime.FlushWriteQueue()
end

---🟦 Server
---Stores one log in the live storage session.
---@param identity table Player identity
---@param entry ClogsLogEntry Forwarded entry
function ClogsBridge.StoreLog(identity, entry)
    return storage_runtime.StoreLog(identity, entry)
end

---🟦 Server
---Flushes live writes and stops the live async flush interval.
function ClogsBridge.ShutdownStorage()
    return storage_runtime.ShutdownStorage()
end
