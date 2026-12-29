#!/usr/bin/env python3
"""ViceFix — SQLite FTS5 Master Indexer for GTA VI 1.0.2.1 Natives & 600K+ Assets.

Builds `%LOCALAPPDATA%/ViceFix-Workbench/catalog.db` (outside git) from:
  1. VISE's `profiles/natives.1.0.2.1.json` enriched with verified Luau signatures
     harvested across ViceFix `src/scripts/` and the local VISE runner SDK libraries.
  2. The GTA VI asset/animation/scenario/audio/script/ped/vehicle name dictionary
     (`%LOCALAPPDATA%/ViceFix-Workbench/data/names.txt`), pre-hashed with both
     JOAAT32 and Murmur3-64 (`name64`) for <1ms forward & reverse lookups.
"""
from __future__ import annotations

import argparse
import json
import os
import pathlib
import re
import sqlite3
import struct
import time


def joaat32(text: str) -> int:
    h = 0
    for b in text.lower().encode("utf-8", errors="ignore"):
        h = (h + b) & 0xFFFFFFFF
        h = (h + (h << 10)) & 0xFFFFFFFF
        h ^= h >> 6
    h = (h + (h << 3)) & 0xFFFFFFFF
    h ^= h >> 11
    h = (h + (h << 15)) & 0xFFFFFFFF
    return h


def mm3_64(text: str) -> int:
    """RAGE9 64-bit MurmurHash3 (seed=0, lowercase UTF-8, h1 output)."""
    data = text.lower().encode("utf-8", errors="ignore")
    length = len(data)
    h1 = 0
    h2 = 0
    c1 = 0x87C37B91114253D5
    c2 = 0x4CF5AD432745937F
    mask = 0xFFFFFFFFFFFFFFFF
    nblocks = length // 16
    for i in range(nblocks):
        k1, k2 = struct.unpack_from("<QQ", data, i * 16)
        k1 = (k1 * c1) & mask
        k1 = ((k1 << 31) | (k1 >> 33)) & mask
        k1 = (k1 * c2) & mask
        h1 ^= k1
        h1 = ((h1 << 27) | (h1 >> 37)) & mask
        h1 = (h1 + h2) & mask
        h1 = (h1 * 5 + 0x52DCE729) & mask

        k2 = (k2 * c2) & mask
        k2 = ((k2 << 33) | (k2 >> 31)) & mask
        k2 = (k2 * c1) & mask
        h2 ^= k2
        h2 = ((h2 << 31) | (h2 >> 33)) & mask
        h2 = (h2 + h1) & mask
        h2 = (h2 * 5 + 0x38495AB5) & mask

    tail = data[nblocks * 16 :]
    k1 = 0
    k2 = 0
    tlen = len(tail)
    for idx in range(tlen - 1, -1, -1):
        if idx >= 8:
            k2 ^= tail[idx] << ((idx - 8) * 8)
        else:
            k1 ^= tail[idx] << (idx * 8)
    if tlen > 8:
        k2 = (k2 * c2) & mask
        k2 = ((k2 << 33) | (k2 >> 31)) & mask
        k2 = (k2 * c1) & mask
        h2 ^= k2
    if tlen > 0:
        k1 = (k1 * c1) & mask
        k1 = ((k1 << 31) | (k1 >> 33)) & mask
        k1 = (k1 * c2) & mask
        h1 ^= k1

    h1 ^= length
    h2 ^= length
    h1 = (h1 + h2) & mask
    h2 = (h2 + h1) & mask
    h1 ^= h1 >> 33
    h1 = (h1 * 0xFF51AFD7ED558CCD) & mask
    h1 ^= h1 >> 33
    h1 = (h1 * 0xC4CEB9FE1A85EC53) & mask
    h1 ^= h1 >> 33
    h2 ^= h2 >> 33
    h2 = (h2 * 0xFF51AFD7ED558CCD) & mask
    h2 ^= h2 >> 33
    h2 = (h2 * 0xC4CEB9FE1A85EC53) & mask
    h2 ^= h2 >> 33
    return (h1 + h2) & mask


