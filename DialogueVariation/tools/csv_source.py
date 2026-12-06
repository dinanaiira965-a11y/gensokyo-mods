"""CSV and state-alias source parser for the DialogueVariation mod."""

from __future__ import annotations

import csv
import io
import json
import pathlib
import re
from dataclasses import dataclass
from typing import Iterable

STATE_NAME_RE = re.compile(r"^[a-z0-9_]+$")

REQUIRED_COLUMNS = (
    "key",
    "state",
    "tags",
    "unless",
    "text_ja",
    "text_en",
    "text_ko",
    "text_zh_CN",
    "face",
    "note",
    "once",
    "top",
    "mods",
    "night_invite",
)

BOOLEAN_DEFAULTS = {
    "once": False,
    "top": False,
    "mods": True,
    "night_invite": False,
}


class CsvSourceError(ValueError):
    """Raised when schema/states.csv or a character CSV violates format rules."""


@dataclass(frozen=True)
class CsvRow:
    """Validated row parsed from a character dialogue CSV."""

    line_number: int
    key: str
    state: str
    tags: tuple[str, ...]
    expanded_tags: tuple[str, ...]
    unless: tuple[str, ...]
    text_ja: str
    text_en: str
    text_ko: str
    text_zh_CN: str
    face: str
    note: str
    once: bool
    top: bool
    mods: bool
    night_invite: bool

    def fingerprint(self) -> tuple:
        """Condition fingerprint used to group rows and match base entries."""
        return (
            self.key,
            tuple(sorted(self.expanded_tags)),
            tuple(sorted(self.unless)),
            self.face,
            self.once,
            self.top,
            self.mods,
            self.night_invite,
        )


def load_columns_schema(schema_path: str | pathlib.Path) -> dict:
    """Load schema/columns.json if present and validate its core structure."""
    data = json.loads(pathlib.Path(schema_path).read_text(encoding="utf-8"))
    if tuple(data.get("required_columns", [])) != REQUIRED_COLUMNS:
        raise CsvSourceError("schema/columns.json required_columns mismatch.")
    return data


def load_states_csv(states_path: str | pathlib.Path) -> dict[str, tuple[str, ...]]:
    """Parse and validate schema/states.csv according to FR-STATE-1..8."""
    raw = pathlib.Path(states_path).read_text(encoding="utf-8-sig")
    normalized = raw.replace("\r\n", "\n").replace("\r", "\n")
    rows = list(csv.reader(io.StringIO(normalized)))
    non_empty = [(idx + 1, r) for idx, r in enumerate(rows) if any(cell.strip() for cell in r)]
    if not non_empty:
        raise CsvSourceError("states.csv is empty.")

    header_line, header = non_empty[0]
    if header != ["name", "tags"]:
        raise CsvSourceError(f"states.csv line {header_line}: header must be exactly 'name,tags', got {header}")

    states: dict[str, tuple[str, ...]] = {}
    for line_no, cells in non_empty[1:]:
        if len(cells) != 2:
            raise CsvSourceError(f"states.csv line {line_no}: expected 2 cells, got {len(cells)}")
        name = cells[0].strip()
        tags_raw = cells[1].strip()
        if not name or not STATE_NAME_RE.match(name):
            raise CsvSourceError(f"states.csv line {line_no}: invalid state name {name!r}")
        if name in states:
            raise CsvSourceError(f"states.csv line {line_no}: duplicate state name {name!r}")
        parsed_tags = parse_tag_list(tags_raw, context=f"states.csv line {line_no} tags")
        states[name] = parsed_tags

    if "default" not in states or states["default"] != ():
        raise CsvSourceError("states.csv must define 'default' with an empty tag list.")

    return states


def parse_tag_list(raw: str, context: str = "tags") -> tuple[str, ...]:
    """Parse a semicolon-separated tag list while rejecting malformed empty segments."""
    trimmed = raw.strip()
    if not trimmed:
        return ()
    out: list[str] = []
    seen: set[str] = set()
    for part in trimmed.split(";"):
        tag = part.strip()
        if not tag:
            raise CsvSourceError(f"{context}: empty tag segment in {raw!r}")
        if tag not in seen:
            seen.add(tag)
            out.append(tag)
    return tuple(out)


def parse_bool_cell(raw: str, column: str, line_no: int) -> bool:
    """Parse strict lowercase 'true'/'false' or blank default."""
    val = raw.strip()
    if val == "":
        return BOOLEAN_DEFAULTS[column]
    if val == "true":
        return True
    if val == "false":
        return False
    raise CsvSourceError(f"CSV line {line_no} column '{column}': expected 'true', 'false', or blank, got {raw!r}")


