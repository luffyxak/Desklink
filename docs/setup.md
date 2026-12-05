# DeskLink setup and troubleshooting

[Back to DeskLink](../README.md)

## Walk-away lock and return wake

DeskLink can lock your Mac when your paired iPhone leaves the desk and wake the display when the phone returns. macOS then accepts Touch ID whenever your account is eligible. After a restart or when macOS requires it, use the Mac password. The native iPhone companion also includes a Desktop tab for mirroring.

1. Open **iPhone/DeskLinkPhone.xcodeproj** in full Xcode with iPhone support. In the **DeskLinkPhone** target’s **Signing & Capabilities**, select your development team. If Xcode asks for a unique bundle identifier, change the target’s identifier to one owned by your team. Select your connected iPhone as the run destination and press **Run**. Follow the iPhone’s trust and Developer Mode prompts if shown. The existing Safari viewer remains available for mirroring.
2. On the Mac, open **Walk-away lock → Pair iPhone**. Allow DeskLink to use Bluetooth and Accessibility if macOS prompts. On iPhone, scan the Mac QR code with Camera, open DeskLink, tap **Pair this Mac**, and allow Bluetooth. You can also enter the 32-character code in the iPhone app. This Bluetooth feature works independently of the Wi-Fi mirroring profile.
3. Stand or sit where you normally use the Mac with the phone in its usual pocket. Wait for **Armed**. If the Mac shows verified readings but stays waiting, select **Calibrate at desk** and allow two more readings. Bluetooth signal strength varies with pockets, walls, and radio conditions.
4. With the Mac lid open, walk away carrying your iPhone. The Mac requests its native lock after about 15 seconds of weak or missing signal. Returning with two consecutive nearby readings wakes the display. Use the Mac’s Touch ID sensor to finish unlocking. The Mac reports an error if it cannot confirm the native lock.
5. Minimize DeskLink while using protection. Closing its window quits the app. **Stop protection** releases the Mac’s idle-sleep assertion. The pairing is remembered, and you can choose **Enable protection** next time you launch the Mac app.

