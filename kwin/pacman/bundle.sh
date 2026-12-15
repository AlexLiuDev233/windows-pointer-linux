#!/usr/bin/bash
set -euo pipefail
shopt -s nullglob

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
bundle="$HOME/.local/share/windows-pointer-linux/kwin"
stage="$bundle/.pacman-stage"
kcm=plasma/kcms/systemsettings/kcm_touchpad.so

fail() {
    printf 'WindowsPointer: %s\n' "$*" >&2
    exit 1
}

replace() {
    local source=$1 destination=$2 mode=$3 temporary
    mkdir -p -- "$(dirname -- "$destination")"
    temporary=$(mktemp -- "$destination.new.XXXXXXXX")
    if ! install -m "$mode" -- "$source" "$temporary" || ! mv -fT -- "$temporary" "$destination"; then
        rm -f -- "$temporary"
        fail "Could not publish $destination."
    fi
}

build_package() (
    local package=$1 version=$2 digest=$3 archive=$4
    local tag=${version#*:} upstream work source build
    upstream=${tag%-*}
    work="$stage/$package"
    build="$work/build"
    mkdir -p "$work/stock" "$work/downloads"

    if ! [[ $package == kwin && $upstream =~ ^6\.8\.[0-9]+$ ||
            $package == plasma-desktop && $upstream =~ ^6\.8\.[0-9]+$ ||
            $package == libinput && $upstream =~ ^1\.32\.[0-9]+$ ]]; then
        fail "No project patch for $package $version. Port the patch and reinstall the hooks."
    fi
    printf '%s  %s\n' "$digest" "$archive" | sha256sum --check --status ||
        fail "Package archive failed verification: $archive"

    printf 'WindowsPointer: preparing %s %s\n' "$package" "$version"
    GIT_TERMINAL_PROMPT=0 git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$tag" \
        "https://gitlab.archlinux.org/archlinux/packaging/packages/$package.git" "$work/recipe"
    cd "$work/recipe"
    GNUPGHOME=$(mktemp -d /tmp/windows-pointer-gpg.XXXXXXXX)
    export GNUPGHOME
    trap 'gpgconf --kill gpg-agent || true; rm -rf -- "$GNUPGHOME"' EXIT
    local keys=(keys/pgp/*.asc)
    if (( ${#keys[@]} )); then
        gpg --batch --quiet --import "${keys[@]}"
    fi
    SRCDEST="$work/downloads" BUILDDIR="$work/recipe" makepkg --nobuild --nodeps --nocolor </dev/null
    cd "$work"
    source="$work/recipe/src/$package-$upstream"

    local files file library hash
    case "$package" in
        kwin)
            files=(usr/bin/kwin_wayland usr/lib/libkwin.so.6)
            bsdtar -xf "$archive" -C stock usr/bin/kwin_wayland 'usr/lib/libkwin.so.6*'
            bash "$repo/kwin/prepare.sh" "$source"
            cmake -S "$source" -B "$build" -G Ninja -DCMAKE_BUILD_TYPE=Release \
                -DCMAKE_INSTALL_PREFIX=/usr -DKDE_INSTALL_LIBEXECDIR=lib -DBUILD_TESTING=OFF
            cmake --build "$build" --parallel "${CMAKE_BUILD_PARALLEL_LEVEL:-4}" --target kwin
            install -m 755 "$build/bin/libkwin.so.6" patched.so
            ;;
        libinput)
            files=(usr/lib/libinput.so.10)
            bsdtar -xf "$archive" -C stock 'usr/lib/libinput.so.10*'
            source="$work/recipe/src/libinput"
            patch --batch --forward --fuzz=0 -d "$source" -p1 < "$repo/kwin/libinput-1.32.0.patch"
            meson setup "$build" "$source" --prefix=/usr -Ddebug-gui=false -Dtests=false \
                -Ddocumentation=false -Dlua-plugins=enabled
            meson compile -C "$build" input:shared_library
            local libraries
            mapfile -d '' -t libraries < <(
                find "$build" -maxdepth 1 -type f -name 'libinput.so.10.*.*' -print0
            )
            [[ ${#libraries[@]} == 1 ]] || fail "Expected a single built libinput library."
            install -m 755 "${libraries[0]}" patched.so
            ;;
        plasma-desktop)
            files=("usr/lib/qt6/plugins/$kcm")
            bsdtar -xf "$archive" -C stock "${files[@]}"
            patch --batch --forward --fuzz=0 -d "$source" -p1 < "$repo/kwin/plasma-touchpad-6.8.3.patch"
            cmake -S "$repo/kwin/touchpad-kcm" -B "$build" -G Ninja \
                -DPLASMA_DESKTOP_SOURCE_DIR="$source"
            cmake --build "$build" --parallel "${CMAKE_BUILD_PARALLEL_LEVEL:-4}" --target kcm_touchpad
            install -m 755 "$build/plugins/$kcm" patched.so
            ;;
    esac

    for file in "${files[@]}"; do
        library=$(realpath -e -- "stock/$file")
        [[ $library == "$work/stock/"* && -f $library ]] ||
            fail "Unexpected path in $package: $file"
        read -r hash _ < <(sha256sum -- "$library")
        printf '%s  /%s\n' "$hash" "$file"
    done > expected.sha256
    if [[ $package == kwin ]]; then
        install -m 755 stock/usr/bin/kwin_wayland kwin_wayland
    fi
    rm -rf -- "$build" "$work/downloads" "$work/recipe" "$work/stock"
)

[[ $EUID != 0 ]] || fail "Run the bundle worker as the session user."
[[ $# == 2 ]] || fail "Expected a phase and a transaction ID."
phase=$1
transaction=$2
case "$phase" in
    pre)
        [[ -x "$bundle/bin/kwin_wayland" ]] || fail "Set up the user-session bundle first."
        rm -rf -- "$stage"
        mkdir -m 700 -- "$stage"
        trap 'rm -rf -- "$stage"' EXIT
        while IFS=$'\t' read -r package version digest archive; do
            build_package "$package" "$version" "$digest" "$archive" </dev/null
        done
        printf '%s\n' "$transaction" > "$stage/transaction"
        trap - EXIT
        ;;
    post)
        [[ -f "$stage/transaction" && $(<"$stage/transaction") == "$transaction" ]] ||
            fail "No prepared bundle for this transaction."

        for manifest in "$stage"/*/expected.sha256; do
            sha256sum --check "$manifest" || fail "The installed package differs from the prepared transaction."
        done

        if [[ -d "$stage/libinput" ]]; then
            replace "$stage/libinput/patched.so" "$bundle/libinput/libinput.so.10" 755
            replace "$stage/libinput/expected.sha256" "$bundle/system-libinput.sha256" 644
        fi
        if [[ -d "$stage/plasma-desktop" ]]; then
            replace "$stage/plasma-desktop/patched.so" "$bundle/touchpad-plugins/$kcm" 755
        fi
        if [[ -d "$stage/kwin" ]]; then
            replace "$stage/kwin/kwin_wayland" "$bundle/runtime/kwin_wayland" 755
            replace "$stage/kwin/patched.so" "$bundle/lib/libkwin.so.6" 755
            replace "$stage/kwin/expected.sha256" "$bundle/system-kwin.sha256" 644
        fi
        rm -rf -- "$stage"
        printf 'WindowsPointer: updated the session bundle. Sign out and back in to load it.\n'
        ;;
    *)
        fail "Unknown phase: $phase"
        ;;
esac
