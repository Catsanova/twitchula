---
name: verify-live
description: Prove chat reading and reconnecting against real Twitch by running chatlog across a cut connection. Not usable until step 3 of docs/architecture.md is built.
---

**Not usable yet.** `chatlog` is a placeholder until step 3, and the script stops with an error while it is. The part after that check has never been run: test it as part of step 3.

Run on Linux, on a machine you can cut off from the network. It needs `iptables` and root, and blocks all outgoing HTTPS for a minute:

    sudo env "PATH=$PATH" "HOME=$HOME" sh .claude/skills/verify-live/verify-live.sh CHANNEL

Pick a channel that is busy now. Put the saved output in the pull request, and check that messages appear both before and after the cut. Reading chat needs a login: `chatlog` must take its token from a file outside the repository. Never pass a token on the command line, and check that the output holds none before sharing it.
