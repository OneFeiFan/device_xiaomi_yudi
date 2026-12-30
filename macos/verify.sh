#!/bin/sh
# SPDX-License-Identifier: MIT
# Local check only. Never initialize submodules, boot, mount or write device data.
set -eu
here=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
tree=$here/integration
test "$#" -ge 1 || { echo "Usage: $0 KERNEL_CHECKOUT [--slot SLOT] [--boot IMG] [--recovery IMG]" >&2; exit 2; }
pinned=$(git -C "$here/.." rev-parse HEAD:macos/integration)
test -f "$tree/.git" && test "$(git -C "$tree" rev-parse HEAD)" = "$pinned" || {
    echo "Check out the pinned macos/integration submodule first." >&2
    exit 1
}
exec python3 -IB "$tree/tools/gpu-native/launch/verify-rec.py" "$here/.." "$@"
