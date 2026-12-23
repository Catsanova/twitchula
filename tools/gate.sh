#!/bin/sh
# The one gate. CI and agents run exactly this.
set -eu
blood pkg lock
git diff --exit-code -- package.lock
blood check
blood build --dev chatlog.main -o .blood/chatlog
blood build --dev tlscheck.main -o .blood/tlscheck
blood test --skip-tag fuzz
blood lint pkg/
blood lint --dead pkg/
sh tools/boundary.sh
