"""Standalone validator for DialogueVariation CSVs, merged JSONs, PCKs, and boundaries."""

from __future__ import annotations

import hashlib
import json
import pathlib
import re
from dataclasses import dataclass
from typing import Iterable

from csv_source import CsvRow, load_columns_schema, load_states_csv, parse_character_csv
from patch_chain import is_version, parse_patch_filename, validate_patch_target
from pck_writer import PckError, read_pck

PLACEHOLDER_RE = re.compile(r"%[-+ 0#]*[0-9]*(?:\.[0-9]+)?[dsfx%]|\{[a-z_]+\}")
RELEASE_LOCALES = ("en", "ko", "zh_CN")

# Constructed dynamically so this scanner source never embeds literal boundary tokens.
_FORBIDDEN_CODE_PATTERNS = (
    "".join(("llm", "_", "debug")),
    "".join(("NTR", "_Gensokyo_", "LLMMOD")),
    "".join((".", "llm", "_", "mod")),
    "".join(("user", "data")),
    "".join(("https", "://")),
    "".join(("http", "://")),
    "".join(("urllib", ".")),
    "".join(("req", "uests")),
    "".join(("http", "x")),
    "".join(("aio", "http")),
    "".join(("api", "_", "key")),
    "".join(("OPENAI", "_API_", "KEY")),
)


class ValidationError(ValueError):
    """Raised when validation fails."""


@dataclass
class BaseContext:
    """Loaded base-game validation metadata."""

    base_dir: pathlib.Path
    expressions: set[str]
    common_keys: set[str]
    known_tags: set[str]
    tag_prefixes: tuple[str, ...]
    exclusive_relation_tags: set[str]
    act_ids: set[str]
    position_ids: set[str]
    character_ids: set[str]
    fingerprint: str


def extract_placeholders(text: str) -> list[str]:
    """Extract sorted placeholder tokens matching I18n.PLACEHOLDER."""
    return sorted(m.group(0) for m in PLACEHOLDER_RE.finditer(text))


def placeholders_compatible(src_ja: str, translated: str) -> bool:
    """Enforce both PRD FR-LOC-6 set parity and Godot I18n.data_placeholders_ok."""
    a = extract_placeholders(src_ja)
    b = extract_placeholders(translated)
    if set(a) != set(b):
        return False
    na = a.count("{name}")
    nb = b.count("{name}")
    if nb > na or (na > 0 and nb == 0):
        return False
    return [p for p in a if p != "{name}"] == [p for p in b if p != "{name}"]


def compute_base_fingerprint(base_dir: pathlib.Path, character_ids: Iterable[str] | None = None) -> str:
    """Compute deterministic SHA-256 fingerprint of base character/dialogue/expression files."""
    candidates = [
        "data/expressions.json",
        "data/dialogue/basic.json",
    ]
    cids = sorted(character_ids) if character_ids is not None else sorted(
        p.stem for p in (base_dir / "data/characters").glob("*.json")
    )
    for cid in cids:
        candidates.append(f"data/characters/{cid}.json")
        for lang in RELEASE_LOCALES:
            candidates.append(f"data/i18n/{lang}/characters/{cid}.json")

    h = hashlib.sha256()
    for rel in sorted(candidates):
        full = base_dir / rel
        if not full.is_file():
            continue
        h.update(rel.encode("utf-8"))
        h.update(b"\0")
        h.update(full.read_bytes())
        h.update(b"\0")
    return h.hexdigest()


