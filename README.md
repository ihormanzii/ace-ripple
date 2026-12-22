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

Ace Ripple bundles native Outpace 1.5.1. The [original Ace Link 2.1.0](https://github.com/blaise-io/acelink/tree/697f88ccef910e763be56471cf748688529cc005) runs Ace Stream 3.2.3 in an x86-64 Docker container.

| Engine benchmark | Ace Link 2.1.0 | Ace Ripple 1.1.1 | Reduction |
|---|---:|---:|---:|
| Time to first API response | 2628.6 ms | 17.0 ms | 99.4% |
| Idle memory | 116.48 MiB | 7.68 MiB | 93.4% |
| Idle CPU | 2.4087% | 0.0014% | — |
| CPU during 200 API requests | 7.52% | 1.32% | 82.5% |

[Medians from four paired runs](docs/engine-benchmarks.csv) on an Apple M5 Pro. Startup includes container creation with Docker running and the image cached. CPU is a percentage of one core over five idle seconds or 200 local version requests in three seconds. Near-zero idle readings are sensitive to background activity.

Memory compares macOS process footprint with Docker container working set. The figures exclude the menu bar apps, video player and Docker VM overhead. No streams were opened, so these results cover engine readiness and API load only.

## Development

**Build** — With Xcode, Git, Python 3 and rustup installed, run `make test && make dmg`. The DMG and checksum are in `dist/`.

**License** — Ace Ripple uses [MIT](LICENSE). Outpace is a separate AGPL-3.0-or-later executable. Its license and source archive ship in `Contents/Resources/Outpace/`.
