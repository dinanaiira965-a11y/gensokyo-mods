"""Unit tests for patch_chain.py and install_rename.py."""

from __future__ import annotations

import pathlib
import sys
import tempfile
import unittest

TOOLS_DIR = pathlib.Path(__file__).resolve().parents[1] / "tools"
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

from install_rename import detect_effective_base_version, install_bundle  # noqa: E402
from patch_chain import (  # noqa: E402
    PATCH_PREFIX,
    PatchChainError,
    micro_version_for,
    patch_chain_filename,
    resolve_patch_chain,
    validate_patch_target,
    version_numbers,
)


class TestPatchChain(unittest.TestCase):
    def test_micro_version_ordering_and_naming(self) -> None:
        self.assertEqual(micro_version_for("1.07.5"), "1.07.5.1")
        self.assertGreater(version_numbers("1.07.5.1"), version_numbers("1.07.5"))
        self.assertGreater(version_numbers("1.07.6"), version_numbers("1.07.5.1"))
        self.assertEqual(
            patch_chain_filename("1.07.5"),
            f"{PATCH_PREFIX}1.07.5-1.07.5.1.pck",
        )

    def test_rejects_next_official_step(self) -> None:
        with self.assertRaises(PatchChainError):
            validate_patch_target("1.07.5", "1.07.6")
        with self.assertRaises(PatchChainError):
            patch_chain_filename("1.07.5", target_version="1.07.6")

    def test_chain_simulation_and_official_update_precedence(self) -> None:
        official = f"{PATCH_PREFIX}1.05-1.07.5.pck"
        mod_1075 = patch_chain_filename("1.07.5")
        self.assertEqual(
            resolve_patch_chain([official, mod_1075], "1.05"),
            [official, mod_1075],
        )

        # Future official 1.07.5-1.07.6 takes precedence over 1.07.5-1.07.5.1.
        future_official = f"{PATCH_PREFIX}1.07.5-1.07.6.pck"
        self.assertEqual(
            resolve_patch_chain([official, mod_1075, future_official], "1.05"),
            [official, future_official],
        )

        # Rebuilt 1.07.6-1.07.6.1 loads after the new official patch.
        mod_1076 = patch_chain_filename("1.07.6")
        self.assertEqual(
            resolve_patch_chain([official, mod_1075, future_official, mod_1076], "1.05"),
            [official, future_official, mod_1076],
        )

    def test_install_rename_detects_official_target(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            game_dir = root / "game"
            game_dir.mkdir()
            (game_dir / f"{PATCH_PREFIX}1.05-1.07.5.pck").write_bytes(b"official")
            (game_dir / f"{PATCH_PREFIX}1.07.5-1.07.5.1.pck").write_bytes(b"old-mod")

            self.assertEqual(detect_effective_base_version(game_dir, "1.05"), "1.07.5")

            # Add future official patch -> effective base becomes 1.07.6
            (game_dir / f"{PATCH_PREFIX}1.07.5-1.07.6.pck").write_bytes(b"official2")
            self.assertEqual(detect_effective_base_version(game_dir, "1.05"), "1.07.6")

            src_bundle = root / "bundle.pck"
            src_bundle.write_bytes(b"new-mod")
            installed = install_bundle(src_bundle, game_dir, "1.05")
            self.assertEqual(installed.name, f"{PATCH_PREFIX}1.07.6-1.07.6.1.pck")
            self.assertEqual(installed.read_bytes(), b"new-mod")


if __name__ == "__main__":
    unittest.main()
