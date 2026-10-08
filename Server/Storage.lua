-- Server/Storage.lua
-- Session folder and per-client log file storage for ClogsBridge.

---🟦 Server
---Current session id (timestamp + port), nil until InitSession runs.
---@type string|nil
local session_id = nil

---🟦 Server
---Pending async writes: array of { path = string, identity = table, line = string }.
---@type table[]
local write_queue = {}

---🟦 Server
---Id of the async flush interval timer, nil when not started.
---@type integer|nil
local flush_timer_id = nil

---🟦 Server
---Async flush interval in milliseconds.
---@type integer
local ASYNC_FLUSH_MS = 250

---🟦 Server
---Monotonic init counter guaranteeing distinct session ids within a lifetime.
---@type integer
local init_count = 0

---🟦 Server
---Sanitizes a token for safe use in a file name.
---@param token string
---@return string sanitized
local function Sanitize(token)
    token = token:gsub("[/\\]", "_")
    token = token:gsub("%.%.", "_")
    token = token:gsub("[^%w_-]", "_")
    return token
end

---🟦 Server
---Initializes the session folder and starts the async flush timer.
function ClogsBridge.InitSession()
    init_count = init_count + 1
    session_id = string.format("%s-%03d-%d-%d",
        os.date("%Y%m%d-%H%M%S"), Server.GetTime() % 1000, Server.GetPort(), init_count)
    File.CreateDirectory(ClogsBridge.GetOutputDir())
    if not flush_timer_id then
        flush_timer_id = Timer.SetInterval(ClogsBridge.FlushWriteQueue, ASYNC_FLUSH_MS)
    end
end

---🟦 Server
---Returns the current session id (timestamp-based, includes the server port).
---@return string|nil session_id
function ClogsBridge.GetSessionId()
    return session_id
end

---🟦 Server
---Returns the output directory for the current session.
---@return string dir BaseDirectory/session_id
function ClogsBridge.GetOutputDir()
    return string.format("%s/%s", ClogsBridge.GetSetting("BaseDirectory"), session_id)
end

---🟦 Server
---Builds the per-client log file path (steam id + player id + name in the file name).
---The player id token disambiguates concurrent clients sharing the same account
---(same SteamID + name, e.g. a server started with --offline can host two clients
---of one account), so each client writes to its own file.
---@param identity table Player identity (must contain SteamID and Name)
---@return string path
function ClogsBridge.GetLogFilePath(identity)
    local file_name = string.format("%s_%d_%s.log",
        Sanitize(identity.SteamID), identity.ID, Sanitize(identity.Name))
    return string.format("%s/%s", ClogsBridge.GetOutputDir(), file_name)
end

---🟦 Server
---Writes a header line when the file is empty (newly created).
---@param file File Open file handle
---@param identity table Player identity
local function WriteHeaderIfNew(file, identity)
    if file:Size() > 0 then return end
    file:Write(string.format("# clogs-bridge session=%s player=%s id=%d steamid=%s\n",
        session_id, identity.Name, identity.ID, identity.SteamID))
end

---🟦 Server
---Opens a file for append without raising. The File constructor raises when
---the parent directory does not exist (e.g. a session folder that was removed
---while pending writes were queued); a nil handle is treated like IsGood() ==
---false by the callers.
---@param path string File path
---@return File|nil file Open handle, or nil when the path cannot be opened
local function OpenAppend(path)
    local ok, file = pcall(function() return File(path, false) end)
    if not ok or not file or not file:IsGood() then
        return nil
    end
    return file
end

---🟦 Server
---Appends a single formatted line to a file (open/append/flush/close).
---@param path string File path
---@param identity table Player identity
---@param line string Formatted log line
local function AppendLine(path, identity, line)
    local file = OpenAppend(path)
    if not file then
        Console.Warn(string.format("clogs: failed to open %s", path))
        return
    end
    WriteHeaderIfNew(file, identity)
    file:Seek(file:Size())
    file:Write(line .. "\n")
    file:Flush()
    file:Close()
end

---🟦 Server
---Flushes the async write queue to disk (grouped per file, order preserved).
function ClogsBridge.FlushWriteQueue()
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
            WriteHeaderIfNew(file, group.identity)
            file:Seek(file:Size())
            for _, line in ipairs(group.lines) do
                file:Write(line .. "\n")
            end
            file:Flush()
            file:Close()
        else
            Console.Warn(string.format("clogs: failed to open %s", path))
        end
    end
end

---🟦 Server
---Stores a formatted log line for a player according to StoreMode.
---@param identity table Player identity
---@param entry ClogsLogEntry Forwarded entry
function ClogsBridge.StoreLog(identity, entry)
    local line = ClogsBridge.FormatLogLine(identity, entry)
    local path = ClogsBridge.GetLogFilePath(identity)

    if ClogsBridge.GetSetting("StoreMode") == "sync" then
        AppendLine(path, identity, line)
    else
        table.insert(write_queue, { path = path, identity = identity, line = line })
    end
end

---🟦 Server
---Flushes pending writes and stops the async flush timer (called on unload).
function ClogsBridge.ShutdownStorage()
    if flush_timer_id then
        Timer.ClearInterval(flush_timer_id)
        flush_timer_id = nil
    end
    ClogsBridge.FlushWriteQueue()
end
