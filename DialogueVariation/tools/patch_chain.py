"""PatchLoader version parsing, micro-version naming, and chain simulation."""

from __future__ import annotations

import pathlib
import re

PATCH_PREFIX = "ふしだら幻想郷_patch_"
PATCH_EXT = ".pck"
PROJECT_VERSION_RE = re.compile(r'^config/version="([^"]+)"\s*$', re.M)


class PatchChainError(ValueError):
    """Raised when patch-chain versioning or naming rules are violated."""


def is_version(version: str) -> bool:
    """Return True if version consists of dot-separated integers (matching PatchLoader)."""
    if not version:
        return False
    parts = version.split(".")
    return all(part.isdigit() for part in parts)


def version_numbers(version: str) -> tuple[int, ...]:
    """Convert dotted version string to integer tuple (matching PatchLoader._numbers)."""
    if not is_version(version):
        raise PatchChainError(f"Invalid version string: {version!r}")
    return tuple(int(part) for part in version.split("."))


def parse_patch_filename(filename: str, prefix: str = PATCH_PREFIX) -> tuple[str, str] | None:
    """Parse '<prefix><from>-<to>.pck' into (from_version, to_version), or None."""
    name = pathlib.Path(filename).name
    if not name.startswith(prefix) or not name.endswith(PATCH_EXT):
        return None
    body = name[len(prefix) : len(name) - len(PATCH_EXT)]
    parts = body.split("-")
    if len(parts) != 2 or not is_version(parts[0]) or not is_version(parts[1]):
        return None
    return parts[0], parts[1]


def pick_patch(files: list[str], base_version: str, prefix: str = PATCH_PREFIX) -> str:
    """Select the highest-'to' patch whose 'from' matches base_version (matching PatchLoader.pick)."""
    best = ""
    best_to: tuple[int, ...] = ()
    base_nums = version_numbers(base_version)
    for fname in files:
        parsed = parse_patch_filename(fname, prefix=prefix)
        if parsed is None or parsed[0] != base_version:
            continue
        to_nums = version_numbers(parsed[1])
        if to_nums > base_nums and (not best or to_nums > best_to):
            best = pathlib.Path(fname).name
            best_to = to_nums
    return best


def resolve_patch_chain(files: list[str], exe_base_version: str, prefix: str = PATCH_PREFIX) -> list[str]:
    """Simulate PatchLoader.chain(files, base_version)."""
    out: list[str] = []
    cur = exe_base_version
    while True:
        chosen = pick_patch(files, cur, prefix=prefix)
        if not chosen:
            break
        out.append(chosen)
        parsed = parse_patch_filename(chosen, prefix=prefix)
        assert parsed is not None
        cur = parsed[1]
    return out


def micro_version_for(base_version: str) -> str:
    """Return the fail-safe micro-version '<base>.1' and assert ordering."""
    if not is_version(base_version):
        raise PatchChainError(f"Unsupported base version for micro-versioning: {base_version!r}")
    target = f"{base_version}.1"
    if not (version_numbers(target) > version_numbers(base_version)):
        raise PatchChainError(f"Micro-version {target} does not sort after {base_version}")
    return target


def validate_patch_target(base_version: str, target_version: str) -> None:
    """Ensure target_version is strictly the fail-safe '<base>.1' micro-version."""
    expected = micro_version_for(base_version)
    if target_version != expected:
        raise PatchChainError(
            f"Patch-chain target {target_version!r} is forbidden; must be fail-safe micro-version {expected!r} "
            f"(never <base>-<next>)."
        )


def patch_chain_filename(base_version: str, target_version: str | None = None, prefix: str = PATCH_PREFIX) -> str:
    """Build the v1 patch-chain filename 'ふしだら幻想郷_patch_<base>-<base>.1.pck'."""
    target = micro_version_for(base_version) if target_version is None else target_version
    validate_patch_target(base_version, target)
    return f"{prefix}{base_version}-{target}{PATCH_EXT}"


def read_project_version(base_dir: str | pathlib.Path) -> str:
    """Read application/config/version from project.godot."""
    project_godot = pathlib.Path(base_dir) / "project.godot"
    if not project_godot.is_file():
        raise PatchChainError(f"project.godot not found in {base_dir}")
    text = project_godot.read_text(encoding="utf-8")
    match = PROJECT_VERSION_RE.search(text)
    if not match:
        raise PatchChainError(f"application/config/version not found in {project_godot}")
    ver = match.group(1).strip()
    if not is_version(ver):
        raise PatchChainError(f"Non-numeric project version {ver!r} in {project_godot}")
    return ver
