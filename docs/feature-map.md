# Feature map

Each feature, how to trigger it, and what proves it works. Steps are the build order in [architecture.md](architecture.md).

| Feature | Trigger | Proof | State |
| --- | --- | --- | --- |
| Reach Twitch over TLS 1.3 (step 0) | Run the `live` workflow, or `blood run tlscheck.main` | A `PASS` line for each of the four hosts | Failing: `irc-ws.chat.twitch.tv` only accepts TLS 1.2. The other three pass |
| Parse chat lines (step 1) | `twitch.irc` | Every benchmark line parses with no allocations | Not built |
| Read a channel with no login (step 2) | `chatlog` | An hour on a busy channel, and recovery after a cut | Not built |
| Log in and refresh tokens (step 3) | `twitch.auth` | The token survives a restart and a forced refresh | Not built |
| Call the API (step 4) | `twitch.helix` | A sent chat message, and a mocked 429 handled | Not built |
| Chat and events for bots (step 5) | `bot` | A command answered, and a mock reconnect survived | Not built |
