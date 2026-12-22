<h1 align="center">Ace Ripple</h1>

<p align="center">
  Open Ace Stream links in your favorite player from the Mac menu bar.<br>
  <strong>Apple Silicon · macOS 15+ · No Docker</strong>
</p>

<p align="center">
  <a href="https://github.com/ihormanzii/ace-ripple/releases/latest"><strong>Download DMG</strong></a> ·
  <a href="docs/ace-ripple.png">Menu screenshot</a> ·
  <a href="#ace-ripple-vs-ace-link">Benchmarks</a>
</p>

![Ace Ripple and VLC on macOS — mockup with sample stream statistics](docs/ace-ripple-live.png)

## Quick start

1. Open the DMG and drag **Ace Ripple** to **Applications**.
2. Launch Ace Ripple and choose VLC, IINA or another HTTP MPEG-TS player.
3. Copy an `acestream://` link or content ID and click **Play from Clipboard**.

To open links directly, select **Settings → Make Default for acestream://**.

The built-in [Outpace](https://github.com/outpace-stream/outpace-engine/tree/78caa9eebd847ffad4abe3d7522972e26dc91a3a) engine plays public, unencrypted streams. A Swift relay reconnects after interruptions.

> [!IMPORTANT]
> Use a trusted network. Peers can see your IP. Anyone who can reach port 6888 can watch or change the stream without authentication. Starting with 1.1.3, the engine API on port 6878 is local to your Mac.

<details>
<summary>macOS blocked the app?</summary>

Ace Ripple is ad hoc signed and hasn't been notarized. See [Apple’s guide](https://support.apple.com/en-us/102445).

</details>

<details>
<summary>Watch on a TV</summary>

Start playback on your Mac. On the same network, open `http://MAC-IP:6888/live` in your TV’s player, replacing `MAC-IP` with your Mac’s local IP address. To switch channels directly from the TV, open `http://MAC-IP:6888/live?id=CONTENT_ID` with a 40-character hex ID.

</details>

## Ace Ripple vs. Ace Link

| Engine benchmark | [Ace Link 2.1.0](https://github.com/blaise-io/acelink/tree/697f88ccef910e763be56471cf748688529cc005) | Ace Ripple 1.1.1 |
|---|---:|---:|
| First API response | 2,629 ms | **17 ms** |
| Idle memory | 116.5 MiB | **7.7 MiB** |
| Idle CPU | 2.41% | **&lt;0.01%** |
| CPU under API load | 7.52% | **1.32%** |

Apple M5 Pro · Median of four paired runs · No live playback

<details>
<summary>How we measured</summary>

We compared Ace Stream 3.2.3 in x86-64 Docker with native Outpace 1.5.1. Startup includes container creation with Docker running and the image cached.

CPU is a percentage of one core over five idle seconds or 200 local version requests in three seconds. Memory compares container working set with macOS process footprint. Figures exclude the menu bar apps, video player and Docker VM overhead.

[Raw results (CSV)](docs/engine-benchmarks.csv)

</details>

<details>
<summary>Build from source</summary>

Install Xcode, Git, Python 3 and rustup. Run `make test && make dmg` to create the DMG and checksum in `dist/`.

</details>

---

Ace Ripple · [MIT](LICENSE) · Outpace · AGPL-3.0-or-later (separate executable, license and source in `Contents/Resources/Outpace/`)
