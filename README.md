# Ace Ripple

A menu bar app for Apple Silicon Macs running macOS 15 or later. Open `acestream://` links in your preferred Mac player. It must support HTTP MPEG-TS streams.

<img src="docs/ace-ripple.png" width="330" alt="Ace Ripple menu with VLC selected and the Play from Clipboard button">

**Under the hood** — [Outpace 1.5.1](https://github.com/outpace-stream/outpace-engine/tree/78caa9eebd847ffad4abe3d7522972e26dc91a3a) is the bundled native Rust engine for public, unencrypted Ace Stream broadcasts. A Swift relay reconnects interrupted streams. No separate engine installation is needed.

1. [Download the DMG](https://github.com/ihormanzii/ace-ripple/releases/latest) and drag **Ace Ripple** to Applications.
2. In **Settings → Media player → Choose…**, select any installed player that supports network streams. Ace Ripple remembers your choice. It can detect [VLC](https://www.videolan.org/vlc/) or [IINA](https://iina.io/) automatically.
3. Copy a link or content ID and click **Play from Clipboard**. For direct links, select **Make Default for acestream://** in Settings.

The app is ad hoc signed and not notarized. See [Apple’s guide](https://support.apple.com/en-us/102445) if macOS blocks it. P2P exposes your IP to peers. Use a trusted network because ports 6878 and 6888 are unauthenticated. For TV playback, open `http://MAC-IP:6888/live` while streaming.

**Build** — With Xcode, Git, Python 3 and rustup installed, run `make test && make dmg`. The DMG and checksum are in `dist/`.

**License** — Ace Ripple uses [MIT](LICENSE). Outpace is a separate AGPL-3.0-or-later executable. Its license and source archive ship in `Contents/Resources/Outpace/`.
