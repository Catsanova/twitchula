# Feature map

Each feature, how to trigger it, and what proves it works. Steps are the build order in [architecture.md](architecture.md).

| Feature | Trigger | Proof | State |
| --- | --- | --- | --- |
| Reach Twitch over TLS 1.3 (step 0) | Run the `live` workflow, or `blood run tlscheck.main` | A `PASS` line for each of the three hosts | Works |
| Log in and refresh tokens (step 1) | `twitch.auth` | The token survives a restart and a forced refresh | Not built |
| Call the API (step 2) | `twitch.helix` | A sent chat message, and a mocked 429 handled | Not built |
| Read a channel's chat (step 3) | `chatlog` | An hour on a busy channel, and recovery after a cut | Not built |
| Answer commands (step 4) | `bot` | A command answered, and a mock reconnect survived | Not built |
