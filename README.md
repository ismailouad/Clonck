# Clonck

A native macOS menu bar app that adds low-latency, spatially panned mechanical keyboard sounds to every keystroke (`macOS 14+`).

## Highlights

- **Real-time C Audio DSP ([`ClonckAudioDSP`](Sources/ClonckAudioDSP/ClonckDSP.c))** — Lock-free ring buffer driving an `AVAudioEngine` `AVAudioSourceNode` graph for near-zero-latency polyphonic playback, linear pitch resampling, subtle humanization, acoustic crosstalk, and room ambience.
- **Spatial Stereo Key Mapping ([`KeyLayoutMap`](Sources/Clonck/Input/KeyLayoutMap.swift))** — Maps key codes to physical left-to-right stereo panning and dedicated acoustic roles (alpha, spacebar, enter, backspace, modifiers, down/up strokes).
- **10 Built-in Switch Profiles** — Includes Cherry MX Black PBT, Cherry MX Black, Cherry MX Brown, Cherry MX Blue, Everglide Crystal Purple, Everglide Oreo, NovelKeys Cream, Holy Panda, Turquoise, and Topre Purple Hybrid PBT, plus custom folder pack import.
- **Menu Bar Popover & Floating Switch Drawer** — Quick volume slider, switch selector, live acoustic & pitch controls, per-app auto-mute exclusion rules, typing stats/WPM tracker, and customizable global toggle shortcut (`⇧⌘K` by default).
- **URL Scheme Automation** — Control Clonck from Shortcuts, Raycast, Alfred, or Terminal via `clonck://toggle`, `clonck://mute`, `clonck://unmute`, `clonck://settings`, `clonck://switch/<id>`, and `clonck://volume/<0-150>`.

## Direct Download

Download **`Clonck-1.0.0-macOS.zip`** from the [Releases](../../releases) page:

1. Unzip `Clonck-1.0.0-macOS.zip` and move `Clonck.app` into `/Applications`.
2. Because the build is ad-hoc signed without Apple notarization, if macOS Gatekeeper blocks first launch, right-click `Clonck.app` → **Open** (or run `xattr -cr /Applications/Clonck.app`).
3. On first launch, click **Grant Access** in the Clonck popover to enable Clonck in **System Settings → Privacy & Security → Accessibility**.

> Note: Whenever you replace an ad-hoc signed build with a new local build, remove (`−`) the old Clonck entry in System Settings → Accessibility and re-toggle/re-add the updated app if macOS stops delivering global keystrokes.

## Building from Source

```bash
# Run unit tests
swift test

# Build release binary and install to /Applications/Clonck.app
./build_app.sh
```

## Sound Pack Licenses

Built-in acoustic sample packs include MIT-licensed assets attributed in [LICENSE_MECHVIBES.txt](Resources/Sounds/LICENSE_MECHVIBES.txt) and [LICENSE_THOMAS_LAI.txt](Resources/Sounds/LICENSE_THOMAS_LAI.txt).
