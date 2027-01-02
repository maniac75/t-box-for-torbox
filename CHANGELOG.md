# Changelog

Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Versions before 0.3.0 are pre-releases.

## [2.3.3] - 2027-01-02

### Fixed
- When something fails, T-Box says so and why, instead of showing it as done. This covers 70+ cases found in a full review.
- Downloads: a .zip that can't be unzipped is reported, stays in Files and is no longer deleted from TorBox.
- Downloads: a file that arrives incomplete, or cut while its parts are joined, is reported instead of shown as finished.
- Downloads: Pause all and Cancel all reach every download, including the ones still starting or waiting.
- Downloads: without enough free space, T-Box says how much is missing. One interrupted when the app closed comes back as "Tap to retry".
- Auto-download waits for your library to load before it turns on or changes tag, so it doesn't download everything.
- Library: "empty" shows only when TorBox returned the whole library; otherwise it says it couldn't load, with Retry.
- Library and details: delete, start, rename, AirLock and queue actions that fail say why.
- Add: what arrives while the sheet is open is added to what's there, and what couldn't be sent is kept to retry.
- Chromecast: a lost connection (with Retry) or a playback error is reported instead of "Playing on…".
- Share: if iOS reports that T-Box couldn't open, the sheet stays with a message instead of closing; what couldn't be read or is too large says what to do.
- Widgets and Live Activity: out-of-date progress and a rejected API key are shown as such.
- Players: a video that can't open or gets cut shows the reason, and the full-screen player always has a close button.
- Account: if the iPhone can't save or delete your API key, session or a permission, T-Box tells you.
- ntfy alerts: T-Box doesn't turn them on if it couldn't check your current webhook, and each account keeps its topic.
- Transfers, assistant, server test, notices and the update window: errors stay on screen instead of an empty or outdated list.

## [2.3.2] - 2026-12-31

### Fixed
- Auto-download no longer downloads your files again when you switch accounts and come back.

## [2.3.1] - 2026-12-29

### Added
- Account › Install or update T-Box: open the store window at any time, to reinstall or switch stores.
- ESign in the store window, on the install page and on GitHub.

## [2.3.0] - 2026-12-29

### Added
- An update window when a new version is out: choose Feather, SideStore, AltStore or FlareStore, or download the .ipa. It opens once per version and stays in Account.
- Install buttons for each store on GitHub and on the install page.

## [2.2.1] - 2026-12-26

### Changed
- Your Gofile, 1fichier, Pixeldrain, Google Drive and OneDrive accounts have their own page: Account › Connected services. Transfers to other services now shows only the transfers.
- A service with a working API key says Connected.
- The What's new window shows every version you skipped, not only the last one.
- Transfers to other services: the help also says what to do when a transfer stays on Uploading 0%.

### Fixed
- T-Box checks a Gofile, 1fichier or Pixeldrain API key when you add it, and doesn't save it if the service rejects it.

## [2.2.0] - 2026-12-26

### Added
- Send a file to your Google Drive or OneDrive. You sign in with Safari, so T-Box never sees your password.
- Choose the Google Drive and OneDrive folders TorBox uploads to, in Account › Transfers to other services.
- Add your Gofile or 1fichier API key so the files you send stay in your account. It's optional.
- Open in Outplayer, alongside Infuse, VLC and VidHub.
- The video menu only shows the players you have installed, and you can turn off the ones you don't use in Account › Library and playback. The ones you don't have show there dimmed.
- A What's new window after each update, not only the big ones.

### Fixed
- Auto-download by tag tries again by itself (up to 3 times) when a download fails. Before, it gave up after the first try.

## [2.1.0] - 2026-12-26

### Added
- Stop seeding a finished torrent or resume a stopped one, from its menu or by holding it in the library.
- Multiple selection: a More button to invert the selection, and to find more peers, resume or stop seeding several torrents at once.
- Hide names: blurs the names in the library to show your screen or take a screenshot (filter menu, or Account › Library and playback).
- The library opens right away with the last list saved on the iPhone while TorBox answers. The copy stays on the device and is deleted when you sign out or switch accounts.

