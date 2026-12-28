# Noctalia V5 source patches

`../noctalia-v5.nix` is the source of truth for enabled patches and their order.
These patches target Noctalia 5.8.0 and abort if their source anchors change.

| Patch | Behavior not provided by stock Noctalia 5.8.0 |
| --- | --- |
| `patch-taskbar-title-color.py` | Per-instance `widget.<taskbar>.window_title_color` in the native taskbar's Windows settings. Stock taskbar titles use `on_surface`; the generic widget foreground does not set their text color. |
| `patch-notification-timeouts.py` | `match_urgencies` on notification filters, so one filter per urgency can set its own `override_duration` in Settings → Notifications → Filtering. Stock `allowed_urgencies` suppresses other levels after matching instead of selecting filters. |
| `patch-icon-theme-name.py` | A Noctalia-only `theme.icon_theme` override in Settings → Appearance → Interface, with system fallback. Stock Noctalia uses the GTK/system icon theme. |
| `patch-panel-background-opacity.py` | Optional `shell.panel.background_opacity` (floating) and `shell.panel.attached_background_opacity` (expanded from the bar) in Settings → Panels → Effects. Without the override, an attached panel inherits the bar opacity. |

Native output selectors, the screenshot `custom_button`, and `open_near_click`
replace the display, screenshot, and click-anchor patches. DeskVis and MediaMini
render their effects as entries in one local plugin. Both share the same native
spectrum frames in the stock 20–20000 Hz range; there is no separate audio capture.
