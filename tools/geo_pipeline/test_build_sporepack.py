import hashlib
import json
import os
import sqlite3
import tempfile
import unittest
import zipfile
from contextlib import redirect_stdout
from io import StringIO

from build_sporepack import build_sporepack


class BuildSporepackTest(unittest.TestCase):
    def setUp(self) -> None:
        self.temp_dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp_dir.cleanup)
        self.root = self.temp_dir.name

        self.map_path = os.path.join(self.root, "map.pmtiles")
        with open(self.map_path, "wb") as map_file:
            map_file.write(b"offline map data")

        self.h3_path = os.path.join(self.root, "h3_grid.sqlite")
        with sqlite3.connect(self.h3_path) as conn:
            conn.execute("CREATE TABLE metadata (key TEXT, value TEXT)")
            conn.execute("CREATE TABLE h3_cells (h3_hex TEXT)")
            conn.execute("CREATE TABLE h3_rtree (id INTEGER)")
            conn.executemany(
                "INSERT INTO metadata (key, value) VALUES (?, ?)",
                [
                    ("region_id", "us-midwest"),
                    ("h3_resolution", "9"),
                    ("total_cells", "1"),
                    ("total_weight", "1.25"),
                    ("bbox", "41.95,-88.25,42.05,-88.10"),
                ],
            )

        self.out_path = os.path.join(self.root, "build", "region.sporepack")

    def test_builds_deterministic_archive_with_checksums(self) -> None:
        with redirect_stdout(StringIO()):
            build_sporepack(
                "us-midwest", 1, self.map_path, self.h3_path, self.out_path
            )
        with open(self.out_path, "rb") as pack_file:
            first_archive = pack_file.read()

        with redirect_stdout(StringIO()):
            build_sporepack(
                "us-midwest", 1, self.map_path, self.h3_path, self.out_path
            )
        with open(self.out_path, "rb") as pack_file:
            self.assertEqual(first_archive, pack_file.read())

        with zipfile.ZipFile(self.out_path) as archive:
            self.assertEqual(
                archive.namelist(),
                ["manifest.json", "map.pmtiles", "h3_grid.sqlite"],
            )
            manifest = json.loads(archive.read("manifest.json"))
            self.assertEqual(manifest["region_id"], "us-midwest")
            self.assertEqual(
                manifest["files"]["map.pmtiles"]["sha256"],
                hashlib.sha256(b"offline map data").hexdigest(),
            )
            with open(self.h3_path, "rb") as h3_file:
                h3_hash = hashlib.sha256(h3_file.read()).hexdigest()
            self.assertEqual(manifest["files"]["h3_grid.sqlite"]["sha256"], h3_hash)

        with open(self.out_path, "rb") as pack_file:
            pack_hash = hashlib.sha256(pack_file.read()).hexdigest()
        with open(f"{self.out_path}.sha256", encoding="utf-8") as sidecar:
            self.assertEqual(
                sidecar.read(),
                f"{pack_hash}  {os.path.basename(self.out_path)}\n",
            )

    def test_refuses_to_overwrite_an_input(self) -> None:
        with self.assertRaisesRegex(ValueError, "must not overwrite"):
            build_sporepack(
                "us-midwest", 1, self.map_path, self.h3_path, self.map_path
            )

        with open(self.map_path, "rb") as map_file:
            self.assertEqual(map_file.read(), b"offline map data")


if __name__ == "__main__":
    unittest.main()
