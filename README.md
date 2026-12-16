# Spore — Find Spores on the Radio

**Spore** is an open-source, feeless, block-lattice cryptocurrency engineered to run **100% off-grid over LoRa mesh radios** (`PRIVATE_APP`, PortNum 256, ≤ 233-byte payloads) — zero internet, zero cell towers, zero transaction fees.

🌐 **Website:** https://senorspore.github.io/Spore/  
📦 **Android APKs:** [Latest GitHub Release](https://github.com/senorspore/Spore/releases/latest)

---

## The Two-App Pipeline

1. **Spore Hunt (`apps/spore_hunt`)** — Standalone geo-location game using offline `.sporepack` maps (`PMTiles` + H3 Res-9 public-land grid). Walk public parks, plazas, greenways, and trails to catch frequent, small-amount geo-drops.
2. **Spore (`apps/spore_wallet`)** — Required off-grid mobile wallet with **CI-enforced zero `INTERNET` permission**, BLE LoRa radio bridge, NFC HCE tap-to-pay, POS Cashier Register mode, SQLite local ledger, and background PoW precaching.
3. **Claim Flow** — Spore Hunt is a separate download and never holds your keys; connect it to the **Spore** app to claim every reward off-grid.

---

## Repository Layout

| Directory | Description | Lifecycle |
| :--- | :--- | :--- |
| `packages/spore_protocol/` | Wire codecs (≤ 233 B StateBlock, FrontierSync, GeoClaim), Balance-LRU priority queue, `SunsetGuard` | Permanent |
| `native/spore_pow/` | Rust Blake2b-64 proof-of-work library (`cdylib`/`rlib`) compiled for Android `arm64-v8a` | Permanent |
| `apps/spore_wallet/` | **Spore** Flutter mobile wallet + Kotlin `LoraForegroundService`, `SporeHceService`, `SporeIntentHandler` | Permanent |
| `docs/` | Phone-first website ("Find Spores on the radio.") served via GitHub Pages | Permanent |
| `tools/geo_pipeline/` | Era 1 offline `.sporepack` packager (`build_sporepack.py`) for `PMTiles` + H3 R-Tree SQLite | **Strippable** after sunset |
| `apps/spore_hunt/` | Standalone **Spore Hunt** geo-catcher Flutter app (`SporePackImporter`) | **Strippable** after sunset |

---

## CI & Automated Offline APK Releases

- **Protocol & Offline Integrity CI (`.github/workflows/protocol_ci.yml`)** runs on every push/PR to `main`:
  - Compiles `native/spore_pow` and runs `dart test` + `dart analyze` in `packages/spore_protocol`.
  - Runs `cargo test` in `native/spore_pow`.
  - **Offline Manifest Audit:** Fails CI if any `apps/*/android/app/src/main/AndroidManifest.xml` declares `android.permission.INTERNET`.
- **Signed APK Releases (`.github/workflows/release-offline-apks.yml`)**: Push a tag (e.g., `v0.1.0`) to automatically compile `spore_pow` for `arm64-v8a`, build & sign both APKs, and publish them to GitHub Releases.

---

## Local Verification

```bash
# Build & test native Rust PoW
cargo test --manifest-path native/spore_pow/Cargo.toml
cargo build --release --manifest-path native/spore_pow/Cargo.toml

# Test Dart protocol package
cd packages/spore_protocol
LD_LIBRARY_PATH=../../native/spore_pow/target/release dart test
```
