Configurable logging bridge from Client to Server

Use the LogEntry event to catch those.

Use Callremote to send the logs to the server.
We have shared config that can add types to the logged values.
By default we only send logs that shows on the client console: use Client.GetLogLevel to know

We have config and an API for scripts to override some settings.
We have commands to change the behavior (server side) filtering.

By default we print the logs too.
But we also store the logs in a directory, clogs/ from the server root, we get one folder per session (package reload/server restart), and one log file per client.
Every different feature can be enabled/disabled via config, API, command.
commands look like this:
clogs stop
clogs start
clogs set <setting> …
The logs need to contain enough information to identify them (on each log): player ID and SteamID.

One use case is client logs for AI agents, to read the logs properly without the usual flush problems + a way to identify them, on each log plus we get a ~timeline of how things were going on server and client using the server logs.

Another use case is a gamemode enabling only error logs to get the client errors to be able to fix them, or just know when things go wrong on clients.

Tests need to be written using collider.
Only serverside tests for now, last task will be to add tests with a client side (not supported by collider yet).