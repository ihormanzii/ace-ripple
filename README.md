<h1 align="center">Ace Ripple</h1>

<p align="center">
  Open Ace Stream links in your favorite player from the Mac menu bar.<br>
  <strong>Apple Silicon · macOS 15+ · No Docker</strong>
</p>

<p align="center">
  <a href="https://github.com/ihormanzii/ace-ripple/releases/latest"><strong>Download DMG</strong></a> ·
  <a href="#watch-on-tv">Watch on TV</a> ·
  <a href="docs/ace-ripple.png">Menu screenshot</a> ·
  <a href="#ace-ripple-vs-ace-link">Benchmarks</a>
</p>

![Ace Ripple and VLC on macOS — mockup with sample stream statistics](docs/ace-ripple-live.png)

## Quick start

1. Open the DMG and drag **Ace Ripple** to **Applications**.
2. Launch Ace Ripple and choose VLC, IINA or another HTTP MPEG-TS player.
3. Copy an `acestream://` link or content ID and click **Play from Clipboard**.

To open links directly, select **Settings → Make Default for acestream://**.

The built-in [Outpace](https://github.com/outpace-stream/outpace-engine) engine plays public, unencrypted streams. A Swift relay reconnects after interruptions.

> [!IMPORTANT]
> Use a trusted network. Peers can see your IP. Anyone who can reach port 6888 can watch or change the stream without authentication. Starting with 1.1.3, the engine API on port 6878 is local to your Mac.

<details>
<summary>macOS blocked the app?</summary>

Ace Ripple is ad hoc signed and hasn't been notarized. See [Apple’s guide](https://support.apple.com/en-us/102445).

</details>

## Watch on TV

Start playback on your Mac and keep it awake. If **Watch on TV** lists several IP addresses, use the Wi-Fi or Ethernet label to pick the IP on the same network as your TV. Open a link in VLC or another network player on the TV.

| TV link | What it opens |
|---|---|
| `http://MAC-IP:6888/live` | The last successfully selected stream. Reopen the link to pick up a change. |
| `http://MAC-IP:6888/live?id=CONTENT_ID` | A specific channel. Replace `CONTENT_ID` with 40 hexadecimal characters. |

Replace `MAC-IP` with your Mac’s local IPv4 address. You can close the Mac player once the TV connects. **Stop** ends playback for everyone.

<details>
<summary>Local endpoints for developers</summary>

The relay accepts `GET` and `HEAD` on both links above. Only a successful `GET /live?id=…` selects a channel.

Outpace listens on `http://127.0.0.1:6878` on the Mac. Ace Ripple uses these endpoints while the engine runs.

| GET path | Result |
|---|---|
| `/server/api?method=get_version` | Engine version |
| `/streams/ace/CONTENT_ID` | Media stream |
| `/streams/ace/CONTENT_ID/status` | Stream statistics |

</details>

<details>
<summary>When does Outpace stop?</summary>

**Stop** and **Quit Ace Ripple** shut down Outpace. By default, Ace Ripple also stops it 90 seconds after the last viewer disconnects, including viewers on TV. You can change this delay in Settings.

If Ace Ripple crashes or you force quit it, Outpace may keep running. Run `pgrep -x outpace` in Terminal to check. No output means no Outpace process is running.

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

Install Xcode, Git, Python 3 and rustup. Run `make test && make dmg` to create the DMG and checksum in `dist/`. To update Outpace, set `version` in [build-engine.sh](Scripts/build-engine.sh) to the release number without the leading `v`.

</details>

---

Ace Ripple · [MIT](LICENSE) · Outpace · AGPL-3.0-or-later (separate executable, license and source in `Contents/Resources/Outpace/`)
