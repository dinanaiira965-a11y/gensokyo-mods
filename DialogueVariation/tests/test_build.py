"""Unit and integration tests for build.py."""

from __future__ import annotations

import json
import pathlib
import sys
import tempfile
import unittest

MOD_ROOT = pathlib.Path(__file__).resolve().parents[1]
TOOLS_DIR = MOD_ROOT / "tools"
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

from build import merge_character, run_build  # noqa: E402
from csv_source import CsvRow  # noqa: E402
from patch_chain import PATCH_PREFIX  # noqa: E402
from pck_writer import read_pck  # noqa: E402
from validate import ValidationError  # noqa: E402

FIXTURE_BASE = MOD_ROOT / "tests/fixtures/base"
FIXTURE_SRC = MOD_ROOT / "tests/fixtures/src"


class TestBuild(unittest.TestCase):
    def test_merge_preserves_base_converts_string_and_groups_new(self) -> None:
        base_char = json.loads((FIXTURE_BASE / "data/characters/marisa.json").read_text(encoding="utf-8"))
        base_i18n = {
            loc: json.loads((FIXTURE_BASE / f"data/i18n/{loc}/characters/marisa.json").read_text(encoding="utf-8"))
            for loc in ("en", "ko", "zh_CN")
        }
        rows = [
            CsvRow(2, "talk", "lover", (), ("lover",), (), "一", "One", "하나", "一", "", "n1", False, False, True, False),
            CsvRow(3, "talk", "lover", (), ("lover",), (), "二", "Two", "둘", "二", "", "n2", False, False, True, False),
            CsvRow(4, "thrust", "lover_high", (), ("lover", "meter_high"), (), "三", "Three", "셋", "三", "", "note A", False, False, True, False),
            CsvRow(5, "thrust", "lover_high", (), ("lover", "meter_high"), (), "四", "Four", "넷", "四", "", "note A", False, False, True, False),
            CsvRow(6, "thrust", "lover_high", (), ("lover", "meter_high"), (), "五", "Five", "다섯", "五", "", "note B", False, False, True, False),
        ]
        merged_char, merged_i18n = merge_character("marisa", rows, base_char, base_i18n)
        talk_lover = merged_char["lines"]["talk"][1]
        self.assertEqual(talk_lover["text"], ["{name}「おう、{pc}」", "一", "二"])
        self.assertEqual(merged_i18n["en"]["一"], "One")

        new_thrust = merged_char["lines"]["thrust"][-1]
        self.assertEqual(new_thrust["tags"], ["lover", "meter_high"])
        self.assertEqual(new_thrust["text"], ["三", "四", "五"])
        self.assertEqual(new_thrust["note"], "note A\nnote B")
        self.assertNotIn("unless", new_thrust)

    def test_ambiguous_base_entry_rejected(self) -> None:
        base_char = {
            "id": "marisa",
            "lines": {
                "talk": [
                    {"tags": ["lover"], "text": "a"},
                    {"tags": ["lover"], "text": "b"},
                ]
            },
        }
        rows = [
            CsvRow(2, "talk", "lover", (), ("lover",), (), "c", "c", "c", "c", "", "", False, False, True, False),
        ]
        with self.assertRaises(ValidationError):
            merge_character("marisa", rows, base_char, {"en": {}, "ko": {}, "zh_CN": {}})

    def test_marisa_prototype_and_full_deterministic_build(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            out_m = pathlib.Path(tmp) / "marisa_only"
            res_m = run_build(
                base_dir=FIXTURE_BASE,
                src_dir=FIXTURE_SRC,
                out_dir=out_m,
                mod_root=MOD_ROOT,
                characters=["marisa"],
            )
            self.assertEqual(res_m["characters"], ["marisa"])
            self.assertEqual([p.name for p in res_m["canonical_pcks"]], ["heroine_states_marisa.pck"])
            self.assertEqual(res_m["patch_chain_pck"].name, f"{PATCH_PREFIX}1.07.5-1.07.5.1.pck")

            canon = read_pck(out_m / "heroine_states_marisa.pck")
            self.assertEqual(
                set(canon.keys()),
                {
                    "res://data/characters/marisa.json",
                    "res://data/i18n/en/characters/marisa.json",
                    "res://data/i18n/ko/characters/marisa.json",
                    "res://data/i18n/zh_CN/characters/marisa.json",
                    "res://dialogue_variation/manifest.json",
                },
            )
            self.assertNotIn("res://project.binary", canon)

            # Combined build across all fixture characters + determinism check
            out1 = pathlib.Path(tmp) / "full1"
            out2 = pathlib.Path(tmp) / "full2"
            r1 = run_build(base_dir=FIXTURE_BASE, src_dir=FIXTURE_SRC, out_dir=out1, mod_root=MOD_ROOT)
            r2 = run_build(base_dir=FIXTURE_BASE, src_dir=FIXTURE_SRC, out_dir=out2, mod_root=MOD_ROOT)
            self.assertEqual(r1["characters"], ["marisa", "reimu"])
            self.assertEqual(
                (out1 / f"{PATCH_PREFIX}1.07.5-1.07.5.1.pck").read_bytes(),
                (out2 / f"{PATCH_PREFIX}1.07.5-1.07.5.1.pck").read_bytes(),
            )
            self.assertEqual(
                (out1 / "heroine_states_marisa.pck").read_bytes(),
                (out2 / "heroine_states_marisa.pck").read_bytes(),
            )

            # --no-patch-chain omits patch bundle
            out_np = pathlib.Path(tmp) / "no_patch"
            r_np = run_build(
                base_dir=FIXTURE_BASE,
                src_dir=FIXTURE_SRC,
                out_dir=out_np,
                mod_root=MOD_ROOT,
                no_patch_chain=True,
            )
            self.assertIsNone(r_np["patch_chain_pck"])
            self.assertFalse((out_np / f"{PATCH_PREFIX}1.07.5-1.07.5.1.pck").exists())


if __name__ == "__main__":
    unittest.main()