def classify_asset(name: str) -> str:
    lo = name.lower()
    if lo.endswith(".awc") or "sound" in lo or "speech" in lo or lo.startswith("sfx_") or "_vo_" in lo:
        return "audio"
    if "@" in lo or lo.startswith(("gameplay@", "ambient@", "cin@", "scripted@", "anim@")):
        return "anim"
    if lo.startswith(("prop_", "prefab_", "p_am_", "v_res_", "v_ilev_", "v_club_", "v_ret_")):
        return "prop"
    if lo.startswith(("int_", "mlo_", "milo_")) or "_int_" in lo or "_mlo" in lo:
        return "mlo_interior"
    if lo.startswith(("a_m_", "a_f_", "s_m_", "s_f_", "g_m_", "g_f_", "cs_", "ig_", "u_m_", "u_f_", "a_c_", "player_")):
        return "ped"
    if lo.startswith(("w_", "weapon_", "lo_")):
        return "weapon"
    if lo.startswith(("itemuse_", "world_human_", "prop_human_", "stand_", "sit_")):
        return "scenario"
    if lo.endswith((".zsc", ".ysc")) or lo.startswith(("am_", "fm_", "gb_", "sp_", "re_", "robbery")):
        return "script"
    if lo.endswith((".gfx", ".swf")) or "scaleform" in lo or "hud_" in lo:
        return "ui"
    if lo.endswith((".dgtex", ".dds", ".ytd", ".ztd")) or "_tex_" in lo:
        return "texture"
    if "/" in lo:
        return "path"
    return "other"


def harvest_verified_signatures(roots: list[pathlib.Path]) -> dict[str, set[str]]:
    sig_re = re.compile(r'["\']([A-Z0-9_]+::[A-Z0-9_]+)["\']\s*,\s*["\']([a-z0-9_,]*->[a-z0-9_,]*)["\']')
    out: dict[str, set[str]] = {}
    for root in roots:
        if not root.is_dir():
            continue
        for f in root.rglob("*.luau"):
            try:
                txt = f.read_text(encoding="utf-8", errors="ignore")
            except OSError:
                continue
            for m in sig_re.finditer(txt):
                out.setdefault(m.group(1), set()).add(m.group(2))
    return out


def default_workbench_dir() -> pathlib.Path:
    env = os.environ.get("VICEFIX_WORKBENCH")
    if env:
        return pathlib.Path(env)
    la = os.environ.get("LOCALAPPDATA") or str(pathlib.Path.home() / "AppData" / "Local")
    return pathlib.Path(la) / "ViceFix-Workbench"


def default_runner_dir() -> pathlib.Path:
    env = os.environ.get("VICEFIX_RUNNER_DIR")
    if env:
        return pathlib.Path(env)
    la = os.environ.get("LOCALAPPDATA") or str(pathlib.Path.home() / "AppData" / "Local")
    return pathlib.Path(la) / "larp-more-better" / "bin"


