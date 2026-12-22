#!/bin/sh
# Runs the unit tests with Lua 5.1 (or $LUA), the tests of install/suji.sh
# (tests/install.test.sh, which needs bash and zip), the tests of
# install/suji.ps1 (tests/install.Tests.ps1, with PowerShell 7 if there is
# one), a smoke test with a windowless mpv and, if xvfb-run is installed, a
# real drag and click test, a test of the messages other scripts send, a
# test of suji's own messages in place of mpv's, a menu
# test (which also needs ffmpeg and mkvmerge), a test of the size the more
# menu remembers, a thumbnail test with a fake thumbfast, a double click test,
# a double click on prev and an action button test (which also need
# xdotool) and a picture in picture test (which needs xwininfo) in a
# virtual display.
# Usage: tests/run.sh [unit|install-sh|install-ps1]
# (from anywhere; needs lua5.1, mpv is optional). With a part, only that part
# runs (the CI runs them one by one); without one, everything.
set -u
part=${1:-}
case $part in
'' | unit | install-sh | install-ps1) ;;
*) echo "usage: tests/run.sh [unit|install-sh|install-ps1]" >&2; exit 2 ;;
esac
want() { [ -z "$part" ] || [ "$part" = "$1" ]; }
cd "$(dirname "$0")/.." || exit 1
LUA=${LUA:-lua5.1}
export LUA_PATH="./suji/?.lua;./tests/?.lua;;"
status=0
tmp=
# Each test in a virtual display fixes its row, so its coordinates hold
# whatever the mpv.
MENU_ROW=pause,time,space,subtitles,audio,playlist,speed,volume,fullscreen

if want unit; then
    for t in tests/test_*.lua; do
        "$LUA" "$t" || status=1
    done
fi

# The macOS and Linux installer, on temporary folders (no mpv needed).
if ! want install-sh; then
    :
elif command -v bash >/dev/null 2>&1; then
    bash tests/install.test.sh || status=1
else
    echo "install: skipped (no bash)"
fi

# The Windows installer, with PowerShell 7 (pwsh in PATH, $PWSH or
# ~/.local/opt/powershell/pwsh).
PWSH=${PWSH:-$(command -v pwsh 2>/dev/null)}
[ -n "$PWSH" ] || [ ! -x "$HOME/.local/opt/powershell/pwsh" ] || PWSH=$HOME/.local/opt/powershell/pwsh
if ! want install-ps1; then
    :
elif [ -n "$PWSH" ] && [ -x "$PWSH" ]; then
    out=$("$PWSH" -NoProfile -NonInteractive -File tests/install.Tests.ps1 2>&1)
    rc=$?
    if [ "$rc" -ne 0 ]; then
        printf 'install.Tests.ps1: FAIL (exit code %s)\n%s\n' "$rc" "$out"
        status=1
    else
        printf 'install.Tests.ps1: %s\n' "$(printf '%s\n' "$out" | tail -n 1)"
    fi
else
    echo "install.Tests.ps1: SKIPPED (no PowerShell 7: pwsh not in PATH, \$PWSH or ~/.local/opt/powershell/pwsh)"
fi
[ -z "$part" ] || exit $status

if ! command -v mpv >/dev/null 2>&1; then
    echo "smoke: skipped (no mpv)"
    echo "xvfb-drag: skipped (no mpv)"
    exit $status
fi

# Only suji's own lines count: errors and warnings from suji or from Lua.
# mpv's OSC is left on: suji has to turn it off by itself.
out=$(timeout 60 mpv --no-config --vo=null --ao=null --script=./suji \
    --script=tests/smoke_title.lua --script-opts=suji-debug=yes --length=5 \
    --msg-level=all=no,suji=info,smoke_title=info \
    'av://lavfi:testsrc=duration=10' 2>&1)
rc=$?
if printf '%s\n' "$out" | grep '^\[suji\]' | grep -qiE 'error|warn|traceback'; then
    printf 'smoke: FAIL\n%s\n' "$out"
    status=1
