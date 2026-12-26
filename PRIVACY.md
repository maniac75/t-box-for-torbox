# T-Box Privacy Policy

*Last updated: 2026-12-26 · [Versión en español](PRIVACY.es.md)*

T-Box is an unofficial, open-source TorBox client for iPhone. It has **no servers, no accounts of its own, no analytics, no ads and no tracking**. This policy explains exactly what data the app handles, where it goes and who can see it.

## Data T-Box handles

| Data | Why | Where it is stored | Who receives it |
|---|---|---|---|
| **Your TorBox API key** | To talk to the TorBox API on your behalf | Only on your iPhone, in the iOS **Keychain** (also in a keychain group shared with T-Box's own Share extension and its Home Screen and Lock Screen widgets) | Only **TorBox** (`api.torbox.app`), in the `Authorization` header or as the `token` parameter TorBox requires to create download links |
| Your TorBox email, plan, expiry date, account totals (how much TorBox downloaded and uploaded for you, how many items you added), and your subscription and payments as TorBox lists them (plan, payment service, date and amount; no card data) | Shown in the Account tab | Memory only, while the app runs | Read from TorBox; not sent anywhere else |
| Your TorBox items (names, sizes, progress) and your referral code | To show your library and your referral link | Memory only | Read from TorBox; not sent anywhere else |
| Files you download | Because you asked to download them | Your iPhone: Files › On My iPhone › T-Box, or Photos if you choose | Nobody, unless you share them |
| App settings (notifications on/off, outage alerts on/off, unzip after download, your ntfy topic if enabled), the IDs of items still in progress, a count of completed downloads, and the results of your last 5 server tests (speeds, latency, data used, your account's server) | To remember your preferences, notify you when an item is ready, and show the support card once | On your iPhone (app settings) | Nobody |
| Pages you visit in Safari, **only if you turn on the T-Box Safari extension** | To find magnets, .torrent links and files from TorBox-supported sites on the page | Read on your iPhone while the page is open; the extension only stores which sites you hid the button on and the list of supported sites | Nobody. Links reach T-Box only when **you** tap the T-Box button. The extension downloads TorBox's public list of supported sites from `api.torbox.app` once a day, with no API key or personal data |
| Diagnostics log (network errors, request paths, app version, iOS version, device model, whether Background App Refresh is on and when the background check last ran, a summary of the last server test and of TorBox's status) | To help fix bugs | On your iPhone. **Your API key is redacted** | Nobody, unless **you** export it and send it (e.g. in a GitHub issue) |

T-Box **does not** collect or store passwords, payment data, contacts, location, or any data from other apps.

## Third parties

- **TorBox** receives every API request, as with any TorBox client. See [TorBox's privacy policy](https://torbox.app/privacy). When you paste a magnet in the Add sheet, T-Box asks TorBox whether it already has that torrent stored, so TorBox sees its identifier (hash) even if you end up not adding it. The same happens when you paste a web link (T-Box sends a fingerprint of the link, not the link) and when you tap a magnet to see its files.
- **App lock** (optional, off by default): Face ID, Touch ID or the passcode are checked by iOS. T-Box only learns whether it worked; it never sees or stores your face, fingerprint or passcode.
- **Automatic cleanup** (optional, off by default): when you turn it on, T-Box asks TorBox to delete the items you've downloaded in full to the iPhone.
- **Sending a file to Gofile, 1fichier or Pixeldrain** (only when you confirm it): T-Box asks TorBox to upload that file to the service you chose. TorBox does the upload; T-Box sends no files to those services. Anyone who has the resulting link can download the file.
- **Gofile, 1fichier and Pixeldrain API keys** (only if you add them): kept on your iPhone in the iOS Keychain. T-Box sends each key to its own service (`api.gofile.io`, `api.1fichier.com` or `pixeldrain.com`) to check that it works, and to TorBox (`api.torbox.app`) with each transfer to that service, so TorBox can upload to your account. Remove them in Account › Connected services.
- **Google Drive and OneDrive** (only if you connect them): you sign in with Google or Microsoft in Apple's Safari view, which T-Box can't read. When you tap Share on TorBox's last page, T-Box receives the temporary permission (about an hour), keeps it in the iOS Keychain and sends it only to TorBox (`api.torbox.app`) with each transfer. **Disconnect** (Account › Connected services) or removing your last TorBox account deletes it and clears that Safari view's sessions.
- **Settings backup** (only when you create one): a file with your settings, favorites and video positions. It has no API keys. T-Box sends it nowhere; you choose where to save it.
- **Reporting a download** (only when you confirm it): T-Box sends TorBox the download's ID, the reason you chose and your comment, if you wrote one.
- **TorBox assistant** (Assistant tab, only when you use it): your messages go to `api.torbox.app`, and TorBox answers them with an AI model. According to TorBox, the AI provider keeps no data and doesn't train on it, and your name is replaced before the AI sees it. TorBox keeps each conversation for 30 days after its last message; you can delete them in the app. T-Box only stores, on your iPhone, the id of the open conversation (removed when you sign out). The assistant can make changes to your TorBox account when you ask it to.
- **ntfy.sh** (optional, off by default): if you turn on *Instant alerts with ntfy*, T-Box configures your TorBox account's webhook to a random ntfy topic. TorBox then sends notifications (including item names) to `ntfy.sh`. You can turn it off at any time in Account.
- **TorBox test servers (`tb-cdn.io`)**: only when you tap *Test servers* (Account › TorBox server and status), T-Box downloads TorBox's public test files from each server to measure speed, then throws them away. No API key or personal data is sent; each server sees your IP address. When you open Account, T-Box may also ask `api.torbox.app` (without your key) which server is closest, to suggest testing again if you're traveling. The result of the last test (speeds, which server was closest and which one you used) stays on your iPhone.
- **TorBox status page (`status.torbox.app`)**: when you open Account or the TorBox server and status screen, when the library fails to load, and in the background only if you turn on *Alert me if TorBox goes down*, T-Box reads TorBox's public status page. It's a request with no API key or personal data; the page is hosted by Better Stack, which sees your IP address like any website does. The *Subscribe* link opens that page in your browser; T-Box doesn't sign you up or send your email.
- **Infuse, VLC and other apps**: only if you choose *Open in…*, *Copy link* or *Share link*, T-Box hands that app a **temporary TorBox download link**. These links don't contain your API key.
- **Chromecast** (only when you choose *Send to Chromecast*): T-Box looks for Cast devices on your local network and gives the one you pick a **temporary TorBox download link** and the playback controls, over your local network. The device downloads the video from TorBox itself. Nothing goes to Google from T-Box, and the link doesn't contain your API key.
- **GitHub (update check)**: every hour, and when you open Account, T-Box asks GitHub's public API which is the latest T-Box version, to show an update notice. It's an anonymous request with no account, API key or personal data; GitHub sees your IP address like any website does.
- **GitHub, Ko-fi**: the Feedback and Support links just open those websites in your browser. T-Box sends them nothing; the app and iOS version are only pre-filled in the bug-report form you see before submitting.

T-Box does not sell, rent or share your data with anyone else.

## Your control

- **Sign out** (Account) deletes that account's API key from the Keychain. If you saved more than one TorBox account (Account › Accounts), each key stays in the Keychain until you remove that account; the Pixeldrain key and the Google Drive and OneDrive permissions are deleted when the last account is removed.
- Deleting the app removes all its local data, including downloaded files in its folder.
- *Copy API key* puts the key on the clipboard for 2 minutes only, and only when you confirm.
- T-Box reads the clipboard only when you tap *Paste* in the Add sheet. Nothing is sent until you confirm there.

## Changes and contact

This policy may change as T-Box evolves; changes are listed in the [CHANGELOG](CHANGELOG.md). Questions: [open an issue](https://github.com/maniac75/t-box-for-torbox/issues) or a [discussion](https://github.com/maniac75/t-box-for-torbox/discussions). The source code is public, so you can verify everything described here.
