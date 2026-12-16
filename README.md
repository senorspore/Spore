# Spore (SPORE)

**Find Spores on the radio.**  
Spore is an open-source, feeless, 100% offline block-lattice cryptocurrency engineered to run exclusively over **LoRa Meshtastic** radios—no internet, no cell towers, and no central servers.

All you need is an **Android phone** and a **Meshtastic LoRa device** (Heltec V3, RAK WisBlock, LilyGO T-Beam).

- **Live Website & 1:1 App Demo:** https://senorspore.github.io/Spore/
- **Max Supply:** `100,000,000 SPORE` (fixed, zero premine, 100% fair public-land Hunt distribution)
- **Fees:** `0.000000 SPORE`
- **Offline Guarantee:** `0 INTERNET` permissions, `0` Firebase/WebSocket/HTTP dependencies (CI-audited on every commit)

---

## Core Architecture

### 1. One Unified Offline App (`apps/spore_wallet`)
Built on audited open-source Flutter wallet security patterns (**Natrium**, MIT) and a clean-room MIT port of **Meshtastic's MapLibre Native** map—stripped of every internet dependency—**Spore** ships as a single Android APK with two unified tabs:

- **Wallet Tab (`Wallet · <balance>`):**
  - **Audit-Hardened Offline Vault (`lib/natrium`):** Salted SHA-256 6-digit PIN with Red4Sec-style 5-strike exponential lockout, biometric unlock, 2-minute sensitive clipboard auto-wipe, `spore:` URI parser, exact `BigInt` microspore math, and multi-account switcher.
  - **2-Step LoRa Send & Live `ROUTING_APP` ACKs:** Natrium-style 2-step Send Confirmation with 3-segment color-highlighted addresses, unicast Meshtastic `packetId`, and live `FromRadio` delivery status (`Pending LoRa… → LoRa ACKed ✓`).
  - **Request over LoRa:** Signed `160 B` `0x19 PAYMENT_REQUEST` packets over `PortNum 256`.
  - **4 Sub-Tabs:** **Activity**, **Contacts** (Address Book with **Locate on Map**), **Chat** (LoRa mesh chat), and **Nodes** (live shared Meshtastic `NodeDB`).
  - **Profile & Settings (`⚙`):** Multi-account switching, 4 offline themes (including Carbon OLED), QR Card, Paper Wallet Sweep, biometric-gated seed/key reveal, and LoRa Guard (`MTU 517 · ChUtil < 25% · CLIENT_MUTE`).
- **Built-In Hunt → Permanent Meshtastic Map Tab (`lib/map` + `lib/hunt`):**
  - Offline **OpenStreetMap** vector tiles loaded directly from disk (`pmtiles://file:///…/map.pmtiles`, zero local HTTP server).
  - Clean-room **Meshtastic MapLibre** overlays: `precision_bits` privacy uncertainty rings, role-colored `shortName` pills (`ROUTER` vs `CLIENT`), multi-hop `TRACEROUTE_APP (70)` polylines with per-hop SNR, and tappable **Meshtastic Node Detail Sheet** with 1-tap handoff to Wallet Send/Request.
  - **Automatic 100%-Mint Sunset (`SunsetGuard`):** Once 100,000,000 SPORE are minted, geo-drops and catch cards automatically disappear and the tab seamlessly becomes your permanent offline **Map** tab keeping the OSM + nearby Meshtastic radio view forever.

---

## SPORE-MESH v1 Wire Protocol (`≤ 233 B` Safe LoRa MTU)

Every protocol packet fits inside a single Meshtastic `PRIVATE_APP` (`PortNum 256`) LoRa frame with byte-for-byte Python ↔ Rust ↔ Dart golden vector verification:

| Type | Name | Size | Purpose |
| :--- | :--- | ---: | :--- |
| `0x11` | `STATE_BLOCK` | `218 B` | Signed Send / Receive / Open / Change block-lattice update |
| `0x12` | `STATE_PROOF_BATCH` | `222 B` | Up to 15 compact 14-byte account state proofs |
| `0x13` | `BEACON_PING` | `134 B` | Periodic public-land beacon heartbeat |
| `0x14` | `BEACON_CLAIM` | `136–216 B` | Geo-catch claim with up to 5 chained X25519 relay hop stamps |
| `0x15` | `BEACON_VOUCHER` | `188 B` | Signed beacon mint voucher |
| `0x16` | `MERGE_SYNC` | `228 B` | Partition-merge frontier synchronization |
| `0x17` | `SUBSEED_UNLOCK` | `176 B` | Hardware/peer escrow unlock |
| `0x18` | `EQUIVOCATION_PROOF` | `232 B` | Stateless double-spend fraud proof |
| `0x19` | `PAYMENT_REQUEST` | `160 B` | Signed offline LoRa payment request |

### Radio & Anti-Spam Protections
- **Meshtastic Congestion & Duty-Cycle Guard:** Pauses non-essential `SyncGossip` and `BeaconPing` whenever `ChUtil >= 25%`, enforces EU 868 MHz 10% hourly duty cycle (`360,000 ms/hr`, `hop_limit = 1` vs. `3` on US 915 MHz), and defaults handhelds to `CLIENT_MUTE`.
- **Hardened BLE Transport:** Negotiates `MTU 517`, uses acknowledged `WRITE` (`CHR_PROPS_WRITE`), enforces single-shot two-stage `want_config_id` (`69420 → 69421`) handshakes, and includes a hardware-free `VirtualMeshtasticBleLink` emulator for developing without a physical LoRa radio.
- **Balance-Bucketed LRU Scheduler:** Prevents dust spam from stalling normal users on low-RAM LoRa nodes.

---

## Repository Structure

| Directory | Role | Lifecycle |
| :--- | :--- | :--- |
| `packages/spore_protocol` | Dart wire codecs (`≤ 233 B`), Balance-LRU queue, `SunsetGuard` | Permanent |
| `native/spore_pow` | Rust Blake2b-64 anti-spam proof-of-work library | Permanent |
| `apps/spore_wallet/lib/natrium` | Offline `SporeVault` (PIN lockout), 3-part URI checksum, 2-step Send Confirm, Account Switcher | Permanent |
| `apps/spore_wallet/lib/map` | Meshtastic MapLibre models, `precision_bits` rings, traceroute overlay, Node Detail sheet | Permanent |
| `apps/spore_wallet/lib/mesh` | Meshtastic BLE session, `FromRadio` `ROUTING_APP` ACK/NAK, `TRACEROUTE_APP`, virtual LoRa emulator | Permanent |
| `tools/geo_pipeline` | Offline `.sporepack` bundler (PMTiles + H3 Res-9 OSM public-land filter) | Auto-Sunset |
| `docs/index.html` | GitHub Pages 1:1 interactive Spore website & app demo | Permanent |
| `.github/workflows/` | Offline manifest CI (`0 INTERNET` audit), Rust/Dart tests, signed APK release | Permanent |

## License

MIT — open source, feeless, and 100% off-grid.