elif [ "$rc" -ne 0 ]; then
    printf 'smoke: FAIL (exit code %s)\n%s\n' "$rc" "$out"
    status=1
elif ! printf '%s\n' "$out" | grep -q '^\[suji\] start:'; then
    printf 'smoke: FAIL (suji did not start)\n%s\n' "$out"
    status=1
elif ! printf '%s\n' "$out" | grep -q '^\[suji\] set-title: Show / Episode / Name'; then
    printf 'smoke: FAIL (no answer to set-title)\n%s\n' "$out"
    status=1
elif ! printf '%s\n' "$out" | grep -q '^\[smoke_title\] osc at start: no'; then
    printf 'smoke: FAIL (the OSC was not turned off)\n%s\n' "$out"
    status=1
elif ! printf '%s\n' "$out" | grep -q '^\[suji\] options: .*scale 1\.500'; then
    printf 'smoke: FAIL (scale not changed at run time)\n%s\n' "$out"
    status=1
elif ! printf '%s\n' "$out" | grep -q '^\[suji\] disabled' ||
     ! printf '%s\n' "$out" | grep -q '^\[smoke_title\] osc when disabled: yes'; then
    printf 'smoke: FAIL (enabled=no at run time)\n%s\n' "$out"
    status=1
else
    echo "smoke: ok"
fi

if command -v xvfb-run >/dev/null 2>&1; then
    tmp=$(mktemp -d) || exit 1
    trap 'rm -rf "$tmp"' EXIT
    trap 'exit 1' INT TERM HUP # exit, so the EXIT trap cleans up
    # A file with a fixed 60 s duration (lavfi sources grow while playing).
    timeout 120 mpv --no-config --really-quiet --o="$tmp/t.mkv" --ovc=mpeg4 \
        'av://lavfi:testsrc=duration=60:size=320x240:rate=10' >/dev/null 2>&1
fi
if [ -z "$tmp" ]; then
    echo "xvfb-drag: skipped (no xvfb-run)"
elif [ ! -s "$tmp/t.mkv" ]; then
    echo "xvfb-drag: skipped (could not make the test video)"
else
    out=$(timeout 60 xvfb-run -a mpv --no-config --vo=x11 --ao=null \
        --geometry=640x480 --pause --keep-open=yes --script=./suji \
        --script=tests/xvfb_drag.lua --script-opts=suji-debug=yes \
        --script-opts-append=suji-controls=pause,time,space,volume,fullscreen \
        --msg-level=all=no,suji=info,xvfb_drag=info \
        "$tmp/t.mkv" 2>&1)
    rc=$?
    if printf '%s\n' "$out" | grep '^\[suji\]' | grep -qiE 'error|warn|traceback'; then
        printf 'xvfb-drag: FAIL\n%s\n' "$out"
        status=1
    elif [ "$rc" -ne 0 ]; then
        printf 'xvfb-drag: FAIL (exit code %s)\n%s\n' "$rc" "$out"
        status=1
    elif ! printf '%s\n' "$out" | grep -q '^\[suji\] remaining time on'; then
        printf 'xvfb-drag: FAIL (click on the time)\n%s\n' "$out"
        status=1
    elif printf '%s\n' "$out" | grep -q 'xvfb-drag: ok'; then
        printf '%s\n' "$out" | grep 'xvfb-drag:'
    else
        printf 'xvfb-drag: FAIL\n%s\n' "$out"
        status=1
    fi
fi

# Messages from another script that behaves like hikari: loaded first, so
# it hears suji-version.
if [ -z "$tmp" ]; then
    echo "xvfb-api: skipped (no xvfb-run)"
elif [ ! -s "$tmp/t.mkv" ]; then
    echo "xvfb-api: skipped (could not make the test video)"
