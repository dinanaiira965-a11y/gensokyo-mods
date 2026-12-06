"""Build tool for DialogueVariation: CSV -> validated merged JSON -> deterministic PCKs."""

from __future__ import annotations

import argparse
import copy
import hashlib
import json
import pathlib
import sys
from collections import OrderedDict
from typing import Any

TOOLS_DIR = pathlib.Path(__file__).resolve().parent
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

from csv_source import CsvRow  # noqa: E402
from patch_chain import micro_version_for, patch_chain_filename, read_project_version  # noqa: E402
from pck_writer import write_pck  # noqa: E402
from validate import (  # noqa: E402
    RELEASE_LOCALES,
    ValidationError,
    entry_text_items,
    validate_merged_character,
    validate_workspace,
    verify_pck_archive,
)

MOD_ROOT = TOOLS_DIR.parent


def deterministic_json_bytes(obj: Any) -> bytes:
    """Serialize JSON deterministically without timestamps or trailing variance."""
    return json.dumps(obj, ensure_ascii=False, separators=(",", ":")).encode("utf-8")


def base_entry_fingerprint(key: str, entry: dict) -> tuple:
    """Compute the exact condition fingerprint of an existing base dialogue entry."""
    return (
        key,
        tuple(sorted(str(t) for t in entry.get("tags", []))),
        tuple(sorted(str(t) for t in entry.get("unless", []))),
        str(entry.get("face", "")),
        bool(entry.get("once", False)),
        bool(entry.get("top", False)),
        bool(entry.get("mods", True)),
        bool(entry.get("night_invite", False)),
    )


def group_csv_rows(rows: list[CsvRow]) -> "OrderedDict[tuple, list[CsvRow]]":
    """Group CSV rows by condition fingerprint while preserving first-seen order."""
    groups: OrderedDict[tuple, list[CsvRow]] = OrderedDict()
    for row in rows:
        fp = row.fingerprint()
        groups.setdefault(fp, []).append(row)
    return groups


def _join_distinct_notes(rows: list[CsvRow]) -> str:
    notes: list[str] = []
    seen: set[str] = set()
    for r in rows:
        if r.note and r.note not in seen:
            seen.add(r.note)
            notes.append(r.note)
    return "\n".join(notes)


def merge_character(
    character_id: str,
    rows: list[CsvRow],
    base_char: dict,
    base_i18n: dict[str, dict[str, str]],
) -> tuple[dict, dict[str, dict[str, str]]]:
    """Merge grouped CSV variants into deep-copied character JSON and locale tables."""
    merged_char = copy.deepcopy(base_char)
    merged_i18n = {loc: copy.deepcopy(base_i18n.get(loc, {})) for loc in RELEASE_LOCALES}
    lines: dict[str, list[dict]] = merged_char.setdefault("lines", {})

    # Index existing base entries by fingerprint.
    fp_index: dict[tuple, list[dict]] = {}
    for key, entries in lines.items():
        for entry in entries:
            fp_index.setdefault(base_entry_fingerprint(key, entry), []).append(entry)

    groups = group_csv_rows(rows)
    for fp, group_rows in groups.items():
        key = group_rows[0].key
        new_ja_texts = [r.text_ja for r in group_rows]
        if len(new_ja_texts) != len(set(new_ja_texts)):
            raise ValidationError(f"{character_id}.{key}: duplicate text_ja inside CSV group for fingerprint {fp}.")

        matches = fp_index.get(fp, [])
        if len(matches) > 1:
            raise ValidationError(
                f"{character_id}.{key}: ambiguous base entry match ({len(matches)} matches) for fingerprint {fp}."
            )

        if len(matches) == 1:
            target = matches[0]
            existing_ja = set(entry_text_items(target))
            for txt in new_ja_texts:
                if txt in existing_ja:
                    raise ValidationError(
                        f"{character_id}.{key}: duplicate text_ja {txt!r} already exists in matched base entry."
                    )
            if isinstance(target["text"], str):
                target["text"] = [target["text"], *new_ja_texts]
            elif isinstance(target["text"], list):
                target["text"] = [*target["text"], *new_ja_texts]
            else:
                raise ValidationError(f"{character_id}.{key}: unsupported base 'text' type {type(target['text']).__name__}.")
        else:
            first = group_rows[0]
            new_entry: dict[str, Any] = {
                "tags": list(first.expanded_tags),
            }
            if first.unless:
                new_entry["unless"] = list(first.unless)
            new_entry["text"] = new_ja_texts[0] if len(new_ja_texts) == 1 else list(new_ja_texts)
            if first.face:
                new_entry["face"] = first.face
            joined_note = _join_distinct_notes(group_rows)
            if joined_note:
                new_entry["note"] = joined_note
            if first.once:
                new_entry["once"] = True
            if first.top:
                new_entry["top"] = True
            if not first.mods:
                new_entry["mods"] = False
            if first.night_invite:
                new_entry["night_invite"] = True
            lines.setdefault(key, []).append(new_entry)
            fp_index.setdefault(fp, []).append(new_entry)

        for r in group_rows:
            loc_map = {"en": r.text_en, "ko": r.text_ko, "zh_CN": r.text_zh_CN}
            for loc, val in loc_map.items():
                if val.strip():
                    merged_i18n[loc][r.text_ja] = val

    return merged_char, merged_i18n


