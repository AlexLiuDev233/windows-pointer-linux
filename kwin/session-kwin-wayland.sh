#!/usr/bin/env bash
set -euo pipefail

bundle=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)

if [[ -x "$bundle/runtime/kwin_wayland" && -r "$bundle/lib/libkwin.so.6" && -r "$bundle/system-kwin.sha256" ]] &&
   sha256sum --check --status "$bundle/system-kwin.sha256"; then
    if [[ -r "$bundle/libinput/libinput.so.10" && -r "$bundle/system-libinput.sha256" ]] &&
       sha256sum --check --status "$bundle/system-libinput.sha256"; then
        export LD_LIBRARY_PATH="$bundle/libinput${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
    fi
    export LD_LIBRARY_PATH="$bundle/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
    exec "$bundle/runtime/kwin_wayland" "$@"
fi

echo "WindowsPointer: the installed KWin changed or the adapter is missing. Starting system KWin." >&2
exec /usr/bin/kwin_wayland "$@"