else
    out=$(timeout 60 xvfb-run -a mpv --no-config --vo=x11 --ao=null \
        --geometry=640x480 --pause --keep-open=yes --script=tests/xvfb_api.lua \
        --script=./suji --msg-level=all=no,suji=info,xvfb_api=info \
        "$tmp/t.mkv" 2>&1)
    rc=$?
    if printf '%s\n' "$out" | grep '^\[suji\]' | grep -qiE 'error|warn|traceback'; then
        printf 'xvfb-api: FAIL\n%s\n' "$out"
        status=1
    elif [ "$rc" -ne 0 ]; then
        printf 'xvfb-api: FAIL (exit code %s)\n%s\n' "$rc" "$out"
        status=1
    elif printf '%s\n' "$out" | grep -q 'xvfb-api: ok'; then
        printf '%s\n' "$out" | grep 'xvfb-api:'
    else
        printf 'xvfb-api: FAIL\n%s\n' "$out"
        status=1
    fi
fi

# suji's own messages, with mpv's terminal OSD forced on (statusline=status
# lets its lines through): suji's notice of the volume and not mpv's, the
# message of another script still there, the controls on a seek with a
# key and osd-level given back at quit.
if [ -z "$tmp" ]; then
    echo "xvfb-notices: skipped (no xvfb-run)"
elif [ ! -s "$tmp/t.mkv" ]; then
    echo "xvfb-notices: skipped (could not make the test video)"
else
    printf 'F1 add volume 7\n' >"$tmp/notices.conf"
    for i in 1 2 3 4 5; do
        printf '%s\n00:00:%s1,000 --> 00:00:%s3,000\nLine %s\n\n' "$i" "$i" "$i" "$i"
    done >"$tmp/walk.srt"
    out=$(timeout 60 xvfb-run -a mpv --no-config --input-conf="$tmp/notices.conf" --vo=x11 --ao=null \
        --geometry=640x480 --keep-open=yes --term-osd=force --script=./suji \
        --script=tests/xvfb_notices.lua --script-opts=suji-debug=yes \
        --script-opts-append=xvfb_notices-sub="$tmp/walk.srt" \
        --msg-level=all=no,suji=info,xvfb_notices=info,statusline=status \
        "$tmp/t.mkv" 2>&1)
    rc=$?
    out=$(printf '%s\n' "$out" | tr '\r' '\n')
    if printf '%s\n' "$out" | grep '^\[suji\]' | grep -qiE 'error|warn|traceback'; then
        printf 'xvfb-notices: FAIL\n%s\n' "$out"
        status=1
    elif [ "$rc" -ne 0 ]; then
        printf 'xvfb-notices: FAIL (exit code %s)\n%s\n' "$rc" "$out"
        status=1
    elif ! printf '%s\n' "$out" | grep -q '^\[suji\] notice info: Volume 107%'; then
        printf 'xvfb-notices: FAIL (no notice of the volume)\n%s\n' "$out"
        status=1
    elif printf '%s\n' "$out" | grep -q 'Volume: 107%'; then
        printf 'xvfb-notices: FAIL (mpv showed its own volume message)\n%s\n' "$out"
        status=1
    elif ! printf '%s\n' "$out" | grep -q 'other-script-osd'; then
        printf 'xvfb-notices: FAIL (mp.osd_message of another script did not show)\n%s\n' "$out"
        status=1
    elif printf '%s\n' "$out" | sed -n '/: quiet walk/,/: loud walk/p' | grep -q 'notice info: Subtitle delay'; then
        printf 'xvfb-notices: FAIL (a card of sub-delay after suji-quiet)\n%s\n' "$out"
        status=1
    elif ! printf '%s\n' "$out" | sed -n '/: loud walk/,$p' | grep -q 'notice info: Subtitle delay'; then
        printf 'xvfb-notices: FAIL (no card of sub-delay without suji-quiet)\n%s\n' "$out"
        status=1
    elif ! printf '%s\n' "$out" | grep -q '^\[suji\] seek with a key'; then
        printf 'xvfb-notices: FAIL (no controls on a seek with a key)\n%s\n' "$out"
        status=1
    elif ! printf '%s\n' "$out" | grep -q 'xvfb-notices: osd-level at quit 1$'; then
        printf 'xvfb-notices: FAIL (osd-level not given back at quit)\n%s\n' "$out"
        status=1
    elif printf '%s\n' "$out" | grep -q 'xvfb-notices: ok'; then
        printf '%s\n' "$out" | grep 'xvfb-notices: ok'
    else
        printf 'xvfb-notices: FAIL\n%s\n' "$out"
        status=1
    fi
