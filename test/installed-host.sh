#!/bin/sh
# Usage: sh test/installed-host.sh PROVIDER.tgz INSTALLED_HELPER OWNED_WINDOW [AT_SPI_ROOT]
# All desktop actions happen in a new PID/network/IPC namespace with a fresh Xvfb and session bus.
set -eu
[ "$#" -eq 3 ] || [ "$#" -eq 4 ] || { echo 'expected: tarball installed-helper fixture [at-spi-root]' >&2; exit 2; }
tests=$(dirname "$(realpath "$0")"); project=$(dirname "$tests")
tarball=$(realpath "$1"); helper=$(realpath "$2"); fixture=$(realpath "$3"); runtime=$(realpath "${4:-/}")
node=$(realpath "$(command -v node)")
[ -x "$helper" ] && [ -x "$fixture" ] && [ -f "$tarball" ] || exit 2
stage=$(mktemp -d); trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/home" "$stage/host"
cp "$tests/installed-host.mjs" "$tests/managed-admission.mjs" "$stage/host/"
# Install in an independent consumer with the same locked public peers. No source checkout in the namespace.
cp "$project/package-lock.json" "$stage/host/"
node --input-type=module - "$project/package.json" "$stage/host/package.json" <<'JS'
import { readFileSync, writeFileSync } from 'node:fs'
const { devDependencies, peerDependencies } = JSON.parse(readFileSync(process.argv[2], 'utf8'))
writeFileSync(process.argv[3], JSON.stringify({ name:'isolated-desktop-host', type:'module', private:true,
  devDependencies, dependencies:peerDependencies }))
JS
cache=$(npm config get cache)
(cd "$stage/host" && env -i PATH="$PATH" HOME="$stage/home" npm_config_cache="$cache" \
  npm install --offline --ignore-scripts --no-audit --no-fund "$tarball")
set -- bwrap --die-with-parent --new-session --unshare-all --cap-drop ALL --clearenv \
  --ro-bind /usr /usr --symlink usr/bin /bin --symlink usr/lib /lib --symlink usr/lib64 /lib64 \
  --dev /dev --proc /proc --tmpfs /tmp --tmpfs /run --dir /var/lib/xkb --dir /etc \
  --ro-bind /etc/machine-id /etc/machine-id --ro-bind /etc/passwd /etc/passwd --ro-bind /etc/group /etc/group \
  --ro-bind /etc/fonts /etc/fonts --ro-bind /etc/alternatives /etc/alternatives \
  --tmpfs /usr/libexec --tmpfs /usr/share \
  --ro-bind /usr/share/X11 /usr/share/X11 --ro-bind-try /usr/share/xkeyboard-config-2 /usr/share/xkeyboard-config-2 \
  --ro-bind /usr/share/fonts /usr/share/fonts --ro-bind /usr/share/fontconfig /usr/share/fontconfig \
  --ro-bind /usr/share/glib-2.0 /usr/share/glib-2.0 --ro-bind /usr/share/dbus-1/session.conf /usr/share/dbus-1/session.conf \
  --ro-bind "$stage/host" /host \
  --ro-bind "$node" /runtime/node --ro-bind-try /usr/share/nodejs /usr/share/nodejs \
  --ro-bind "$helper" /opt/gxde/bin/gxde-computer-use --ro-bind "$fixture" /fixture/window
for rel in usr/libexec/at-spi-bus-launcher usr/libexec/at-spi2-registryd usr/share/defaults/at-spi2/accessibility.conf usr/share/dbus-1/services/org.a11y.Bus.service usr/share/dbus-1/accessibility-services/org.a11y.atspi.Registry.service; do
  set -- "$@" --ro-bind "$runtime/$rel" "/$rel"
done
"$@" --chdir /tmp --setenv PATH /usr/bin:/bin --setenv HOME /tmp/home --setenv DSH_HOME /tmp/home/dsh \
  --setenv XDG_RUNTIME_DIR /run/computer-use --setenv XDG_SESSION_TYPE x11 --setenv XDG_CURRENT_DESKTOP GXDE-ISOLATED-HOST \
  --setenv QT_QPA_PLATFORM xcb --setenv QT_LINUX_ACCESSIBILITY_ALWAYS_ON 1 --setenv GSETTINGS_BACKEND memory \
  --setenv LC_ALL C.UTF-8 --setenv DSH_TELEMETRY_DISABLED 1 \
  --setenv GXDE_PARENT_PIDNS "$(readlink /proc/self/ns/pid)" --setenv GXDE_PARENT_NET "$(readlink /proc/self/ns/net)" \
  /bin/sh -ec 'umask 077; mkdir -m 700 "$HOME" "$XDG_RUNTIME_DIR"; /runtime/node /host/managed-admission.mjs /host /opt/gxde/bin/gxde-computer-use; exec xvfb-run -n 93 -e /dev/stderr -s "-screen 0 900x650x24 -nolisten tcp" dbus-run-session -- /runtime/node /host/installed-host.mjs'
