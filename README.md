<div align="center">
  <img src="Bridge/web/icon.png" width="96" height="96" alt="DeskLink logo">
  <h1>DeskLink</h1>
  <p>See and control your Mac from your iPhone, and lock it when you walk away.</p>
  <p>
    <a href="https://github.com/luffyxak/Desklink/actions/workflows/build.yml"><img src="https://img.shields.io/github/actions/workflow/status/luffyxak/Desklink/build.yml?branch=main&label=build" alt="Build status"></a>
    <img src="https://img.shields.io/badge/macOS-14%2B%20%C2%B7%20Apple%20silicon-black?logo=apple" alt="macOS 14 or later on Apple silicon">
    <img src="https://img.shields.io/badge/Go-1.24-00ADD8?logo=go&logoColor=white" alt="Go 1.24">
  </p>
  <p><a href="https://github.com/luffyxak/Desklink/releases/latest">Download for Mac</a> · <a href="docs/setup.md">Setup guide</a> · <a href="docs/setup.md#connection-help">Help</a></p>
</div>

DeskLink runs on your Mac and shares one display over your Wi-Fi. You open it in Safari on your iPhone, so there is nothing to install on the phone for mirroring and control. The walk-away lock works with no iPhone app too, as long as the phone uses the same Apple Account as the Mac.

<p align="center">
  <img src="docs/images/iphone-pairing.png" width="285" alt="DeskLink on iPhone showing the pairing screen">
</p>

## What it does

- **Mirror a display.** Pick a display in the macOS sharing picker and watch it live in iPhone Safari.
- **Control the Mac.** Click, right-click, drag, scroll, type and send shortcuts. Trackpad mode moves the pointer like a laptop trackpad, and a long press right-clicks. Keys reach the Mac as you type them, so Spotlight, search boxes and chats work like they do with a real keyboard.
- **Open any app.** The Apps list shows every app on the Mac with its icon. Search by name and tap one to open it.
- **Lock when you leave.** The Mac locks after about 15 seconds without your iPhone nearby, and wakes the display when you come back. You still unlock with Touch ID or your password.
- **Stay out of the way.** DeskLink lives in the menu bar, so closing the window keeps sharing and the walk-away lock running.

## Get started

You need a Mac with Apple silicon on macOS 14 or later, and an iPhone on the same Wi-Fi.

1. Download **DeskLink-mac.zip** from [Releases](https://github.com/luffyxak/Desklink/releases/latest), unzip it and move **DeskLink.app** to Applications. The app is not notarized, so the first time macOS blocks it: open **System Settings → Privacy & Security** and click **Open Anyway**.
2. In DeskLink, click **Show setup code** under **iPhone setup** and scan the QR code with the iPhone Camera. Safari downloads a small profile that lets it trust this Mac. Install it in Settings, then turn on full trust under **General → About → Certificate Trust Settings**. The setup guide walks through it with the exact screens.
3. Click **Start sharing** and pick a display. Turn on **Allow iPhone to control the Mac** first if you want to control it.
4. Scan the sharing QR code and type the eight-digit code into Safari.

You only do step 2 once per iPhone. [Full setup guide](docs/setup.md)

## Walk-away lock

Open **Walk-away lock** in the Mac app and choose one of two ways:

- **Use my iPhone, no app.** DeskLink lists nearby Apple devices. Pick your iPhone. This works when the phone is signed in to the same Apple Account as the Mac, because only then can the Mac keep recognizing it.
- **Pair the iPhone app.** The DeskLink iPhone app answers signed Bluetooth challenges, so another phone can't keep your Mac unlocked by pretending to be yours. It needs to be installed on the phone (see below).

The no-app way only checks the signal of a known phone. The app way also proves that the phone is really yours. Both keep the Mac awake while they run so they can notice when you return.

## The iPhone app

The iPhone app is optional. Apple only lets an iPhone run apps that are signed, and that has some limits:

- **TestFlight or the App Store** need a paid Apple Developer Program membership.
- **Without Xcode or a paid account**, every build here produces **DeskLinkPhone-unsigned.ipa**. A sideloading tool such as Sideloadly or AltStore can sign it with your free Apple ID and install it. Apple makes free signing expire after 7 days and allows 3 such apps at a time.
- **With Xcode**, open `iPhone/DeskLinkPhone.xcodeproj`, choose your team and run it on your phone.

## Build from source

You need Go 1.24 or later and the Xcode Command Line Tools, which are much smaller than Xcode. Use a version that includes the macOS 15.2 SDK or newer.

```sh
xcode-select --install
git clone https://github.com/luffyxak/Desklink.git
cd Desklink
./scripts/build.sh
open build/DeskLink.app
```

[Build checks](https://github.com/luffyxak/Desklink/actions) · [How it stays private](docs/setup.md#what-the-connection-covers) · [Project files](docs/setup.md#project-files)
