"""Unit tests for validate.py."""

from __future__ import annotations

import copy
import json
import pathlib
import shutil
import sys
import tempfile
import unittest

MOD_ROOT = pathlib.Path(__file__).resolve().parents[1]
TOOLS_DIR = MOD_ROOT / "tools"
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

from csv_source import CsvRow  # noqa: E402
from validate import (  # noqa: E402
    ValidationError,
    load_base_context,
    scan_no_llm_references,
    validate_character_rows,
    validate_merged_character,
)

FIXTURE_BASE = MOD_ROOT / "tests/fixtures/base"


def _row(**overrides) -> CsvRow:
    base = dict(
        line_number=2,
        key="talk",
        state="lover",
        tags=(),
        expanded_tags=("lover",),
        unless=(),
        text_ja="新しいセリフ{pc}",
        text_en="New line {pc}",
        text_ko="새 대사 {pc}",
        text_zh_CN="新台词 {pc}",
        face="",
        note="note",
        once=False,
        top=False,
        mods=True,
        night_invite=False,
    )
    base.update(overrides)
    return CsvRow(**base)


class TestValidate(unittest.TestCase):
    def setUp(self) -> None:
        self.ctx = load_base_context(FIXTURE_BASE, MOD_ROOT)
        self.base_char = json.loads((FIXTURE_BASE / "data/characters/marisa.json").read_text(encoding="utf-8"))
        self.base_i18n = {
            loc: json.loads((FIXTURE_BASE / f"data/i18n/{loc}/characters/marisa.json").read_text(encoding="utf-8"))
            for loc in ("en", "ko", "zh_CN")
        }

    def test_valid_row_passes(self) -> None:
        validate_character_rows("marisa", [_row()], self.base_char, self.base_i18n, self.ctx)

    def test_rejects_unknown_key_tag_face_and_placeholders(self) -> None:
        with self.assertRaises(ValidationError):
            validate_character_rows("marisa", [_row(key="nonexistent_key")], self.base_char, self.base_i18n, self.ctx)

        with self.assertRaises(ValidationError):
            validate_character_rows(
                "marisa",
                [_row(expanded_tags=("unknown_tag",))],
                self.base_char,
                self.base_i18n,
                self.ctx,
            )

        with self.assertRaises(ValidationError):
            validate_character_rows(
                "marisa",
                [_row(unless=("unknown_unless",))],
                self.base_char,
                self.base_i18n,
                self.ctx,
            )

        with self.assertRaises(ValidationError):
            validate_character_rows(
                "marisa",
                [_row(expanded_tags=("lover", "hate"))],
                self.base_char,
                self.base_i18n,
                self.ctx,
            )

        with self.assertRaises(ValidationError):
            validate_character_rows(
                "marisa",
                [_row(expanded_tags=(), top=True)],
                self.base_char,
                self.base_i18n,
                self.ctx,
            )

        with self.assertRaises(ValidationError):
            validate_character_rows("marisa", [_row(face="bad_face")], self.base_char, self.base_i18n, self.ctx)

        with self.assertRaises(ValidationError):
            validate_character_rows("marisa", [_row(text_en="Missing placeholder")], self.base_char, self.base_i18n, self.ctx)

    def test_rejects_base_i18n_conflict(self) -> None:
        with self.assertRaises(ValidationError):
            validate_character_rows(
                "marisa",
                [_row(text_ja="{name}「よっ」", text_en="{name}「Different!」", text_ko="{name}「여어」", text_zh_CN="{name}「哟」")],
                self.base_char,
                self.base_i18n,
                self.ctx,
            )

    def test_rejects_shadowing_and_base_mutation(self) -> None:
        merged = copy.deepcopy(self.base_char)
        merged["lines"]["talk"].append({"tags": ["lover"], "text": "shadow"})
        with self.assertRaises(ValidationError):
            validate_merged_character("marisa", self.base_char, merged, self.base_i18n, self.base_i18n, self.ctx)

        merged_drop = copy.deepcopy(self.base_char)
        merged_drop["lines"]["talk"].pop(0)
        with self.assertRaises(ValidationError):
            validate_merged_character("marisa", self.base_char, merged_drop, self.base_i18n, self.base_i18n, self.ctx)

    def test_no_llm_boundary_scan(self) -> None:
        self.assertEqual(scan_no_llm_references(MOD_ROOT), [])
        with tempfile.TemporaryDirectory() as tmp:
            copy_dir = pathlib.Path(tmp) / "mod"
            shutil.copytree(MOD_ROOT / "schema", copy_dir / "schema")
            (copy_dir / "mod.json").write_text((MOD_ROOT / "mod.json").read_text(encoding="utf-8"), encoding="utf-8")
            (copy_dir / "tools").mkdir()
            forbidden = "from " + "tools." + "llm_debug" + " import pck_builder\n"
            (copy_dir / "tools/bad.py").write_text(forbidden, encoding="utf-8")
            violations = scan_no_llm_references(copy_dir)
            self.assertTrue(any("bad.py" in v for v in violations))


if __name__ == "__main__":
    unittest.main()