def _build_manifest(
    mod_meta: dict,
    base_fp: str,
    base_version: str,
    artifact_type: str,
    characters: list[str],
    csv_files: dict[str, pathlib.Path],
    mod_root: pathlib.Path,
    patch_filename: str | None = None,
) -> dict:
    csv_hashes: dict[str, str] = {}
    csv_paths: list[str] = []
    for cid in sorted(characters):
        p = csv_files[cid]
        try:
            rel = p.resolve().relative_to(mod_root.resolve()).as_posix()
        except ValueError:
            rel = p.name
        csv_paths.append(rel)
        csv_hashes[rel] = hashlib.sha256(p.read_bytes()).hexdigest()

    manifest = {
        "mod_id": mod_meta["mod_id"],
        "mod_version": mod_meta["mod_version"],
        "schema_version": mod_meta["schema_version"],
        "base_game_version": base_version,
        "base_data_fingerprint": base_fp,
        "artifact_type": artifact_type,
        "characters": sorted(characters),
        "locales": list(mod_meta["locales"]),
        "source_csv_paths": csv_paths,
        "source_csv_sha256": csv_hashes,
    }
    if patch_filename is not None:
        manifest["patch_chain_filename"] = patch_filename
    return manifest


def run_build(
    base_dir: pathlib.Path,
    src_dir: pathlib.Path,
    out_dir: pathlib.Path,
    mod_root: pathlib.Path = MOD_ROOT,
    patch_base: str | None = None,
    characters: list[str] | None = None,
    validate_only: bool = False,
    no_patch_chain: bool = False,
    dev_mode: bool = False,
) -> dict:
    """Execute full validate -> merge -> pack -> verify pipeline."""
    mod_meta = json.loads((mod_root / "mod.json").read_text(encoding="utf-8"))
    ctx, parsed_by_char, warnings = validate_workspace(
        base_dir=base_dir,
        mod_root=mod_root,
        src_dir=src_dir,
        characters=characters,
        allow_missing_translations=dev_mode,
    )

    merged_outputs: dict[str, tuple[dict, dict[str, dict[str, str]]]] = {}
    for cid, (_csv_path, rows) in sorted(parsed_by_char.items()):
        base_char = json.loads((base_dir / "data/characters" / f"{cid}.json").read_text(encoding="utf-8"))
        base_i18n = {
            loc: json.loads((base_dir / "data/i18n" / loc / "characters" / f"{cid}.json").read_text(encoding="utf-8"))
            for loc in RELEASE_LOCALES
            if (base_dir / "data/i18n" / loc / "characters" / f"{cid}.json").is_file()
        }
        merged_char, merged_i18n = merge_character(cid, rows, base_char, base_i18n)
        validate_merged_character(cid, base_char, merged_char, base_i18n, merged_i18n, ctx)
        merged_outputs[cid] = (merged_char, merged_i18n)

    resolved_base_version = patch_base or read_project_version(base_dir)
    target_version = micro_version_for(resolved_base_version)
    bundle_name = patch_chain_filename(
        resolved_base_version,
        target_version=target_version,
        prefix=mod_meta.get("patch_prefix", "ふしだら幻想郷_patch_"),
    )

    result = {
        "warnings": warnings,
        "characters": sorted(merged_outputs.keys()),
        "base_version": resolved_base_version,
        "target_version": target_version,
        "canonical_pcks": [],
        "patch_chain_pck": None,
    }

    if validate_only:
        return result

    out_dir.mkdir(parents=True, exist_ok=True)
    csv_map = {cid: p for cid, (p, _rows) in parsed_by_char.items()}
    combined_files: dict[str, bytes] = {}

    for cid, (merged_char, merged_i18n) in sorted(merged_outputs.items()):
        char_files: dict[str, bytes] = {
            f"res://data/characters/{cid}.json": deterministic_json_bytes(merged_char),
        }
        for loc in RELEASE_LOCALES:
            char_files[f"res://data/i18n/{loc}/characters/{cid}.json"] = deterministic_json_bytes(merged_i18n[loc])

        combined_files.update(char_files)

        canonical_manifest = _build_manifest(
            mod_meta=mod_meta,
            base_fp=ctx.fingerprint,
            base_version=resolved_base_version,
            artifact_type="canonical_heroine",
            characters=[cid],
            csv_files=csv_map,
            mod_root=mod_root,
        )
        canonical_files = dict(char_files)
        canonical_files["res://dialogue_variation/manifest.json"] = deterministic_json_bytes(canonical_manifest)

        canonical_path = out_dir / f"heroine_states_{cid}.pck"
        write_pck(canonical_path, canonical_files)
        verify_pck_archive(canonical_path, canonical_files.keys(), expected_artifact_type="canonical_heroine")
        result["canonical_pcks"].append(canonical_path)

    if not no_patch_chain:
        bundle_manifest = _build_manifest(
            mod_meta=mod_meta,
            base_fp=ctx.fingerprint,
            base_version=resolved_base_version,
            artifact_type="patch_chain",
            characters=sorted(merged_outputs.keys()),
            csv_files=csv_map,
            mod_root=mod_root,
            patch_filename=bundle_name,
        )
        bundle_files = dict(combined_files)
        bundle_files["res://dialogue_variation/manifest.json"] = deterministic_json_bytes(bundle_manifest)

        bundle_path = out_dir / bundle_name
        write_pck(bundle_path, bundle_files)
        verify_pck_archive(
            bundle_path,
            bundle_files.keys(),
            expected_artifact_type="patch_chain",
            base_version=resolved_base_version,
        )
        result["patch_chain_pck"] = bundle_path

    return result


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Build DialogueVariation static PCK packages.")
    parser.add_argument("--base", required=True, help="Path to recovered-project base directory.")
    parser.add_argument("--src", default="src", help="Path to CSV source directory (default: src).")
    parser.add_argument("--out", default="dist", help="Output directory for PCK artifacts (default: dist).")
    parser.add_argument("--patch-base", default=None, help="Override base game version for patch-chain PCK.")
    parser.add_argument("--character", action="append", default=None, help="Filter character id (repeatable).")
    parser.add_argument("--validate-only", action="store_true", help="Run validation and merge checks without packing.")
    parser.add_argument("--no-patch-chain", action="store_true", help="Emit canonical per-heroine PCKs only.")
    parser.add_argument("--dev", action="store_true", help="Allow missing non-Japanese translations with warnings.")
    args = parser.parse_args(argv)

    base_dir = pathlib.Path(args.base).resolve()
    src_arg = pathlib.Path(args.src)
    src_dir = src_arg if src_arg.is_absolute() else (MOD_ROOT / src_arg).resolve()
    out_arg = pathlib.Path(args.out)
    out_dir = out_arg if out_arg.is_absolute() else (MOD_ROOT / out_arg).resolve()

    chars: list[str] | None = None
    if args.character:
        chars = []
        for item in args.character:
            chars.extend(part.strip() for part in item.split(",") if part.strip())

    summary = run_build(
        base_dir=base_dir,
        src_dir=src_dir,
        out_dir=out_dir,
        mod_root=MOD_ROOT,
        patch_base=args.patch_base,
        characters=chars,
        validate_only=args.validate_only,
        no_patch_chain=args.no_patch_chain,
        dev_mode=args.dev,
    )

    for w in summary["warnings"]:
        print(f"WARNING: {w}", file=sys.stderr)
    print(f"Validated characters: {', '.join(summary['characters'])}")
    if not args.validate_only:
        for pck in summary["canonical_pcks"]:
            print(f"Built canonical PCK: {pck}")
        if summary["patch_chain_pck"]:
            print(f"Built patch-chain PCK: {summary['patch_chain_pck']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
