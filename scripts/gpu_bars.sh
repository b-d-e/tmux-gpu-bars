#!/bin/sh
# Render per-GPU utilisation bars and the largest free memory block on any
# single GPU, as a tmux status-line fragment, e.g.  GPU ▁▃▆█ 23G free
#
# Prints nothing (and exits 0) when there is no usable NVIDIA GPU, so the same
# status line works on CPU-only hosts.

command -v nvidia-smi >/dev/null 2>&1 || exit 0

# ---- options (one tmux call; defaults apply when unset or outside tmux) ----
opt_label='GPU '
opt_max_shown=8
opt_spacing=on
opt_show_mem=on
opt_cache_ttl=5
opt_color_low=green
opt_color_mid=yellow
opt_color_high=colour208
opt_color_max=red

opts=$(tmux show-options -g 2>/dev/null | grep '^@gpu_bars_') || opts=
if [ -n "$opts" ]; then
    # Lines look like:  @gpu_bars_label "GPU "   or   @gpu_bars_max_shown 4
    while IFS= read -r line; do
        key=${line%% *}
        val=${line#* }
        case $val in \"*\") val=${val#\"}; val=${val%\"} ;; esac
        case $key in
            @gpu_bars_label)      opt_label=$val ;;
            @gpu_bars_max_shown)  opt_max_shown=$val ;;
            @gpu_bars_spacing)    opt_spacing=$val ;;
            @gpu_bars_show_mem)   opt_show_mem=$val ;;
            @gpu_bars_cache_ttl)  opt_cache_ttl=$val ;;
            @gpu_bars_color_low)  opt_color_low=$val ;;
            @gpu_bars_color_mid)  opt_color_mid=$val ;;
            @gpu_bars_color_high) opt_color_high=$val ;;
            @gpu_bars_color_max)  opt_color_max=$val ;;
        esac
    done <<OPTS
$opts
OPTS
fi

# ---- query, with a short cache shared by all clients of this user ----------
# nvidia-smi can take hundreds of ms on a busy node; status lines refresh per
# client, so several sessions would otherwise query it many times a second.
query() {
    # Don't let a wedged driver leave a query hanging every refresh.
    if command -v timeout >/dev/null 2>&1; then
        timeout 2 nvidia-smi --query-gpu=utilization.gpu,memory.used,memory.total \
            --format=csv,noheader,nounits 2>/dev/null
    else
        nvidia-smi --query-gpu=utilization.gpu,memory.used,memory.total \
            --format=csv,noheader,nounits 2>/dev/null
    fi
}

cache="${TMPDIR:-/tmp}/tmux-gpu-bars-$(id -u).cache"
now=$(date +%s)
stats=

case $opt_cache_ttl in ''|*[!0-9]*) opt_cache_ttl=5 ;; esac
if [ "$opt_cache_ttl" -gt 0 ] && [ -r "$cache" ]; then
    # First line is the epoch time the entry was written.
    stamp=$(head -n 1 "$cache")
    case $stamp in
        ''|*[!0-9]*) ;;
        *) [ $((now - stamp)) -lt "$opt_cache_ttl" ] && stats=$(tail -n +2 "$cache") ;;
    esac
fi

if [ -z "$stats" ]; then
    stats=$(query) || exit 0
    [ -n "$stats" ] || exit 0
    if [ "$opt_cache_ttl" -gt 0 ]; then
        # Write-then-rename so concurrent clients never read a partial file.
        if tmp=$(mktemp "$cache.XXXXXX" 2>/dev/null); then
            if ! { printf '%s\n%s\n' "$now" "$stats" >"$tmp" && mv -f "$tmp" "$cache"; }; then
                rm -f "$tmp"
            fi
        fi
    fi
fi

# ---- render ------------------------------------------------------------------
printf '%s\n' "$stats" | awk -F' *, *' \
    -v label="$opt_label" -v max_shown="$opt_max_shown" -v show_mem="$opt_show_mem" \
    -v spacing="$opt_spacing" \
    -v c_low="$opt_color_low" -v c_mid="$opt_color_mid" \
    -v c_high="$opt_color_high" -v c_max="$opt_color_max" '
BEGIN {
    # Eighth-blocks, low -> high. Split on space so this stays portable
    # across awk implementations (mawk cannot split on "").
    split("▁ ▂ ▃ ▄ ▅ ▆ ▇ █", bar, " ")
    max_shown += 0
    if (max_shown < 1) max_shown = 8
    best_free = -1
    # Full-height block glyphs fill the whole cell, so adjacent busy GPUs
    # merge into one solid slab; a space keeps each card countable.
    sep = (spacing == "on") ? " " : ""
}
NF >= 3 {
    # Non-numeric fields ("[N/A]", "[Not Supported]", e.g. MIG) coerce to 0.
    util = $1 + 0
    n++
    # Headroom on the emptiest single GPU: pooled memory hides imbalance, and
    # what decides whether a job fits is the largest free block on one device.
    if ($3 + 0 > 0) {
        free = $3 - $2
        if (free > best_free) { best_free = free; best_total = $3 }
    }
    if (n <= max_shown) {
        lvl = int(util * 8 / 100) + 1
        if (lvl > 8) lvl = 8
        if (lvl < 1) lvl = 1
        if      (util < 20) c = c_low
        else if (util < 60) c = c_mid
        else if (util < 90) c = c_high
        else                c = c_max
        bars = bars ((n > 1) ? sep : "") sprintf("#[fg=%s]%s", c, bar[lvl])
    }
}
END {
    if (n == 0) exit 0
    extra = (n > max_shown) ? sprintf("%s+%d", sep, n - max_shown) : ""
    out = sprintf("%s%s#[default]%s", label, bars, extra)
    if (show_mem == "on" && best_free >= 0) {
        # Floor the GiB figure: it is a "will my job fit" number.
        gib = int(best_free / 1024)
        frac = best_free / best_total
        if      (frac >= 0.5)  c = c_low
        else if (frac >= 0.25) c = c_mid
        else                   c = c_max
        out = out sprintf(" #[fg=%s]%dG free#[default]", c, gib)
    }
    printf "%s", out
}
'
