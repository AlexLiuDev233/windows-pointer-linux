#!/usr/bin/bash
set -euo pipefail
export PATH=/usr/bin

if [[ $EUID != 0 || $# != 1 ]]; then
    printf 'Usage: sudo bash kwin/install-pacman-hooks.sh SESSION_USER\n' >&2
    exit 1
fi

user=$1
[[ $user =~ ^[[:alnum:]_][[:alnum:]_.-]*$ ]] || exit 1
entry=$(getent passwd "$user")
IFS=: read -r user _ uid _ _ user_home _ <<< "$entry"
[[ $uid != 0 && $user_home == /* ]] || exit 1

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
directory=/usr/local/lib/windows-pointer-linux
hook_dir=/etc/pacman.d/hooks
bundle="$user_home/.local/share/windows-pointer-linux/kwin"
as_user=(runuser -u "$user" --)

if ! "${as_user[@]}" test -x "$bundle/bin/kwin_wayland" ||
    ! "${as_user[@]}" test -r "$bundle/lib/libkwin.so.6" ||
    ! "${as_user[@]}" test -r "$bundle/system-kwin.sha256"; then
    printf 'WindowsPointer: set up the KWin user-session bundle in kwin/README.md first.\n' >&2
    exit 1
fi

targets=(kwin)
if "${as_user[@]}" test -r "$bundle/system-libinput.sha256"; then
    targets+=(libinput)
fi
if "${as_user[@]}" test -r "$bundle/touchpad-plugins/plasma/kcms/systemsettings/kcm_touchpad.so"; then
    targets+=(plasma-desktop)
fi

(
    cd "$repo"
    for path in kwin/pacman/{transaction,bundle}.sh kwin/prepare.sh kwin/*.patch \
        kwin/{adapter.cpp,adapter.h,konsole_scroll.h,repeated_scroll.h} \
        kwin/touchpad-kcm/CMakeLists.txt src/engine.cpp include/windows_pointer/engine.hpp; do
        install -D -m 644 -- "$path" "$directory/$path"
    done
)

install -d -m 755 "$hook_dir"
write_hook() {
    local file=$1 when=$2 phase=$3 description=$4 temporary
    temporary=$(mktemp "$hook_dir/.windows-pointer.XXXXXXXX")
    {
        printf '[Trigger]\nOperation = Install\nOperation = Upgrade\nType = Package\n'
        printf 'Target = %s\n' "${targets[@]}"
        printf '\n[Action]\nDescription = %s\nWhen = %s\n' "$description" "$when"
        printf 'Exec = /usr/bin/bash %s/kwin/pacman/transaction.sh %s %s\n' "$directory" "$phase" "$user"
        if [[ $phase == pre ]]; then
            printf 'NeedsTargets\nAbortOnFail\n'
        fi
    } > "$temporary"
    chmod 644 "$temporary"
    mv -fT -- "$temporary" "$hook_dir/$file"
}

write_hook 95-windows-pointer-deploy.hook PostTransaction post "Installing the patched Windows Pointer session bundle"
write_hook 05-windows-pointer-build.hook PreTransaction pre "Building Windows Pointer patches for the incoming packages"
printf 'WindowsPointer: installed pacman hooks for %s (%s).\n' "$user" "${targets[*]}"
