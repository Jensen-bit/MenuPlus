# Menu+

A native macOS menu bar app (SwiftUI + AppKit) for system stats, clipboard history, window snapping and more.

**Home:** CPU / memory / disk rings, battery, network and GPU at a glance, then toggles for Window Manager, Clipboard History, Keyboard Cleaning and Prevent Sleep (15m, 30m, 1h, 2h, 4h or until you turn it off), plus display brightness.

**Apps:** every app you have open, with its icon, window count, CPU and memory use. Click one to switch to it, hide or quit it from its row, or use Hide others / Quit others. You can sort by name, CPU or memory and search the list.

**Monitor:** CPU, Mem, Net, Disk and Stats tabs.
- **CPU:** usage chart and a searchable process list that folds helpers into their app. Right-click a row to quit it.
- **Mem:** app, wired, compressed, cached and swap, plus the biggest memory users.
- **Net:** live download/upload graphs and totals.
- **Disk:** capacity, read/write activity and **Disk Clean**. Disk Clean scans caches, logs, browser and developer junk, the Trash and files over 500 MB, and you pick what goes.
- **Stats:** per-core graphs for every core type, including the M6's Super, Performance and Efficiency cores, CPU/GPU temperatures on Apple silicon, GPU usage, battery and SSD temperature.

**Clipboard:** searchable history with pins, images and source app. Press **⌘⇧V** anywhere for a floating picker: ↑↓ to choose, ↩ to paste, ⌘1–9 to paste quickly. It skips passwords from password managers.

**Windows:** a big **Fill screen** button (⌃⌥↩) that fills the screen without entering full-screen mode, and restores the window when pressed again. There are also ⌃⌥ shortcuts for halves, quarters, thirds, two thirds, maximize, center, next display and restore. You can set an adjustable gap between windows and save/restore whole layouts.

**Settings:** Black or White theme with an optional see-through Glass look (adjustable from clear to solid), CPU % in the menu bar, launch at login and history size.

## Install (one command)

You need macOS 13 Ventura or newer. It's written for Apple silicon, including the M6 MacBook Pro on macOS 27.

1. If you've never installed developer tools, run `xcode-select --install` in Terminal and accept the prompt. Full Xcode is not needed.
2. Unzip this folder, open Terminal in it, and run:

   ```bash
   ./build.sh
   ```

   It compiles the app, installs **Menu+.app** into /Applications and opens it. Look for the grid icon in your menu bar.
3. When macOS asks, allow **Accessibility** (System Settings → Privacy & Security → Accessibility). Window snapping, paste-into-app and keyboard cleaning need it. Everything else works without it.

When you rebuild, `build.sh` clears the old Accessibility entry for you, because macOS treats each build as a new app. Just turn Menu+ back on when it asks.

## Notes

- **External monitor brightness:** hardware (DDC) control uses the free `m1ddc` tool on Apple silicon (`brew install m1ddc`). Without it, external displays use software dimming. "Reset dimming" in Settings undoes it.
- **Temperatures** use Apple silicon's sensor service. Intel Macs show usage stats but no temperatures.
- **Disk Clean** permanently deletes the caches, logs and Trash contents you tick. Large files are moved to the Trash instead. Nothing is touched until you review the list and confirm.
- Everything stays on your Mac in `~/Library/Application Support/Menu+`.
