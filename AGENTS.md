# AGENTS.md

## Status
Set up only. pkg/irc, pkg/chat and apps/chatlog are placeholders, and no library code exists yet.
Not usable yet: the verify-live skill (needs step 2), fixtures/ (starts in step 1), and any real fuzzing (the one fuzz test is a placeholder).
Step 0 found that Twitch's chat host only accepts TLS 1.2, and Blood only speaks 1.3. Step 2 is blocked until the user picks a way around it.
On Linux, install `lld` as well as Clang: dev builds in Blood 0.0.19 do not link with GNU ld (anomalyco/blood#82).

## Project
A Twitch library in Blood 0.0.19: chat, login, API and EventSub.
Blood is pre-alpha and changes between versions. Do not write it from memory.

## Commands (run these exactly)
- Learn the language: `blood guide`, then `blood guide std`
- Find a definition: `blood show NAME`, or `blood map PATH`
- Quick check: `blood check pkg/irc`
- Test one: `blood test -k 'part of the name'`
- Test all: `blood test --skip-tag fuzz`
- Fuzz: `blood test --engine vm --tag fuzz --fuzz 30s`
- Before every push: `sh tools/gate.sh`

## Hard boundaries
- Never open a socket or read a clock in session logic. Take the time as an argument and return actions.
- Never add `needs` to pkg/irc. Put that code in pkg/chat.
- Never call a package that is not in your package's `deps`. Blood will not stop you, but the gate will.
- Never log or print a token. Keep it in `std.crypto.Secret`.
- Never fail on an unknown Twitch message. Return it as `Unknown` with its raw text.
- Do not edit fixtures/ to make a test pass. Record a new line instead.
- Ask before: new dependencies, a new Blood version, changes to login or token storage, any real message sent to Twitch.

## Design rules
- Events are one enum the caller matches. Blood cannot store callbacks.
- Views stay inside the parser. Events own their text.
- One task owns each socket.
- Use `std.SecureMap` for keys that come from chat.

## Done
- The gate passes, and its output is in the pull request.
- The evidence for this kind of change is there too: see docs/evidence.md.
- Say which input reaches each new branch. There is no coverage tool.

## Process
- One build step at a time. Refactor first, then change behaviour.
- If Twitch's docs and this repository disagree, stop and ask.

## More
- docs/architecture.md, docs/feature-map.md
- Skills: verify-live, upgrade-blood
