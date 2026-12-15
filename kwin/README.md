# KWin 6.8 on Plasma Wayland

The adapter runs in KWin’s libinput path. It preserves physical mouse report
boundaries, shares the engine across mice, and uses the scale of the output
under the cursor. KWin passes the original unaccelerated delta to Wayland
relative-pointer clients. Touchpad cursor motion, tablet input, virtual
pointers, and fractional raw deltas use the standard KWin path.

## Build

Use the source, distribution patches, build dependencies, and CMake options
for your installed KWin package. On Arch Linux, use the packaging recipe for
your installed release. Run the adapter’s preparation script after applying
the distribution patches and before configuring KWin.

```sh
bash kwin/prepare.sh /path/to/kwin-6.8.4
cmake -S /path/to/kwin-6.8.4 -B build/kwin-compositor -G Ninja \
  -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr \
  -DKDE_INSTALL_LIBEXECDIR=lib -DBUILD_TESTING=OFF
cmake --build build/kwin-compositor --target kwin
```

## Configure

With the patched KWin running in your Plasma Wayland session, these settings
take effect when KWin next starts. Pointer speed accepts `1/20` through
`20/20`. `10/20` and Enhance Pointer Precision are the Windows 11 defaults.

```sh
kwriteconfig6 --file kwinrc --group WindowsPointer --key Enabled --type bool true
kwriteconfig6 --file kwinrc --group WindowsPointer --key PointerSpeed '10/20'
kwriteconfig6 --file kwinrc --group WindowsPointer --key EnhancePointerPrecision --type bool true
kwriteconfig6 --file kwinrc --group WindowsPointer --key RepeatedTouchpadScroll --type bool true
kwriteconfig6 --file kwinrc --group WindowsPointer --key KonsoleKineticScroll --type bool true
```

`RepeatedTouchpadScroll` defaults to `false` and can be enabled independently
of physical mouse acceleration. Select two-finger scrolling in Plasma’s
touchpad settings. Each new same-direction stroke started within 300 ms of
the previous stroke’s end adds 0.25× to the scroll multiplier, up to 2×.
Pausing longer or reversing direction restores 1×. Each touchpad and scroll
axis tracks its own sequence.

`KonsoleKineticScroll` defaults to `false`. It gives fast vertical two-finger
strokes over Konsole a brief deceleration after release. Konsole still renders
the scrollback in whole lines. The setting applies to Konsole’s Wayland
windows and takes effect at the next login.

## Fine touchpad scroll speed

Plasma Desktop 6.8 uses preset positions for the touchpad scroll speed
slider. KWin already stores a per-device decimal factor. The optional
Touchpad settings patch keeps the preset slider and makes the adjacent field
editable in increments of 0.01. The field shows the actual multiplier, not
the preset position: 0.20 lies between the old positions 1 (0.10) and 2 (0.30).

With the Qt 6, KDE Frameworks and extra-cmake-modules development packages
installed, build the settings module from the matching Plasma Desktop source:

```sh
plasma_src=/path/to/plasma-desktop-6.8.4
patch --forward --fuzz=0 -d "$plasma_src" -p1 < kwin/plasma-touchpad-6.8.3.patch
cmake -S kwin/touchpad-kcm -B build/touchpad-kcm -G Ninja \
  -DPLASMA_DESKTOP_SOURCE_DIR="$plasma_src"
cmake --build build/touchpad-kcm --target kcm_touchpad

plugins="$HOME/.local/share/windows-pointer-linux/kwin/touchpad-plugins"
install -D -m 755 build/touchpad-kcm/plugins/plasma/kcms/systemsettings/kcm_touchpad.so \
  "$plugins/plasma/kcms/systemsettings/kcm_touchpad.so"
QT_PLUGIN_PATH="$plugins${QT_PLUGIN_PATH:+:$QT_PLUGIN_PATH}" kcmshell6 kcm_touchpad
```

The command opens the patched Touchpad settings page without replacing the
system module. Enter a multiplier and apply the change; no logout is needed.
Use the original System Settings entry to open the unchanged system module.
Rebuild the user module against matching sources before use after a Plasma
update.

## Arch Linux user-session setup

The following commands apply to the standard Plasma Wayland systemd user unit
whose vendor command is `/usr/bin/kwin_wayland_wrapper --xwayland`. They put
the patched library and a copy of the installed compositor in the current
user’s home directory. The copied compositor runs without the system binary’s
`CAP_SYS_NICE` file capability. The launcher falls back to system KWin if the
installed executable or library changes.

