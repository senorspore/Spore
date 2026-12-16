# Spore (SPORE)

**Find Spores on the radio.**  
Spore is an open-source, feeless, 100% offline block-lattice cryptocurrency engineered to run exclusively over **LoRa Meshtastic** radios—no internet, no cell towers, and no central servers.

All you need is an **Android phone** and a **Meshtastic LoRa device** (Heltec V3, RAK WisBlock, LilyGO T-Beam).

- **Live Website & 1:1 App Demo:** https://senorspore.github.io/Spore/
- **Max Supply:** `100,000,000 SPORE` (fixed, zero premine, 100% fair public-land Hunt distribution)
- **Fees:** `0.000000 SPORE`
- **Offline Guarantee:** `0 INTERNET` permissions (CI-audited on every commit)

---

## Core Architecture

### 1. One Unified Offline App (`apps/spore_wallet`)
Forked from an audited open-source Flutter wallet design (Natrium) and stripped of every internet dependency, **Spore** ships as a single Android APK with two bottom tabs:
- **Wallet Tab (`Wallet · <balance>`):**
  - Off-grid LoRa balance with 1-tap `Hide` privacy mode
  - **Send over LoRa** (`0x11 STATE_BLOCK`, `218 B / 233 B`, `0 fee`)
  - **Request over LoRa** (`0x19 PAYMENT_REQUEST`, `160 B / 233 B`, Ed25519 signed)
  - 4 sub-tabs: **Activity** (tap any row for `Copy Hash`, 1-tap `Rebroadcast`, `+ Contact`), **Contacts** (offline Address Book), **Chat** (LoRa mesh chat), and **Radar** (nearby mesh radios)
  - **Profile & Settings (`⚙`):** Multi-account switcher, 4 offline themes (including Carbon OLED), QR Card, Paper Wallet Sweep (24-word BIP39 or 64-hex seed with live `spore_1…` address preview), biometric-gated seed/private key reveal, and LoRa Guard (`MTU 517 · ChUtil < 25% · CLIENT_MUTE`)
- **Built-In Hunt Tab (`kEnableHuntTab = true`):**
  - Minimalist offline **OpenStreetMap** vector map loaded directly from disk (`pmtiles://file:///…/map.pmtiles`, zero local HTTP server)
  - Displays nearby **Meshtastic LoRa mesh devices** (`NodeInfo` + `Position` beacons) alongside public-land geo-catches
  - Catches credit straight into your **Wallet** balance with offline mock-GPS + velocity anti-spoofing
  - **Cleanly Strippable:** Once 100% of the 100M supply is claimed, flip `kEnableHuntTab = false` and delete the Hunt module—leaving a pure, lightweight radio wallet forever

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
- **Hardened BLE Transport:** Negotiates `MTU 517` (rejects Android's silent 23-byte fallback), uses acknowledged `WRITE` (`CHR_PROPS_WRITE`), and enforces single-shot two-stage `want_config_id` (`69420 → 69421`) handshakes.
- **Balance-Bucketed LRU Scheduler:** Prevents dust spam from stalling normal users on low-RAM LoRa nodes.

---

## Repository Structure

```text
Spore/
├── apps/
│   ├── spore_wallet/              # Unified Flutter Spore app (Wallet + Hunt shell, BLE, Settings, 0 INTERNET)
│   └── spore_hunt/                # Cleanly strippable Hunt map, offline PMTiles style & .sporepack importer
├── packages/
│   └── spore_protocol/            # Dart block-lattice, balance-LRU scheduler, wire codec & golden tests
├── native/
│   └── spore_pow/                 # On-device Rust FFI proof-of-work library
├── tools/
│   └── geo_pipeline/              # OpenStreetMap public-land filter & 1-command .sporepack builder
├── docs/
│   └── index.html                 # GitHub Pages website & 1:1 interactive Spore app demo
└── .github/workflows/
    └── protocol_ci.yml            # Rust, Dart, and 0-INTERNET AndroidManifest CI audit
```

---

## Building a Regional `.sporepack` (Offline OpenStreetMap + Public-Land Drops)

```bash
python3 tools/geo_pipeline/build_region_sporepack.py \
  --region us-midwest \
  --version 1 \
  --osm-json region_osm_features.geojson \
  --pmtiles region.pmtiles \
  --out us-midwest-v1.sporepack
```

- Maps drops across accessible public OpenStreetMap features (`leisure=park`, `amenity=cafe`, `historic=monument`, plazas, trails) weighted by population density.
- Strictly rejects private property, residential lots, water bodies, and motorways.
- Map data © [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors (ODbL).

---

## License

MIT — 100% open source, self-custodial, and community-run.