fi

# Menus: a file with two audio tracks, two subtitle tracks and three chapters.
if [ -n "$tmp" ] && command -v ffmpeg >/dev/null 2>&1 && command -v mkvmerge >/dev/null 2>&1; then
    printf '1\n00:00:00,000 --> 00:00:30,000\nOne\n' >"$tmp/a.srt"
    printf '1\n00:00:00,000 --> 00:00:30,000\nTwo\n' >"$tmp/b.srt"
    printf 'CHAPTER01=00:00:00.000\nCHAPTER01NAME=One\nCHAPTER02=00:00:10.000\nCHAPTER02NAME=Two\nCHAPTER03=00:00:20.000\nCHAPTER03NAME=Three\n' \
        >"$tmp/chapters.txt"
    timeout 120 ffmpeg -v error -f lavfi -i testsrc=duration=30:size=320x240:rate=10 \
        -f lavfi -i sine=frequency=440:duration=30 -f lavfi -i sine=frequency=880:duration=30 \
        -i "$tmp/a.srt" -i "$tmp/b.srt" -map 0 -map 1 -map 2 -map 3 -map 4 \
        -c:v mpeg4 -c:a aac -c:s srt "$tmp/m0.mkv" >/dev/null 2>&1 &&
        timeout 60 mkvmerge -q -o "$tmp/m.mkv" --chapters "$tmp/chapters.txt" "$tmp/m0.mkv" >/dev/null 2>&1
fi
if [ -z "$tmp" ]; then
    echo "xvfb-menu: skipped (no xvfb-run)"
elif [ ! -s "$tmp/m.mkv" ]; then
    echo "xvfb-menu: skipped (could not make the test video: needs ffmpeg and mkvmerge)"
else
    out=$(timeout 60 xvfb-run -a mpv --no-config --vo=x11 --ao=null \
        --geometry=640x480 --pause --keep-open=yes --script=./suji \
        --script=tests/xvfb_menu.lua --msg-level=all=no,suji=info,xvfb_menu=info \
        --script-opts-append=suji-controls=$MENU_ROW \
        "$tmp/m.mkv" 2>&1)
    rc=$?
    if printf '%s\n' "$out" | grep '^\[suji\]' | grep -qiE 'error|warn|traceback'; then
        printf 'xvfb-menu: FAIL\n%s\n' "$out"
        status=1
    elif [ "$rc" -ne 0 ]; then
        printf 'xvfb-menu: FAIL (exit code %s)\n%s\n' "$rc" "$out"
        status=1
    elif printf '%s\n' "$out" | grep -q 'xvfb-menu: ok'; then
        printf '%s\n' "$out" | grep 'xvfb-menu:'
    else
        printf 'xvfb-menu: FAIL\n%s\n' "$out"
        status=1
    fi
fi

# The size in the more menu, remembered: two mpv in a row, with a config
# folder and a state folder of their own (no --no-config: with it mpv has
# no state folder; so mpv also reads /etc/mpv, if there is one). The
# second starts at the size the first chose. Then again with no state
# folder: the file goes to the config folder.
if [ -z "$tmp" ]; then
    echo "xvfb-size: skipped (no xvfb-run)"
elif [ ! -s "$tmp/t.mkv" ]; then
    echo "xvfb-size: skipped (could not make the test video)"