def load_base_context(base_dir: str | pathlib.Path, mod_root: str | pathlib.Path) -> BaseContext:
    """Load base data and schema/tags.json for validation."""
    base = pathlib.Path(base_dir)
    mod = pathlib.Path(mod_root)

    tags_schema = json.loads((mod / "schema/tags.json").read_text(encoding="utf-8"))
    known_tags = set(tags_schema.get("known", []))
    tag_prefixes = tuple(tags_schema.get("prefixes", []))
    exclusive = set(tags_schema.get("exclusive_relation_tags", []))
    act_ids = set(tags_schema.get("act_ids", []))
    position_ids = set(tags_schema.get("position_ids", []))

    expr_data = json.loads((base / "data/expressions.json").read_text(encoding="utf-8"))
    expressions = {str(f["id"]) for f in expr_data.get("faces", []) if "id" in f}

    basic_data = json.loads((base / "data/dialogue/basic.json").read_text(encoding="utf-8"))
    common_keys = set(basic_data.get("lines", {}).keys())

    char_dir = base / "data/characters"
    character_ids = {p.stem for p in char_dir.glob("*.json")} if char_dir.is_dir() else set()

    # Merge dynamic tags if optional base tables exist.
    traits_path = base / "data/traits.json"
    if traits_path.is_file():
        traits = json.loads(traits_path.read_text(encoding="utf-8"))
        for axis in traits.get("axes", {}).values():
            for val in axis.get("values", {}).values():
                if val.get("tag"):
                    known_tags.add(str(val["tag"]))

    day_loop_path = base / "data/day_loop.json"
    if day_loop_path.is_file():
        day_loop = json.loads(day_loop_path.read_text(encoding="utf-8"))
        for slot in day_loop.get("slots", []):
            if slot.get("id"):
                known_tags.add(str(slot["id"]))

    balance_path = base / "data/balance.json"
    if balance_path.is_file():
        balance = json.loads(balance_path.read_text(encoding="utf-8"))
        for k in balance.get("tags", {}).keys():
            if not str(k).startswith("_"):
                known_tags.add(str(k))

    sex_acts_path = base / "data/sex_acts.json"
    if sex_acts_path.is_file():
        sex_acts = json.loads(sex_acts_path.read_text(encoding="utf-8"))
        for act in sex_acts.get("acts", []):
            if act.get("id"):
                act_ids.add(str(act["id"]))
                if act.get("position"):
                    position_ids.add(str(act["id"]))

    fp = compute_base_fingerprint(base)
    return BaseContext(
        base_dir=base,
        expressions=expressions,
        common_keys=common_keys,
        known_tags=known_tags,
        tag_prefixes=tag_prefixes,
        exclusive_relation_tags=exclusive,
        act_ids=act_ids,
        position_ids=position_ids,
        character_ids=character_ids,
        fingerprint=fp,
    )


def is_known_tag(tag: str, ctx: BaseContext) -> bool:
    """Match DataLoader._known_tag semantics."""
    if tag.startswith("face:"):
        return tag[len("face:") :] in ctx.expressions
    if tag in ctx.known_tags:
        return True
    for pre in ctx.tag_prefixes:
        if tag.startswith(pre) and len(tag) > len(pre):
            suffix = tag[len(pre) :]
            if pre in ("act:", "prev:", "last:"):
                return suffix in ctx.act_ids
            if pre in ("position:", "from:"):
                return suffix in ctx.position_ids
            if pre in ("heroine_present:", "seen_by:"):
                return suffix in ("pc", "rival") or suffix in ctx.character_ids
            return True
    return False


