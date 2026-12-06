"""Unit tests for csv_source.py."""

from __future__ import annotations

import pathlib
import sys
import tempfile
import unittest

TOOLS_DIR = pathlib.Path(__file__).resolve().parents[1] / "tools"
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

from csv_source import CsvSourceError, load_states_csv, parse_character_csv  # noqa: E402

HEADER = "key,state,tags,unless,text_ja,text_en,text_ko,text_zh_CN,face,note,once,top,mods,night_invite"


class TestCsvSource(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.root = pathlib.Path(self.tmp.name)
        self.states_path = self.root / "states.csv"
        self.states_path.write_text(
            "name,tags\ndefault,\nlover,lover\nlover_high,lover;meter_high\n",
            encoding="utf-8",
        )
        self.states = load_states_csv(self.states_path)

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def _write_csv(self, content: str, encoding: str = "utf-8") -> pathlib.Path:
        p = self.root / "Marisa.csv"
        p.write_bytes(content.encode(encoding))
        return p

    def test_valid_csv_quoting_bom_crlf_blank_lines_and_defaults(self) -> None:
        csv_text = (
            "\ufeff"
            "key,state,tags,unless,text_ja,text_en,text_ko,text_zh_CN,face,note,once,top,mods,night_invite\r\n"
            "\r\n"
            'talk,lover_high,horny,forced,"やあ, ""{pc}""","Hey, ""{pc}""","안녕, ""{pc}""","你好, ""{pc}""",smile,note,,,,\r\n'
            "\r\n"
        )
        p = self._write_csv(csv_text)
        cid, rows, warnings = parse_character_csv(p, self.states)
        self.assertEqual(cid, "marisa")
        self.assertEqual(warnings, [])
        self.assertEqual(len(rows), 1)
        r = rows[0]
        self.assertEqual(r.expanded_tags, ("lover", "meter_high", "horny"))
        self.assertEqual(r.unless, ("forced",))
        self.assertEqual(r.text_ja, 'やあ, "{pc}"')
        self.assertEqual(r.text_en, 'Hey, "{pc}"')
        self.assertFalse(r.once)
        self.assertFalse(r.top)
        self.assertTrue(r.mods)
        self.assertFalse(r.night_invite)

    def test_reordered_columns_allowed(self) -> None:
        cols = HEADER.split(",")
        reordered = list(reversed(cols))
        row_map = {
            "key": "talk",
            "state": "default",
            "tags": "",
            "unless": "",
            "text_ja": "あ",
            "text_en": "a",
            "text_ko": "아",
            "text_zh_CN": "啊",
            "face": "",
            "note": "",
            "once": "true",
            "top": "false",
            "mods": "false",
            "night_invite": "true",
        }
        p = self._write_csv(",".join(reordered) + "\n" + ",".join(row_map[c] for c in reordered) + "\n")
        _cid, rows, _ = parse_character_csv(p, self.states)
        self.assertTrue(rows[0].once)
        self.assertFalse(rows[0].top)
        self.assertFalse(rows[0].mods)
        self.assertTrue(rows[0].night_invite)

    def test_rejects_unknown_and_missing_columns(self) -> None:
        p = self._write_csv(HEADER + ",weight\ntalk,default,,,a,b,c,d,,,,,\n")
        with self.assertRaises(CsvSourceError):
            parse_character_csv(p, self.states)

        bad_hdr = HEADER.replace(",night_invite", "")
        p2 = self._write_csv(bad_hdr + "\ntalk,default,,,a,b,c,d,,,,,\n")
        with self.assertRaises(CsvSourceError):
            parse_character_csv(p2, self.states)

    def test_rejects_embedded_newline_and_extra_cells(self) -> None:
        p = self._write_csv(HEADER + '\ntalk,default,,,"line1\nline2",b,c,d,,,,,,\n')
        with self.assertRaises(CsvSourceError):
            parse_character_csv(p, self.states)

        p2 = self._write_csv(HEADER + "\ntalk,default,,,a,b,c,d,,,,,,,extra\n")
        with self.assertRaises(CsvSourceError):
            parse_character_csv(p2, self.states)

    def test_rejects_invalid_booleans_and_unknown_state(self) -> None:
        p = self._write_csv(HEADER + "\ntalk,default,,,a,b,c,d,,,yes,,,\n")
        with self.assertRaises(CsvSourceError):
            parse_character_csv(p, self.states)

        p2 = self._write_csv(HEADER + "\ntalk,unknown_state,,,a,b,c,d,,,,,,\n")
        with self.assertRaises(CsvSourceError):
            parse_character_csv(p2, self.states)

    def test_dev_mode_warns_on_missing_translation(self) -> None:
        p = self._write_csv(HEADER + "\ntalk,default,,,あ,,,,,,,,,\n")
        with self.assertRaises(CsvSourceError):
            parse_character_csv(p, self.states, allow_missing_translations=False)
        _cid, rows, warnings = parse_character_csv(p, self.states, allow_missing_translations=True)
        self.assertEqual(len(rows), 1)
        self.assertEqual(len(warnings), 3)

    def test_states_csv_validation(self) -> None:
        bad = self.root / "bad_states.csv"
        bad.write_text("id,tags\ndefault,\n", encoding="utf-8")
        with self.assertRaises(CsvSourceError):
            load_states_csv(bad)

        bad.write_text("name,tags\nBadCase,lover\ndefault,\n", encoding="utf-8")
        with self.assertRaises(CsvSourceError):
            load_states_csv(bad)

        bad.write_text("name,tags\ndefault,lover\n", encoding="utf-8")
        with self.assertRaises(CsvSourceError):
            load_states_csv(bad)


if __name__ == "__main__":
    unittest.main()
