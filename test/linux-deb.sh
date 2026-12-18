#!/bin/sh
# Run after apt install, as an unprivileged user. Test tools: desktop-file-utils,
# dbus-daemon, xvfb, xauth, xdotool, libglib2.0-bin and jq.
set -eu
revision=${1:?usage: sh test/linux-deb.sh EXPECTED_GIT_COMMIT}
export LC_ALL=C.UTF-8
helper=/usr/bin/gxde-computer-use
doc=/usr/share/doc/gxde-computer-use
desktop=/usr/share/applications/gxde-computer-use-safety.desktop
version=$(tar -xOzf "$doc/source.tar.gz" gxde-computer-use/package.json | jq -er '.version')
test "$(dpkg-query -W -f='${Version}:${Architecture}' gxde-computer-use)" = "$version:amd64"
grep -Fx "Source: https://github.com/jiwangyihao/dsh-computer-use-gxde/tree/$revision" "$doc/copyright"
grep -Fx 'Mozilla Public License Version 2.0' "$doc/LICENSE"
test -s "$doc/NOTICE.md"
tar -xOzf "$doc/source.tar.gz" --wildcards --no-wildcards-match-slash 'gxde-computer-use/*NOTICE.md' | cmp - "$doc/NOTICE.md"
desktop-file-validate "$desktop"
if grep -aEq '/(home|root|tmp|build|usr/local|usr/include)/' "$helper"; then
    echo 'Development path in installed helper' >&2
    exit 1
fi

# No host display, session bus, input, preferences or persistent stop state.
env -i PATH=/usr/bin:/bin LANG=C.UTF-8 sh "$(dirname "$0")/isolated.sh" dbus-run-session xvfb-run \
    timeout 20 sh -eu -s -- "$helper" "$desktop" <<'EOF'
helper=$1
# Keep stdin open until the menu action stops the helper, not merely until EOF.
mkfifo "$HOME/input" "$HOME/events"
exec 4<>"$HOME/input"
"$helper" <&4 > "$HOME/events" &
pid=$!
exec 5<"$HOME/events"
printf '%s\n' '{"id":1,"method":"hello","params":{}}' >&4
head -n 2 <&5 | jq -es 'any(.[]; .event == "safety" and .value.state == "idle") and
    any(.[]; .id == 1 and .result.version == 1 and .result.provider == "gxde-computer-use-linux")'

gio launch "$2"
window=$(xdotool search --sync --onlyvisible --limit 1 --name '^GXDE desktop access safety$')
xdotool windowfocus --sync "$window" key Return
wait "$pid"
jq -es 'last | .event == "safety" and .value.state == "stopped"' <&5
# Escape destroys the window on key-down; don't address key-up to a stale XID.
xdotool windowfocus --sync "$window" key Escape
"$helper" </dev/null > "$HOME/restart"
jq -es 'first | .event == "safety" and .value.state == "stopped"' "$HOME/restart"
"$helper" --stop
EOF
