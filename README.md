# Menu+

A native macOS menu bar app (SwiftUI + AppKit) for system stats, clipboard history, window snapping and more.

**Home:** CPU / memory / disk rings (hover one for used, free and total), network and GPU at a glance, then Control Center-style buttons for Windows, Clipboard, Clean Keys and Stay Awake. Stay Awake's chip picks how long: 15m, 30m, 1h, 2h, 4h or until you turn it off.

**Monitor:** Stats, CPU, Mem, Net and Disk tabs.
- **Stats:** per-core graphs for every core type, including the M6's Super, Performance and Efficiency cores, CPU/GPU temperatures on Apple silicon, GPU usage, battery and SSD temperature.
- **CPU:** usage chart and a searchable process list that folds helpers into their app. Right-click a row to quit it.
- **Mem:** app, wired, compressed, cached and swap, plus the biggest memory users.
- **Net:** live download/upload graphs and totals.
- **Disk:** capacity and read/write activity.

**Apps:** every app you have open, with its icon, window count, CPU and memory use. Click one to switch to it, hide or quit it from its row, or use Hide others / Quit others. You can sort by name, CPU or memory and search the list.

**Clipboard:** searchable history with pins, images and source app. Press **⌘⇧V** anywhere for a floating picker: ↑↓ to choose, ↩ to paste, ⌘1–9 to paste quickly. It skips passwords from password managers.

**Windows:** quick ⌃⌥ keyboard shortcuts and one-click buttons to snap the front window into halves, quarters, thirds and more, move it to another display, or put it back. You can also set a gap between windows and save and restore whole layouts.

**Settings:** Black or White theme with an optional see-through Glass look (adjustable from clear to solid), CPU % in the menu bar, launch at login and history size.

## Install (one command)

You need an Apple silicon Mac (M1 or later) on macOS 13 Ventura or newer.

1. If you've never installed developer tools, run `xcode-select --install` in Terminal and accept the prompt. Full Xcode is not needed, but if you have it, `build.sh` uses it.
2. Get the code. Either click **Code → Download ZIP** on GitHub and unzip it, or clone it:

   ```bash
   git clone https://github.com/Jensen-bit/MenuPlus.git
   ```
3. Open Terminal in the `MenuPlus` folder (`MenuPlus-main` if you downloaded the ZIP) and run:

   ```bash
   ./build.sh
   ```

   It compiles the app, installs **Menu+.app** into /Applications and opens it. Look for the CPU percentage in your menu bar.
4. When macOS asks, allow **Accessibility** (System Settings → Privacy & Security → Accessibility). Window snapping, paste-into-app and keyboard cleaning need it. Everything else works without it.

When you rebuild, `build.sh` clears the old Accessibility entry for you, because macOS treats each build as a new app. Just turn Menu+ back on when it asks.

## Notes

- **Temperatures** use Apple silicon's sensor service.
- Everything stays on your Mac in `~/Library/Application Support/Menu+`.

## License

MIT. See [LICENSE](LICENSE).
