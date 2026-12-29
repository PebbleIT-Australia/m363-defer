# Installing and uninstalling M363-Defer

**Website: [m363-defer.pebbleit.com.au](https://m363-defer.pebbleit.com.au)**

## What you need

- A Mac with Apple silicon, running macOS 15 or later.
- M365 apps downloaded from Microsoft, which come with Microsoft AutoUpdate. Apps from
  the Mac App Store are updated by the App Store and don't need M363-Defer.

## Install

1. Download `M363-Defer.dmg` from the [website](https://m363-defer.pebbleit.com.au) or the
   [latest release](https://github.com/PebbleIT-Australia/m363-defer/releases/latest).
2. Open it and drag **M363-Defer** to **Applications**, then eject the disk image.
3. Open M363-Defer from Applications. It is signed by Pebble IT and notarised by Apple, so it opens like
   any other app.
4. The Welcome window explains what it does. Before Update now closes Word, Excel or PowerPoint for an
   update, it asks the app whether every document is saved, so nothing unsaved is closed. Choose
   **Allow Access**, then **Allow** when macOS asks for each app.
5. Choose **Continue** to see Settings.

The M appears in the menu bar. M363-Defer opens when you log in, so it's ready whenever AutoUpdate
appears. You can change this in **System Settings › General › Login Items**.

## Uninstall

M363-Defer doesn't change Microsoft AutoUpdate or your M365 apps. Once it's removed, they behave just as
they did before it was installed.

1. If Update now is under way, let it finish first, so the apps it closed are opened again.
2. Choose **Quit M363-Defer** in the M's menu.
3. Drag **M363-Defer** from Applications to the Bin.
4. In **System Settings › General › Login Items**, remove M363-Defer if it's still listed.

To remove its settings, records and Automation permissions too, run these in Terminal:

```bash
defaults delete com.pebbleitau.m363-defer
rm -rf ~/Library/Application\ Support/M363-Defer ~/Library/Caches/com.pebbleitau.m363-defer \
    ~/Library/HTTPStorages/com.pebbleitau.m363-defer ~/Library/HTTPStorages/com.pebbleitau.m363-defer.binarycookies \
    ~/Library/WebKit/com.pebbleitau.m363-defer
tccutil reset AppleEvents com.pebbleitau.m363-defer
```

If you had deferred updates, Microsoft AutoUpdate shows its window again at its next check.
