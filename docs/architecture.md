# Twitch library for Blood: architecture outline

Dec 23, 2026

> **Changed after step 0 (Dec 23, 2026).** Twitch's IRC hosts only accept TLS 1.2, and Blood only speaks 1.3. IRC is dropped: there is no `twitch.irc` or `twitch.chat`, and chat is read through EventSub, which needs a login. This copy has been updated to match, so it differs from the original outline.

## Summary

Build one workspace of three small packages: `twitch.auth`, `twitch.helix` and `twitch.eventsub`. Protocol logic stays free of sockets and clocks, so almost everything can be tested without Twitch.

- **One way to read chat.** EventSub plus the Helix API, which is what [Twitch recommends](https://dev.twitch.tv/docs/chat/irc/). It needs an account.
- **First useful release:** log in, read any channel’s chat, and reconnect on its own.
- **Hosts:** Blood reaches `eventsub.wss.twitch.tv`, `id.twitch.tv` and `api.twitch.tv` over TLS 1.3.
- **Not for production secrets yet.** Blood is pre-alpha and its TLS package is unaudited.

A web search found no existing Twitch library for Blood. Facts here were checked on 22 and 23 December 2026 against Blood 0.0.19.

## What to take from the libraries

The IRC libraries are here for their design ideas only.

The main Go library is go-twitch-irc for chat, usually paired with helix for the API. Rust has two main ones: twitch-irc for chat and twitch\_api for Helix and EventSub. All of these had commits in 2026 except tmi.js (last in November 2025) and the Rust `tmi` parser (September 2025).

| Library | Covers | Take | Avoid |
| --- | --- | --- | --- |
| [Twurple](https://github.com/twurple/twurple) (TypeScript) | Everything | Separate packages. One auth provider shared by all of them. EventSub event types kept apart from the connection. | Its size: about 40 Helix and EventSub areas at once |
| [tmi.js](https://github.com/tmijs/tmi.js) (JavaScript) | Chat | Reading a channel in a few lines, with no login | Events named by strings, and one giant switch for notices |
| [TwitchIO](https://github.com/TwitchIO/TwitchIO) (Python) | API, EventSub, bots | EventSub first for bots, managed tokens, commands as an add-on. Version 3 removed IRC from its core. | – |
| [go-twitch-irc](https://github.com/gempir/go-twitch-irc) (Go) | Chat | Sends its own pings to spot dead connections. Hands unknown messages to the user. Replaceable join limiter. | Registered callbacks, which Blood cannot store |
| [helix](https://github.com/nicklaw5/helix) (Go) | API | Replaceable HTTP client, base URL and rate limiter | One method per endpoint, written by hand |
| [twitch-irc](https://github.com/robotty/twitch-irc-rs) (Rust) | Chat | One typed message enum. Login, token storage and transport are all replaceable. | Its connection pool, until someone needs many channels |
| [twitch\_api](https://github.com/twitch-rs/twitch_api) (Rust) | API, EventSub | Each endpoint is a type holding its path, scope and reply | Covering every endpoint before the core works |
| [tmi](https://github.com/jprochazk/twitch-rs) (Rust) | Parsing | Messages that borrow from the received line, and SIMD scanning | SIMD before the plain parser is correct |

## Package layout and layers

Each layer can be used without the ones above it.

An arrow means: uses

twitch.eventsub → twitch.helix → twitch.auth → http and tls, from Blood

- `twitch.eventsub`: chat and events. Typed events, one session.
- `twitch.helix`: sends chat, calls the API. One type per endpoint.
- `twitch.auth`: hands out a valid token, and saves a new one before using it.
- `http` and `tls`: WebSocket for EventSub, HTTPS for the API and login.

```
workspace.blood        members, toolchain pin, capability grants
pkg/auth/              login, refresh, token storage
pkg/helix/             API client and endpoints
pkg/eventsub/          event types, session logic, one network driver
apps/chatlog/          example: print a channel's chat
apps/bot/              example: reply to a command
fixtures/              recorded event payloads
```

Command helpers for bots become a fourth package later. They must not leak into the three above.

Publishing is a Git tag, because Blood has no central registry. Users add one package with `blood pkg add github:owner/repo@v0.1.0 --path pkg/eventsub`.

## Design of each part

The code in this section comes from one small file that passes `blood check` and two tests on Blood 0.0.19. It shows shapes, not finished code.

### The shared pattern

Every connection has two halves. The logic half takes a message and the current time, and returns actions. The driver half owns the socket and carries the actions out. Tests drive the logic half directly.

```blood
pub enum Action {
    Send(str),
    Emit(Event),
    Reconnect { after_ms: u64 },
}

pub fn Session.receive(mut s: Session, message: Message, now_ns: u64, mut out: Vec<Action>)

/// The one seam between session logic and the network.
pub service Link {
    fn next(deadline_ns: u64) -> Option<str> fails { LinkError }
    fn send(text: str) -> () fails { LinkError }
}

pub fn run(mut s: Session, on: (Event) -> ()) needs { Link, std.sys.Clock } fails { LinkError }
```

The real `Link` wraps `http.WsConn`. The test `Link` plays back a list of messages.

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

### twitch.eventsub: chat and events

- Events are one enum, matched by the caller. Blood cannot store callbacks.
- Unknown message and event types stay readable as raw text. They are never an error, because Twitch adds new ones.
- Twitch sends a keepalive when nothing else happens. If none arrives in time, reconnect. Wait longer each time, with random jitter.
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
| TLS 1.3 only, unaudited | No IRC, because Twitch's IRC hosts only accept 1.2. The EventSub, login and API hosts work. |
| The dialer uses IPv4 only | Networks with only IPv6 will not work. |
| Closures cannot be stored | No `on_message(callback)`. Use an event enum. |
| A WebSocket needs exclusive access to read or write | One task owns the socket. Others send to it through a channel, and reads use short deadlines so sends are not held up. |
| Views cannot outlive the text they came from | Views inside the decoder, owned text in events that reach the caller. |
| `std.Map` is open to hash flooding | Use `std.SecureMap` for keys that come from chat, such as names. |
| No compatibility promise before 1.0 | Pin the compiler version. Upgrade in its own pull request. |

## Testing

Most tests need no network:

- **Event decoding:** recorded payloads, plus property tests. Any text must decode or fail cleanly.
- **Sessions:** scripted messages and a fake clock. Cover reconnect, missed keepalive, failed subscribe, revoked subscription and overlap during an EventSub reconnect.
- **Tokens:** crash between refresh and save, and two callers refreshing at once.
- **Helix and EventSub:** Twitch’s own [twitch-cli](https://github.com/twitchdev/twitch-cli) has a mock API and a mock EventSub server.
- **Live check:** a manual or nightly run that reads a busy channel. It never blocks a merge.

## Build order

Each step ends with something that can be shown working. Do not start the next one before its check passes.

| Step | Build | Done when |
| --- | --- | --- |
| 0 | A throwaway program that connects to `eventsub.wss.twitch.tv`, `id.twitch.tv` and `api.twitch.tv` | **Done.** All three finish a TLS 1.3 handshake |
| 1 | `twitch.auth` | Device login works, and the token survives a restart and a forced refresh |
| 2 | `twitch.helix` with four endpoints | It sends a chat message, and handles a mocked 429 |
| 3 | `twitch.eventsub` and the `chatlog` example | It reads a busy channel for an hour, and recovers after the network is cut |
| 4 | The `bot` example | The bot answers a command, and survives a reconnect from the mock server |
| 5 | More endpoints, event types and bot helpers | Decided by what people ask for |

Steps 1 to 3 make the first useful release.

## Open questions

- [ ] Licence. MIT matches most of the libraries above.
