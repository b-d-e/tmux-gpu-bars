#!/usr/bin/env bash
# TPM entry point: replace #{gpu_bars} in status-left/status-right with a
# call to the renderer. Options are read by the renderer at run time, so they
# can be changed without re-sourcing the plugin.

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

placeholder='#{gpu_bars}'
command="#($CURRENT_DIR/scripts/gpu_bars.sh)"

interpolate() {
	local option="$1" value
	value="$(tmux show-option -gqv "$option")"
	tmux set-option -gq "$option" "${value//"$placeholder"/$command}"
}

interpolate status-right
interpolate status-left
