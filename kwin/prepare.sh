#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 1 ]]; then
    echo "Usage: bash kwin/prepare.sh /path/to/kwin-6.8.x" >&2
    exit 2
fi

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source_tree=$(cd -- "$1" && pwd)

if ! grep -Eq '^set\(PROJECT_VERSION "6\.8\.[0-9]+"\) # Handled by release scripts$' "$source_tree/CMakeLists.txt"; then
    echo "Expected a KWin 6.8 source tree." >&2
    exit 1
fi

for patch_name in kwin-6.8.3.patch repeated-scroll-6.8.3.patch konsole-scroll-6.8.3.patch; do
    patch_file="$repo/kwin/$patch_name"
    if patch --dry-run --batch --forward --fuzz=0 --silent -d "$source_tree" -p1 -i "$patch_file" >/dev/null; then
        patch --batch --forward --fuzz=0 -d "$source_tree" -p1 -i "$patch_file"
    elif ! patch --dry-run --batch --reverse --forward --fuzz=0 --silent -d "$source_tree" -p1 -i "$patch_file" >/dev/null; then
        echo "$patch_name does not match this KWin source tree." >&2
        exit 1
    fi
done

adapter_dir="$source_tree/src/windows_pointer"
install -d "$adapter_dir/include/windows_pointer"
install -m 644 "$repo/kwin/adapter.h" "$repo/kwin/adapter.cpp" "$repo/kwin/konsole_scroll.h" "$repo/kwin/repeated_scroll.h" "$repo/src/engine.cpp" "$adapter_dir/"
install -m 644 "$repo/include/windows_pointer/engine.hpp" "$adapter_dir/include/windows_pointer/"