def validate_character_rows(
    character_id: str,
    rows: list[CsvRow],
    base_char_data: dict,
    base_i18n: dict[str, dict[str, str]],
    ctx: BaseContext,
    allow_missing_translations: bool = False,
) -> None:
    """Validate parsed CSV rows against base character data, tags, expressions, and locales."""
    if character_id not in ctx.character_ids:
        raise ValidationError(f"Unknown character id {character_id!r} (not in base data/characters).")

    char_keys = set(base_char_data.get("lines", {}).keys()) | ctx.common_keys
    csv_translations: dict[str, dict[str, str]] = {loc: {} for loc in RELEASE_LOCALES}

    for row in rows:
        where = f"{character_id}.csv line {row.line_number}"
        if row.key not in char_keys:
            raise ValidationError(f"{where}: unknown dialogue key {row.key!r} (must exist in base character or common lines).")

        for tag in row.expanded_tags:
            if not is_known_tag(tag, ctx):
                raise ValidationError(f"{where}: unknown tag {tag!r}.")

        for utag in row.unless:
            if not is_known_tag(utag, ctx):
                raise ValidationError(f"{where}: unknown unless tag {utag!r}.")

        rels = [t for t in row.expanded_tags if t in ctx.exclusive_relation_tags]
        if len(rels) >= 2 and not (len(rels) == 2 and set(rels) == {"lover", "wavering"}):
            raise ValidationError(f"{where}: mutually exclusive relation tags {rels}.")

        if row.top and not row.expanded_tags:
            raise ValidationError(f"{where}: 'top=true' is only valid when expanded tags are non-empty.")

        if row.face and row.face not in ctx.expressions:
            raise ValidationError(f"{where}: unknown face {row.face!r} (not in expressions.json).")

        loc_values = {
            "en": row.text_en,
            "ko": row.text_ko,
            "zh_CN": row.text_zh_CN,
        }
        for loc, tr in loc_values.items():
            if not tr.strip():
                if allow_missing_translations:
                    continue
                raise ValidationError(f"{where}: missing '{loc}' translation.")
            if not placeholders_compatible(row.text_ja, tr):
                raise ValidationError(
                    f"{where}: placeholder mismatch for '{loc}': "
                    f"ja={extract_placeholders(row.text_ja)} vs {loc}={extract_placeholders(tr)}"
                )
            base_table = base_i18n.get(loc, {})
            if row.text_ja in base_table and base_table[row.text_ja] != tr:
                raise ValidationError(
                    f"{where}: translation conflict for {loc} against base i18n table for key text {row.text_ja!r}."
                )
            prev = csv_translations[loc].get(row.text_ja)
            if prev is not None and prev != tr:
                raise ValidationError(
                    f"{where}: conflicting {loc} translations for identical Japanese text {row.text_ja!r}."
                )
            csv_translations[loc][row.text_ja] = tr


def entry_text_items(entry: dict) -> list[str]:
    """Return Japanese string items contained in a dialogue entry's text field."""
    raw = entry.get("text", "")
    if isinstance(raw, str):
        return [raw]
    if isinstance(raw, list):
        out: list[str] = []
        for item in raw:
            if isinstance(item, str):
                out.append(item)
            elif isinstance(item, dict) and isinstance(item.get("text"), str):
                out.append(item["text"])
        return out
    return []


