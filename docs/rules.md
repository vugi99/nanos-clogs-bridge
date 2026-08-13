# Custom Rules for ClogsBridge Package

This document defines package-specific rules for the `clogs-bridge` package. All AI agents working on `clogs-bridge` must strictly adhere to these guidelines (HIGHEST PRIORITY).

---

## 1. Console Logging Guidelines

### No Redundant Prefixes
- **Do NOT** prefix `Console.Log`, `Console.Warn`, or `Console.Error` output strings with `[ClogsBridge]` or `[clogs-bridge]`.
- Nanos World automatically prefixes all console log output originating from this package.
- **Bad**: `Console.Log("[ClogsBridge] Session folder created: " .. dir)`
- **Good**: `Console.Log("Session folder created: " .. dir)`

---

## 2. Re-entrancy Guard (Feedback Loop Prevention)

The bridge captures the engine `LogEntry` event on the client. Any `Console.Log` call made by the bridge itself on the client also fires `LogEntry`, which would cause the bridge to capture and forward its own logs — and, when the server prints received logs, could amplify into a feedback loop.

- A client-side guard flag MUST suppress `LogEntry` capture while the bridge is emitting its own log output.
- The server MUST NOT subscribe to the engine `LogEntry` event for forwarding purposes (the server only receives logs via the `ClogsBridge:SubmitLog` remote event).

```lua
-- GOOD: suppress self-capture
local capturing = false

local function bridge_log(...)
    capturing = true
    Console.Log(...)
    capturing = false
end

Events.Subscribe("LogEntry", function(text, log_type)
    if capturing then return end
    -- forward
end)
```

---

## 3. Authoritative Player Identity

- Player identity (`ID`, `SteamID`, `Name`) MUST always be derived **server-side** from the remote `player` argument of `Events.SubscribeRemote`.
- Never accept identity fields from the client payload. The forwarded `entry` payload carries only `Text`, `Type`, and `ClientTime`.

---

## 4. Path Safety

- The `SteamID` used to build log file paths MUST be sanitized (strip `/`, `\`, `..`) before interpolation to prevent path traversal.
- `BaseDirectory` is always resolved relative to the server root; no absolute paths are constructed from client-supplied data.

---

## 5. File Handle Lifecycle

- All `File` handles MUST be released with `file:Close()` when a player disconnects or the package reloads.
- Per-client file handles are cached in a map keyed by SteamID and closed on `Player.Subscribe("Destroy", ...)`.
