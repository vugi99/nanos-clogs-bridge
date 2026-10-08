-- Shared/Buffer.lua
-- Pure buffer/stacking helpers for the client log buffer (server-testable).

---🟨 Shared
---A single forwarded log entry.
---@class ClogsLogEntry
---@field Text string Log message
---@field Type string Canonical log type name
---@field ClientTime? integer Client timestamp of the first occurrence
---@field Count? integer Number of stacked identical logs (default 1)
local ClogsLogEntry = {}

---🟨 Shared
---Pushes an entry onto a buffer, stacking consecutive identical entries.
---When stack_identical is true and the last buffered entry has the same
---Text and Type, the last entry's Count is incremented and the first
---occurrence's ClientTime is preserved.
---@param buffer ClogsLogEntry[] Destination buffer
---@param entry ClogsLogEntry Entry to add (Count defaults to 1)
---@param stack_identical boolean Whether identical consecutive entries stack
---@return boolean stacked True when the entry was stacked onto the previous one
function ClogsBridge.BufferPush(buffer, entry, stack_identical)
    entry.Count = entry.Count or 1
    local last = buffer[#buffer]
    if stack_identical and last and last.Text == entry.Text and last.Type == entry.Type then
        last.Count = last.Count + 1
        return true
    end
    table.insert(buffer, entry)
    return false
end

---🟨 Shared
---Returns true when the buffer must be flushed before adding more entries.
---@param buffer ClogsLogEntry[] Buffer
---@param max_entries integer BufferMaxEntries setting
---@return boolean should_flush
function ClogsBridge.BufferAtCapacity(buffer, max_entries)
    return #buffer >= max_entries
end
