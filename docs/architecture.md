# Twitch library for Blood: architecture outline

Dec 23, 2026

## Summary

Build one workspace of five small packages: `twitch.irc`, `twitch.chat`, `twitch.auth`, `twitch.helix` and `twitch.eventsub`. Protocol logic stays free of sockets and clocks, so almost everything can be tested without Twitch.

- **Two ways to read chat.** IRC for reading without a login. EventSub plus the Helix API for bots with an account, which is what [Twitch recommends](https://dev.twitch.tv/docs/chat/irc/).
- **First useful release:** read any channel’s chat with no login, and reconnect on its own.
- **Biggest risk:** Blood only speaks TLS 1.3, and Twitch’s chat and EventSub servers have not been tested against it. Milestone 0 is that test, before any other code.
- **Not for production secrets yet.** Blood is pre-alpha and its TLS package is unaudited.

A web search found no existing Twitch library for Blood. Facts here were checked on 22 and 23 December 2026 against Blood 0.0.19.

## What to take from the libraries

The main Go library is go-twitch-irc for chat, usually paired with helix for the API. Rust has two main ones: twitch-irc for chat and twitch\_api for Helix and EventSub. All of these had commits in 2026 except tmi.js (last in November 2025) and the Rust `tmi` parser (September 2025).

| Library | Covers | Take | Avoid |
| --- | --- | --- | --- |
| [Twurple](https://github.com/twurple/twurple) (TypeScript) | Everything | Separate packages. One auth provider shared by all of them. EventSub event types kept apart from the connection. | Its size: about 40 Helix and EventSub areas at once |
| [tmi.js](https://github.com/tmijs/tmi.js) (JavaScript) | Chat | Reading a channel in a few lines, with no login | Events named by strings, and one giant switch for notices |
| [TwitchIO](https://github.com/TwitchIO/TwitchIO) (Python) | API, EventSub, bots | EventSub first for bots, managed tokens, commands as an add-on. Version 3 removed IRC from its core. | Dropping IRC, since it is the only way to read without a login |
| [go-twitch-irc](https://github.com/gempir/go-twitch-irc) (Go) | Chat | Sends its own pings to spot dead connections. Hands unknown messages to the user. Replaceable join limiter. | Registered callbacks, which Blood cannot store |
| [helix](https://github.com/nicklaw5/helix) (Go) | API | Replaceable HTTP client, base URL and rate limiter | One method per endpoint, written by hand |
| [twitch-irc](https://github.com/robotty/twitch-irc-rs) (Rust) | Chat | One typed message enum. Login, token storage and transport are all replaceable. | Its connection pool, until someone needs many channels |
| [twitch\_api](https://github.com/twitch-rs/twitch_api) (Rust) | API, EventSub | Each endpoint is a type holding its path, scope and reply | Covering every endpoint before the core works |
| [tmi](https://github.com/jprochazk/twitch-rs) (Rust) | Parsing | Messages that borrow from the received line, and SIMD scanning | SIMD before the plain parser is correct |

## Package layout and layers

Each layer can be used alone. Someone who only wants a fast parser takes `twitch.irc` and gets no network code.

*Diagram: Only the parser never touches the network (package layers · 5 packages over Blood's http)*

An arrow means: uses\
twitch.chat · Reads chat with no login · Joins, limits, reconnects\
twitch.eventsub · Chat and events for bots · Typed events, one session\
twitch.helix · Sends chat, calls the API · One type per endpoint\
twitch.irc · Line in, views out\
twitch.auth · Hands out a valid token, and saves a new one before using it\
http and tls, from Blood · WebSocket for chat and EventSub, HTTPS for the API and login

```
workspace.blood        members, toolchain pin, capability grants
pkg/irc/               parser, no dependencies
pkg/chat/              connection logic, limits, one network driver
pkg/auth/              login, refresh, token storage
pkg/helix/             API client and endpoints
pkg/eventsub/          event types, session logic, one network driver
apps/chatlog/          example: print a channel's chat
apps/bot/              example: reply to a command
fixtures/              recorded chat lines and event payloads
```

Command helpers for bots become a sixth package later. They must not leak into the five above.

Publishing is a Git tag, because Blood has no central registry. Users add one package with `blood pkg add github:owner/repo@v0.1.0 --path pkg/chat`.

## Design of each part

The code in this section comes from one small file that passes `blood check` and two tests on Blood 0.0.19. It shows shapes, not finished code.

### The shared pattern

Every connection has two halves. The logic half takes a line and the current time, and returns actions. The driver half owns the socket and carries the actions out. Tests drive the logic half directly.

```blood
pub enum Action {
    Send(str),
    Emit(Event),
    Reconnect { after_ms: u64 },
}

pub fn Session.receive(mut s: Session, line: Line, now_ns: u64, mut out: Vec<Action>)

/// The one seam between chat logic and the network.
pub service Link {
    fn next(deadline_ns: u64) -> Option<str> fails { LinkError }
    fn send(line: str) -> () fails { LinkError }
}

pub fn run(mut s: Session, on: (Event) -> ()) needs { Link, std.sys.Clock } fails { LinkError }
```

The real `Link` wraps `http.WsConn`. The test `Link` plays back a list of lines.

### twitch.irc: the parser

```blood
/// One IRC line. Every field is a view into the received text.
pub struct Line {
    pub tags: view str,
    pub prefix: view str,
    pub command: view str,
    pub params: view str,
}

pub fn Line.parse(raw: str) -> Line from { raw } fails { ParseError }
```

- Parsing a line allocates nothing. Tags are read only when asked for.
- One WebSocket message can hold several lines, so a splitter comes first.
- A second step turns a `Line` into a typed message: chat message, notice, user notice, room state, clear chat and so on.
- Unknown commands, tags and notice kinds stay readable as raw text. They are never an error, because Twitch adds new ones.

### twitch.chat: the connection

- **Connect** to `wss://irc-ws.chat.twitch.tv:443` with a `justinfan` name. The libraries rely on this no-login access, but Twitch does not document it.
- **Events** are one enum, matched by the caller. Twurple and go-twitch-irc use registered callbacks, which Blood cannot store.
- **Join limits:** 20 joins per 10 seconds, and at most [100 channels at once](https://dev.twitch.tv/docs/chat/). Make both settings, not constants.
- **Join results:** a full room state means success. A notice such as `msg_channel_suspended` means failure. Twitch silently ignores a channel that does not exist, so a join also needs a timeout.
- **Dead connections:** send our own ping when the line goes quiet, and reconnect if no answer comes.
- **Reconnect** on Twitch’s `RECONNECT`, on a drop, or on a missed ping. Wait longer each time, with random jitter, then rejoin every channel.
- **Read only in version 1.** Sending goes through Helix.

### twitch.auth: logins and tokens

```blood
pub service Auth {
    fn token(user_id: str, force_refresh: bool) -> std.crypto.Secret<Vec<u8>> fails { AuthError }
}
```

- Start with the [device code flow](https://dev.twitch.tv/docs/authentication/getting-tokens-oauth/). It needs no client secret and no local web server.
- These refresh tokens work once. Save the new one to disk before using the new access token, or a crash locks the user out.
- Only one refresh per user may run at a time. Other callers wait for its result.
- [Check tokens](https://dev.twitch.tv/docs/authentication/validate-tokens/) at start and every hour, as Twitch requires.
- Storage is a separate service, with a file version and an in-memory version for tests.
- Tokens travel in `Secret`, which prints as `<REDACTED>` and must be wiped.

### twitch.helix: the API

- Describe each endpoint as a type with its method, path, scopes, request and reply. One shared function sends them all.
- Start with four: get users, get streams, send chat message, and create EventSub subscription.
- [Rate limits](https://dev.twitch.tv/docs/api/guide/) come from the reply headers. On 429, wait until the reset time. On 503, retry once.
- Pages may be empty or repeat items, so stop on a missing cursor and not on an empty page.
- Provide a raw request function, so users are never blocked by a missing endpoint.

### twitch.eventsub: chat and events for bots

- Payload types live apart from the connection, so a webhook transport can be added later without touching them.
- After the welcome message there are [10 seconds to subscribe](https://dev.twitch.tv/docs/eventsub/handling-websocket-events/). Subscriptions are created through Helix with a user token.
- When Twitch asks for a reconnect, keep the old socket until the new one says welcome. Subscriptions carry over.
- After a lost connection, subscribe again. Missed events are not replayed, so tell the caller there was a gap.
- Drop repeats by message id.
- Stop, and do not retry, when a subscription is revoked. Report the reason.
- Start with `channel.chat.message`, `stream.online` and `stream.offline`. Everything else arrives as raw JSON until it has a type.

## Blood limits that shape the design

| Limit in 0.0.19 | What it means here |
| --- | --- |
| TLS 1.3 only, unaudited | Test every Twitch host first. A [third-party tracker](https://apitracker.io/post-quantum/twitch) lists `api.twitch.tv` as 1.3. The chat, EventSub and login hosts are unknown. |
| The dialer uses IPv4 only | Networks with only IPv6 will not work. |
| Closures cannot be stored | No `on_message(callback)`. Use an event enum. |
| A WebSocket needs exclusive access to read or write | One task owns the socket. Others send to it through a channel, and reads use short deadlines so sends are not held up. |
| Views cannot outlive the line they came from | Views inside the parser, owned text in events that reach the caller. |
| `std.Map` is open to hash flooding | Use `std.SecureMap` for keys that come from chat, such as names. |
| No compatibility promise before 1.0 | Pin the compiler version. Upgrade in its own pull request. |

## Testing and benchmark

Most tests need no network:

- **Parser:** recorded real lines, plus property tests. Any text must parse or fail cleanly, and splitting input at any byte must give the same messages.
- **Sessions:** scripted lines and a fake clock. Cover reconnect, missed ping, failed join, revoked subscription and overlap during an EventSub reconnect.
- **Tokens:** crash between refresh and save, and two callers refreshing at once.
- **Helix and EventSub:** Twitch’s own [twitch-cli](https://github.com/twitchdev/twitch-cli) has a mock API and a mock EventSub server. It has no chat server, so chat needs a small fake one of our own.
- **Live check:** a manual or nightly run that reads a busy channel. It never blocks a merge.

For speed, use the existing [Twitch IRC benchmark](https://github.com/jprochazk/twitch-irc-benchmarks), which parses 1,000 real lines. Its published results date from 2023, on a Ryzen 7950X:

| Library | Time for 1,000 lines |
| --- | --- |
| tmi (Rust, SIMD) | 158 µs |
| twitch-irc (Rust) | 1,773 µs |
| go-twitch-irc | 3,750 µs |
| Twurple | 6,105 µs |

Aim to beat twitch-irc with the plain parser, and try SIMD only after that. Run every library again on the same machine before publishing a comparison.

## Build order

Each step ends with something that can be shown working. Do not start the next one before its check passes.

| Step | Build | Done when |
| --- | --- | --- |
| 0 | A throwaway program that connects to `irc-ws.chat.twitch.tv`, `eventsub.wss.twitch.tv`, `id.twitch.tv` and `api.twitch.tv` | All four finish a TLS handshake. If chat fails, stop and choose a way around it. |
| 1 | `twitch.irc` | Every line in the benchmark data parses, with no allocations, and the timing is recorded |
| 2 | `twitch.chat` and the `chatlog` example | It reads a busy channel for an hour, and recovers after the network is cut |
| 3 | `twitch.auth` | Device login works, and the token survives a restart and a forced refresh |
| 4 | `twitch.helix` with four endpoints | It sends a chat message, and handles a mocked 429 |
| 5 | `twitch.eventsub` and the `bot` example | The bot answers a command, and survives a reconnect from the mock server |
| 6 | More endpoints, event types and bot helpers | Decided by what people ask for |

Steps 0 to 2 make a useful first release without any login.

## Open questions

- [ ] Library name and licence. The sketches use `twitch`, and MIT matches most of the libraries above.
- [ ] Where the repository lives. None is attached to this project yet.
- [ ] If a Twitch host refuses TLS 1.3: wait for Blood, call a C TLS library, or put a small proxy in front? A C library is the likely choice.
- [ ] Should version 1 also send chat over IRC? This outline says no.

## Starting prompt for the implementation chat

Set up the repository first, using [the environment and CI prerequisites](https://claude.ai/artifact/S6qhukMetoTedmsTThS4oD). Then paste this:

```
Build a Twitch library in Blood (https://github.com/anomalyco/blood, pinned to 0.0.19).
Read these two documents in full before writing code:
- Architecture: https://claude.ai/artifact/568WCEmDngADfBrhJYkUC5
- Environment and CI: https://claude.ai/artifact/S6qhukMetoTedmsTThS4oD

Start with step 0 only: a throwaway program that opens a TLS connection from Blood
to irc-ws.chat.twitch.tv, eventsub.wss.twitch.tv, id.twitch.tv and api.twitch.tv.
Run it on a machine with normal internet access, and show me the output for each host.
If the chat host fails, stop and give me the options. If all pass, go on to step 1,
the twitch.irc parser. Finish one step, with its evidence, before starting the next.
Run `blood guide` before writing Blood, because the language changes between versions.
```
