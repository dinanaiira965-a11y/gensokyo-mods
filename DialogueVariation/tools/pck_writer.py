"""Deterministic Godot 4 GDPC v2 overlay PCK writer and reader."""

from __future__ import annotations

import hashlib
import pathlib
import struct
from typing import Iterable, Mapping

MAGIC = b"GDPC"
PACK_VERSION = 2
PACK_REL_FILEBASE = 2
DEFAULT_ENGINE_VERSION = (4, 7, 2)
HEADER_FORMAT = "<4sIIIIIQ16I"
HEADER_SIZE = struct.calcsize(HEADER_FORMAT)
DATA_ALIGN = 32

FORBIDDEN_OVERLAY_BASENAMES = {"project.binary", "project.godot"}
FORBIDDEN_OVERLAY_SUFFIXES = (".gd", ".gdc", ".cs", ".gdextension", ".dll", ".so", ".dylib", ".exe", ".py", ".sh")


class PckError(ValueError):
    """Raised when PCK inputs or binary contents are invalid."""


def normalize_res_path(path: str) -> str:
    """Normalize an archive path into canonical res:// form."""
    cleaned = path.strip().replace("\\", "/")
    if cleaned.startswith("res://"):
        cleaned = cleaned[len("res://") :]
    cleaned = cleaned.lstrip("/")
    if not cleaned:
        raise PckError("Empty resource path is not allowed.")
    if ".." in cleaned.split("/"):
        raise PckError(f"Path traversal is not allowed in PCK entry: {path}")
    return f"res://{cleaned}"


def _align(value: int, align: int = DATA_ALIGN) -> int:
    return ((value + align - 1) // align) * align


def _pad_path(res_path: str) -> bytes:
    raw = res_path.encode("utf-8")
    padded_len = ((len(raw) + 4) // 4) * 4
    return raw.ljust(padded_len, b"\x00")


def _validate_overlay_entries(entries: list[tuple[str, bytes]]) -> None:
    seen: set[str] = set()
    for res_path, _ in entries:
        if res_path in seen:
            raise PckError(f"Duplicate PCK entry path: {res_path}")
        seen.add(res_path)
        rel = res_path[len("res://") :]
        basename = rel.rsplit("/", 1)[-1].lower()
        if basename in FORBIDDEN_OVERLAY_BASENAMES:
            raise PckError(f"Forbidden main-pack file in overlay PCK: {res_path}")
        if basename.endswith(FORBIDDEN_OVERLAY_SUFFIXES):
            raise PckError(f"Forbidden executable/script file in overlay PCK: {res_path}")


def pack_bytes(
    files: Mapping[str, bytes] | Iterable[tuple[str, bytes]],
    engine_version: tuple[int, int, int] = DEFAULT_ENGINE_VERSION,
    overlay_only: bool = True,
) -> bytes:
    """Build deterministic GDPC v2 archive bytes from (path, bytes) pairs."""
    items = files.items() if isinstance(files, Mapping) else files
    normalized = sorted(((normalize_res_path(p), bytes(data)) for p, data in items), key=lambda kv: kv[0])
    if overlay_only:
        _validate_overlay_entries(normalized)

    padded_paths = [_pad_path(p) for p, _ in normalized]
    dir_size = 4 + sum(4 + len(pp) + 8 + 8 + 16 + 4 for pp in padded_paths)
    file_base = _align(HEADER_SIZE + dir_size, DATA_ALIGN)

    payload_offsets: list[int] = []
    cursor = 0
    for _, data in normalized:
        payload_offsets.append(cursor)
        cursor = _align(cursor + len(data), DATA_ALIGN)

    major, minor, patch = engine_version
    out = bytearray()
    out += struct.pack(HEADER_FORMAT, MAGIC, PACK_VERSION, major, minor, patch, PACK_REL_FILEBASE, file_base, *([0] * 16))
    out += struct.pack("<I", len(normalized))

    for (res_path, data), pp, rel_ofs in zip(normalized, padded_paths, payload_offsets):
        md5 = hashlib.md5(data).digest()
        out += struct.pack("<I", len(pp))
        out += pp
        out += struct.pack("<QQ16sI", rel_ofs, len(data), md5, 0)

    if len(out) < file_base:
        out += b"\x00" * (file_base - len(out))

    for (_, data), rel_ofs in zip(normalized, payload_offsets):
        target_pos = file_base + rel_ofs
        if len(out) < target_pos:
            out += b"\x00" * (target_pos - len(out))
        out += data

    if cursor > 0:
        final_len = file_base + cursor
        if len(out) < final_len:
            out += b"\x00" * (final_len - len(out))

    return bytes(out)


def write_pck(
    out_path: str | pathlib.Path,
    files: Mapping[str, bytes] | Iterable[tuple[str, bytes]],
    engine_version: tuple[int, int, int] = DEFAULT_ENGINE_VERSION,
    overlay_only: bool = True,
) -> pathlib.Path:
    """Write a deterministic GDPC v2 archive to disk."""
    dest = pathlib.Path(out_path)
    dest.parent.mkdir(parents=True, exist_ok=True)
    blob = pack_bytes(files, engine_version=engine_version, overlay_only=overlay_only)
    dest.write_bytes(blob)
    return dest


def read_pck(pck_path: str | pathlib.Path) -> dict[str, bytes]:
    """Read and MD5-verify a GDPC v2 archive from disk."""
    raw = pathlib.Path(pck_path).read_bytes()
    if len(raw) < HEADER_SIZE + 4:
        raise PckError("PCK file is truncated.")

    magic, pack_version, _maj, _min, _pat, flags, file_base = struct.unpack("<4sIIIIIQ", raw[:32])
    if magic != MAGIC:
        raise PckError(f"Invalid PCK magic: {magic!r}")
    if pack_version != PACK_VERSION:
        raise PckError(f"Unsupported PCK version: {pack_version}")

    pos = HEADER_SIZE
    (file_count,) = struct.unpack("<I", raw[pos : pos + 4])
    pos += 4

    entries: dict[str, bytes] = {}
    for _ in range(file_count):
        (path_len,) = struct.unpack("<I", raw[pos : pos + 4])
        pos += 4
        raw_path = raw[pos : pos + path_len]
        pos += path_len
        res_path = raw_path.rstrip(b"\x00").decode("utf-8")
        ofs, size, expected_md5, entry_flags = struct.unpack("<QQ16sI", raw[pos : pos + 36])
        pos += 36
        if entry_flags & 1:
            raise PckError(f"Encrypted PCK entries are unsupported: {res_path}")
        abs_ofs = file_base + ofs
        data = raw[abs_ofs : abs_ofs + size]
        if len(data) != size:
            raise PckError(f"Truncated payload for {res_path}")
        if hashlib.md5(data).digest() != expected_md5:
            raise PckError(f"MD5 mismatch for {res_path}")
        entries[res_path] = data

    return entries
