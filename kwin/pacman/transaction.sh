#!/usr/bin/bash
set -euo pipefail
export PATH=/usr/bin
export LC_ALL=C

directory=/usr/local/lib/windows-pointer-linux

fail() {
    printf 'WindowsPointer: %s\n' "$*" >&2
    exit 1
}

[[ $EUID == 0 ]] || fail "The transaction hook requires root."
[[ $# == 2 ]] || fail "Expected a phase and a session user."
phase=$1
user=$2
entry=$(getent passwd "$user") || fail "Unknown session user: $user"
IFS=: read -r user _ uid _ _ user_home _ <<< "$entry"
[[ $uid != 0 && $user_home == /* ]] || fail "Expected an unprivileged session user."

worker=(runuser -u "$user" -- env -i "HOME=$user_home" "USER=$user" PATH=/usr/bin LC_ALL=C
    /usr/bin/bash "$directory/kwin/pacman/bundle.sh")

case "$phase" in
    post)
        exec "${worker[@]}" post "$PPID"
        ;;
    pre)
        ;;
    *)
        fail "Unknown phase: $phase"
        ;;
esac

mapfile -t targets
[[ ${#targets[@]} -gt 0 ]] || fail "pacman provided no targets."
[[ /proc/$PPID/exe -ef /usr/bin/pacman ]] || fail "Expected pacman as the hook's parent."
mapfile -d '' -t command < "/proc/$PPID/cmdline"

# NeedsTargets supplies package names. Replay the ordinary sync upgrade in
# print mode using the databases already refreshed by the parent transaction.
plan_options=()
plan_targets=()
sync=0
upgrades=0
end_options=0
for argument in "${command[@]:1}"; do
    if [[ $end_options == 1 ]]; then
        plan_targets+=("$argument")
        continue
    fi
    case "$argument" in
        --sync)
            sync=1
            ;;
        --refresh)
            ;;
        --sysupgrade)
            upgrades=$((upgrades + 1))
            ;;
        --noconfirm|--confirm|--needed)
            plan_options+=("$argument")
            ;;
        --)
            end_options=1
            ;;
        [!-]*)
            plan_targets+=("$argument")
            ;;
        *)
            [[ $argument =~ ^-[Syu]+$ ]] ||
                fail "Cannot inspect this transaction. Use paru -Syu or pacman -Syu for these packages."
            flags=${argument#-}
            [[ $flags != *S* ]] || sync=1
            flags=${flags//[Sy]/}
            upgrades=$((upgrades + ${#flags}))
            ;;
    esac
done
case "$sync:$upgrades" in
    1:1) sysupgrade=-Su ;;
    1:2) sysupgrade=-Suu ;;
    *) fail "Use paru -Syu or pacman -Syu for these packages." ;;
esac
plan=$(pacman "$sysupgrade" "${plan_options[@]}" --print --print-format $'%n\t%v\t%f\t%h' -- "${plan_targets[@]}" </dev/null)
cache_dirs=$(pacman-conf CacheDir)
mapfile -t caches <<< "$cache_dirs"

records=()
for target in "${targets[@]}"; do
    case "$target" in
        kwin|libinput|plasma-desktop) ;;
        *) fail "Unexpected package: $target" ;;
    esac
    record=$(awk -F '\t' -v target="$target" '$1 == target {print}' <<< "$plan")
    [[ -n $record && $record != *$'\n'* ]] || fail "Cannot identify the incoming $target package."
    IFS=$'\t' read -r package version filename digest <<< "$record"
    [[ $filename =~ ^[[:alnum:]_.+:%-]+$ && $digest =~ ^[[:xdigit:]]{64}$ ]] ||
        fail "Cannot verify the incoming $target package archive."
    archive=
    for cache in "${caches[@]}"; do
        candidate="$cache/$filename"
        if [[ -f $candidate ]]; then
            archive=$candidate
            break
        fi
    done
    [[ -n $archive ]] || fail "Package archive is missing from pacman's cache: $filename"
    records+=("$package"$'\t'"$version"$'\t'"$digest"$'\t'"$archive")
done

printf '%s\n' "${records[@]}" | "${worker[@]}" pre "$PPID"
