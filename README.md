<img src="Resources/Assets.xcassets/AppIcon.appiconset/icon_256.png" width="112" alt="M363-Defer icon">

# M363-Defer

**M365 updates when you choose, not when Microsoft AutoUpdate decides.**

Microsoft AutoUpdate checks for M365 updates and opens its window whenever it finds one. M363-Defer keeps
that window out of your way and shows a gold M in the menu bar instead, so you decide when to update.

It's free and open source, signed by Pebble IT and notarised by Apple.

**[Download M363-Defer](https://github.com/PebbleIT-Australia/m363-defer/releases/latest/download/M363-Defer.dmg)**
· [All releases](https://github.com/PebbleIT-Australia/m363-defer/releases)
· [Website](https://m363-defer.pebbleit.com.au)

## Contents

- [What you need](#what-you-need)
- [Install M363-Defer](#install-m363-defer)
- [Use it](#use-it)
- [Update or uninstall](#update-or-uninstall)
- [Look through the code](#look-through-the-code)
- [Build it yourself](#build-it-yourself)
- [Support, privacy and security](#support-privacy-and-security)
- [Licence](#licence)

## What you need

- A Mac with Apple silicon (M1 or later). To check, choose Apple menu › **About This Mac**: the chip is an
  Apple one, such as Apple M2.
- macOS 15 or later.
- M365 apps downloaded from Microsoft, such as Word, Excel or Outlook. They come with Microsoft AutoUpdate.
  Apps from the Mac App Store are updated by the App Store and don't need M363-Defer.

## Install M363-Defer

1. **Download it.** Click
   [M363-Defer.dmg](https://github.com/PebbleIT-Australia/m363-defer/releases/latest/download/M363-Defer.dmg).
   It goes to your Downloads folder.
2. **Open the download.** Double-click **M363-Defer.dmg**. A window opens with M363-Defer and an Applications
   folder in it.
3. **Copy it to your Mac.** Drag **M363-Defer** onto the **Applications** folder in that window.
4. **Eject the disk image.** In the Finder sidebar, click the eject button beside M363-Defer. You can then
   delete M363-Defer.dmg.
5. **Open it.** In your Applications folder, double-click **M363-Defer**. The first time, macOS says it was
   downloaded from the internet. Choose **Open**.
6. **Allow it to check for unsaved documents.** In the Welcome window, choose **Allow Access**, then **Allow**
   when macOS asks about each of Word, Excel and PowerPoint. M363-Defer only asks these apps whether your
   documents are saved, so that it never closes one that isn't.
7. **Choose your settings.** Choose **Continue** to see Settings, change anything you like, then choose
   **Close**.

That's it. The M is in your menu bar, at the top right of the screen, and M363-Defer opens by itself whenever
you log in.

**If you don't see the M:**

- On a Mac with a notch, a full menu bar can hide it. While updates are waiting, M363-Defer shows its choices
  in a small window at the top of the screen instead.
- If you turned on **Auto-hide**, the M hides while nothing is waiting. Open M363-Defer from Applications again
  to bring it back.

**If you chose Don't Allow by mistake:** open **System Settings › Privacy & Security › Automation** and turn on
the apps listed under M363-Defer.

## Use it

| The M | What it means |
|---|---|
| Black or white | Nothing is waiting. |
| Gold | Updates are waiting. You can choose teal or red instead. |
| Sleeping, Mᶻᶻ | You've deferred the updates. Hold the pointer over it to see until when. |

Click the M to choose:

- **Update now** checks Word, Excel and PowerPoint for unsaved documents, closes the M365 apps, installs the
  updates and, once they're all installed, reopens the apps it closed.
- **Defer…** puts the updates off for a number of hours or days, or until a date and time.
- **Show** brings Microsoft AutoUpdate forward, so you can update in its own window.
- **Details** shows Microsoft's latest M365 for Mac release, what is waiting on this Mac, the 3 updates before,
  and when each was installed.
- **Hide now** hides the M while nothing is waiting or deferred.
- **Settings…** can keep AutoUpdate out of the app switcher, hide the M when nothing is waiting, set the
  countdown before Update now goes ahead, and choose the alert colour.

**Help**, in the same menu, explains each of these in full.

M363-Defer doesn't change how Microsoft AutoUpdate works. AutoUpdate still finds the updates and installs
them. M363-Defer only controls when its window comes on screen and, when you choose Update now, when the
updates are installed, using standard macOS techniques.

## Update or uninstall

- **To update:** M363-Defer checks for a new version of itself once a day. When there is one, choose **Install
  M363-Defer…** in the M's menu. See [Updating M363-Defer](UPDATING.md).
- **To uninstall:** choose **Quit M363-Defer** in the M's menu, then drag M363-Defer from Applications to the
  Bin. See [Installing and uninstalling](INSTALL.md) to remove its settings too.

## Look through the code

M363-Defer is written in Swift, with SwiftUI and AppKit. All of its code is here. The one thing it adds is
[Sparkle](https://github.com/sparkle-project/Sparkle), the open source framework that updates M363-Defer
itself.

| To see how it | Look in |
|---|---|
| Keeps AutoUpdate's window out of the way | [`Sources/AutoUpdateWatcher.swift`](Sources/AutoUpdateWatcher.swift) |
| Checks for unsaved documents, and for Teams using the microphone | [`Sources/OfficeChecks.swift`](Sources/OfficeChecks.swift) |
| Closes apps, installs updates and reopens the apps | [`Sources/UpdateRunner.swift`](Sources/UpdateRunner.swift) |
| Runs Microsoft's own update tool, `msupdate` | [`Sources/MSUpdate.swift`](Sources/MSUpdate.swift) |
| Reads Microsoft's release history | [`Sources/ReleaseHistory.swift`](Sources/ReleaseHistory.swift) |
| Updates itself | [`Sources/SelfUpdater.swift`](Sources/SelfUpdater.swift) |
| Draws its menu and the M | [`Sources/AppDelegate.swift`](Sources/AppDelegate.swift), [`Sources/MenuBarIcon.swift`](Sources/MenuBarIcon.swift) |
| Lays out its windows | [`Sources/Views`](Sources/Views) |
| Is put together, with its permissions and settings | [`project.yml`](project.yml) |

M363-Defer isn't sandboxed, because it runs `msupdate`, so it is downloaded from here rather than the Mac App
Store.

## Build it yourself

You don't need an Apple Developer account.

1. **Install Xcode** 16 or later from the
   [Mac App Store](https://apps.apple.com/app/xcode/id497799835), then open it once so it can finish setting up.
2. **Install [XcodeGen](https://github.com/yonaskolb/XcodeGen)**, which makes the Xcode project from
   `project.yml`. With [Homebrew](https://brew.sh), run this in Terminal:

   ```bash
   brew install xcodegen
   ```

3. **Get the code:**

   ```bash
   git clone https://github.com/PebbleIT-Australia/m363-defer.git
   cd m363-defer
   ```

4. **Build it.** The first build also downloads Sparkle.

   ```bash
   xcodegen generate
   xcodebuild -project M363-Defer.xcodeproj -scheme M363-Defer -configuration Release \
       -derivedDataPath build CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= \
       ENABLE_HARDENED_RUNTIME=NO
   ```

   It ends with `** BUILD SUCCEEDED **`.
5. **Quit M363-Defer** if it's already running, from the M's menu. Only one copy runs at a time: a second one
   hands over to the first and quits.
6. **Open your copy:**

   ```bash
   open build/Build/Products/Release/M363-Defer.app
   ```

   To keep it, drag it from that folder to Applications.

Good to know about a copy you build:

- macOS asks for its permissions again each time you build it, because each build is signed differently.
- It still checks for new versions and offers you the official release. To stop that, turn off **Check for
  M363-Defer updates automatically** in Settings.
- **To work on it in Xcode**, set `DEVELOPMENT_TEAM` in `project.yml` to your own Apple team, run
  `xcodegen generate` and open `M363-Defer.xcodeproj`.

## Support, privacy and security

- **Support:** there is no commercial support for M363-Defer. If you have a genuine problem on a Mac with Apple
  silicon running macOS 15 or later, email
  [m363-defer@pebbleit.com.au](mailto:m363-defer@pebbleit.com.au) and we'll try to help when we can.
- **Privacy:** no accounts, advertising or analytics. See [Privacy](PRIVACY.md) for what M363-Defer sends and
  keeps.
- **Security:** see [Security](SECURITY.md) to report a security problem privately.

## Licence

[MIT License](LICENSE). © 2026 Pebble IT Solutions Pty Ltd (Australia),
[pebbleit.com.au](https://www.pebbleit.com.au).

The licence covers the code. It doesn't cover the names, logos and icons of M363-Defer, Pebble IT and its other
apps, or Apple's and GitHub's logos.

M363-Defer is not made by or affiliated with Microsoft.