def _dedupe_preserve(items: Iterable[str]) -> tuple[str, ...]:
    out: list[str] = []
    seen: set[str] = set()
    for item in items:
        if item not in seen:
            seen.add(item)
            out.append(item)
    return tuple(out)


def parse_character_csv(
    csv_path: str | pathlib.Path,
    states: dict[str, tuple[str, ...]],
    allow_missing_translations: bool = False,
) -> tuple[str, list[CsvRow], list[str]]:
    """Parse and structurally validate a character dialogue CSV file."""
    path = pathlib.Path(csv_path)
    character_id = path.stem.lower()
    raw = path.read_text(encoding="utf-8-sig")
    normalized = raw.replace("\r\n", "\n").replace("\r", "\n")

    reader = csv.reader(io.StringIO(normalized))
    header: list[str] | None = None
    header_map: dict[str, int] = {}
    parsed_rows: list[CsvRow] = []
    warnings: list[str] = []

    for row_idx, cells in enumerate(reader, start=1):
        for cell in cells:
            if "\n" in cell or "\r" in cell:
                raise CsvSourceError(f"{path.name} line {row_idx}: embedded newlines inside CSV cells are forbidden in v1.")

        if not any(cell.strip() for cell in cells):
            continue

        if header is None:
            header = [c.strip() for c in cells]
            if len(header) != len(set(header)):
                raise CsvSourceError(f"{path.name} line {row_idx}: duplicate column names in header.")
            missing = [c for c in REQUIRED_COLUMNS if c not in header]
            unknown = [c for c in header if c not in REQUIRED_COLUMNS]
            if missing or unknown:
                raise CsvSourceError(
                    f"{path.name} line {row_idx}: invalid header (missing={missing}, unknown={unknown})."
                )
            header_map = {col: idx for idx, col in enumerate(header)}
            continue

        if len(cells) != len(header):
            raise CsvSourceError(
                f"{path.name} line {row_idx}: expected {len(header)} cells, got {len(cells)}."
            )

        def meta(col: str) -> str:
            return cells[header_map[col]].strip()

        def text_cell(col: str) -> str:
            return cells[header_map[col]]

        key = meta("key")
        if not key:
            raise CsvSourceError(f"{path.name} line {row_idx}: 'key' is required.")

        state = meta("state")
        if state:
            if state not in states:
                raise CsvSourceError(f"{path.name} line {row_idx}: unknown state alias {state!r}.")
            state_tags = states[state]
        else:
            state_tags = ()

        row_tags = parse_tag_list(meta("tags"), context=f"{path.name} line {row_idx} tags")
        unless = parse_tag_list(meta("unless"), context=f"{path.name} line {row_idx} unless")
        expanded_tags = _dedupe_preserve((*state_tags, *row_tags))

        text_ja = text_cell("text_ja")
        text_en = text_cell("text_en")
        text_ko = text_cell("text_ko")
        text_zh_cn = text_cell("text_zh_CN")

        if not text_ja.strip():
            raise CsvSourceError(f"{path.name} line {row_idx}: 'text_ja' is required and must be non-empty.")

        for loc_col, loc_val in (("text_en", text_en), ("text_ko", text_ko), ("text_zh_CN", text_zh_cn)):
            if not loc_val.strip():
                msg = f"{path.name} line {row_idx}: '{loc_col}' is empty."
                if allow_missing_translations:
                    warnings.append(msg)
                else:
                    raise CsvSourceError(msg)

        face = meta("face")
        note = meta("note")
        once = parse_bool_cell(meta("once"), "once", row_idx)
        top = parse_bool_cell(meta("top"), "top", row_idx)
        mods = parse_bool_cell(meta("mods"), "mods", row_idx)
        night_invite = parse_bool_cell(meta("night_invite"), "night_invite", row_idx)

        parsed_rows.append(
            CsvRow(
                line_number=row_idx,
                key=key,
                state=state,
                tags=row_tags,
                expanded_tags=expanded_tags,
                unless=unless,
                text_ja=text_ja,
                text_en=text_en,
                text_ko=text_ko,
                text_zh_CN=text_zh_cn,
                face=face,
                note=note,
                once=once,
                top=top,
                mods=mods,
                night_invite=night_invite,
            )
        )

    if header is None:
        raise CsvSourceError(f"{path.name}: missing CSV header.")

    return character_id, parsed_rows, warnings