def build_catalog(
    repo_root: pathlib.Path,
    workbench_dir: pathlib.Path,
    runner_dir: pathlib.Path,
    names_path: pathlib.Path | None = None,
) -> pathlib.Path:
    t0 = time.time()
    workbench_dir.mkdir(parents=True, exist_ok=True)
    db_path = workbench_dir / "catalog.db"
    tmp_path = workbench_dir / "catalog.db.tmp"
    if tmp_path.exists():
        tmp_path.unlink()

    con = sqlite3.connect(str(tmp_path))
    cur = con.cursor()
    cur.executescript(
        """
        PRAGMA journal_mode = OFF;
        PRAGMA synchronous = OFF;
        PRAGMA temp_store = MEMORY;

        CREATE TABLE meta (
            key TEXT PRIMARY KEY,
            val TEXT NOT NULL
        );

        CREATE TABLE natives (
            id INTEGER PRIMARY KEY,
            namespace TEXT NOT NULL,
            name TEXT NOT NULL,
            full_name TEXT NOT NULL UNIQUE,
            hash64 TEXT NOT NULL,
            rva TEXT NOT NULL,
            rva_int INTEGER NOT NULL,
            verified_sigs TEXT NOT NULL
        );
        CREATE INDEX idx_natives_hash ON natives(hash64);
        CREATE INDEX idx_natives_rva ON natives(rva_int);
        CREATE VIRTUAL TABLE natives_fts USING fts5(
            namespace, name, full_name, verified_sigs,
            content='natives', content_rowid='id',
            tokenize='unicode61 tokenchars _'
        );

        CREATE TABLE assets (
            id INTEGER PRIMARY KEY,
            name TEXT NOT NULL,
            category TEXT NOT NULL,
            joaat32 TEXT NOT NULL,
            mm3_64 TEXT NOT NULL
        );
        CREATE INDEX idx_assets_joaat ON assets(joaat32);
        CREATE INDEX idx_assets_mm3 ON assets(mm3_64);
        CREATE INDEX idx_assets_cat ON assets(category);
        CREATE VIRTUAL TABLE assets_fts USING fts5(
            name, category,
            content='assets', content_rowid='id',
            tokenize='unicode61 tokenchars _'
        );
        """
    )

    # 1. Harvest verified VISE Luau signatures across ViceFix + runner SDK
    verified_sigs = harvest_verified_signatures(
        [repo_root / "src" / "scripts", runner_dir / "scripts" / "lib"]
    )

    # 2. Load GTA VI 1.0.2.1 natives profile
    nat_json = runner_dir / "profiles" / "natives.1.0.2.1.json"
    native_count = 0
    if nat_json.is_file():
        data = json.loads(nat_json.read_text(encoding="utf-8"))
        raw = data.get("natives", data) if isinstance(data, dict) else data
        entries: list[dict] = []
        if isinstance(raw, dict):
            for v in raw.values():
                if isinstance(v, list):
                    entries.extend(v)
                elif isinstance(v, dict):
                    entries.extend(v.values())
        elif isinstance(raw, list):
            entries = raw

        rows = []
        seen_names: set[str] = set()
        for n in entries:
            if not isinstance(n, dict) or not n.get("name"):
                continue
            full = str(n["name"])
            if full in seen_names:
                continue
            seen_names.add(full)
            if "::" in full:
                ns, short = full.split("::", 1)
            else:
                ns, short = "GLOBAL", full
            h64 = str(n.get("hash", "")).upper()
            rva_s = str(n.get("rva", "0x0")).upper()
            try:
                rva_i = int(rva_s, 16) if rva_s.startswith("0X") else int(rva_s)
            except ValueError:
                rva_i = 0
            sigs = "; ".join(sorted(verified_sigs.get(full, set())))
            rows.append((ns, short, full, h64, rva_s, rva_i, sigs))

        cur.executemany(
            "INSERT INTO natives(namespace, name, full_name, hash64, rva, rva_int, verified_sigs) VALUES (?,?,?,?,?,?,?)",
            rows,
        )
        cur.execute("INSERT INTO natives_fts(natives_fts) VALUES('rebuild')")
        native_count = len(rows)

    # 3. Load GTA VI asset dictionary (`names.txt`)
    npath = names_path or (workbench_dir / "data" / "names.txt")
    asset_count = 0
    if npath.is_file():
        batch: list[tuple[str, str, str, str]] = []
        seen_a: set[str] = set()
        with npath.open("r", encoding="utf-8", errors="ignore") as f:
            for line in f:
                s = line.strip()
                if not s or s.startswith("#") or len(s) > 220:
                    continue
                if s in seen_a:
                    continue
                seen_a.add(s)
                # Strip extension for RAGE9 name64 convention when path has an extension
                base_for_mm3 = s.rsplit(".", 1)[0] if ("." in s and "/" not in s.rsplit(".", 1)[1]) else s
                j32 = f"0x{joaat32(s):08X}"
                m64 = f"0x{mm3_64(base_for_mm3):016X}"
                batch.append((s, classify_asset(s), j32, m64))
                if len(batch) >= 25000:
                    cur.executemany(
                        "INSERT INTO assets(name, category, joaat32, mm3_64) VALUES (?,?,?,?)",
                        batch,
                    )
                    asset_count += len(batch)
                    batch.clear()
        if batch:
            cur.executemany(
                "INSERT INTO assets(name, category, joaat32, mm3_64) VALUES (?,?,?,?)",
                batch,
            )
            asset_count += len(batch)
        cur.execute("INSERT INTO assets_fts(assets_fts) VALUES('rebuild')")

    cur.executemany(
        "INSERT INTO meta(key, val) VALUES (?,?)",
        [
            ("built_at", time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())),
            ("native_count", str(native_count)),
            ("asset_count", str(asset_count)),
            ("verified_sig_count", str(len(verified_sigs))),
        ],
    )
    con.commit()
    con.close()

    if db_path.exists():
        db_path.unlink()
    tmp_path.replace(db_path)
    dt = time.time() - t0
    print(
        f"[ViceFix-RE] Built {db_path} in {dt:.1f}s: "
        f"{native_count:,} natives ({len(verified_sigs)} with verified Luau sigs), "
        f"{asset_count:,} GTA VI assets indexed."
    )
    return db_path


def main() -> int:
    ap = argparse.ArgumentParser(description="Build ViceFix SQLite FTS5 GTA VI 1.0.2.1 catalog.")
    ap.add_argument("--repo", type=pathlib.Path, default=pathlib.Path(__file__).resolve().parents[2])
    ap.add_argument("--workbench", type=pathlib.Path, default=default_workbench_dir())
    ap.add_argument("--runner", type=pathlib.Path, default=default_runner_dir())
    ap.add_argument("--names", type=pathlib.Path, default=None)
    args = ap.parse_args()
    build_catalog(args.repo, args.workbench, args.runner, args.names)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
