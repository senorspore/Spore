#!/usr/bin/env python3
"""
build_sporepack.py — Era 1 Regional `.sporepack` Bundle Packager for Spore.

Bundles:
  - `manifest.json`   (region metadata + inner SHA-256 checksums)
  - `map.pmtiles`     (offline MapLibre vector tiles)
  - `h3_grid.sqlite`  (R-Tree indexed H3 Resolution 9 drop grid)

into a single offline `.sporepack` archive verified by `SporePackImporter` in
`apps/spore_hunt`.

Usage:
  python3 tools/geo_pipeline/build_sporepack.py \
    --region us-midwest \
    --version 1 \
    --map build/us-midwest.pmtiles \
    --h3 build/h3_grid.sqlite
"""

import argparse
import hashlib
import json
import os
import sqlite3
import zipfile
from typing import Dict

FIXED_ZIP_TIMESTAMP = (2026, 1, 1, 0, 0, 0)


def sha256_file(path: str) -> str:
    hasher = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            hasher.update(chunk)
    return hasher.hexdigest()


def read_and_validate_h3_metadata(sqlite_path: str) -> Dict[str, str]:
    conn = sqlite3.connect(f"file:{os.path.abspath(sqlite_path)}?mode=ro", uri=True)
    try:
        cur = conn.cursor()
        tables = {
            row[0]
            for row in cur.execute(
                "SELECT name FROM sqlite_master WHERE type='table';"
            ).fetchall()
        }
        required = {"metadata", "h3_cells", "h3_rtree"}
        missing = required - tables
        if missing:
            raise ValueError(
                f"{sqlite_path} is missing required tables: {sorted(missing)}"
            )

        rows = cur.execute("SELECT key, value FROM metadata;").fetchall()
        meta = {str(k): str(v) for k, v in rows}

        total_cells = int(meta.get("total_cells", "0"))
        if total_cells <= 0:
            raise ValueError(f"{sqlite_path} contains 0 H3 drop cells.")

        return meta
    finally:
        conn.close()


def write_deterministic_zip_entry(
    zf: zipfile.ZipFile, arcname: str, source_path: str
) -> None:
    info = zipfile.ZipInfo(filename=arcname, date_time=FIXED_ZIP_TIMESTAMP)
    info.compress_type = zipfile.ZIP_STORED
    info.create_system = 3
    info.external_attr = 0o644 << 16

    with open(source_path, "rb") as src, zf.open(info, "w") as dst:
        for chunk in iter(lambda: src.read(65536), b""):
            dst.write(chunk)


def build_sporepack(
    region: str,
    version: int,
    map_path: str,
    h3_path: str,
    out_path: str,
) -> None:
    if not os.path.isfile(map_path):
        raise FileNotFoundError(f"PMTiles file not found: {map_path}")
    if not os.path.isfile(h3_path):
        raise FileNotFoundError(f"H3 SQLite file not found: {h3_path}")

    out_realpath = os.path.realpath(out_path)
    if out_realpath in {os.path.realpath(map_path), os.path.realpath(h3_path)}:
        raise ValueError("Output path must not overwrite an input file.")

    meta = read_and_validate_h3_metadata(h3_path)
    if meta.get("region_id") and meta["region_id"] != region:
        raise ValueError(
            f"Region mismatch: CLI --region={region} vs SQLite region_id={meta['region_id']}"
        )

    map_sha256 = sha256_file(map_path)
    h3_sha256 = sha256_file(h3_path)

    manifest = {
        "format_version": 1,
        "region_id": region,
        "pack_version": version,
        "h3_resolution": int(meta.get("h3_resolution", "9")),
        "total_cells": int(meta["total_cells"]),
        "total_weight": float(meta.get("total_weight", "0.0")),
        "bbox": [float(x) for x in meta["bbox"].split(",")]
        if "bbox" in meta
        else None,
        "files": {
            "map.pmtiles": {
                "sha256": map_sha256,
                "size_bytes": os.path.getsize(map_path),
            },
            "h3_grid.sqlite": {
                "sha256": h3_sha256,
                "size_bytes": os.path.getsize(h3_path),
            },
        },
    }

    manifest_bytes = (json.dumps(manifest, indent=2, sort_keys=True) + "\n").encode(
        "utf-8"
    )

    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    if os.path.exists(out_path):
        os.remove(out_path)

    with zipfile.ZipFile(out_path, mode="w", compression=zipfile.ZIP_STORED) as zf:
        m_info = zipfile.ZipInfo(filename="manifest.json", date_time=FIXED_ZIP_TIMESTAMP)
        m_info.compress_type = zipfile.ZIP_STORED
        m_info.create_system = 3
        m_info.external_attr = 0o644 << 16
        zf.writestr(m_info, manifest_bytes)

        write_deterministic_zip_entry(zf, "map.pmtiles", map_path)
        write_deterministic_zip_entry(zf, "h3_grid.sqlite", h3_path)

    pack_sha256 = sha256_file(out_path)
    sha_sidecar = f"{out_path}.sha256"
    with open(sha_sidecar, "w", encoding="utf-8") as f:
        f.write(f"{pack_sha256}  {os.path.basename(out_path)}\n")

    print(f"[OK] Packaged {out_path} ({os.path.getsize(out_path):,} bytes)")
    print(f"     map.pmtiles    SHA-256: {map_sha256}")
    print(f"     h3_grid.sqlite SHA-256: {h3_sha256}")
    print(f"     .sporepack     SHA-256: {pack_sha256}")


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Package verified .pmtiles and h3_grid.sqlite into a .sporepack bundle."
    )
    parser.add_argument("--region", required=True, help="Region slug (e.g. us-midwest)")
    parser.add_argument(
        "--version", type=int, required=True, help="Integer pack version (e.g. 1)"
    )
    parser.add_argument("--map", required=True, help="Input .pmtiles basemap path")
    parser.add_argument("--h3", required=True, help="Input h3_grid.sqlite path")
    parser.add_argument(
        "--out",
        default=None,
        help="Output .sporepack path (default: build/<region>-v<version>.sporepack)",
    )
    args = parser.parse_args()

    out_path = args.out or os.path.join(
        "build", f"{args.region}-v{args.version}.sporepack"
    )

    build_sporepack(
        region=args.region,
        version=args.version,
        map_path=args.map,
        h3_path=args.h3,
        out_path=out_path,
    )


if __name__ == "__main__":
    main()