### Fixed
- A finished download says Preparing, not Ready, until its files are in TorBox. The Ready notification waits too.
- Downloads TorBox reports as missing show as expired, so you can add them again.
- A torrent that just finished no longer keeps a Stops seeding date when it isn't seeding.

### Removed
- Usenet (Pro): the Pause and Resume buttons. TorBox can only delete a Usenet download.

## [2.0.0] - 2026-12-25

### Added
- Built-in player for MKV, AVI, WebM and most formats iOS doesn't open: Play here, with audio and subtitle choice, Picture in Picture, AirPlay and resume. Needs iOS 17.4 (was 17.0); the installer grows from 6 to 18 MB.
- Chromecast: send a video or song to a Chromecast or a TV with Google Cast and control it from the iPhone (file menu › Send to Chromecast). MP4 and WebM play well; MKV depends on the device, and the controls say so in case there is no sound. Reopening the app brings back the controls of a video T-Box left playing.
- Several TorBox accounts: add them and switch between them in Account › Accounts.
- Back up your settings, favorites and video positions to a file and restore them later (Account › Settings backup). The file never has your API keys.
- The "Ready on TorBox" notification has two buttons: Download to iPhone and Open.
- Notifications before your TorBox plan expires: seven days before, the day before and on the day (Account › Alerts, on by default).
- Send a file or a whole download to Pixeldrain, with the API key of your Pixeldrain account (kept in the iPhone keychain).
- Pro plan, built from TorBox's documentation and waiting for testers with Pro: Usenet (Account › Usenet), RSS feeds with a filter tester (Account › RSS) and TorBox streaming with audio, subtitle and quality choice, which also fixes silent MKVs on Chromecast (file menu).
- Account usage: a chart of what TorBox downloaded each day of the last 30 days, your ratio and AirLock use.
- TorBox settings from the app (Account › TorBox settings): seeding, .zip downloads, file name in links, and TorBox's email, Discord and Telegram alerts.
- Torrents that seed with an end date show when they stop, with a "Seeding ends within 24 h" filter and an optional alert two hours before.
- Save the .torrent file of a torrent (download menu).
- TorBox queue: "Start all" button, which stops when there are no free slots left, and how many download slots are in use.

### Changed
- New app icon: a glass cube with a glowing download arrow.
- Auto-download by tag: choose the tag (it was always "iphone") and decide what happens with items that already have it.
- Credits and licenses of the components T-Box includes (Account › About).
- Account tab reorganized into four groups: your account, your TorBox, app settings and T-Box. Copy API key moved to Accounts, the referral code to Support T-Box and the update check to About.

### Fixed
- Safari extension: posts from Instagram, YouTube, TikTok, X, Reddit, Vimeo or SoundCloud embedded in another site no longer bring up the T-Box button. It still appears on those sites themselves.
- Safari extension: the list of links was unreadable on some sites.
- YouTube videos opened inside a mix or playlist are sent as the single video, instead of being rejected as a playlist.

## [1.0.1] - 2026-12-24

### Fixed
- Picking a .torrent file: on some iPhones tapping Open did nothing. T-Box now asks for a copy of the file, and says why when a file can't be read.
- Sharing a .torrent file from Files to T-Box: on some iPhones T-Box opened without the file. T-Box's Share sheet now takes .torrent files too.

## [1.0.0] - 2026-12-24

### Added
- Add sheet: tap a magnet to see its files, size and sources before adding it.
- Add sheet: web links say when TorBox already has them stored (ready instantly) or when they're already in your library.
- Copy or share the magnet of a torrent in your library (item › ⋯).
- Send a file or a whole download to Gofile or 1fichier from TorBox and get a link that lasts longer (item › ⋯, or the file menu); follow it in Account › Transfers to other services.
- Downloads TorBox has expired now say "Expired" instead of "Ready", with a filter to see them, and can be added again or deleted.
- Transfers: swipe to remove a finished, failed or stuck one, or remove all the failed ones at once.
- Quick actions on the app icon: Add, On iPhone and Assistant.
- Account usage: your subscription and your payments.

