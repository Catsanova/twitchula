#!/bin/sh
# Runs chatlog on a busy channel, cuts the connection for a minute, and saves the output.
# NOT USABLE until step 3: chatlog is a placeholder, and everything after that check is untested.
set -eu
channel=${1:?usage: verify-live.sh CHANNEL}
if grep -q PLACEHOLDER apps/chatlog/main.blood; then
    echo "verify-live: chatlog is still a placeholder (step 3 is not built)" >&2
    exit 1
fi
out=.blood/verify-live.txt
rule="OUTPUT -p tcp --dport 443 -j REJECT --reject-with tcp-reset"
blood build --dev chatlog.main -o .blood/chatlog
.blood/chatlog "$channel" >"$out" 2>&1 &
pid=$!
trap 'kill $pid 2>/dev/null || :; iptables -D $rule 2>/dev/null || :' EXIT
sleep 60
echo "=== connection cut ===" >>"$out"
iptables -I $rule
sleep 60
iptables -D $rule
echo "=== connection restored ===" >>"$out"
sleep 120
echo "saved to $out"