def validate_merged_character(
    character_id: str,
    base_char: dict,
    merged_char: dict,
    base_i18n: dict[str, dict[str, str]],
    merged_i18n: dict[str, dict[str, str]],
    ctx: BaseContext,
) -> None:
    """Validate post-merge character JSON and translations (FR-VAL-13..18)."""
    base_lines = base_char.get("lines", {})
    merged_lines = merged_char.get("lines", {})

    if list(merged_lines.keys())[: len(base_lines)] != list(base_lines.keys()):
        raise ValidationError(f"{character_id}: base dialogue key order was modified.")

    for key, base_entries in base_lines.items():
        if key not in merged_lines:
            raise ValidationError(f"{character_id}.{key}: missing base key after merge.")
        merged_entries = merged_lines[key]
        if len(merged_entries) < len(base_entries):
            raise ValidationError(f"{character_id}.{key}: base entries were removed.")

        for idx, base_entry in enumerate(base_entries):
            me = merged_entries[idx]
            for field, val in base_entry.items():
                if field == "text":
                    continue
                if me.get(field) != val:
                    raise ValidationError(f"{character_id}.{key}[{idx}]: base field {field!r} was modified.")
            base_texts = base_entry["text"] if isinstance(base_entry["text"], list) else [base_entry["text"]]
            merged_texts = me["text"] if isinstance(me["text"], list) else [me["text"]]
            if merged_texts[: len(base_texts)] != base_texts:
                raise ValidationError(f"{character_id}.{key}[{idx}]: base text variants were modified or reordered.")

    for key, entries in merged_lines.items():
        base_had_default = any(
            not e.get("tags") and not e.get("unless") and not e.get("once", False)
            for e in base_lines.get(key, [])
        )
        if base_had_default and not any(
            not e.get("tags") and not e.get("unless") and not e.get("once", False)
            for e in entries
        ):
            raise ValidationError(f"{character_id}.{key}: default tags:[] entry missing after merge.")

        seen_sigs: set[tuple] = set()
        for idx, e in enumerate(entries):
            if e.get("top", False) and not e.get("tags"):
                raise ValidationError(f"{character_id}.{key}[{idx}]: top=true with empty tags.")
            if "unless" in e and (not isinstance(e["unless"], list) or not e["unless"]):
                raise ValidationError(f"{character_id}.{key}[{idx}]: unless must be non-empty list when present.")
            if e.get("face") and str(e["face"]) not in ctx.expressions:
                raise ValidationError(f"{character_id}.{key}[{idx}]: unknown face {e['face']!r}.")

            sig = (
                tuple(sorted(str(t) for t in e.get("tags", []))),
                tuple(sorted(str(t) for t in e.get("unless", []))),
                bool(e.get("once", False)),
                bool(e.get("top", False)),
            )
            if sig in seen_sigs:
                raise ValidationError(
                    f"{character_id}.{key}[{idx}]: shadowed entry shares (tags, unless, once, top)={sig}."
                )
            seen_sigs.add(sig)

            items = entry_text_items(e)
            if len(items) != len(set(items)):
                raise ValidationError(f"{character_id}.{key}[{idx}]: duplicate Japanese text inside entry.")

    for loc in RELEASE_LOCALES:
        b_tbl = base_i18n.get(loc, {})
        m_tbl = merged_i18n.get(loc, {})
        for k, v in b_tbl.items():
            if m_tbl.get(k) != v:
                raise ValidationError(f"{character_id} i18n.{loc}: existing base translation modified for {k!r}.")
        for k, v in m_tbl.items():
            if not isinstance(v, str):
                raise ValidationError(f"{character_id} i18n.{loc}: non-string translation for {k!r}.")


def scan_no_llm_references(mod_root: str | pathlib.Path) -> list[str]:
    """Scan mod code, schemas, and CSVs for forbidden LLM/network references (FR-VAL-20/21)."""
    root = pathlib.Path(mod_root)
    violations: list[str] = []
    scan_dirs = ("tools", "schema", "src")
    scan_files = [root / "mod.json"]
    for sub in scan_dirs:
        sub_path = root / sub
        if sub_path.is_dir():
            for p in sorted(sub_path.rglob("*")):
                if p.is_file() and "__pycache__" not in p.parts:
                    scan_files.append(p)

    for file_path in scan_files:
        if not file_path.is_file():
            continue
        text = file_path.read_text(encoding="utf-8", errors="replace")
        for token in _FORBIDDEN_CODE_PATTERNS:
            if token in text:
                violations.append(f"{file_path.relative_to(root)}: forbidden reference {token!r}")
    return violations


def verify_pck_archive(
    pck_path: str | pathlib.Path,
    expected_paths: Iterable[str],
    expected_artifact_type: str | None = None,
    base_version: str | None = None,
) -> dict:
    """Re-read a generated PCK and verify contents, JSON validity, and manifest (FR-VAL-19)."""
    path = pathlib.Path(pck_path)
    entries = read_pck(path)
    actual = set(entries.keys())
    expected = set(expected_paths)
    if actual != expected:
        raise ValidationError(
            f"{path.name}: PCK contents mismatch.\n  expected={sorted(expected)}\n  actual={sorted(actual)}"
        )

    for res_path, blob in entries.items():
        if res_path.endswith(".json"):
            try:
                json.loads(blob.decode("utf-8"))
            except Exception as exc:
                raise ValidationError(f"{path.name}: invalid JSON at {res_path}: {exc}") from exc

    manifest = json.loads(entries["res://dialogue_variation/manifest.json"].decode("utf-8"))
    if expected_artifact_type and manifest.get("artifact_type") != expected_artifact_type:
        raise ValidationError(f"{path.name}: unexpected manifest artifact_type={manifest.get('artifact_type')!r}")

    if expected_artifact_type == "patch_chain" and base_version:
        parsed = parse_patch_filename(path.name)
        if parsed is None:
            raise ValidationError(f"{path.name}: invalid patch-chain filename.")
        if parsed[0] != base_version:
            raise ValidationError(f"{path.name}: from-version {parsed[0]!r} != base {base_version!r}")
        validate_patch_target(parsed[0], parsed[1])
        if not is_version(parsed[1]):
            raise ValidationError(f"{path.name}: invalid target version.")

    for blob in entries.values():
        text = blob.decode("utf-8", errors="ignore")
        for token in _FORBIDDEN_CODE_PATTERNS[:5]:
            if token in text:
                raise ValidationError(f"{path.name}: forbidden reference {token!r} found inside PCK.")

    return manifest


