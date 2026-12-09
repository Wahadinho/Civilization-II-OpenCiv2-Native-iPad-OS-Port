# Civilization II — OpenCiv2 for iOS / iPadOS

Native iOS/iPadOS port of **OpenCiv2** (Civilization II Multiplayer Gold Edition reimplementation) with a custom Civilization II marble top menu bar, full multi-touch gesture support, landscape fullscreen rendering, HD graphics, audio, and iPadOS Game Mode (`https://vrkutak.com.civ2`).
---
<a href="https://ko-fi.com/wahadinho"><img src="https://img.shields.io/badge/Support%20on-Ko--fi-FF5E5B?style=for-the-badge&logo=ko-fi&logoColor=white" alt="Support on Ko-fi" /></a>

---

## Included Files
* `Civilization_II_OpenCiv2_iOS.ipa` — Ready-to-install iPadOS/iOS package (`Bundle ID: https://vrkutak.com.civ2`).
* `build_ios.sh` — Complete automated build, touch-patch, icon-generation, and `.ipa` packaging script for macOS.
* `icon.png` — Custom application icon.
* `HOW_TO_PLAY.md` — Quick-start gameplay and touch controls guide (English).
* `KAKO_SE_IGRA.md` — Quick-start gameplay and touch controls guide (Serbian).
* `TROUBLESHOOTING_AND_FIXES.md` — iOS port post-mortem, technical fixes, and troubleshooting guide.
* `CREDITS.md` & `LICENSE` — Upstream attribution, developer gratitude, and MIT License.

---

## iPad Touch Controls

### 1. Map & Unit Gestures

| Gesture | Action |
| :--- | :--- |
| **1-Finger Tap** | Select unit, click buttons, choose dialog options |
| **1-Finger Double-Tap** | Open City screen / activate stacked unit |
| **1-Finger Press & Drag (`75 ms`)** | Move unit / draw Go-To path line (`Left Mouse Hold + Drag`) |
| **2-Finger Tap** | Right-click (inspect terrain tile / cancel action) |
| **2-Finger Pinch Out / Pinch In** | Zoom map In (`Z`) / Out (`X`) |
| **2-Finger Swipe Right / Left** | Wait / Next Unit (`W`) / Skip Turn (`Space`) |
| **3-Finger Tap** | Toggle on-screen iOS Keyboard (for naming cities & leader) |

### 2. Top Marble Menu Bar (8 Buttons / 26 Commands)
* **`GAME`**: `SAVE` (`Ctrl+S`), `LOAD` (`Ctrl+L`), `OPTIONS` (`Ctrl+O`), `GRAPHICS` (`Ctrl+P`), `QUIT` (`Ctrl+Q`)
* **`BUILD`**: `CITY` (`B`), `ROAD` (`R`), `IRRIG` (`I`), `MINE` (`M`), `AUTO` (`K`), `CLEAN` (`P`)
* **`ARMY`**: `FORTIFY` (`F`), `SENTRY` (`S`), `UNLOAD` (`U`), `PILLAGE` (`Shift+P`), `DISBAND` (`Shift+D`)
* **`KINGDOM`**: `TAX` (`Shift+T`), `REVOLT` (`Shift+R`), `CITIES` (`F1`), `DEFENSE` (`F2`), `TRADE` (`F5`)
* **`WORLD`**: `FOREIGN` (`F3`), `SCIENCE` (`F6`), `WONDERS` (`F7`), `TOP 5` (`F8`), `DEMOGR` (`F11`)
* **Right-Side Turn Flow**: `WAIT` (`W`), `SKIP` (`Space`), `TURN` (`Enter`)

---

## Installation on iPad
1. Connect your iPad to your Mac or PC.
2. Open **Sideloadly** (or AltStore / TrollStore).
3. Drag and drop `Civilization_II_OpenCiv2_iOS.ipa` into the tool and install it using your Apple ID.
4. On your iPad, go to **Settings → General → VPN & Device Management**, trust your developer certificate, and launch **Civilization II**.

---

## Rebuilding from Source (macOS)
Requires Xcode, CMake, and SDL2 (`brew install cmake sdl2`):
```bash
chmod +x build_ios.sh
./build_ios.sh
```
The packaged `.ipa` will be generated at `build-ios/Civilization_II_OpenCiv2_iOS.ipa`.

---

## Credits & License
Huge thanks to **Richard Penman**, **Peter Johnson**, and all contributors to **[OpenCiv2](https://github.com/openciv2/openciv2)** for reconstructing *Civilization II* as portable open-source code and creating the HD asset pack.

This port is distributed under the **MIT License** (see `LICENSE` and `CREDITS.md` for full upstream attributions).