### Changed
- VoiceOver: labels for the buttons and status icons that were missing one.

## [0.11.0] - 2026-12-23

### Added
- Report a problem: tell TorBox's Safety team that a download doesn't work, is missing files, is slow, or has malware or illegal content (item › ⋯, or press and hold it in the library).

## [0.10.1] - 2026-12-11

### Added
- T-Box has a Discord server: after updating, a one-time notice with a button to join. The link is also in Account › Help and diagnostics and on the welcome and what's-new screens.

## [0.10.0] - 2026-12-11

### Added
- Add sheet: each magnet shows whether TorBox already has it stored (ready instantly), will have to download it first, or is already in your library.
- Account › Account usage: what your library adds up to today, TorBox's totals for your account and the days left on your plan.
- Lock T-Box with Face ID, Touch ID or the iPhone passcode (Account). Its content is hidden in the app switcher too.
- Downloads: on mobile data, T-Box can ask before downloading anything over a size you choose (off by default).
- Automatic cleanup (off by default): delete from TorBox what you've downloaded in full to the iPhone.
- On iPhone: create folders, rename, and move files and folders between them.
- iPad layout: the library on the left and the item you open on the right.
- Portuguese (Brazil), French, German and Italian, in the app and in the Safari extension.

### Changed
- The support card can come back once per major version (at most every three months), never again once you've opened one of its options. The what's-new screen has a small Ko-fi link.

### Fixed
- The permission prompts (Photos, Face ID) are no longer in Spanish for everyone: they follow the iPhone's language.

## [0.9.0] - 2026-12-08

### Added
- Assistant tab: chat with TorBox's AI assistant about your account (ask questions or have it add, organize, tag or delete downloads), with today's usage and past conversations. Can be hidden in Account › Settings.
- Account › Tags: every tag on your TorBox account with how many items and how much space it has; rename or delete a tag on all its items at once.
- Safari extension: recognizes AI models and datasets on Hugging Face, Ollama, Docker Hub, Kaggle, ModelScope and CivitAI, and .gguf/.safetensors files.
- maniac75.com (more projects by the author) on the loading screen, the welcome screen and About.

### Changed
- Auto-download of items tagged "iphone": with the app closed it first asks TorBox only for tagged items, so downloads start sooner.
- Sharing T-Box now sends the short link t-box.maniac75.com.

## [0.8.2] - 2026-12-08

### Fixed
- Safari extension: the button sometimes didn't show up until the page was reloaded (the list of supported sites came back empty). It now uses the saved list, retries, and asks again when you move to another video without reloading.
- Safari extension: if the list can't load, the panel says so instead of "This site isn't on TorBox's list".
- Safari extension: the list request to TorBox gives up after 10 s and falls back to the saved list.

## [0.8.1] - 2026-12-08

### Fixed
- Safari extension: on supported sites without their own rule (GitHub and many others) it marked every link, so profiles, repos and menus got the T-Box icon. Now it only marks links that look like a file (a known file extension or a file code). GitHub only counts release downloads, archives and raw files.
- Safari extension: it no longer offers to send a whole page that isn't a file. The floating button shows up when the page has a video, declares itself as a video, or its address is a file; or when the page has 2 or more files to send.

## [0.8.0] - 2026-12-06

### Added
- TorBox server and status (Account): test every server from the iPhone, with one connection and with several, and switch the account's server with one tap.
- Two recommendations: for streaming (Stremio, Infuse, VLC) and for downloading.
- Recommendations use the worst of your last tests in the same place; the last test is saved with the data it used, and you can check a single server.
- Travel hint: suggests testing again when TorBox places you somewhere else, and offers the home server when you're back.
- TorBox status on the same screen: only what the app uses and your server, and open incidents that affect you.
- The library says when a loading error matches a TorBox outage.
- Optional outage alerts when TorBox reports the API, torrents, web downloads or your server as down.

## [0.7.1] - 2026-12-05

