#!/bin/sh
# Re-render assets/demo.gif with VHS (https://github.com/charmbracelet/vhs).
#
# Runs the real plugin in a throwaway tmux server (socket "gpudemo") against
# bin/nvidia-smi, a fake that replays a scripted, deterministic 8x80GB load
# pattern. The shell runs with a sandboxed HOME and a bare "$ " prompt, so no
# host, user or path details reach the recording.
set -eu
DEMO=$(cd "$(dirname "$0")" && pwd)
ROOT=$(dirname "$DEMO")
WORK=$(mktemp -d)
trap 'tmux -L gpudemo kill-server 2>/dev/null || true; rm -rf "$WORK"' EXIT

mkdir "$WORK/home"
cp "$DEMO/home/tmux.conf" "$WORK/home/.tmux.conf"
TMUX_BIN_DIR=$(dirname "$(command -v tmux)")
SAFE_PATH="$DEMO/bin:$TMUX_BIN_DIR:/usr/bin:/bin"

{
    cat "$DEMO/tmux.conf"
    printf 'set -g default-command "env -i HOME=%s TERM=tmux-256color PATH=%s PS1=\x27$ \x27 BASH_SILENCE_DEPRECATION_WARNING=1 /bin/bash --norc --noprofile"\n' \
        "$WORK/home" "$SAFE_PATH"
    printf 'run-shell %s/gpu-bars.tmux\n' "$ROOT"
} >"$WORK/tmux.conf"

cat >"$WORK/demo.tape" <<TAPE
Output "$ROOT/assets/demo.gif"
Set Shell "bash"
Set FontSize 22
Set Width 1150
Set Height 300
Set Padding 16
Set Theme "Catppuccin Mocha"
Set TypingSpeed 40ms
Hide
Type 'unset TMUX TMUX_PANE; export HOME=$WORK/home DEMO_DIR=$WORK PATH=$SAFE_PATH; tmux -L gpudemo -f $WORK/tmux.conf new -s gpu-box -n train'
Enter
Sleep 1.5s
Type 'clear; cd; date +%s > $WORK/start'
Enter
Sleep 0.5s
Show
Type 'cat ~/.tmux.conf'
Sleep 0.4s
Enter
Sleep 23s
TAPE

env -u TMUX -u TMUX_PANE vhs "$WORK/demo.tape"
