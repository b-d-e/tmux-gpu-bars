#!/bin/sh
# Plain-sh test runner: fakes nvidia-smi and tmux on PATH, checks rendered
# output. No dependencies beyond a POSIX shell and awk.
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
SCRIPT="$ROOT/scripts/gpu_bars.sh"
FIX="$ROOT/tests/fixtures"
pass=0 fail=0
SH=$(command -v sh)
AWK=${AWK:-awk}   # e.g. AWK=mawk sh tests/run.sh

# Populate a bin dir with only the tools the renderer needs, so a real
# nvidia-smi or tmux on the host can never leak into a test.
mkbin() {
    mkdir "$1"
    for tool in cat date grep head id mktemp mv rm tail timeout; do
        p=$(command -v "$tool") && ln -s "$p" "$1/$tool"
    done
    ln -s "$(command -v "$AWK")" "$1/awk"
}

# run <fixture|-> <tmux-options-text> : prints renderer output
#   fixture "-" means no nvidia-smi on PATH; "FAIL" means nvidia-smi exits 1.
run() {
    work=$(mktemp -d)
    mkbin "$work/bin"
    case $1 in
        -) ;;
        FAIL) printf '#!/bin/sh\nexit 1\n' >"$work/bin/nvidia-smi" ;;
        *) printf '#!/bin/sh\ncat "%s"\n' "$FIX/$1" >"$work/bin/nvidia-smi" ;;
    esac
    printf '%s\n' "$2" >"$work/opts"
    printf '#!/bin/sh\ncat "%s"\n' "$work/opts" >"$work/bin/tmux"
    chmod +x "$work/bin/nvidia-smi" "$work/bin/tmux" 2>/dev/null
    PATH="$work/bin" TMPDIR="$work" "$SH" "$SCRIPT"
    rm -rf "$work"
}

check() { # name expected actual
    if [ "$2" = "$3" ]; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        printf 'FAIL %s\n  expected: %s\n  actual:   %s\n' "$1" "$2" "$3"
    fi
}

NOCACHE='@gpu_bars_cache_ttl 0'

check "no nvidia-smi -> silent" "" "$(run - "$NOCACHE")"
check "nvidia-smi fails -> silent" "" "$(run FAIL "$NOCACHE")"
check "no GPUs listed -> silent" "" "$(run empty.csv "$NOCACHE")"

check "four GPUs, mixed load, defaults" \
    'GPU #[fg=green]▁ #[fg=yellow]▄ #[fg=colour208]▆ #[fg=red]█#[default] #[fg=green]78G free#[default]' \
    "$(run four_mixed.csv "$NOCACHE")"

check "single idle GPU" \
    'GPU #[fg=green]▁#[default] #[fg=green]24G free#[default]' \
    "$(run single_idle.csv "$NOCACHE")"

# MIG: util [N/A] -> 0; row with no memory totals ignored for headroom.
check "MIG / N/A fields" \
    'GPU #[fg=green]▁ #[fg=green]▁#[default] #[fg=green]35G free#[default]' \
    "$(run mig.csv "$NOCACHE")"

check "more GPUs than max_shown" \
    'GPU #[fg=yellow]▅ #[fg=yellow]▅ #[fg=yellow]▅#[default] +7 #[fg=green]15G free#[default]' \
    "$(run ten.csv "$NOCACHE
@gpu_bars_max_shown 3")"

check "custom label, colours, mem off" \
    '#[fg=#a6e3a1]▁#[default]' \
    "$(run single_idle.csv "$NOCACHE
@gpu_bars_label \"\"
@gpu_bars_color_low \"#a6e3a1\"
@gpu_bars_show_mem off")"

check "low headroom is red" \
    'GPU #[fg=red]█#[default] #[fg=red]0G free#[default]' \
    "$(printf '100, 16000, 16384\n' >"$FIX/.tmp_full.csv"; run .tmp_full.csv "$NOCACHE"; rm -f "$FIX/.tmp_full.csv")"

check "spacing off packs bars" \
    'GPU #[fg=green]▁#[fg=yellow]▄#[fg=colour208]▆#[fg=red]█#[default] #[fg=green]78G free#[default]' \
    "$(run four_mixed.csv "$NOCACHE
@gpu_bars_spacing off")"

# Cache: second call within TTL must not re-query nvidia-smi.
work=$(mktemp -d); mkbin "$work/bin"
printf '#!/bin/sh\necho x >>"%s/calls"\ncat "%s"\n' "$work" "$FIX/single_idle.csv" >"$work/bin/nvidia-smi"
printf '#!/bin/sh\necho "@gpu_bars_cache_ttl 60"\n' >"$work/bin/tmux"
chmod +x "$work/bin/nvidia-smi" "$work/bin/tmux" 2>/dev/null
a=$(PATH="$work/bin" TMPDIR="$work" "$SH" "$SCRIPT")
b=$(PATH="$work/bin" TMPDIR="$work" "$SH" "$SCRIPT")
check "cache: same output" "$a" "$b"
check "cache: one query" "1" "$(wc -l <"$work/calls" | tr -d ' ')"
rm -rf "$work"

printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