### Changed
- Ko-fi link now points to ko-fi.com/maniac75.
- Exported diagnostics say whether Background App Refresh is on and when the background check last ran, and log what auto-download did with the app closed.

### Fixed
- The size of an item that is downloading no longer gets cut off in the library.

## [0.7.0] - 2026-12-03

### Added
- Filter the library by content type: video, music, images, books or other.
- Lock Screen widget: a circle, a rectangle or a line above the clock.
- Auto-download: tag something "iphone" on TorBox and it downloads to the iPhone when it's ready. Off by default, in Account › Downloads.
- TorBox notifications inside the app, in Account › Alerts.
- "TorBox status" action for Shortcuts and Siri: what is downloading and how many are ready.
- The app also tells you when a newer build of the same version is out.

### Changed
- Picking several files or items starts right away: each link is requested when its turn comes, so one slow link no longer holds up the rest.
- Files in "On iPhone" use the same type icons as the library.
- Shorter diagnostics log: network errors from one refresh share a line, and start-up lines are not repeated.

### Fixed
- The "New in" screen was titled with the installed version instead of the edition it describes.

## [0.6.1] - 2026-12-01

### Fixed
- Big downloads started from zero after closing the app. They now go in small pieces, so only the pieces in flight are lost.
- A big download that fails keeps what it had: retrying asks only for what is missing, with a fresh link if the old one expired.
- Signing out no longer erases your favorites.
- In "On iPhone", finished downloads had the check mark too far from the text.
- The app could close while deleting files in "On iPhone".

### Added
- Sort the library by smallest first.

## [0.6.0] - 2026-12-01

### Added
- Pick several files of a torrent and download them in one go.
- TorBox tags: see, edit and filter by them. Search also matches file names and tags.
- Preferred player goes first when you tap a video. The built-in player remembers where you left off.
- Home Screen widget and an "Add to TorBox" action for Shortcuts and Siri.
- Downloads to iPhone wait in line (3 at a time) and their history survives closing the app.
- On iPhone: press and hold a file for all its actions, browse folders in the app, and see the space used and free.

### Changed
- Retrying a download continues where it stopped, or asks TorBox for a fresh link if the old one expired.
- T-Box checks free space before downloading. Joining a multipart download no longer needs twice the space.
- New file menu with icons, Account split into sections, type icons in the library, one accent color everywhere.
- While something downloads in TorBox, the app asks only for those items instead of the whole list.

### Fixed
- Signing out no longer leaves the previous account's referral code, queue, favorites or ntfy topic behind.
- The Safari extension no longer offers sites TorBox has paused, and Add warns about them.
- Preview is limited to small files and can be cancelled.
- Turning on ntfy alerts warns before replacing a webhook you already had.

## [0.5.2] - 2026-11-30

### Changed
- Clearer help text in Add: magnets, links and .torrent files can go together.

### Removed
- Leftover code and texts from features replaced in earlier versions (old folder picker, old Torrents/Web tabs).

## [0.5.1] - 2026-11-28

### Changed
- The app checks for updates every hour, and again when you open Account, instead of every 12 hours.

### Added
- "Check for updates" button in Account.

### Docs
- Privacy policy and README updated: update check every hour, list of connections, and an FAQ on why use the app instead of the website (2026-11-29).

## [0.5.0] - 2026-11-28

### Added
- Safari extension: a T-Box button next to magnets, .torrent links and files from supported sites, and on supported file pages. Send one or pick several. Turn it on in Settings › Apps › Safari › Extensions.
- Links to .torrent files now work in Add and Share.
- After updating, a short "What's new" screen instead of the full welcome. The version now shows at the bottom.

## [0.4.1] - 2026-11-28

### Added
- Animated welcome the first time you open the app.
- Animated loading screen while your library loads.
- About screen in Account, with sharing and GitHub links.
- A one-time card asking to share T-Box or star it on GitHub.
- Update in Feather with one tap from the update notice in Account.
- Pause and resume downloads to iPhone.
- Download on Wi-Fi only (in Account).
- Clean titles in the library: "The Office S03E04" instead of the full release name. Can be turned off.

## [0.4.0] - 2026-11-23

