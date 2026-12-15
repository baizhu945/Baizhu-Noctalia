# Media Mini (V4)

Runs on stock Noctalia 5.8 without a source patch. The widget's spectrum style setting offers:

- **Native**: Noctalia's normal line graph.
- **V4 wave**: A filled, centered wave sampled from the same linear band mapping and cubic Hermite profile as V4. It uses one stock UI rectangle per logical pixel (74–214), so edge smoothing differs slightly from the original shader. It only draws during active playback with spectrum data.

## Shared DeskVis spectrum

Add a desktop widget of type `baizhu/media_mini:deskvis` and keep a MediaMini
bar instance with `audio_spectrum = true` for the data source. Both entries use
the exact native spectrum amplitudes from that bar, including its band count.
DeskVis draws a per-bar gradient, with no CAVA process, independent FFT,
resampling, or extra display gain. A 90° counterclockwise rotation places low
frequencies at the bottom; the design size is 810×120 before rotation.

## Menu

The right-click menu follows Noctalia's active MPRIS player. While open, it uses `busctl` from `PATH` to read that player's `CanGoPrevious` and `CanGoNext` properties asynchronously over the user D-Bus. The buttons stay disabled until the first reply, and refresh about once per second. Missing or failed capability queries disable the corresponding buttons; play/pause and settings still work without `busctl`.
