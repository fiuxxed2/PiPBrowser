# PiP Browser

A small iPhone browser that can pop any web video into Picture-in-Picture and
keep it playing next to other apps' audio.

## Features

- **PiP button** (works inside embedded players too)
- **Auto-PiP** when you leave the app while a video is playing
- **Tabs** with a visual switcher (tap the number box)
- **Bookmarks + history** (… menu > Bookmarks & History)
- **Popup + ad blocker** (blocks known ad networks, script popups, app-store hijacks)
- **Mute** button for the video
- **Volume boost** slider (0-300%), remembered per website
- **Home screen** with Google search, recent sites, bookmarks and quick links
  (… menu > Go Home; "Set Current Page as Home" still works)
- **Remembers everything**: open tabs, active tab, boost per site, mute,
  home page, settings, bookmarks, history
- Pull down to refresh, tap link target=_blank opens a new tab

- **Other apps** switch (volume panel): Mix / Quieter / Normal. Uses the web
  Audio Session API (iOS 16.4+). Experimental. Mix and Quieter may follow the
  silent switch.
- Volume boost uses Web Audio, which WebKit can't apply to YouTube-style (MediaSource) or HLS video.
  For those the app tries an experimental stream-capture path and switches it off with a toast if the
  audio comes out silent. Check the Debug Log lines starting with "boost:".
- **YouTube ad blocker** (part of the Ad & Popup Blocker switch): strips ad data from YouTube's
  player requests, skips ads that still play and hides ad slots. Best effort: YouTube changes often.

- **Debug Log** (… menu): records play, pause and PiP events. Tap Copy to share
  it. Has an optional auto-resume switch.

- **Extensions** (… menu > Extensions shows what loaded). Uses WebKit's web extension support, so the
  app now needs iOS 18.4 or newer. Every folder inside `Extensions/` is loaded at launch. The build
  downloads uBlock Origin Lite (the Chrome/MV3 release) from its official GitHub releases into
  `Extensions/uBOLite`. If that step fails the app still builds, just without it.

## Build the IPA (no Mac needed)

1. Put every file from this folder in your GitHub repo (replace the old ones),
   including the hidden `.github` folder.
2. Actions tab > **Build IPA** > **Run workflow**.
3. When it's green, open the run's **Summary** page, scroll to **Artifacts**,
   download **PiPBrowser-ipa**, unzip to get `PiPBrowser.ipa`.

## Install

Sideloadly: plug in the iPhone, sign in with your Apple ID, drag in the IPA,
Start. Then Settings > General > VPN & Device Management > Trust.

## Notes / known limits

- Volume boost uses Web Audio. It can't work on a few videos (the app tells
  you) and DRM video (Netflix etc.) won't PiP or boost.
- Boost can't change *other* apps' volume. Lower your phone volume for the
  other app, then boost the PiP video.
- Auto-PiP triggers when the app becomes inactive, so pulling down
  Notification/Control Center while a video plays can also start PiP.
  Turn it off in the … menu if that bugs you.
- iOS allows one PiP window at a time.
- Free Apple IDs: installs expire after 7 days, reinstall to refresh.