**Power and background operation.** While protection is enabled, the Mac stays awake through ordinary idle time so Bluetooth can run while the display sleeps. This uses additional battery. A closed lid, deliberate system sleep, or low battery can still put the Mac to sleep. Wake it normally in those cases. The iPhone app uses Core Bluetooth’s background central role and reconnects to the paired Mac. If you force-quit it, open it again. A radio outage can look like walking away and trigger the lock. [Apple’s idle-sleep assertion](https://developer.apple.com/documentation/iokit/kiopmassertiontypepreventuseridlesystemsleep) · [Core Bluetooth background operation](https://developer.apple.com/library/archive/documentation/NetworkingInternetWeb/Conceptual/CoreBluetooth_concepts/CoreBluetoothBackgroundProcessingForIOSApps/PerformingTasksWhileYourAppIsInTheBackground.html)

**How pairing works.** The QR code contains a random pairing secret. The Mac advertises a derived Bluetooth service identifier. The iPhone reports signal strength in response to authenticated challenges, and the Mac accepts a response only for an outstanding challenge from that connection. The phone keeps its pairing in Keychain. The Mac uses a user-private pairing file. The first strong readings arm protection. A return issues a display-wake request only. The native lock and authentication screen belong to macOS. [Mac lock shortcut](https://support.apple.com/en-by/102650) · [Apple’s display-wake API](https://developer.apple.com/documentation/iokit/1557127-iopmassertiondeclareuseractivity)

## First desktop mirroring connection

Desktop mirroring works in Safari on iPhone and needs no Xcode. The separate walk-away lock uses a native Bluetooth companion. Installing it requires a signed iPhone build. A build distributed through TestFlight can be installed on the phone without Xcode on the Mac. [Apple TestFlight](https://developer.apple.com/testflight/)

1. Connect your unlocked Mac and iPhone to the same private Wi-Fi. A Mac on wired Ethernet also works if the phone can reach it on the same subnet.
2. In DeskLink on the Mac, open **Set up this iPhone** and choose **AirDrop certificate**. Send **DeskLink.mobileconfig** directly to your own iPhone. If Finder opens, use Finder’s Share → AirDrop. This profile contains one public certificate for your Mac.
3. Accept the file on iPhone. In Settings, open **Profile Downloaded** (or General → VPN & Device Management), select the DeskLink profile for your Mac, and install it. Then open **General → About → Certificate Trust Settings** and enable full trust for that DeskLink certificate. This gives Safari a way to verify this particular Mac over HTTPS. [Apple’s certificate trust instructions](https://support.apple.com/en-ie/102390)
4. Click **Start sharing**, then choose your display and confirm sharing in the macOS screen picker. This confirms screen access for the session. Turn on **Allow iPhone to control the Mac** before starting if you want touch and keyboard input, and grant this copy of DeskLink Accessibility access. Allow local network access if prompted. [Apple’s screen-sharing picker](https://developer.apple.com/documentation/screencapturekit/sccontentsharingpicker)
5. Scan the QR code with the iPhone Camera or open the displayed address in Safari. Type the eight digits shown on the Mac. The code lasts three minutes. After five incorrect entries, start a new session on the Mac.
6. To keep an app icon, open the sharing address in Safari, tap **Share → Add to Home Screen**, enable **Open as Web App** if offered, and tap **Add**. Open the icon and use a fresh pairing code if prompted. [Apple’s Home Screen instructions](https://support.apple.com/en-lamr/guide/iphone/iphea86e5236/ios)

## Using your desktop

Rotate the phone for a larger desktop view. Select **Click**, **Double-click**, or **Right-click**, then tap the item on the display. **Drag** sends the drag when you lift your finger. **Scroll** sends a vertical swipe to the area under your finger. Pinch to zoom for small Mac controls.

Tap the desired Mac text field, enter text in **Type on your Mac**, and tap **Send**. **Keys and shortcuts** includes Return, Backspace, arrows, Spotlight, app switching, and copy/paste using the Mac’s clipboard.

**Stop sharing** on the Mac or **Disconnect** on the phone ends the session. A Mac lock, sleep, user switch, or display configuration change also triggers teardown. After a disconnect, start a fresh session on the Mac. A backgrounded viewer times out after 90 seconds without requests. Each session has a one-hour maximum lifetime. Desktop mirroring requires an awake, unlocked Mac. Walk-away protection continues listening after the session locks.

## What the connection covers

- One selected display at a time, including normal Mac applications, Finder, and the menu bar. ScreenCaptureKit supplies JPEG frames up to 1600 pixels on the long edge, configured for a maximum of 12 frames per second. Actual frame rate depends on the desktop and network. Audio is outside this version’s scope. Protected media and system-controlled surfaces follow macOS capture rules. [Apple’s capture documentation](https://developer.apple.com/documentation/screencapturekit/capturing-screen-content-in-macos)
- The QR code contains the local HTTPS address. Pairing requires the separate one-time code. The server grants one browser session a secure HTTP-only cookie and accepts input only when the Mac owner enabled control. Frame data stays in memory.
- Start sharing binds a listener on TCP 49271 on a private IPv4 Wi-Fi or Ethernet address. The host checks the peer subnet, hostname, and origin for actions. Reachability on the local network does not measure the physical distance between devices.
- Apple documents Auto Unlock of a Mac with Apple Watch and a separate, Apple-controlled remote session for iPhone Mirroring. DeskLink uses the current unlocked Mac login and does not provide physical proximity unlock for either device. [Apple Platform Security](https://support.apple.com/en-mo/guide/security/sec6ab47ebfc/web) · [iPhone Mirroring](https://support.apple.com/en-us/120421)

## Connection help

| What you see | What to check |
| --- | --- |
| Safari cannot verify the website | Check that the address exactly matches the one in the Mac window. Install the certificate received directly from this Mac and enable trust. A Mac local-hostname change or annual certificate renewal requires sending the new certificate. |
| Safari cannot find the Mac | Keep DeskLink sharing. Check Wi-Fi, local network permissions, the Mac firewall’s incoming application permission, and whether the network permits Bonjour and connections between clients. Guest Wi-Fi or a VPN can isolate devices. |
| A code has expired or the phone was already paired | Click Stop sharing and then Start sharing to issue a new code. Pair inside the Home Screen app if that is where you will use it. |
| An old Screen Recording grant does not apply | Click **Start sharing** and confirm the display in the macOS picker. |
| Only viewing is available | Start a new session with remote control enabled and grant the current DeskLink build Accessibility permission on the Mac. If the old entry stays enabled but input is blocked after a rebuild, remove that DeskLink entry and add the current app again. |

The public certificate and a private server identity are stored under **~/Library/Application Support/DeskLink/**. The certificate authority’s private signing key exists only during initial generation. Only the server leaf key is retained. To remove phone trust, remove the installed DeskLink profile under **Settings → General → VPN & Device Management**. You can also revoke the Mac app’s permissions in Privacy & Security.

## Build and verification

The Mac package on GitHub Releases is built for Apple silicon. The build script targets the architecture of the Mac that runs it. The iPhone companion targets iOS 16 or newer and requires an iPhone development build for device installation. To rebuild, use a Mac with a macOS 15.2 or newer SDK and Go 1.24 or newer. The build uses local ad-hoc signing. A release archive downloaded from GitHub is not notarized. If macOS blocks it, build from source on your Mac. Rebuilding can invalidate Accessibility grants for previous ad-hoc builds.

```sh
./scripts/build.sh
./scripts/test-presence.sh
go test -race ./Bridge
go vet ./Bridge
```

The optional end-to-end test needs Python with Playwright and its WebKit browser installed. Run it in an unlocked graphical Mac login with existing screen recording and input permissions for the test runner. Keep its disposable window in front while it runs. The test creates a temporary identity, pairs a mobile WebKit viewport, checks live image pixels and real native input, then disconnects and removes its temporary files. It leaves the system trust store alone.

```sh
playwright install webkit
./scripts/test-phone.sh
```

If Playwright uses a different Python installation, set **DESKLINK_PYTHON** to that interpreter. The browser test uses a disposable trust exception in its isolated WebKit context. It separately verifies the real server’s TLS certificate against the generated public root with curl. First-time iOS profile installation, Home Screen installation, and touch behavior on physical hardware require an iPhone.

The presence checks exercise real pairing packets, invalid and replayed replies, time-based locking and return decisions, and the Mac power APIs while the display is already awake. The pocket-to-lock, screen-off-to-wake, and Touch ID sequence requires a physical iPhone and Mac.

## Project files

| Path | Contents |
| --- | --- |
| [Mac](../Mac) | SwiftUI host, ScreenCaptureKit, cursor and keyboard control, Bluetooth, and display wake |
| [Bridge](../Bridge) | Go HTTPS server and embedded iPhone web client |
| [iPhone](../iPhone) | SwiftUI companion, assets, Xcode project, and shared scheme |
| [Shared](../Shared) | Authenticated Bluetooth presence messages used by both native apps |
| [scripts](../scripts) and [tests](../tests) | Build, protocol, power, and mobile WebKit checks |