else
    mkdir -p "$tmp/config" "$tmp/state-state/mpv" "$tmp/config-home" # no state-home
    out=
    rc=0
    for run in state:1 state:2 home:1 home:2; do
        folder=${run%:*}
        if [ "$folder" = state ]; then cfg="$tmp/config"; else cfg="$tmp/config-home"; fi
        o=$(XDG_STATE_HOME="$tmp/state-$folder" timeout 60 xvfb-run -a mpv --config-dir="$cfg" \
            --vo=x11 --ao=null --geometry=640x480 --pause --keep-open=yes --script=./suji \
            --script=tests/xvfb_size.lua --msg-level=all=no,suji=info,xvfb_size=info \
            --script-opts-append=suji-controls=pause,time,space,more,volume,fullscreen \
            --script-opts-append=xvfb_size-phase=${run#*:} \
            --script-opts-append=xvfb_size-folder=$folder \
            "$tmp/t.mkv" 2>&1)
        rc=$?
        out=$(printf '%s\n%s' "$out" "$o")
        [ "$rc" -eq 0 ] || break
    done
    if printf '%s\n' "$out" | grep '^\[suji\]' | grep -qiE 'error|warn|traceback'; then
        printf 'xvfb-size: FAIL\n%s\n' "$out"
        status=1
    elif [ "$rc" -ne 0 ]; then
        printf 'xvfb-size: FAIL (exit code %s)\n%s\n' "$rc" "$out"
        status=1
    elif [ "$(printf '%s\n' "$out" | grep -c 'xvfb-size: ok')" -eq 4 ]; then
        printf '%s\n' "$out" | grep 'xvfb-size:'
    else
        printf 'xvfb-size: FAIL\n%s\n' "$out"
        status=1
    fi
fi

# Thumbnails: what suji asks of thumbfast, here a fake one that only notes
# it down (tests/fake/thumbfast.lua).
if [ -z "$tmp" ]; then
    echo "xvfb-thumbnail: skipped (no xvfb-run)"
elif [ ! -s "$tmp/t.mkv" ]; then
    echo "xvfb-thumbnail: skipped (could not make the test video)"
else
    out=$(timeout 60 xvfb-run -a mpv --no-config --vo=x11 --ao=null \
        --geometry=640x480 --pause --keep-open=yes --script=./suji \
        --script=tests/fake/thumbfast.lua --script=tests/xvfb_thumbnail.lua \
        --script-opts-append=suji-controls=pause,time,space,volume,fullscreen \
        --msg-level=all=no,suji=info,thumbfast=info,xvfb_thumbnail=info \
        "$tmp/t.mkv" 2>&1)
    rc=$?
    if printf '%s\n' "$out" | grep '^\[suji\]' | grep -qiE 'error|warn|traceback'; then
        printf 'xvfb-thumbnail: FAIL\n%s\n' "$out"
        status=1
    elif [ "$rc" -ne 0 ]; then
        printf 'xvfb-thumbnail: FAIL (exit code %s)\n%s\n' "$rc" "$out"
        status=1
    elif printf '%s\n' "$out" | grep -q 'xvfb-thumbnail: ok'; then
        printf '%s\n' "$out" | grep 'xvfb-thumbnail:'
    else
        printf 'xvfb-thumbnail: FAIL\n%s\n' "$out"
        status=1
    fi
fi

# Double clicks need real X events: xdotool.
if [ -z "$tmp" ] || [ ! -s "$tmp/m.mkv" ]; then
    echo "xvfb-dblclick: skipped (no test video)"
elif ! command -v xdotool >/dev/null 2>&1; then
    echo "xvfb-dblclick: skipped (no xdotool)"
else
    timeout 60 xvfb-run -a -s "-screen 0 1280x1024x24" sh tests/xvfb_dblclick.sh "$tmp/m.mkv" "$tmp/dbl.log" "$MENU_ROW"
    rc=$?
    # The speed set by the entry, then fullscreen from the second double
    # click only, at least a second later.
    sped=$(sed -n 's/^\[xvfb_dblclick\] speed 2\.0* at //p' "$tmp/dbl.log" | head -1)
    full=$(sed -n 's/^\[xvfb_dblclick\] fullscreen yes at //p' "$tmp/dbl.log" | head -1)
    if grep '^\[suji\]' "$tmp/dbl.log" | grep -qiE 'error|warn|traceback'; then
        printf 'xvfb-dblclick: FAIL\n%s\n' "$(cat "$tmp/dbl.log")"
        status=1
    elif [ "$rc" -ne 0 ]; then
        printf 'xvfb-dblclick: FAIL (exit code %s)\n%s\n' "$rc" "$(cat "$tmp/dbl.log")"
        status=1
    elif [ -z "$sped" ]; then
        printf 'xvfb-dblclick: FAIL (the menu entry was not chosen)\n%s\n' "$(cat "$tmp/dbl.log")"
        status=1
    elif [ -z "$full" ]; then
        printf 'xvfb-dblclick: FAIL (a later double click on the video did not reach mpv)\n%s\n' "$(cat "$tmp/dbl.log")"
        status=1
    elif ! awk -v a="$sped" -v b="$full" 'BEGIN { exit !(b - a > 1) }'; then
        printf 'xvfb-dblclick: FAIL (the double click on the menu toggled fullscreen)\n%s\n' "$(cat "$tmp/dbl.log")"
        status=1
    else
        echo "xvfb-dblclick: ok speed 2 at $sped, fullscreen only at $full"
    fi
fi

# A double click on prev, with xdotool: one entry back, not two.
if [ -z "$tmp" ] || [ ! -s "$tmp/t.mkv" ]; then
    echo "xvfb-skip: skipped (no test video)"
elif ! command -v xdotool >/dev/null 2>&1; then
    echo "xvfb-skip: skipped (no xdotool)"
else
    timeout 60 xvfb-run -a -s "-screen 0 1280x1024x24" sh tests/xvfb_skip.sh "$tmp/t.mkv" "$tmp/skip.log"
    rc=$?
    # The positions after the second entry started (-1 comes first).
    moves=$(sed -n 's/^\[xvfb_dblclick\] playlist-pos \([^ ]*\) at .*/\1/p' "$tmp/skip.log" |
        awk 'seen { printf "%s ", $0 } $0 == "1" { seen = 1 }')
    if grep '^\[suji\]' "$tmp/skip.log" | grep -qiE 'error|warn|traceback'; then
        printf 'xvfb-skip: FAIL\n%s\n' "$(cat "$tmp/skip.log")"
        status=1
    elif [ "$rc" -ne 0 ]; then
        printf 'xvfb-skip: FAIL (exit code %s)\n%s\n' "$rc" "$(cat "$tmp/skip.log")"
        status=1
    elif [ "$moves" != "0 " ]; then
        printf 'xvfb-skip: FAIL (playlist-pos after 1: %s)\n%s\n' "$moves" "$(cat "$tmp/skip.log")"
        status=1
    elif grep -q '^\[xvfb_dblclick\] fullscreen yes' "$tmp/skip.log"; then
        printf 'xvfb-skip: FAIL (the double click toggled fullscreen)\n%s\n' "$(cat "$tmp/skip.log")"
        status=1
    else
        echo "xvfb-skip: ok a double click on prev went back one entry, from 1 to 0"
    fi
fi

# An action button, clicked with xdotool.
if [ -z "$tmp" ] || [ ! -s "$tmp/t.mkv" ]; then
    echo "xvfb-actions: skipped (no test video)"
elif ! command -v xdotool >/dev/null 2>&1; then
    echo "xvfb-actions: skipped (no xdotool)"
else
    timeout 60 xvfb-run -a -s "-screen 0 1280x1024x24" sh tests/xvfb_actions.sh "$tmp/t.mkv" "$tmp/act.log" "$MENU_ROW"
    rc=$?
    if grep '^\[suji\]' "$tmp/act.log" | grep -qiE 'error|warn|traceback'; then
        printf 'xvfb-actions: FAIL\n%s\n' "$(cat "$tmp/act.log")"
        status=1
    elif [ "$rc" -ne 0 ]; then
        printf 'xvfb-actions: FAIL (exit code %s)\n%s\n' "$rc" "$(cat "$tmp/act.log")"
        status=1
    elif ! grep -q '^\[xvfb_actions\] shown true' "$tmp/act.log"; then
        printf 'xvfb-actions: FAIL (show-action not delivered)\n%s\n' "$(cat "$tmp/act.log")"
        status=1
    elif ! grep -q '^\[xvfb_actions\] clicked 1' "$tmp/act.log"; then
        printf 'xvfb-actions: FAIL (the click did not run the command)\n%s\n' "$(cat "$tmp/act.log")"
        status=1
    elif grep -q '^\[xvfb_actions\] clicked 2' "$tmp/act.log"; then
        printf 'xvfb-actions: FAIL (hide-action did not remove the button)\n%s\n' "$(cat "$tmp/act.log")"
        status=1
    elif ! grep -q '^\[xvfb_actions\] stayed 1' "$tmp/act.log"; then
        printf 'xvfb-actions: FAIL (the double click did not run the command)\n%s\n' "$(cat "$tmp/act.log")"
        status=1
    elif grep -q '^\[xvfb_actions\] stayed 2' "$tmp/act.log"; then
        printf 'xvfb-actions: FAIL (the double click ran the command twice)\n%s\n' "$(cat "$tmp/act.log")"
        status=1
    else
        echo "xvfb-actions: ok the click ran the command once, hide-action removed the button, a double click ran it once"
    fi
fi

# Picture in picture: the real window, measured with xwininfo, in a
# 1280x1024 display with a 1280x720 video (a lavfi source: its duration
# grows, which this test does not mind). Three times: centred by mpv, at a
# place of the user's (--geometry), which must come back, and with the
# user's force-window-position=yes, which suji sets inside and must leave.
if ! command -v xvfb-run >/dev/null 2>&1; then
    echo "xvfb-pip: skipped (no xvfb-run)"
elif ! command -v xwininfo >/dev/null 2>&1; then
    echo "xvfb-pip: skipped (no xwininfo)"
else
    out=
    rc=0
    for option in --geometry= --geometry=+100+100 --force-window-position=yes; do
        o=$(timeout 60 xvfb-run -a -s "-screen 0 1280x1024x24" mpv --no-config "$option" --vo=x11 \
            --ao=null --pause --keep-open=yes --script=./suji --script=tests/xvfb_pip.lua \
            --msg-level=all=no,suji=info,xvfb_pip=info \
            'av://lavfi:testsrc=duration=60:size=1280x720:rate=10' 2>&1)
        rc=$?
        out=$(printf '%s\n%s' "$out" "$o")
        [ "$rc" -eq 0 ] || break
    done
    if printf '%s\n' "$out" | grep '^\[suji\]' | grep -qiE 'error|warn|traceback'; then
        printf 'xvfb-pip: FAIL\n%s\n' "$out"
        status=1
    elif [ "$rc" -ne 0 ]; then
        printf 'xvfb-pip: FAIL (exit code %s)\n%s\n' "$rc" "$out"
        status=1
    elif printf '%s\n' "$out" | grep -q 'xvfb-pip: FAIL'; then
        printf 'xvfb-pip: FAIL\n%s\n' "$out"
        status=1
    elif [ "$(printf '%s\n' "$out" | grep -c 'xvfb-pip: ok')" -eq 3 ]; then
        printf '%s\n' "$out" | grep 'xvfb-pip:'
    else
        printf 'xvfb-pip: FAIL\n%s\n' "$out"
        status=1
    fi
fi

exit $status
