# GridDraw

<p align="center"><img src="docs/demo.webp" alt="GridDraw demo" width="720"></p>

<p align="center"><a href="docs/griddraw-teaser.mp4">Watch the full demo (with sound)</a></p>

**GridDraw is a macOS menu bar app that places windows by drawing a rectangle on a grid.**

If fixed halves and quarters are too limiting, press a shortcut and select exactly the cells you want. GridDraw also swaps windows, resizes adjacent windows together, and saves whole layouts so you can restore your workspace later. It lives in the menu bar and doesn't show a Dock icon.

## System requirements

- macOS 14 Sonoma or later
- Accessibility permission to move and resize other apps' windows
- To build: Swift 5.9 or later and the macOS SDK (Xcode or Xcode Command Line Tools)

## Install

There are no prebuilt GitHub releases yet. Build the app from source on your Mac:

```bash
git clone https://github.com/zhhngln/GridDraw.git
cd GridDraw
./Scripts/build-app.sh release
ditto build/GridDraw.app /Applications/GridDraw.app
open /Applications/GridDraw.app
```

1. In the welcome guide, choose **Open Accessibility Settings**. You can also open **System Settings → Privacy & Security → Accessibility** yourself.
2. Turn on GridDraw. If it isn't listed, use **+** to add `/Applications/GridDraw.app`.
3. Return to GridDraw and click **Recheck**, then **Start Using GridDraw**.

The build is signed ad hoc and is not notarized. Apps you build yourself normally open without a Gatekeeper warning. If you copy a downloaded build and macOS blocks it, go to **System Settings → Privacy & Security** and choose **Open Anyway**, but only if you trust where the app came from.

## Features

### Draw a window's position

Focus an app and press **⌥⌘G**. The grid opens on the display under the mouse pointer and leaves the menu bar and Dock clear. Drag across the cells and release to move and resize the window. You can draw across the outlines of existing windows.

To use the keyboard, press the arrow keys. The selection starts at the cell under the pointer, or at the upper-left corner if no cell is hovered. Press **Return** to apply it.

### Choose or switch the target window

Click another window's app icon in the overlay to make that window the target, even if both windows belong to the same app. You can also press **Tab** or click the app name, type to filter running apps, and choose one with **↑/↓** and **Return**, or with **1–8**.

### Swap windows and resize them together

- **Swap:** drag a window's app icon onto another window's outline. Adjacent windows that line up trade places and keep their sizes; other pairs exchange their frames. Dragging an icon a very short distance won't start a swap, so a simple click still selects the window.
- **Resize together:** drag the highlighted edge between two adjacent windows. The edge snaps to the grid and both windows change size.
- **Undo:** press **⌥⌘Z**. GridDraw remembers up to 32 actions, including snaps, swaps, linked resizes, and applied layouts.

### Save a position for each app

Press **R** to toggle **Remember for this app**, or hold **Shift** when applying a selection with the mouse or **Return**. Then press **⌥⌘A** to move that app back to its saved position. Manage these rules under **Settings → App Bindings**. **Auto-snap bound apps** in Settings places an app when it launches or becomes active. You can also apply all rules from the menu bar.

### Workspace layouts

Arrange your windows and click **Save Layout…** in the overlay or **Save Current…** in the menu bar. Name the layout, for example "Coding" or "Meeting". Click a saved layout to restore it on the selected display. Layouts store the grid settings and window regions, and scale to the destination display. Apps that aren't open are skipped.

Each display has its own grid settings. In Settings, choose a display under **Grid** to change:

- **Density:** six presets, or any custom grid up to 24×16. The default is 12×8. Grids whose cells would be smaller than 80 pt are disabled.
- **Outer Margin:** space between windows and the visible screen edge, from 0 to 48 pt (default 12 pt).
- **Cell Gap:** space between adjacent cells, from 0 to 24 pt (default 4 pt).

### Back up layouts

In **Settings → Workspace Layouts → JSON Backup**, choose **Export…** to save all layouts as JSON. On another Mac, choose **Import…**. Importing adds layouts without moving windows or replacing existing ones. Duplicate layouts are skipped.

### Other settings

Enable **Launch at Login** in Settings to start GridDraw with your Mac. You can re-record the overlay and app-rule shortcuts there. GridDraw follows the macOS Reduce Transparency and Reduce Motion settings.

## Keyboard and mouse controls

| Control | Action |
| --- | --- |
| **⌥⌘G** | Open the grid for the focused app (global, configurable) |
| **⌥⌘A** | Move the focused app to its saved position (global, configurable) |
| **⌥⌘Z** | Undo the last window change (global) |
| Drag across cells | Select an area; release to place the window |
| **Arrow keys** | Move the selection |
| **Shift + Arrow keys** | Expand the selection; reverse direction to shrink it |
| **Return** / **Enter** | Apply the keyboard selection |
| **R** | Toggle remembering the next position for this app |
| **Shift** on mouse release or Return | Apply the selection and remember it for this app |
| **1–6** | Change grid density: 4×3, 6×4, 8×4, 8×6, 12×8, 16×10 |
| Click a window's app icon | Switch to that window |
| **Tab** | Open or close the app picker |
| Drag an app icon | Swap that window with the one you drop it on |
| Drag a shared edge | Resize adjacent windows together |
| **Esc** | Cancel the current drag; otherwise close the picker or the grid |

## Build from source

Clone the repository and run:

```bash
swift build -c release
swift test
./Scripts/build-app.sh release
open build/GridDraw.app
```

`./Scripts/build-app.sh debug` makes a debug build. The script builds the Swift package, generates the app icon, packages `build/GridDraw.app`, and signs it ad hoc. You can also open `Package.swift` in Xcode.

Window and grid calculations are in `Sources/GridDrawCore`; the AppKit and SwiftUI interface is in `Sources/GridDraw`. To try the overlay without moving windows, quit GridDraw and run:

```bash
open build/GridDraw.app --args --show-overlay --hold-overlay
```

## FAQ

**Why doesn't anything happen when I press the shortcut?**  
Check that GridDraw is running in the menu bar and has Accessibility permission. Another app may be using the same shortcut; record a different one in Settings.

**Why did permission stop working after I rebuilt the app?**  
Ad hoc signatures change between builds, so macOS may no longer recognize the app. Remove GridDraw from **Privacy & Security → Accessibility** with **−**, add the current copy with **+**, enable it, and reopen the app.

**Why won't some windows move or resize?**  
Exit native full screen, restore minimized windows, or close modal dialogs, then try again. Some apps enforce a minimum size or don't allow resizing.

**Does GridDraw record my screen or keyboard?**  
No. The overlay uses window positions and app icons. GridDraw doesn't need Screen Recording or Input Monitoring permission. Layouts are stored on your Mac.

**Can I stop using it?**  
Quit GridDraw from its menu and move `/Applications/GridDraw.app` to the Trash.

## 繁體中文

GridDraw 是 macOS 14 以上的選單列視窗管理工具。按 **⌥⌘G** 叫出格線，用滑鼠或方向鍵選取範圍即可擺放視窗。也能拖曳圖示交換視窗、同時調整相鄰視窗大小，以及儲存、匯入和匯出工作版面。目前需依上方步驟自行建置，並在「系統設定 → 隱私權與安全性 → 輔助使用」授予權限。

## License

[MIT](LICENSE) © 2026 zhhngln