def validate_workspace(
    base_dir: str | pathlib.Path,
    mod_root: str | pathlib.Path,
    src_dir: str | pathlib.Path,
    characters: list[str] | None = None,
    allow_missing_translations: bool = False,
) -> tuple[BaseContext, dict[str, tuple[pathlib.Path, list[CsvRow]]], list[str]]:
    """Run pre-merge validation across mod tree and selected character CSVs."""
    mod = pathlib.Path(mod_root)
    src = pathlib.Path(src_dir)
    warnings: list[str] = []

    violations = scan_no_llm_references(mod)
    if violations:
        raise ValidationError("No-LLM boundary check failed:\n  " + "\n  ".join(violations))

    load_columns_schema(mod / "schema/columns.json")
    states = load_states_csv(mod / "schema/states.csv")
    ctx = load_base_context(base_dir, mod)

    mod_meta = json.loads((mod / "mod.json").read_text(encoding="utf-8"))
    recorded_fp = mod_meta.get("base_data_fingerprint", "")
    if recorded_fp and recorded_fp != ctx.fingerprint:
        warnings.append(
            f"Base data fingerprint differs from mod.json ({ctx.fingerprint[:12]} != {recorded_fp[:12]})."
        )

    char_dir = src / "characters"
    csv_files = sorted(char_dir.glob("*.csv"))
    if not csv_files:
        raise ValidationError(f"No character CSV files found in {char_dir}")

    selected = {c.lower() for c in characters} if characters else None
    parsed_by_char: dict[str, tuple[pathlib.Path, list[CsvRow]]] = {}

    for csv_file in csv_files:
        cid_hint = csv_file.stem.lower()
        if selected is not None and cid_hint not in selected:
            continue
        cid, rows, csv_warnings = parse_character_csv(
            csv_file,
            states=states,
            allow_missing_translations=allow_missing_translations,
        )
        warnings.extend(csv_warnings)
        base_char_path = pathlib.Path(base_dir) / "data/characters" / f"{cid}.json"
        if not base_char_path.is_file():
            raise ValidationError(f"Base character file not found: {base_char_path}")
        base_char = json.loads(base_char_path.read_text(encoding="utf-8"))
        base_i18n = {
            loc: json.loads((pathlib.Path(base_dir) / "data/i18n" / loc / "characters" / f"{cid}.json").read_text(encoding="utf-8"))
            for loc in RELEASE_LOCALES
            if (pathlib.Path(base_dir) / "data/i18n" / loc / "characters" / f"{cid}.json").is_file()
        }
        validate_character_rows(
            character_id=cid,
            rows=rows,
            base_char_data=base_char,
            base_i18n=base_i18n,
            ctx=ctx,
            allow_missing_translations=allow_missing_translations,
        )
        parsed_by_char[cid] = (csv_file, rows)

    if selected is not None:
        missing = sorted(selected - set(parsed_by_char.keys()))
        if missing:
            raise ValidationError(f"Requested characters not found in {char_dir}: {missing}")

    return ctx, parsed_by_char, warnings
