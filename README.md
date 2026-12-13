# PiP Browser

A tiny iPhone browser that can pop any web video into Picture-in-Picture and
keeps it playing alongside other apps' audio (mix-with-others audio session).

## Build the IPA (no Mac needed)

1. Make a free GitHub account and create a new repository.
2. Upload everything from this folder to the repo, including the hidden
   `.github` folder (drag the whole contents onto the repo page).
   If `.github` won't upload: Add file > Create new file, name it
   `.github/workflows/build.yml`, and paste in the contents of that file.
3. Open the repo's **Actions** tab, pick **Build IPA**, press **Run workflow**.
4. When it turns green (a few minutes), open the run and download the
   **PiPBrowser-ipa** artifact. Unzip it to get `PiPBrowser.ipa`.

## Install

1. Open Sideloadly, plug in the iPhone.
2. Sign in with the NEW Apple ID (app-specific password if it asks for 2FA).
3. Drag in `PiPBrowser.ipa` and press Start.
4. On the phone: Settings > General > VPN & Device Management > Trust.
   If asked, enable Developer Mode (Settings > Privacy & Security).

## Use

- Browse to a video page and press play.
- Tap **PiP** in the bottom bar.
- If nothing happens and the player is an embedded iframe, tap **Embed**
  (loads the player on its own), press play, then tap **PiP**.
- Fullscreen then swipe home also works for auto-PiP.

## Notes

- DRM video (Netflix, Disney+, etc.) may not PiP.
- iOS only allows one PiP window at a time.
- Free Apple IDs: installs expire after 7 days, then reinstall.
