# Bottom Bar Utilities

Local Noctalia V5 plugin used by the secondary bottom bar.

It provides:

- a native `hyprpicker`-based color picker with format conversion and persistent recent-color history;
- a one-second battery power draw monitor and battery information panel;
- one display hub for enabling/disabling displays, changing modes and scale, adjusting external monitor DDC/CI, and mirroring with `wl-mirror`.

## Display compatibility

- Display configuration uses `wlr-randr` (with `--json` support) and the compositor's `wlr-output-management-unstable-v1` protocol, not compositor IPC. Changes apply to the running session only. The last active display cannot be disabled from the panel.
- If the tool or protocol is unavailable, the hub still lists the active outputs reported by Noctalia, but leaves display configuration read-only. DDC/CI via `ddcutil` requires a supported external monitor and a reported serial or model.
- Mirroring is independent of the configuration backend. It uses `wl-mirror --fullscreen-output` to target the monitor whose bottom-bar widget opened the panel. It requires a compositor capture protocol supported by `wl-mirror` (for example `ext-image-copy-capture-v1` or `wlr-screencopy-unstable-v1`). Without one, the panel reports the capture failure. Mirrors are stopped when Noctalia unloads the service.

The center application list uses Noctalia's native flat taskbar with window titles.

## Attribution

This implementation was written for Noctalia's Luau plugin API and retains attribution for the earlier widgets that inspired several functions:

- Power Usage Monitor by Daniel-42-z.
- Display Manager by felri, originally Apache-2.0 licensed.
- Display Mirror by jfchenier, originally GPL-3.0 licensed.

Because the combined compatibility plugin implements the GPL-licensed mirror workflow, this plugin is distributed under GPL-3.0-only.
