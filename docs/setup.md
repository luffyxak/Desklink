# DeskLink setup guide

[Back to DeskLink](../README.md)

## Install the Mac app

1. Download **DeskLink-mac.zip** from [Releases](https://github.com/luffyxak/Desklink/releases/latest). Every build on the [Actions page](https://github.com/luffyxak/Desklink/actions) also has it under **Artifacts** if you are signed in to GitHub.
2. Unzip it and move **DeskLink.app** to Applications.
3. Open it. macOS blocks it the first time because it is not notarized. Open **System Settings → Privacy & Security**, scroll down and click **Open Anyway**. If you prefer Terminal, `xattr -dr com.apple.quarantine /Applications/DeskLink.app` does the same.

The download is built for Apple silicon and needs macOS 14 or later. On an Intel Mac, [build from source](#build-from-source).

DeskLink shows a window and a menu bar icon. Closing the window keeps DeskLink running in the menu bar. Use **Quit DeskLink** in the menu bar to stop it.

## Let Safari trust your Mac (once per iPhone)

DeskLink makes its own certificate so the connection between your iPhone and Mac is encrypted. Your iPhone needs to trust that certificate once.

1. Put the Mac and iPhone on the same Wi-Fi. Guest networks often block devices from reaching each other, so use your normal network.
2. In DeskLink, open **iPhone setup** and click **Show setup code**.
3. Scan the QR code with the iPhone Camera and tap the banner. Safari asks to download a configuration profile. Tap **Allow**.
4. Open **Settings**. Tap **Profile Downloaded** near the top (or go to **General → VPN & Device Management**), choose the DeskLink profile and tap **Install**.
5. Open **General → About → Certificate Trust Settings** and turn on the DeskLink certificate.

The setup link only works on your local network and closes after 10 minutes. The Mac window shows the start of the certificate's SHA-256 fingerprint. If you want to be sure the profile came from your Mac, compare it with the fingerprint shown in **Settings → General → VPN & Device Management → DeskLink → More Details**.

If the QR code doesn't work on your network, click **Use AirDrop instead** and send **DeskLink.mobileconfig** to your iPhone. Then continue from step 4.

## Share your screen

1. If you want to control the Mac, turn on **Allow iPhone to control the Mac** first. macOS asks you to allow DeskLink under Accessibility the first time.
2. Click **Start sharing** and pick a display in the macOS picker.
3. Scan the QR code with the iPhone Camera, or type the address shown into Safari.
4. Type the eight-digit code from the Mac. It lasts three minutes and allows five tries.

To keep DeskLink on your Home Screen, tap **Share → Add to Home Screen** in Safari.

**Stop sharing** on the Mac or **Disconnect** on the iPhone ends the session. Sharing also ends when the Mac locks or sleeps, after 90 seconds with the viewer in the background, or after one hour.

## Using the desktop

Pick a pointer mode under the picture:

| Mode | What it does |
| --- | --- |
| Click | Tap to click. Press and hold to right-click. |
| Trackpad | Slide a finger anywhere on the picture to move the pointer, then tap to click where the pointer is. Good for small buttons. |
| Double | Tap to double-click. |
| Right | Tap to right-click. |
| Drag | Trace from an item to where it should go and lift. |
| Scroll | Swipe up or down over the area to scroll. |

Pinch to zoom in on small controls. Turn the phone sideways for a bigger picture, or tap **Hide controls** to give the picture the whole screen.

To type, tap a text field on the Mac first, then tap **Type on your Mac**. Each key goes to the Mac as you type it, using the Mac's own keyboard layout. **Return** (or Return on the iPhone keyboard) presses Return on the Mac and clears the box, and **⌫** deletes on the Mac even when the box is empty. For Spotlight, open **Keys and shortcuts**, tap **Spotlight**, type the name, then Return.

**Apps** lists every app in Applications, System Applications and your own Applications folder, plus Finder. Type part of a name to filter, then tap an app, or press Go on the iPhone keyboard to open the first match. Apps is only there when remote control is on.

**Keys and shortcuts** has Return, arrows, copy, cut, paste, find, Spotlight, app switching, Mission Control, closing a window and **Lock Mac**.

If Wi-Fi drops for a moment, the last picture stays on screen, greyed out, while DeskLink reconnects.

## Walk-away lock

DeskLink locks the Mac when your iPhone leaves the desk and wakes the display when you come back. macOS handles the lock screen, so you unlock with Touch ID or your password as usual.

### Without an iPhone app

1. Open **Walk-away lock** and click **Use my iPhone, no app**.
2. Allow Bluetooth if macOS asks.
3. Pick your iPhone from the list. The strongest signal is at the top.

This works when the iPhone is signed in to the same Apple Account as the Mac. Apple devices change their Bluetooth address every few minutes for privacy, and only devices on the same account can keep recognizing each other. If the list never shows your iPhone, use the iPhone app instead.

### With the iPhone app

The iPhone app proves it is your phone with a shared secret, so it is the stricter option. Install it first (see [the iPhone app](#the-iphone-app)).

1. Stop screen sharing, so the pairing code isn't shown on a shared screen.
2. Open **Walk-away lock** and click **Pair the iPhone app**.
3. Scan the QR code with the iPhone Camera, open DeskLink and tap **Pair this Mac**. Allow Bluetooth.

### Getting it right

Sit where you normally work, with the phone where you normally keep it. Wait until DeskLink shows **Armed**. If it keeps waiting, click **Calibrate at desk**.

When you walk away, the Mac locks after about 15 seconds of weak or missing signal. When you come back, the display wakes.

While the lock is on, DeskLink keeps the Mac from going to sleep on its own, so it can notice when you return. This uses more battery. Closing the lid still puts the Mac to sleep. Bluetooth trouble can look like you walked away and lock the Mac.

## The iPhone app

You don't need the iPhone app for mirroring, control or the no-app walk-away lock. It adds the stricter walk-away lock and a Desktop tab.

Apple only lets an iPhone run signed apps:

- **TestFlight or the App Store** need a paid Apple Developer Program membership. There is no public TestFlight build of DeskLink.
- **Sideloading.** Every build produces **DeskLinkPhone-unsigned.ipa** under Artifacts (and on Releases). A sideloading tool such as Sideloadly or AltStore signs it with your own Apple ID and installs it. With a free Apple ID, the app stops opening after 7 days until you sign it again, and you can have 3 such apps at a time.
- **Xcode.** Open `iPhone/DeskLinkPhone.xcodeproj`, pick your team under **Signing & Capabilities** (change the bundle identifier if Xcode asks), choose your iPhone and click **Run**.

The app needs iOS 16 or later.

## What the connection covers

- DeskLink shares one display at a time as JPEG pictures, up to 1600 pixels on the long side and 12 frames a second. There is no sound.
- The server listens on port 49271 on your Wi-Fi or Ethernet address, uses HTTPS with a certificate only your Mac has, and accepts one iPhone per session. It checks that requests come from your local network.
- The setup link uses plain HTTP on port 49270 because the iPhone can't trust the Mac yet. It serves only the public certificate, at a random address, to devices on your network, and closes after 10 minutes. The fingerprint check above lets you confirm the profile wasn't swapped.
- Frames stay in memory. Nothing goes through the internet.
- The certificate and the server's private key are in `~/Library/Application Support/DeskLink/`. The key used to make the certificate is thrown away after setup. To stop trusting your Mac, remove the DeskLink profile under **Settings → General → VPN & Device Management**.

## Connection help

| What you see | What to try |
| --- | --- |
| Safari can't verify the website | Install the profile from this Mac and turn on trust in Certificate Trust Settings. After the Mac's name changes, or once a year, install the new profile. |
| Safari can't find the Mac | Keep DeskLink sharing. Check that both are on the same Wi-Fi, that the Mac firewall allows DeskLink, and that no VPN is on. Guest networks often block this. |
| The setup QR code doesn't open | Your network may block it. Use **Use AirDrop instead**. |
| The code expired | Click **Stop sharing**, then **Start sharing** for a new code. |
| Only viewing works | Turn on control before sharing and allow DeskLink under **Privacy & Security → Accessibility**. After installing a new build, remove the old DeskLink entry there and add it again. |
| The walk-away lock can't see my iPhone | Check that Bluetooth is on and the phone uses the same Apple Account, or use the iPhone app. |

## Build from source

You need Go 1.24 or later and the Xcode Command Line Tools with the macOS 15.2 SDK or newer. Full Xcode is only needed for the iPhone app.

```sh
xcode-select --install
./scripts/build.sh
open build/DeskLink.app
```

The app is built for the Mac you build on and signed ad hoc. Each rebuild may need Accessibility allowed again.

### Checks

```sh
go test -race ./Bridge
go vet ./Bridge
./scripts/test-presence.sh
```

GitHub Actions runs these on every push and pull request, builds the Mac app and the unsigned iPhone app, and keeps both as downloads. Pushing a tag that starts with `v`, such as `v0.2.0`, also attaches them to a GitHub release.

The end-to-end test drives the real server from mobile WebKit and sends real clicks and typing to a throwaway window. It needs Python with Playwright, an unlocked Mac, and screen recording and input permission for Terminal.

```sh
playwright install webkit
./scripts/test-phone.sh
```

Set `DESKLINK_PYTHON` if Playwright is installed for a different Python.

## Project files

| Path | Contents |
| --- | --- |
| [Mac](../Mac) | SwiftUI app, screen capture, pointer and keyboard control, Bluetooth and display wake |
| [Bridge](../Bridge) | Go HTTPS server, setup link and the Safari viewer |
| [iPhone](../iPhone) | SwiftUI iPhone app and Xcode project |
| [Shared](../Shared) | Signed Bluetooth messages used by both apps |
| [scripts](../scripts) and [tests](../tests) | Build scripts and checks |
