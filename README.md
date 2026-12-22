<picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/hero-night.svg"><img src="docs/readme/hero-day.svg" width="100%" alt="DeskLink. Your Mac, on your iPhone. Pixel art: a boy walks out of his room with his phone and the Mac on his desk locks itself. He comes back and it wakes."></picture>

<h1 align="center">See and drive your Mac from your iPhone</h1>

<p align="center">
  Walk off with the phone, and the Mac locks behind you.<br>
  DeskLink runs over your own Wi-Fi and opens in Safari, so the phone needs no app.
</p>

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/fact-mac-night.svg"><img src="docs/readme/fact-mac-day.svg" height="26" alt="macOS 14 or later on Apple silicon"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/fact-phone-night.svg"><img src="docs/readme/fact-phone-day.svg" height="26" alt="iPhone, in Safari"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/fact-go-night.svg"><img src="docs/readme/fact-go-day.svg" height="26" alt="Go 1.24 and Swift"></picture>
  <br><br>
  <a href="https://github.com/luffyxak/Desklink/actions/workflows/build.yml"><img src="https://github.com/luffyxak/Desklink/actions/workflows/build.yml/badge.svg?branch=main" alt="Build status"></a>
</p>

<table>
  <tr>
    <td width="33%" align="center"><img src="docs/readme/viewer-pair.webp" width="100%" alt="The pairing screen in Safari, asking for the eight-digit code"><br><sub>Type the code from the Mac</sub></td>
    <td width="33%" align="center"><img src="docs/readme/viewer-control.webp" width="100%" alt="The Mac desktop in Safari with six pointer modes and a typing box under it"><br><sub>See the screen and use it</sub></td>
    <td width="33%" align="center"><img src="docs/readme/viewer-apps.webp" width="100%" alt="The Apps list, a grid of app icons with a search box"><br><sub>Open any app on the Mac</sub></td>
  </tr>
</table>

<p align="center"><sub>The real viewer page, captured in a phone-sized browser. The Mac desktop and app icons in it are drawings.</sub></p>

## On the Mac, on the iPhone

| Your Mac | Your iPhone |
| --- | --- |
| Shares one display that you pick | Shows it live in Safari, up to 12 pictures a second |
| Takes the clicks, drags and scrolls | Sends them from six pointer modes |
| Types with its own keyboard layout | Sends each key as you type, so Spotlight and search boxes keep up |
| Knows every app in its Applications folders | Lists them with a search box and opens the one you tap |
| Locks when the phone leaves | Stays in your pocket |

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/modes-night.svg"><img src="docs/readme/modes-day.svg" width="100%" alt="Six pointer modes: click, trackpad, double-click, right-click, drag and scroll"></picture>

Trackpad moves the pointer the way a laptop does. In Click, press and hold to right-click. Pinch to zoom in on small buttons.

## Walk-away lock

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/walk-away-night.svg"><img src="docs/readme/walk-away-day.svg" width="100%" alt="The iPhone's Bluetooth signal over time. It is strong at the desk and drops when you leave. After 15 seconds the Mac locks. When the phone is near again, the display wakes."></picture>

The Mac listens for your iPhone over Bluetooth. After about 15 seconds of weak or missing signal it locks. When you're back, the display wakes and you unlock it with Touch ID or your password as usual.

| | Use my iPhone, no app | Pair the iPhone app |
| --- | --- | --- |
| **On the phone** | Nothing to install | The DeskLink iPhone app |
| **How it knows you** | It recognizes your phone's signal | The phone answers a signed challenge, so another device can't pose as yours |
| **What it needs** | The same Apple Account on both | [A way to sign the app](docs/setup.md#the-iphone-app) |

Both keep the Mac from sleeping on its own while they run, which uses more battery.

## Set it up

You need a Mac with Apple silicon on macOS 14 or later, and an iPhone on the same Wi-Fi.

1. **Get the app.** Download the newest build from [Actions](https://github.com/luffyxak/Desklink/actions/workflows/build.yml): open the latest green run on `main` and take **DeskLink** under Artifacts (you need to be signed in to GitHub). Or [build it](#build-it-yourself).
2. **Open it once.** Move **DeskLink.app** to Applications. It isn't notarized, so macOS stops it the first time: go to **System Settings → Privacy & Security** and click **Open Anyway**.
3. **Let Safari trust your Mac.** Click **Show setup code** under **iPhone setup** and scan it with the iPhone Camera. Install the profile in Settings, then turn on trust under **General → About → Certificate Trust Settings**. You do this once per iPhone.
4. **Share.** Turn on **Let the iPhone control this Mac** if you want to use it and not only watch. Click **Start sharing** and pick a display.
5. **Connect.** Scan the second code with the iPhone and type the eight digits.

The [setup guide](docs/setup.md) has every screen, plus [help when something doesn't connect](docs/setup.md#connection-help).

> [!NOTE]
> The download on the [Releases page](https://github.com/luffyxak/Desklink/releases/latest) is v1.0.0, from before the QR setup, the no-app lock, live typing and the Apps list.

## What goes over the wire

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/wires-night.svg"><img src="docs/readme/wires-day.svg" width="100%" alt="Inside the Mac app: screen capture through ScreenCaptureKit, and pointer and keys through Accessibility. Both go through a Go bridge that serves HTTPS on port 49271 to Safari on your iPhone, over your Wi-Fi."></picture>

- **It stays at home.** The Mac serves your iPhone directly on your network. Nothing goes through the internet, and pictures stay in memory.
- **It's encrypted.** The Mac makes its own certificate, which is why Safari has to trust it once.
- **One phone at a time.** The pairing code lasts three minutes and allows five tries. A session ends after an hour, or after 90 seconds in the background, or when the Mac locks.

There is no sound yet. [More about the connection](docs/setup.md#what-the-connection-covers).

## Build it yourself

You need Go 1.24 or later and the Xcode Command Line Tools with the macOS 15.2 SDK or newer. Full Xcode is only for the iPhone app.

```sh
xcode-select --install
git clone https://github.com/luffyxak/Desklink.git
cd Desklink
./scripts/build.sh
open build/DeskLink.app
```

| Folder | What's inside |
| --- | --- |
| [`Mac`](Mac) | The Mac app: capture, pointer and keys, Bluetooth, menu bar |
| [`Bridge`](Bridge) | The Go server and the Safari viewer it serves |
| [`iPhone`](iPhone) and [`Shared`](Shared) | The optional iPhone app and the signed Bluetooth messages both apps use |
| [`tests`](tests) | Checks for the viewer, typing and the lock. GitHub runs them on a Mac for every push. |

<a href="https://github.com/luffyxak"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/door-night.svg"><img src="docs/readme/door-day.svg" width="100%" alt="The landing outside. Floor 5 of the stepwell, Akshay's profile."></picture></a>
