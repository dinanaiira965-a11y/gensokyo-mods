"""Unit tests for pck_writer.py."""

from __future__ import annotations

import pathlib
import sys
import tempfile
import unittest

TOOLS_DIR = pathlib.Path(__file__).resolve().parents[1] / "tools"
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

from pck_writer import PckError, pack_bytes, read_pck, write_pck  # noqa: E402


class TestPckWriter(unittest.TestCase):
    def test_roundtrip_and_determinism(self) -> None:
        files_a = {
            "res://data/characters/marisa.json": b'{"id":"marisa"}',
            "res://dialogue_variation/manifest.json": b'{"mod_id":"dialogue_variation"}',
            "data/i18n/en/characters/marisa.json": b'{"a":"b"}',
        }
        files_b = {
            "data/i18n/en/characters/marisa.json": b'{"a":"b"}',
            "res://dialogue_variation/manifest.json": b'{"mod_id":"dialogue_variation"}',
            "res://data/characters/marisa.json": b'{"id":"marisa"}',
        }
        blob_a = pack_bytes(files_a)
        blob_b = pack_bytes(files_b)
        self.assertEqual(blob_a, blob_b)
        self.assertTrue(blob_a.startswith(b"GDPC"))

        with tempfile.TemporaryDirectory() as tmp:
            pck_path = pathlib.Path(tmp) / "test.pck"
            write_pck(pck_path, files_a)
            unpacked = read_pck(pck_path)
            self.assertEqual(
                unpacked,
                {
                    "res://data/characters/marisa.json": b'{"id":"marisa"}',
                    "res://data/i18n/en/characters/marisa.json": b'{"a":"b"}',
                    "res://dialogue_variation/manifest.json": b'{"mod_id":"dialogue_variation"}',
                },
            )

    def test_rejects_project_binary_and_scripts(self) -> None:
        with self.assertRaises(PckError):
            pack_bytes({"res://project.binary": b"bad"})
        with self.assertRaises(PckError):
            pack_bytes({"res://scripts/hook.gd": b"extends Node"})
        with self.assertRaises(PckError):
            pack_bytes({"res://../escape.json": b"{}"})


if __name__ == "__main__":
    unittest.main()