### Added
- Up to 10x faster downloads to iPhone: big files download in several parts at once (can be turned off in Account).
- Live progress in the Dynamic Island and on the Lock Screen.
- Speed and time left for each download.
- Select several items to favorite, AirLock, download or delete them at once.
- Filter and sort your library.

### Changed
- Torrents and Web are now one Library tab.

### Fixed
- Failed web downloads show as errors instead of looking stuck.

## [0.3.3] - 2026-11-19

### Added
- Open in VidHub, alongside Infuse and VLC (thanks @goon-123).
- Update notice: Account shows when a new version is out.
- Retry button for failed downloads to iPhone.
- A note when your install can't download in the background.

## [0.3.2] - 2026-11-16

### Added
- Search by hash.

### Fixed
- Large libraries: all torrents and web downloads load, not only the first 1,000.
- Downloads to iPhone retry automatically when iOS can't create the file (some sideloaded setups).
- Search ignores accents ("pokemon" finds "Pokémon").
- New items sort correctly at the top.
- More detail in diagnostics for download errors.

## [0.3.1] - 2026-11-16

### Added
- Favorites: star a torrent or web download to keep it at the top.
- Privacy policy link in Account.

### Changed
- The search bar is always visible in Torrents and Web.

### Fixed
- The status label no longer splits into two lines.

## [0.3.0] - 2026-11-15

### Added
- AirLock: keep items from TorBox's 30-day cleanup (paid plans).
- Queue: see, start or delete queued downloads.
- Rename torrents and web downloads.
- Your referral code and link, ready to share.
- Copy your API key from Account.
- Feedback and Support sections in Account.

### Changed
- Share › T-Box opens the Add sheet directly.
- Downloads go to Files › On My iPhone › T-Box.
- Fewer false network-error messages.

## [0.2.3] - 2026-11-15

### Fixed
- Attempted fix for the folder picker (replaced in 0.3.0).

## [0.2.2] - 2026-11-15

### Added
- Delete stalled items and cancel all downloads from Activity.
- Clear the "Recently finished" list.

## [0.2.1] - 2026-11-15

### Added
- T-Box in the Share sheet of any app.
- Test notification button.
- Option to show 18+ supported sites.

## [0.2.0] - 2026-11-15

### Added
- One Add sheet for magnets, web links and .torrent files.
- Live status of each link, with Download and To Photos when ready.
- Activity bar with progress in TorBox and on the iPhone.
- Notifications when downloads finish or items are ready.
- Preview PDFs, images, documents and audio; unzip .zip files.
- Instant alerts with ntfy (experimental).

### Fixed
- Large .torrent files no longer fail.
- Scribd links now work.

## [0.1.1] - 2026-11-15

### Fixed
- Random "Operation cancelled" errors in the lists.

## [0.1.0] - 2026-11-15

### Added
- First version: sign in, torrent and web lists, add magnets and .torrent files, play videos or open in Infuse/VLC, background downloads to Files and Photos. English and Spanish.

[0.3.3]: https://github.com/maniac75/t-box-for-torbox/releases/tag/v0.3.3
[0.3.2]: https://github.com/maniac75/t-box-for-torbox/releases/tag/v0.3.2
[0.3.1]: https://github.com/maniac75/t-box-for-torbox/releases/tag/v0.3.1
[0.3.0]: https://github.com/maniac75/t-box-for-torbox/releases/tag/v0.3.0
[0.2.3]: https://github.com/maniac75/t-box-for-torbox/releases/tag/v0.2.3
[0.2.2]: https://github.com/maniac75/t-box-for-torbox/releases/tag/v0.2.2
[0.2.1]: https://github.com/maniac75/t-box-for-torbox/releases/tag/v0.2.1
[0.2.0]: https://github.com/maniac75/t-box-for-torbox/releases/tag/v0.2.0
[0.1.1]: https://github.com/maniac75/t-box-for-torbox/releases/tag/v0.1.1
[0.1.0]: https://github.com/maniac75/t-box-for-torbox/releases/tag/v0.1.0
