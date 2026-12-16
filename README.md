# Spore — Find Spores on the Radio

**Spore** is an open-source, feeless, block-lattice cryptocurrency engineered to run **100% off-grid over LoRa mesh radios** (PortNum 420) — zero internet, zero cell towers, zero transaction fees.

---

## The Two-App Pipeline

1. **Spore Hunt (`spore-web/releases/spore-hunt-v0.1.0.apk`)** — Standalone geo-location game with a fast, minimalistic flat-designed map. Walk public parks, plazas, greenways, and trails to catch frequent, small-amount geo-drops.
2. **Spore (`spore-web/releases/spore-v0.1.0.apk`)** — Required off-grid mobile wallet (lightweight open-source wallet fork) with **zero `INTERNET` permission**, BLE pairing to a pocket LoRa radio, integrated LoRa Mesh Chat, and Radio Radar.
3. **Claim Flow (`spore://claim`)** — Spore Hunt never holds keys. Tap **Claim in Spore** to hand off every catch directly into your **Spore** app.

---

## Workspace Layout

| Directory | Description | Lifecycle |
| :--- | :--- | :--- |
| `spore-spec/` | Wire protocol RFCs (`RFC-0001`–`RFC-0004`), Python verifier, and golden vectors | Permanent |
| `spore-core/` | `no_std` Rust block-lattice ledger, 218-byte radio wire codec, 14-byte state proofs, 232-byte equivocation proofs | Permanent |
| `spore-beacon/` | Solar Geo-Beacon firmware logic, repeater aging/dedup, and zero-drift `mesh_sim` | Permanent |
| `spore-bridge/` | LoRa BLE protobuf bridge (`0x94 0xC3` framing), Signal Radar, and C-ABI FFI | Permanent |
| `spore-wasm/` | WebAssembly build of `spore-core` powering the website's live Packet Lab | Permanent |
| `spore-wallet/` | **Spore** mobile app (Flutter + Android APK source & `build_apk.sh`) | Permanent |
| `spore-web/` | Phone-first website ("Find Spores on the radio."), modern mycelium SVG logo, WASM Packet Lab, and signed APKs in `releases/` | Permanent |
| `spore-drop-engine/` | Modular Earth render model (population-weighted, strict public-land-only filter, zero-drift manifest root) | **Strippable** after 100% Genesis claim |
| `spore-hunt/` | Standalone **Spore Hunt** Android app source & `build_apk.sh` | **Strippable** after 100% Genesis claim |

---

## Quickstart

### Run All Rust Tests & Earth Drop Engine
```bash
cargo test --workspace
cargo clippy --workspace --all-targets -- -D warnings
cargo run -p spore-drop-engine --bin generate_drops
```

### Preview the Website Locally
```bash
python3 -m http.server 8080 --directory spore-web
```

### Rebuild Signed Android APKs
```bash
./spore-wallet/android-apk/build_apk.sh
./spore-hunt/android-apk/build_apk.sh
```

### Cleanly Stripping Distribution After 100% Genesis Claim
Once `SunsetCertificate::safe_to_strip_engine == true`:
1. Remove `"spore-drop-engine"` from root `Cargo.toml`.
2. Delete `spore-drop-engine/` and `spore-hunt/`.
3. `cargo test --workspace` continues passing with zero impact on `spore-core`, `spore-bridge`, or the **Spore** app.

---

## License
Dual-licensed under **MIT OR Apache-2.0**.
