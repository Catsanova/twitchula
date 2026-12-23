#!/bin/sh
# Checks each package with only the packages it is allowed to use.
set -eu
root=$(pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

only() { # the package under test, then what it may use
    rm -rf "$tmp/w"
    mkdir -p "$tmp/w/pkg"
    for p in "$@"; do cp -R "$root/pkg/$p" "$tmp/w/pkg/$p"; done
    if grep -q '"http"' "$tmp"/w/pkg/*/package.blood; then
        cp "$root/workspace.blood" "$tmp/w/"
    else # Blood refuses the http grants when nothing here uses http
        pin=$(grep 'toolchain:' "$root/workspace.blood")
        printf 'Workspace {\n    members: ["pkg/*"]\n%s\n}\n' "$pin" >"$tmp/w/workspace.blood"
    fi
    (cd "$tmp/w" && blood pkg lock >/dev/null && blood check) || {
        echo "boundary broken: pkg/$1 uses something outside: $*" >&2
        exit 1
    }
}

if grep -rn "needs" "$root/pkg/irc" --include='*.blood'; then
    echo "boundary broken: pkg/irc must stay pure" >&2
    exit 1
fi
only irc
only chat irc