```sh
bundle="$HOME/.local/share/windows-pointer-linux/kwin"
dropin="$HOME/.config/systemd/user/plasma-kwin_wayland.service.d"
install -d "$bundle/bin" "$bundle/lib" "$bundle/runtime" "$dropin"
install -m 755 /usr/bin/kwin_wayland "$bundle/runtime/kwin_wayland"
install -m 755 kwin/session-kwin-wayland.sh "$bundle/bin/kwin_wayland"
install -m 755 build/kwin-compositor/bin/libkwin.so.6 "$bundle/lib/libkwin.so.6"
sha256sum /usr/bin/kwin_wayland /usr/lib/libkwin.so.6 > "$bundle/system-kwin.sha256"
cat > "$dropin/60-windows-pointer.conf" <<'EOF'
[Service]
ExecStart=
ExecStart=/usr/bin/bash -c "export PATH='%h/.local/share/windows-pointer-linux/kwin/bin':$$PATH; exec /usr/bin/kwin_wayland_wrapper --xwayland"
EOF
systemctl --user daemon-reload
```

Sign out and back into Plasma Wayland to activate the change. Move a physical
mouse and check for `WindowsPointer: processing mouse reports` in
`journalctl --user -b -u plasma-kwin_wayland.service`. Setting `Enabled` to
`false` switches back to normal motion on the next session. Removing the
`60-windows-pointer.conf` drop-in and reloading the user manager restores the
system compositor on the next session.

## Switch from pointer motion to two-finger scrolling

KWin receives the scroll events after libinput recognizes the gesture. On
libinput 1.32.0, apply the companion patch to the source for your installed
package. It recognizes parallel two-finger motion after each finger moves
0.5 mm and sends the first scroll delta in the same input report. When a
second finger joins an ongoing pointer motion, nearby fingers can start
scrolling as soon as either finger moves 0.5 mm. The patch also allows wider
horizontal finger spacing away from the click and palm regions, where speed
alone could otherwise cause the second finger to be treated as a thumb.
Libinput still checks for pinches, taps, and dragging.

From the repository root, build libinput with the distribution’s usual
dependencies and options. The following commands use the Arch session bundle
above and the libinput 1.32.0 shared-library name.

```sh
libinput_src=/path/to/libinput-1.32.0
patch --forward -d "$libinput_src" -p1 < kwin/libinput-1.32.0.patch
meson setup build/libinput "$libinput_src" --prefix=/usr \
  -Ddebug-gui=false -Dtests=false -Dlua-plugins=enabled
meson compile -C build/libinput input:shared_library

bundle="$HOME/.local/share/windows-pointer-linux/kwin"
install -d "$bundle/libinput"
install -m 755 build/libinput/libinput.so.10.13.0 "$bundle/libinput/libinput.so.10"
install -m 755 kwin/session-kwin-wayland.sh "$bundle/bin/kwin_wayland"
sha256sum /usr/lib/libinput.so.10 > "$bundle/system-libinput.sha256"
```

Sign out and back in, move the cursor with one finger, and place a second
finger nearby while continuing the motion. The launcher uses system libinput
if the installed library changes. Removing `system-libinput.sha256` from the
bundle restores system libinput on the next session.

## Rebuild automatically after Arch package updates

Set up the user-session bundle above and install the build tools and
dependencies for the components you use. Check the Arch packaging recipes
for the matching releases. The hooks use Git, GnuPG and makepkg to fetch and
verify the Arch package sources. KWin and the touchpad settings module use
CMake and Ninja. The KWin build also needs `extra-cmake-modules`,
`plasma-wayland-protocols`, `vulkan-headers` and `wayland-protocols`.
The libinput build uses Meson and Ninja.

```sh
sudo bash kwin/install-pacman-hooks.sh "$(id -un)"
```

The installer always registers KWin and includes libinput and the Plasma
touchpad settings module if they are present in the user's bundle. Rerun the
installer after changing the selected components or updating this project's
patches. The hooks use the installed copy of the project files and build as
the session user.

Run a standard sync upgrade such as `paru -Syu` or `sudo pacman -Syu`.
Paru runs pacman for repository packages, so both commands use the same
hooks. For transactions involving a registered package, the
pre-transaction hook identifies the incoming archive and builds the patches
while pacman still uses the installed dependencies. An unsupported release,
source verification failure, or patch or build error aborts the transaction.
The hooks try the patches for KWin and Plasma Desktop 6.8.x and libinput
1.32.x. Patch context must match exactly, though line numbers may move.
The patches have been used with KWin and Plasma Desktop 6.8.3 and 6.8.4
and libinput 1.32.0. A new release series needs a port.

After pacman commits, the post-transaction hook verifies the installed files
against the incoming archive and publishes the built files to the session
bundle. A deployment error at this point leaves the pacman transaction
committed. Sign out and back in to load the new bundle.

The hook can inspect standard sync upgrades in pacman's short and long
option forms. Other transaction forms involving a registered package,
such as `pacman -U`, are aborted because the hook receives package names
without versions.
To remove the integration, delete
`/etc/pacman.d/hooks/05-windows-pointer-build.hook` and
`/etc/pacman.d/hooks/95-windows-pointer-deploy.hook` as root.
