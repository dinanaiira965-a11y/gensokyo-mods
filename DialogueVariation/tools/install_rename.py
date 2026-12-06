"""Optional installer/renamer that detects official patch target and emits <base>-<base>.1.pck."""

from __future__ import annotations

import argparse
import pathlib
import shutil
import sys

TOOLS_DIR = pathlib.Path(__file__).resolve().parent
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

from patch_chain import (  # noqa: E402
    PATCH_PREFIX,
    parse_patch_filename,
    patch_chain_filename,
    resolve_patch_chain,
)


def detect_effective_base_version(
    game_dir: str | pathlib.Path,
    exe_base_version: str,
    prefix: str = PATCH_PREFIX,
) -> str:
    """Walk official patches in game_dir (ignoring existing .1 mod bundles) to find current base version."""
    folder = pathlib.Path(game_dir)
    if not folder.is_dir():
        raise FileNotFoundError(f"Game directory not found: {folder}")

    official_files: list[str] = []
    for item in sorted(folder.iterdir()):
        if not item.is_file():
            continue
        parsed = parse_patch_filename(item.name, prefix=prefix)
        if parsed is None:
            continue
        from_v, to_v = parsed
        # Skip existing fail-safe mod bundles (<base>-<base>.1) when detecting official base.
        if to_v == f"{from_v}.1":
            continue
        official_files.append(item.name)

    chain = resolve_patch_chain(official_files, exe_base_version, prefix=prefix)
    if not chain:
        return exe_base_version
    last_parsed = parse_patch_filename(chain[-1], prefix=prefix)
    assert last_parsed is not None
    return last_parsed[1]


def install_bundle(
    source_pck: str | pathlib.Path,
    game_dir: str | pathlib.Path,
    exe_base_version: str,
    prefix: str = PATCH_PREFIX,
) -> pathlib.Path:
    """Copy a patch-chain bundle to game_dir using the detected fail-safe <base>-<base>.1 name."""
    src = pathlib.Path(source_pck)
    if not src.is_file():
        raise FileNotFoundError(f"Bundle PCK not found: {src}")
    dest_dir = pathlib.Path(game_dir)
    effective_base = detect_effective_base_version(dest_dir, exe_base_version, prefix=prefix)
    target_name = patch_chain_filename(effective_base, prefix=prefix)
    dest = dest_dir / target_name
    shutil.copy2(src, dest)
    return dest


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Install/rename DialogueVariation patch-chain PCK without modifying exe/official PCKs.")
    parser.add_argument("--bundle", required=True, help="Path to built patch-chain PCK.")
    parser.add_argument("--game-dir", required=True, help="Target game directory containing exe/official patches.")
    parser.add_argument("--exe-version", default="1.05", help="Base version embedded in the game executable (default: 1.05).")
    args = parser.parse_args(argv)

    dest = install_bundle(args.bundle, args.game_dir, args.exe_version)
    print(f"Installed bundle as {dest}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
