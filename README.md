<div align="center">
  <img src="Bridge/web/icon.png" width="100" height="100" alt="DeskLink logo">
  <h1>DeskLink</h1>
  <p>See and control your Mac desktop from your iPhone.</p>
  <p><a href="https://github.com/luffyxak/Desklink/releases/latest">Download for Mac</a> · <a href="docs/setup.md">Setup guide</a> · <a href="iPhone/DeskLinkPhone.xcodeproj">iPhone Xcode project</a></p>
</div>

DeskLink runs on your Mac and shares a display over your local network. Open the viewer in iPhone Safari to use Finder, open Mac apps, type, and control the pointer. The optional native iPhone companion can tell your Mac when you walk away and when you return.

<p align="center">
  <img src="docs/images/iphone-pairing.png" width="285" alt="DeskLink on iPhone showing the eight-digit pairing screen">
</p>

## What you can do

| Feature | How it works |
| --- | --- |
| **Mirror your desktop** | Choose a display in the macOS sharing picker and open the local viewer in iPhone Safari. No iPhone app install is required. |
| **Control Mac apps** | Enable remote control on the Mac, then click, drag, scroll, type, and send keyboard shortcuts from your iPhone. |
| **Lock when you leave** | Pair the native iPhone companion over Bluetooth. DeskLink requests the macOS lock after about 15 seconds of weak or missing signal. |
| **Wake when you return** | A verified nearby phone wakes the display while the Mac is still awake. Unlock the Mac with Touch ID or your password. |

## Start mirroring

1. Download the Apple silicon preview from [GitHub Releases](https://github.com/luffyxak/Desklink/releases/latest), or [build the Mac app from source](#build-from-source). Open **DeskLink.app**.
2. Put both devices on the same Wi-Fi. On your first connection, AirDrop the certificate profile from DeskLink, then install and trust it on your iPhone. [Certificate setup](docs/setup.md#first-desktop-mirroring-connection)
3. Click **Start sharing**, choose a display in the macOS picker, and confirm. Enable **Allow iPhone to control the Mac** before sharing if you want input, then grant Accessibility access when prompted.
4. Scan the Mac’s QR code and enter the separate eight-digit code in Safari. Use **Share → Add to Home Screen** to keep the viewer as an icon.

DeskLink uses HTTPS on your local network, a short-lived pairing code, and one viewer per session. **Stop sharing** ends the session. Mirroring also stops when the Mac locks or sleeps.

## Set up walk-away lock

Open **DeskLinkPhone.xcodeproj** in full Xcode, select your signing team and connected iPhone, and run the **DeskLinkPhone** scheme. In the Mac app, open **Walk-away lock → Pair iPhone** and scan that pairing QR and confirm in the companion.

The project includes the SwiftUI app, app icon, Info.plist, shared Swift source, and a checked-in Xcode scheme. It targets iOS 16 or later. Device installation requires your signing team. The Mac must stay awake with the lid open for return detection. [Native companion setup and calibration](docs/setup.md#walk-away-lock-and-return-wake)

## Build from source

The Mac app runs on macOS 14 or later. Building requires Go 1.24 or later and Apple Command Line Tools or Xcode with the macOS 15.2 or newer SDK.

```sh
git clone https://github.com/luffyxak/Desklink.git
cd Desklink
./scripts/build.sh
open build/DeskLink.app
```

The Mac download uses ad-hoc signing. If macOS blocks the downloaded preview, use the source build above. The Safari viewer needs no Xcode installation.

[Build checks](https://github.com/luffyxak/Desklink/actions) · [Troubleshooting](docs/setup.md#connection-help) · [Project files](docs/setup.md#project-files)
