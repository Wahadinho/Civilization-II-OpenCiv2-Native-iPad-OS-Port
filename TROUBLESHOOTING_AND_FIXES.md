# iOS Port Post-Mortem, Engineering Fixes & Troubleshooting

This document summarizes the technical challenges encountered while porting **OpenCiv2** to iOS/iPadOS, how each issue was resolved, and solutions to common user issues.

---

## Part 1: iOS Port Post-Mortem & Key Fixes

### 1. Fullscreen Landscape Rendering & Retina Scaling
* **Issue:** The desktop build assumed a resizable `1024x768` macOS window with desktop positioning helpers (`host_mac_fill_screen`), resulting in incorrect scaling and borders on iPad screens.
* **Fix:** Configured the SDL window on iOS with `SDL_WINDOW_FULLSCREEN_DESKTOP | SDL_WINDOW_ALLOW_HIGHDPI`, queried native landscape dimensions dynamically (`1180x820` logical / `2360x1640` Retina), and rendered through Metal-backed `SDL_Renderer`.

### 2. Read-Only App Bundle vs. Writable `GameData` Sandbox
* **Issue:** iOS `.app` bundles are strictly read-only at runtime, whereas Civilization II writes `OpenCiv2-setup.txt`, `smeds.log`, and `.sav` savegames to its working directory.
* **Fix:** On startup, the iOS wrapper creates `<AppContainer>/Documents/GameData`, copies initial configuration/data files if missing, and switches the working directory (`chdir`) there so saves and settings persist across app reinstalls.

### 3. Translating Desktop Mouse & Hotkeys into Multi-Touch Gestures (`ios_touch.h`)
* **Issue:** OpenCiv2 relies on mouse hover, left-click, left-button press-and-drag (Go-To movement), right-click, and dozens of keyboard shortcuts that do not exist natively on iPadOS.
* **Fix:** Implemented a custom multi-touch state machine (`src/host/ios_touch.h`) intercepting `SDL_FINGERDOWN`, `SDL_FINGERMOTION`, and `SDL_FINGERUP`:
  * **1-Finger Tap:** Left mouse click.
  * **1-Finger Double-Tap (`<= 340 ms`):** Double-click (opens City screen).
  * **1-Finger Press & Drag (`>= 75 ms`):** Holds left mouse button down and tracks finger motion to draw the Go-To movement line.
  * **2-Finger Tap:** Right mouse click (inspect terrain tile / cancel).
  * **2-Finger Pinch Out/In & Swipe Left/Right:** Map zoom (`Z`/`X`) and Wait/Skip (`W`/`Space`).
  * **3-Finger Tap:** Toggles the native iOS software keyboard (`SDL_StartTextInput`).

### 4. Custom Civilization II Marble Top Menu Bar (`IOS_BAR_H`)
* **Issue:** Win32 `SetMenu` / `DrawMenuBar` calls are no-ops on iOS, leaving players without access to `Save`, `Load`, `Build City`, `Irrigate`, `Fortify`, `Tax Rate`, or `Advisors`.
* **Fix:** Reserved a `30 px` top strip (`IOS_BAR_H`), scaled the game framebuffer into `[IOS_BAR_H .. screen_h]` with proportional Y-coordinate mapping (`ios_map_y`), and rendered a procedural carved-marble toolbar (`GAME`, `BUILD`, `ARMY`, `KINGDOM`, `WORLD`, `WAIT`, `SKIP`, `TURN`) with 5 marble dropdown menus containing all 26 core Civilization II commands.

### 5. Missing Function Key Constants (`VK_F2`–`VK_F12`) on Non-Windows Targets
* **Issue:** `host.h` only defined `VK_F1`, causing `CompileC` errors in `host_sdl.c` when binding advisor hotkeys (`F2`–`F11`) to the marble dropdown menus.
* **Fix:** Added guarded `#ifndef VK_F2` virtual key definitions (`0x71`–`0x7B`) in `src/host/ios_touch.h`.

### 6. Event-Driven ~9 FPS Idle Frame Rate & Battery Optimization
* **Observation:** Apple's Metal Performance HUD reports ~8.7 FPS (`115 ms` frame interval) while idle on the world map, with ~`1.1 ms` GPU time.
* **Explanation:** OpenCiv2 uses event-driven rendering (`SDL_WaitEventTimeout`) synchronized to Civilization II's ~115 ms unit-blink timer rather than spinning a 60 FPS loop. It wakes up immediately on touch input while keeping CPU/GPU power draw near zero when idle.

### 7. Automated iPad App Icons, Metadata & iPadOS Game Mode
* **Issue:** Standard CMake iOS output lacked app icons, used generic bundle identifiers, and did not declare itself as a game to iPadOS.
* **Fix:** Added a post-build stage in `build_ios.sh` using macOS `sips` and Python `plistlib` to generate all iPad/iOS icon sizes (`AppIcon60x60@2x`, `AppIcon76x76@2x~ipad`, `AppIcon83.5x83.5@2x~ipad`, `AppIcon1024x1024`), configure `LSApplicationCategoryType = public.app-category.games`, enable `GCSupportsGameMode = true`, and package `Civilization_II_OpenCiv2_iOS.ipa`.

---

## Part 2: User & Build Troubleshooting

### App Does Not Open ("Untrusted Developer")
* **Cause:** Sideloaded `.ipa` signed with a personal Apple ID.
* **Solution:** On your iPad, open **Settings → General → VPN & Device Management**, select your Apple ID profile, and tap **Trust**.

### Keyboard Does Not Appear When Naming a City or Leader
* **Solution:** Tap anywhere on the screen with **3 fingers simultaneously** to toggle the iPad on-screen keyboard. Tap with 3 fingers again to dismiss it.

### Unit Moves Immediately Instead of Showing the Go-To Line
* **Solution:** Keep your finger pressed on the screen for a split second (`~0.07s`) before dragging—this activates left-button hold so you can preview the movement path before lifting your finger.

### `build_ios.sh` Fails with Missing `cmake` or `SDL2`
* **Solution:** Install the required dependencies via Homebrew on macOS:
  ```bash
  brew install cmake sdl2
  ```
