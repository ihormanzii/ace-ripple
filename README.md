# Ace Ripple

![Ace Ripple showing stream statistics alongside a football match in VLC](docs/ace-ripple-live.png)
*Illustrative mockup with sample stream statistics. [View the actual menu](docs/ace-ripple.png).*

A menu bar app for Apple Silicon Macs running macOS 15 or later. Open `acestream://` links in your preferred Mac player. It must support HTTP MPEG-TS streams.

**Under the hood** — [Outpace 1.5.1](https://github.com/outpace-stream/outpace-engine/tree/78caa9eebd847ffad4abe3d7522972e26dc91a3a) is the bundled native Rust engine for public, unencrypted Ace Stream broadcasts. A Swift relay reconnects interrupted streams. No separate engine installation is needed.

1. [Download the DMG](https://github.com/ihormanzii/ace-ripple/releases/latest) and drag **Ace Ripple** to Applications.
2. In **Settings → Media player → Choose…**, select any installed player that supports network streams. Ace Ripple remembers your choice. It can detect [VLC](https://www.videolan.org/vlc/) or [IINA](https://iina.io/) automatically.
3. Copy a link or content ID and click **Play from Clipboard**. For direct links, select **Make Default for acestream://** in Settings.

The app is ad hoc signed and not notarized. See [Apple’s guide](https://support.apple.com/en-us/102445) if macOS blocks it. P2P exposes your IP to peers. Use a trusted network because ports 6878 and 6888 are unauthenticated. For TV playback, open `http://MAC-IP:6888/live` while streaming.

## Ace Ripple vs. Ace Link

Ace Ripple bundles native Outpace 1.5.1. The Ace Link 3.5.0 fork ran Ace Stream 3.2.17 in Docker.

| Engine benchmark | Ace Link 3.5.0 | Ace Ripple | Reduction |
|---|---:|---:|---:|
| Time to first API response | 617.4 ms | 28.0 ms | 95% |
| Idle memory | 100.75 MiB | 7.64 MiB | ~92% |
| CPU time for 200 API requests | 160.3 ms | 48.6 ms | 70% |

[Medians from six paired runs](docs/engine-benchmarks.csv) on an Apple M5 Pro. Docker was running with the image cached. Startup includes container creation. Memory compares the native process footprint with the container working set, including its proxy. Measurements exclude the Mac apps, player and Docker VM overhead. Playback and time to first frame were outside this test.

## Development

**Build** — With Xcode, Git, Python 3 and rustup installed, run `make test && make dmg`. The DMG and checksum are in `dist/`.

**License** — Ace Ripple uses [MIT](LICENSE). Outpace is a separate AGPL-3.0-or-later executable. Its license and source archive ship in `Contents/Resources/Outpace/`.
