<div align="center">

<a href="https://maniac75.github.io/t-box-for-torbox/install.html?v=stable"><img src="docs/preview-en.png" width="720" alt="T-Box for TorBox: watch, download and cast your library from your iPhone or iPad" /></a>

# T-Box

**Unofficial [TorBox](https://torbox.app) client for iPhone.**
Native, fast, for iPhone and iPad, in English, Spanish, Portuguese, French, German and Italian. Built to be sideloaded.

[![Latest release](https://img.shields.io/github/v/release/maniac75/t-box-for-torbox?label=release)](https://github.com/maniac75/t-box-for-torbox/releases/latest)
[![Build](https://github.com/maniac75/t-box-for-torbox/actions/workflows/build.yml/badge.svg)](https://github.com/maniac75/t-box-for-torbox/actions/workflows/build.yml)
![iOS 17.4+](https://img.shields.io/badge/iOS-17.4%2B-black?logo=apple)
![SwiftUI](https://img.shields.io/badge/SwiftUI-native-orange?logo=swift)

<a href="https://maniac75.github.io/t-box-for-torbox/install.html?v=stable&app=feather"><img src="docs/buttons/feather.svg" width="200" alt="Install with Feather" /></a>
<a href="https://maniac75.github.io/t-box-for-torbox/install.html?v=stable&app=sidestore"><img src="docs/buttons/sidestore.svg" width="200" alt="Install with SideStore" /></a><br />
<a href="https://maniac75.github.io/t-box-for-torbox/install.html?v=stable&app=altstore"><img src="docs/buttons/altstore.svg" width="200" alt="Install with AltStore" /></a>
<a href="https://maniac75.github.io/t-box-for-torbox/install.html?v=stable&app=flarestore"><img src="docs/buttons/flarestore.svg" width="200" alt="Install with FlareStore" /></a><br />
<a href="https://maniac75.github.io/t-box-for-torbox/install.html?v=stable&app=esign"><img src="docs/buttons/esign.svg" width="200" alt="Install with ESign" /></a>
<a href="https://github.com/maniac75/t-box-for-torbox/releases/latest/download/T-Box.ipa"><img src="docs/buttons/ipa.svg" width="200" alt="Download T-Box.ipa" /></a>

[What's new](CHANGELOG.md) · [Supported sites](docs/SITES.md) · **[🇪🇸 Español](README.es.md)**

</div>

> T-Box is not affiliated with TorBox. "TorBox" is a trademark of its respective owners.

---

## What is it?

TorBox is a cloud service that downloads torrents, files from hosts like Mega or Mediafire, and videos from YouTube, Instagram or X, and hands them to you through a fast link. Its website works on iPhone, but it's clunky. **T-Box** is a native app that talks directly to the TorBox API: no middleman servers, no ads, no tracking.

## Screenshots

<p align="center">
  <img src="docs/screenshots/en-library.png" width="260" />
  <img src="docs/screenshots/en-assistant.png" width="260" />
  <img src="docs/screenshots/en-safari.png" width="260" />
</p>
<p align="center">
  <img src="docs/screenshots/en-live-activity.png" width="400" />
</p>
<p align="center">
  <img src="docs/screenshots/en-file-menu.png" width="260" />
  <img src="docs/screenshots/en-downloads.png" width="260" />
  <img src="docs/screenshots/en-share-add.png" width="260" />
</p>
<p align="center">
  <img src="docs/screenshots/en-multiselect.png" width="260" />
  <img src="docs/screenshots/en-tag-list.png" width="260" />
  <img src="docs/screenshots/en-account.png" width="260" />
</p>

*The library, the TorBox assistant, the Safari extension on a page of free torrents, a download in the Dynamic Island, file actions (play, Infuse, VLC, VidHub, Photos), downloads to iPhone, adding a magnet, multi-select, TorBox tags and the Account tab. All content shown is free or public domain.*

## Features

### Add
- **One place for everything**: paste magnets and web links mixed together, one per line. Each is recognized and goes to Torrents or Web.
- **`.torrent` files or links**, several at once, from Files or the Share sheet.
- **Live result** for each link (added, cached, queued, or error with its reason) and its progress in TorBox until it's ready.
- Tapping a **magnet in Safari** opens T-Box directly.
- **"Only if cached"** option, so you don't spend slots on downloads from scratch.
- **Cached or not, before you add**: each magnet says whether TorBox already has it stored (ready instantly), will have to download it first, or is already in your library. Web links say it too when TorBox already has them.
- **See what's inside a magnet** before adding it: its files, how big it is and how many sources it has.
- **Supported site detection** when you paste a link, with a warning if the site is down. Fixes some problematic links automatically (Scribd).

### Library
- **One library** for torrents and web downloads, with status, progress, speed and time left. Refreshes itself while something is in progress.
- **Opens right away**: shows the last library saved on the iPhone while TorBox answers. The copy never leaves the device and is deleted when you sign out or switch accounts.
- **Filter by content type** (video, music, images, books), by status or by tag.
- **Filter, sort and favorites**, plus **clean titles** ("The Office S03E04" instead of the full release name; can be turned off).
- **TorBox tags**: see them, edit them and filter by them. They live in your TorBox account, so they follow you everywhere. Account › Tags shows how many items and how much space each tag has, and renames or deletes a tag on all its items at once.
- **Select several items** to favorite, AirLock, download or delete them at once. Invert the selection, and find more peers, resume or stop seeding several torrents.
- **Hide names**: blur the names in the library to show your screen or take a screenshot (filter menu).
- Floating **activity bar** with what's downloading in TorBox and to the iPhone. Delete stalled items or cancel downloads from there.
- Search by name, file name, tag or hash. Delete and reannounce.
- **Stop seeding** a finished torrent or **resume** a stopped one (TorBox has no pause for a download in progress).
- **Copy or share the magnet** of any torrent in your library.
- **TorBox queue**: what's waiting for a free slot, with how many download slots are in use and a **Start all** button.
- **Report a problem** with a download (doesn't work, missing files, slow, malware, illegal content) to TorBox's Safety team.
- **AirLock** (paid plans): keep items out of TorBox's 30-day inactivity cleanup, with a 🔒 on protected items.

### Files
- **Play inside the app**, MKV included: MP4/MOV with the iOS player, and MKV, AVI, WebM and most other formats with a built-in player where you choose audio and subtitles (new in 2.0). Picture in Picture, AirPlay, and it picks up where you left off. **Open in Infuse, VLC, VidHub or Outplayer** is still there: the menu only shows the ones you have installed, you can turn off the ones you don't use, and your **preferred player** goes first.
- **Chromecast**: send a video or song to a Chromecast or a TV with Google Cast and control it from the iPhone (play, pause, seek, volume). MP4 and WebM play well; MKV depends on the device. No Google account or SDK involved.
- **Pick several files** of a torrent and download them in one go.
- **Preview** small PDFs, images, documents and audio without saving them.
- **Download to iPhone** in the background, even if you close the app, to **Files › On My iPhone › T-Box**.
- **Faster downloads**: big files download in several parts at once (can be turned off). **Pause and resume**, and a **Wi-Fi only** option. Prefer mobile data with care? T-Box can **ask before downloading anything over a size you choose**.
- **Auto-download**: tag something "iphone" on TorBox (or the tag you choose) and it downloads to the iPhone when it's ready. If it fails, T-Box tries again by itself (off by default).
- **Sturdy downloads**: T-Box checks free space first, runs 3 at a time, and a download that gets cut off keeps what it already had and gets a fresh link from TorBox if the old one expired.
- **On iPhone**: press and hold a file for all its actions, browse folders, and see the space used and free. **Create folders, rename, and move** files between them.
- **Automatic cleanup** (off by default): delete from TorBox what you've downloaded in full to the iPhone.
- **Live progress in the Dynamic Island** and on the Lock Screen.
- **Save photos and videos straight to Photos**, e.g. from Instagram or X.
- **Download everything as .zip** and **unzip** automatically or on demand.
- Copy or share the temporary link (it doesn't expose your API key).
- **Send a file to Gofile, 1fichier or Pixeldrain**: TorBox uploads it for you and gives you a link that lasts longer than its own. Gofile and 1fichier need no account, but you can add your API key so the files stay in yours; Pixeldrain always needs it. Add the keys in Account › Connected services: T-Box checks that they work and keeps them in the iPhone keychain. Follow the uploads in Account › Transfers to other services.
- **Send a file to your Google Drive or OneDrive**: TorBox uploads it straight to your account, without using your data. You sign in with Google or Microsoft in Safari, so T-Box never sees your password, and tap Share on the last page to finish. Choose the folder, connect or disconnect in Account › Connected services. The permission lasts about an hour and stays in the iPhone keychain. Google only lets TorBox see the files it uploads; Microsoft gives it access to your whole OneDrive.
- **Expired downloads**: what TorBox removed for lack of use shows as "Expired" instead of "Ready", with a filter to see them together. Add it again from its original link or delete it.

### Share
- **T-Box in the Share sheet** of any app: send magnets, links and `.torrent` files to TorBox from wherever you are. [Details](#share-from-other-apps)
- **Shortcuts and Siri**: an "Add to TorBox" action that sends a link without opening the app, and a "TorBox status" action that tells you what is downloading.
- **Home Screen and Lock Screen widgets** with what TorBox is downloading now.
- **Quick actions**: press and hold the T-Box icon to add something, open your iPhone downloads or the assistant.
- **Safari extension**: a T-Box button appears next to magnets, `.torrent` links and files from TorBox-supported sites, and on supported file pages, including AI models and datasets (Hugging Face, Ollama, Docker Hub, Kaggle, ModelScope, CivitAI). Send one or pick several. One tap sends them to T-Box. Turn it on in Settings › Apps › Safari › Extensions.

### TorBox assistant
- **Assistant tab**: chat with TorBox's own AI assistant about your account. Ask what's downloading or how much space you use, or ask it to add, organize, tag or delete downloads. It only answers about TorBox (no web search).
- Answers appear as they're written, with today's usage and when it resets. Pick up past conversations (TorBox keeps them for 30 days) or delete them.
- It's TorBox's service, free for apps like T-Box. Hide the tab in Account › Settings, or turn off all AI features in your account at torbox.app › Settings.

### Notifications
- In-app alert when something finishes.
- **TorBox notifications** from your account, inside the app.
- **Notifications** when a download to iPhone finishes or something is ready in TorBox. The "Ready on TorBox" one has **Download to iPhone** and **Open** buttons. **Test notification** button in Account › Alerts.
- **Plan alerts**: notifications seven days before, the day before and on the day your TorBox plan expires (can be turned off).
- Optional: **instant alerts with [ntfy](https://ntfy.sh)** (experimental), set up with one tap.

### TorBox server and status
- **Test TorBox's servers from your iPhone** (Account › TorBox server and status): each one with a single connection, like a player, and with several at once, like a download.
- Two recommendations: **for streaming** (Stremio, Infuse, VLC: fastest with one connection; latency only breaks near ties) and **for downloading** (fastest with several connections). Switch your account's server with one tap.
- Recommendations use the worst result of your last tests in the same place, so one good moment doesn't switch you. Don't leave the app while it tests: if you do, the test stops so it doesn't save wrong numbers.
- The last test is saved, with how much data it used. **Check only your server**, or any server from the list, in about 15 seconds when something feels slow.
- **Travel hint**: if TorBox places you somewhere else, it suggests testing again, and when you're back it offers your home server.

- **Is TorBox down?** The same screen (and its row in Account) shows a summary from [TorBox's status page](https://status.torbox.app), counting only what the app uses and your account's server, plus any open incident that affects you.
- If the library fails to load while TorBox reports problems, it tells you it's not your internet.
- Optional **outage alerts** (Account › Alerts): a notification when TorBox reports the API, torrents, web downloads or your server as down, and when it's back.

### iPad and languages
- **iPad layout**: the library on the left and the item you open on the right.
- **Six languages**: English, Spanish, Portuguese (Brazil), French, German and Italian, following your iPhone's language. The Safari extension too.
- **VoiceOver**: buttons and rows are labeled so the app can be used with the screen reader.

### Account and privacy
- **Account usage**: what your library adds up to today, a chart of what TorBox downloaded each day of the last 30 days, TorBox's totals for your account, the days left on your plan, your subscription and your payments.
- **TorBox settings**: change seeding, .zip downloads, the file name in links and TorBox's own email, Discord and Telegram alerts without opening the website.
- **Seeding end**: torrents that seed with an end date show when they stop; filter the ones ending within 24 h, get an optional alert two hours before, and save the .torrent file.
- **Lock with Face ID**, Touch ID or the iPhone passcode. T-Box's content is hidden in the app switcher too.
- **Several TorBox accounts**: add them in Account › Accounts and switch with one tap. Each API key stays in the iPhone keychain.
- **Settings backup**: save your settings, favorites and video positions to a file and restore them after reinstalling (Account › Settings backup). The file never has your API keys.

### Updates
- **Update notice** in Account, checked every hour, with a **Check for updates** button in Account › About T-Box. It also catches a newer build of the same version.
- **Update window** when a new version is out: choose Feather, SideStore, AltStore, FlareStore or ESign, or download the .ipa. It opens by itself once per version, and any time from Account › Install or update T-Box, to reinstall or switch stores. SideStore, AltStore and ESign open the T-Box source, and you update from there. From a browser, [this page](https://maniac75.github.io/t-box-for-torbox/install.html) has the same buttons.

## What works on each TorBox plan

| | Free | Essential / Standard | Pro |
|---|:-:|:-:|:-:|
| Torrents, library, downloads to iPhone, play and preview | ✅ | ✅ | ✅ |
| Web downloads (YouTube, Instagram, Mega…) | — | ✅ | ✅ |
| TorBox assistant (daily limit grows with the plan) | ⚠️ | ✅ | ✅ |
| Usenet, TorBox streaming, RSS *(new in 2.0, see the note below)* | — | — | ✅ |

⚠️ TorBox's documentation says the free plan either can't use the assistant or gets a few messages a day.

**Pro features need testers.** Usenet (Account › Usenet), RSS feeds with a filter tester (Account › RSS) and TorBox streaming with audio, subtitle and quality choice (file menu › TorBox streaming) were built from TorBox's documentation: the author has no Pro plan. If you have Pro, please try them and say how it went on [Discord](https://discord.gg/PQDuAUjMCt) or in an issue.

No account yet? **[Create one with the author's referral code](https://torbox.app/subscription?referral=7b4a584a-00a5-430e-aa31-809aa4934cb0)**. According to TorBox, when you buy a paid plan you both get 7 extra days for each month purchased.

## Install

1. On your iPhone, tap your store in [the buttons at the top](#t-box), or download **[T-Box.ipa](https://github.com/maniac75/t-box-for-torbox/releases/latest/download/T-Box.ipa)**.
2. Sign and install it with your sideloading method:
   - **Your own certificate**: Feather, FlareStore, ESign, KSign or another signing app.
   - **Free Apple ID**: SideStore or AltStore (AltStore Classic, not PAL). The signature expires every 7 days and renews itself.
   - **Or add the T-Box source** to Feather, ESign, SideStore or AltStore to install it and get update notices right there:
     ```
     https://raw.githubusercontent.com/maniac75/t-box-for-torbox/main/docs/source.json
     ```
3. Open T-Box and tap **Get access code**: approve it on torbox.app and the app receives your API key by itself. You can also paste the key manually.

**LiveContainer is not recommended.** Install T-Box with one of the methods above. Inside LiveContainer, iOS doesn't load app extensions, so you lose the widgets, the Dynamic Island, the Safari extension and the Share sheet, T-Box can't tell which video players you have installed, so it doesn't offer them, and big downloads may freeze. If you use it anyway, turn off Account › Downloads › Fast download in several parts.

New versions appear in [Releases](https://github.com/maniac75/t-box-for-torbox/releases) with their changes. Each one includes `T-Box-X.Y.Z.ipa` (version in the name) and `T-Box.ipa` (same file, fixed name, for the direct download button). Versions marked **Pre-release** are test builds.

## Share from other apps

**T-Box appears in the Share sheet** of Safari, Instagram, YouTube, X, Scribd and any app that shares links, and for `.torrent` files in Files. Tapping it **opens T-Box with the Add sheet already filled in**: check what was detected and tap **Add**, like sharing to WhatsApp.

If T-Box doesn't appear in the Share sheet, your signing app removed the extension: make sure **"Remove PlugIns / Remove extensions"** is off and sign again, or use the Shortcut below.

- The first time, T-Box may not be among the main icons: scroll the row to **More** and enable it.
- With SideStore/AltStore and a free Apple ID, the extension uses one more of the 10 weekly app IDs Apple allows.

### Alternative: Shortcut

If the extension doesn't work for you, an iOS Shortcut does the same:

1. Shortcuts › new shortcut › turn on **Show in Share Sheet**, receiving **URLs** and **Text**.
2. **URL Encode** action on the shortcut input.
3. **Open URLs** action: `tbox://add?text=` followed by the encoded result.

## Found a bug or have an idea?

- 🐞 **[Report a bug](https://github.com/maniac75/t-box-for-torbox/issues/new?template=bug_report.yml)**. Attach the diagnostics from Account › Help and diagnostics › Export diagnostics: the API key is redacted automatically.
- 💡 **[Suggest an improvement](https://github.com/maniac75/t-box-for-torbox/issues/new?template=feature_request.yml)**
- 💬 **[Questions and conversation](https://github.com/maniac75/t-box-for-torbox/discussions)**
- 🎧 **[Discord server](https://discord.gg/PQDuAUjMCt)**: help, ideas and news of every new version.

You can also do it from the app: Account › Feedback. Writing in English or Spanish is fine.

## Support the project

T-Box is free and always will be. If it's useful to you and you'd like to support it:

- ☕ [Buy me a coffee on Ko-fi](https://ko-fi.com/maniac75) (card or PayPal, no account needed)
- ♥ [Sponsor on GitHub](https://github.com/sponsors/maniac75)
- 🎁 [Create or upgrade your TorBox account with the referral code](https://torbox.app/subscription?referral=7b4a584a-00a5-430e-aa31-809aa4934cb0): it costs you nothing and you both get extra days.

## About

T-Box is designed, tested and maintained by [maniac75](https://github.com/maniac75). The code is written with the help of Claude (AI); every feature is decided, reviewed and tested on a real iPhone before release.

More projects by maniac75: **[maniac75.com](https://maniac75.com)** (also shown in the app: loading screen, welcome screen and About). Short link to share T-Box: **[t-box.maniac75.com](https://t-box.maniac75.com)**

## Privacy

Full details in the **[Privacy Policy](PRIVACY.md)**.


- The API key is stored in the **iPhone keychain** and is only sent to `api.torbox.app`.
- No analytics, no ads, no servers of our own.
- The only other connections: **GitHub**, to check for a new version (anonymous, no account or key), **TorBox's test servers** (`tb-cdn.io`), only when you test servers, **TorBox's status page** (`status.torbox.app`), when you open Account or the library fails to load, and in the background if you turn on outage alerts, and **ntfy.sh**, only if you turn on instant alerts.
- **Assistant**: what you type in the Assistant tab goes to `api.torbox.app`, where TorBox answers it with AI. According to TorBox: no data retention by the AI provider, no training on your data, and your name is replaced before the AI sees it. TorBox keeps conversations for 30 days; T-Box keeps nothing but the id of the open one.
- Links you share with other apps are temporary and don't contain your key.
- The exportable diagnostics (Account › Help and diagnostics › Export diagnostics) **redact the API key** automatically.

## FAQ

**Why use this instead of the TorBox website?**
The website works on iPhone, but it's clunky. T-Box lets you send magnets and links straight from Safari (with the extension or the Share sheet), download in the background to Files with pause/resume, follow progress in the Dynamic Island, and open files in Infuse, VLC, VidHub or Outplayer with one tap.

**Does an MKV play inside the app?**
Yes, since 2.0: tap **Play here**. T-Box brings its own player for MKV and the other formats iOS doesn't open, with audio and subtitle choice. If a file gives trouble, **Open in Infuse**, **Open in VLC**, **Open in VidHub** and **Open in Outplayer** are still in the same menu.

**Where are my downloads?**
In the Files app › On My iPhone › T-Box. To move a file to iCloud or another folder, swipe it in "On iPhone" › Save to… › Save to Files.

**TorBox notifications arrive late when the app is closed.**
iOS decides when an app can check in the background: sometimes every 15 minutes, sometimes every few hours. For instant alerts, turn on **ntfy** in Account › Alerts.

**I re-signed the app and it asks me to sign in again.**
That's normal if you changed certificates: the keychain is tied to whoever signed the app.

**Can I use it with another account or build my own version?**
Yes. The referral code and links are in [`TBox/Config.swift`](TBox/Config.swift).

## Roadmap

- [ ] Usenet inside the library, next to torrents and web downloads
- [x] Built-in MKV player (2.0)
- [ ] Watch: catalog with AIOStreams/Torrentio sources (including watching while it downloads)

## Build

Each change to `main` is built and tested on GitHub Actions and published as a pre-release. Stable versions are promoted manually. Release notes come from [CHANGELOG.md](CHANGELOG.md).

On a Mac with Xcode 27 or later (the video player needs it):

```
brew install xcodegen
xcodegen generate
open TBox.xcodeproj
```

The [supported sites](docs/SITES.md) list updates itself weekly from the TorBox API.

## License

T-Box is released under the [MIT License](LICENSE).

The built-in video player uses [AetherEngine](https://github.com/superuser404notfound/AetherEngine/tree/7.86.0) (LGPL-3.0) and [FFmpeg](https://github.com/superuser404notfound/FFmpegBuild/tree/4.2.2) (LGPL-2.1), plus dav1d, zimg, libzvbi, libdovi and Anime4K. The app lists every component with its license and the exact source in Account › About › Credits and licenses; the license texts are in [TBox/Licenses](TBox/Licenses).
