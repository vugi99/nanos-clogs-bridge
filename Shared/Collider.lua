-- Shared/Collider.lua
-- Collider test configuration manifest for clogs-bridge.
-- ClientTestTimeout is raised: the client suite uses timer-driven waits
-- (Async.WaitUntil polls on its own timeout timer).
return {
    Server = { "Server/Tests/*.lua" },
    Client = { "Client/Tests/*.lua" },
    Shared = { "Shared/Tests/*.lua" },
    ClientTestTimeout = 60000,
}
