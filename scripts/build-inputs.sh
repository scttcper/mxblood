#!/bin/sh
# Compare content across checkouts, including additions and deletions. Git
# checkout times and the timestamp on a downloaded ZIP are unrelated.
set -eu
cd "$(dirname "$0")/.."
export LC_ALL=C
shasum -a 256 workspace.blood package.lock scripts/blood.sha256 \
    core/*.blood mapper/*.blood editor/*.blood compat/*.blood \
    mac/*.plist mac/*.strings mac/*.png mac/artwork/*.png ./*.sh scripts/*.sh
