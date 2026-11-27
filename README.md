# tmux-gpu-bars

An at-a-glance NVIDIA GPU monitor for the tmux status line: **one bar per GPU**
plus the **largest free memory block on any single GPU**.

![tmux-gpu-bars in a tmux status line, showing eight GPUs as load shifts between them](assets/demo.gif)

<sub>Simulated 8 × 80 GB node; regenerate with `demo/render.sh`.</sub>

Each bar's height shows that GPU's utilisation, and its colour shows the load
band (<20%, <60%, <90%, ≥90%). The memory figure is rounded down to whole GiB.

## Install

### With [TPM](https://github.com/tmux-plugins/tpm)

```tmux
set -g @plugin 'b-d-e/tmux-gpu-bars'
set -g status-right '#{gpu_bars} | %a %d %b %H:%M'
```

Then press `prefix + I`.

### Manually

```sh
git clone https://github.com/b-d-e/tmux-gpu-bars ~/.tmux/plugins/tmux-gpu-bars
```

```tmux
set -g status-right '#{gpu_bars} | %H:%M'
run-shell ~/.tmux/plugins/tmux-gpu-bars/gpu-bars.tmux
```

`run-shell` must come *after* `status-right`/`status-left` are set, because it
replaces the `#{gpu_bars}` placeholder in those options.

## Options

| Option | Default | Meaning |
|---|---|---|
| `@gpu_bars_label` | `"GPU "` | Text printed before the bars (`""` to hide) |
| `@gpu_bars_max_shown` | `8` | Max bars; further GPUs are summarised as `+N` |
| `@gpu_bars_spacing` | `on` | Space between bars; `off` packs them (adjacent full bars then merge) |
| `@gpu_bars_show_mem` | `on` | Show the largest free block (`off` to hide) |
| `@gpu_bars_cache_ttl` | `5` | Seconds to reuse an `nvidia-smi` result (`0` disables) |
| `@gpu_bars_color_low` | `green` | Utilisation <20%; ≥50% of one card free |
| `@gpu_bars_color_mid` | `yellow` | Utilisation <60%; 25–50% free |
| `@gpu_bars_color_high` | `colour208` | Utilisation <90% |
| `@gpu_bars_color_max` | `red` | Utilisation ≥90%; <25% free |

Colours take any tmux colour: names, `colourN`, or `#rrggbb`. For example,
Catppuccin Mocha:

```tmux
set -g @gpu_bars_color_low  '#a6e3a1'
set -g @gpu_bars_color_mid  '#f9e2af'
set -g @gpu_bars_color_high '#fab387'
set -g @gpu_bars_color_max  '#f38ba8'
```

Options are read each time the widget refreshes, so changes apply without
reloading the plugin.

## Notes

- **Cost.** tmux refreshes the status line every `status-interval` seconds for
  each client, and `nvidia-smi` can take hundreds of ms on a busy node. Results
  are cached per user in `$TMPDIR` for `@gpu_bars_cache_ttl` seconds, so several
  attached clients share one query. Each query is also killed after 2 s if
  `timeout` is available, so a hung driver can't pile up processes.
- **MIG / unsupported fields.** If `nvidia-smi` reports `[N/A]` for
  utilisation, that GPU is shown as idle. Devices without a memory total are
  left out of the free-memory figure.
- **NVIDIA only** for now. AMD (`rocm-smi`) support would be welcome as a PR.
- Requires a POSIX `sh` and `awk`, and bash for the TPM entry point. Tested
  on macOS and Linux (dash + mawk).

## Development

`demo/render.sh` re-records `assets/demo.gif` with
[VHS](https://github.com/charmbracelet/vhs): the real plugin, a throwaway tmux
server, and a fake `nvidia-smi` replaying a scripted load pattern.

```sh
sh tests/run.sh          # fakes nvidia-smi/tmux on PATH; no dependencies
shellcheck gpu-bars.tmux scripts/*.sh tests/*.sh
```

## Licence

MIT
