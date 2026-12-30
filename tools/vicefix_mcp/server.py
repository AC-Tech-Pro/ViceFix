#!/usr/bin/env python3
"""ViceFix Engine MCP Server (`vicefix-engine`).

Purpose-built Model Context Protocol (stdio) reverse-engineering, RAGE9 asset,
crash analysis, build/validation, and live GTA VI 1.0.2.1 engine inspection server
for long-term ViceFix development.

Zero hardcoded personal paths: configured via environment variables with safe
standard defaults:
  - VICEFIX_ROOT       (default: repo root two levels above this file)
  - VICEFIX_WORKBENCH  (default: %LOCALAPPDATA%/ViceFix-Workbench)
  - VICEFIX_RUNNER_DIR (default: %LOCALAPPDATA%/larp-more-better/bin)
  - VICEFIX_GAME_DIR   (default: C:/Games/Rockstar Games/Grand Theft Auto VI/Game)
"""
from __future__ import annotations

import json
import os
import pathlib
import re
import shutil
import sqlite3
import struct
import subprocess
import time
import uuid
from typing import Any

from capstone import CS_ARCH_X86, CS_MODE_64, Cs
from mcp.server.fastmcp import FastMCP

# Local hash helpers
import sys

HERE = pathlib.Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))
from build_index import joaat32, mm3_64  # noqa: E402

REPO_ROOT = pathlib.Path(os.environ.get("VICEFIX_ROOT") or HERE.parents[1])
_LA = os.environ.get("LOCALAPPDATA") or str(pathlib.Path.home() / "AppData" / "Local")
WORKBENCH_DIR = pathlib.Path(os.environ.get("VICEFIX_WORKBENCH") or (pathlib.Path(_LA) / "ViceFix-Workbench"))
RUNNER_DIR = pathlib.Path(os.environ.get("VICEFIX_RUNNER_DIR") or (pathlib.Path(_LA) / "larp-more-better" / "bin"))
GAME_DIR = pathlib.Path(
    os.environ.get("VICEFIX_GAME_DIR") or r"C:\Games\Rockstar Games\Grand Theft Auto VI\Game"
)
GAME_EXE = GAME_DIR / "game_scarlett_master.exe"
CATALOG_DB = WORKBENCH_DIR / "catalog.db"

mcp = FastMCP("vicefix-engine")


# ---------------------------------------------------------------------------
# Cached PE Section Table + RVA->Name map for instant binary RE
# ---------------------------------------------------------------------------
_PE_SECS: list[tuple[str, int, int, int, int]] | None = None
_RVA_TO_NATIVE: dict[int, str] | None = None


def _get_db() -> sqlite3.Connection:
    if not CATALOG_DB.is_file():
        raise RuntimeError(
            f"Catalog database not found at {CATALOG_DB}. "
            f"Run: python {HERE / 'build_index.py'}"
        )
    con = sqlite3.connect(f"file:{CATALOG_DB}?mode=ro", uri=True)
    con.row_factory = sqlite3.Row
    return con


def _load_pe_sections() -> list[tuple[str, int, int, int, int]]:
    global _PE_SECS
    if _PE_SECS is not None:
        return _PE_SECS
    if not GAME_EXE.is_file():
        raise RuntimeError(f"GTA VI executable not found at {GAME_EXE}")
    with GAME_EXE.open("rb") as f:
        f.seek(0x3C)
        pe_off = struct.unpack("<I", f.read(4))[0]
        f.seek(pe_off + 6)
        nsec = struct.unpack("<H", f.read(2))[0]
        f.seek(pe_off + 20)
        opt_sz = struct.unpack("<H", f.read(2))[0]
        f.seek(pe_off + 24 + opt_sz)
        secs: list[tuple[str, int, int, int, int]] = []
        for _ in range(nsec):
            hdr = f.read(40)
            name = hdr[:8].rstrip(b"\x00").decode("ascii", "ignore")
            vsize, va, rsize, roff = struct.unpack("<4I", hdr[8:24])
            secs.append((name, va, vsize, roff, rsize))
    _PE_SECS = secs
    return secs


def _rva_to_file_off(rva: int) -> int | None:
    for _, va, vsize, roff, rsize in _load_pe_sections():
        if va <= rva < va + max(vsize, rsize):
            off = roff + (rva - va)
            if rva - va < rsize:
                return off
    return None


def _load_rva_native_map() -> dict[int, str]:
    global _RVA_TO_NATIVE
    if _RVA_TO_NATIVE is not None:
        return _RVA_TO_NATIVE
    mp: dict[int, str] = {}
    if CATALOG_DB.is_file():
        con = _get_db()
        try:
            for row in con.execute("SELECT rva_int, full_name FROM natives WHERE rva_int > 0"):
                mp[int(row["rva_int"])] = str(row["full_name"])
        finally:
            con.close()
    _RVA_TO_NATIVE = mp
    return mp


def _read_exe_cstring(f, rva: int) -> str | None:
    off = _rva_to_file_off(rva)
    if off is None:
        return None
    f.seek(off)
    raw = f.read(96)
    if not raw:
        return None
    # Try printable ASCII
    nul = raw.find(b"\x00")
    s_bytes = raw[:nul] if nul != -1 else raw
    if len(s_bytes) >= 4 and all(0x20 <= b < 0x7F for b in s_bytes):
        return s_bytes.decode("ascii")
    # Try UTF-16LE
    if len(raw) >= 8 and raw[1] == 0 and raw[3] == 0 and 0x20 <= raw[0] < 0x7F:
        chars = []
        for i in range(0, len(raw) - 1, 2):
            c = raw[i] | (raw[i + 1] << 8)
            if c == 0:
                break
            if 0x20 <= c < 0x7F:
                chars.append(chr(c))
            else:
                return None
        if len(chars) >= 4:
            return "L" + "".join(chars)
    return None


def _disasm_rva_internal(rva: int, count: int = 48) -> dict[str, Any]:
    off = _rva_to_file_off(rva)
    if off is None:
        return {"error": f"RVA 0x{rva:X} does not map into any PE section of {GAME_EXE.name}"}
    count = max(4, min(count, 200))
    nat_map = _load_rva_native_map()
    md = Cs(CS_ARCH_X86, CS_MODE_64)
    md.detail = False
    lines: list[str] = []
    with GAME_EXE.open("rb") as f:
        f.seek(off)
        code = f.read(count * 15)
        rip_re = re.compile(r"\[rip ([+-]) 0x([0-9a-fA-F]+)\]")
        for idx, insn in enumerate(md.disasm(code, rva)):
            if idx >= count:
                break
            note = ""
            # Annotate direct call/jmp targets
            if insn.mnemonic in ("call", "jmp") and insn.op_str.startswith("0x"):
                try:
                    tgt = int(insn.op_str, 16)
                    if tgt in nat_map:
                        note = f"  ; -> {nat_map[tgt]}"
                except ValueError:
                    pass
            # Annotate RIP-relative string or native pointer
            m = rip_re.search(insn.op_str)
            if m:
                delta = int(m.group(2), 16)
                tgt = (insn.address + insn.size + delta) if m.group(1) == "+" else (insn.address + insn.size - delta)
                s = _read_exe_cstring(f, tgt)
                if s:
                    note = f'  ; @0x{tgt:X} "{s}"'
                elif tgt in nat_map:
                    note = f"  ; @0x{tgt:X} {nat_map[tgt]}"
                else:
                    note = f"  ; @0x{tgt:X}"
            lines.append(f"0x{insn.address:08X}:  {insn.mnemonic:<9s} {insn.op_str}{note}")
            if insn.mnemonic == "int3" and idx > 4:
                break
    return {
        "rva": f"0x{rva:08X}",
        "file_offset": f"0x{off:08X}",
        "native_at_rva": nat_map.get(rva, ""),
        "instructions": lines,
    }


def _fts_query(raw: str) -> str:
    tokens = [re.sub(r'[^A-Za-z0-9_]', '', t) for t in raw.strip().split() if t.strip()]
    tokens = [t for t in tokens if t]
    if not tokens:
        return ""
    return " AND ".join(f'"{t}"*' for t in tokens)


# ---------------------------------------------------------------------------
# MCP Tools
# ---------------------------------------------------------------------------
@mcp.tool()
def gtavi_search_natives(query: str, namespace: str = "", limit: int = 25) -> str:
    """Search all GTA VI 1.0.2.1 natives by keyword/namespace; returns hash64, RVA, and verified Luau signatures."""
    limit = max(1, min(limit, 100))
    con = _get_db()
    try:
        q_fts = _fts_query(query)
        rows = []
        if q_fts:
            sql = """
                SELECT n.full_name, n.hash64, n.rva, n.verified_sigs
                FROM natives_fts f
                JOIN natives n ON n.id = f.rowid
                WHERE natives_fts MATCH ?
            """
            params: list[Any] = [q_fts]
            if namespace:
                sql += " AND UPPER(n.namespace) = UPPER(?)"
                params.append(namespace)
            sql += " LIMIT ?"
            params.append(limit)
            rows = [dict(r) for r in con.execute(sql, params)]
        if not rows:
            # Multi-token substring fallback (matches words anywhere inside snake_case names!)
            toks = [t for t in query.strip().split() if t]
            conds = ["full_name LIKE ?" for _ in toks]
            params = [f"%{t}%" for t in toks]
            if namespace:
                conds.append("UPPER(namespace) = UPPER(?)")
                params.append(namespace)
            sql = "SELECT full_name, hash64, rva, verified_sigs FROM natives"
            if conds:
                sql += " WHERE " + " AND ".join(conds)
            sql += " ORDER BY full_name LIMIT ?"
            params.append(limit)
            rows = [dict(r) for r in con.execute(sql, params)]
        return json.dumps({"count": len(rows), "natives": rows}, indent=2)
    finally:
        con.close()


@mcp.tool()
def gtavi_search_assets(query: str, category: str = "", limit: int = 30) -> str:
    """Search 600K+ GTA VI asset names (prop, mlo_interior, ped, vehicle, weapon, anim, scenario, audio, script, ui, texture) with precomputed JOAAT32 & Murmur3-64 hashes."""
    limit = max(1, min(limit, 100))
    con = _get_db()
    try:
        q_fts = _fts_query(query)
        rows = []
        if q_fts:
            sql = """
                SELECT a.name, a.category, a.joaat32, a.mm3_64
                FROM assets_fts f
                JOIN assets a ON a.id = f.rowid
                WHERE assets_fts MATCH ?
            """
            params: list[Any] = [q_fts]
            if category:
                sql += " AND a.category = ?"
                params.append(category.lower())
            sql += " LIMIT ?"
            params.append(limit)
            rows = [dict(r) for r in con.execute(sql, params)]
        if not rows:
            toks = [t for t in query.strip().split() if t]
            conds = ["name LIKE ?" for _ in toks]
            params = [f"%{t}%" for t in toks]
            if category:
                conds.append("category = ?")
                params.append(category.lower())
            sql = "SELECT name, category, joaat32, mm3_64 FROM assets"
            if conds:
                sql += " WHERE " + " AND ".join(conds)
            sql += " LIMIT ?"
            params.append(limit)
            rows = [dict(r) for r in con.execute(sql, params)]
        return json.dumps({"count": len(rows), "assets": rows}, indent=2)
    finally:
        con.close()


@mcp.tool()
def gtavi_hash_lookup(value: str) -> str:
    """Bidirectional GTA VI hash oracle: pass text to compute JOAAT32 + Murmur3-64, or pass a 0x... hex hash to resolve matching Rockstar asset names & natives."""
    v = value.strip()
    out: dict[str, Any] = {"input": v}
    if re.fullmatch(r"(0[xX])?[0-9a-fA-F]{8,16}", v):
        raw = v[2:] if v.lower().startswith("0x") else v
        h_upper = "0x" + raw.upper()
        con = _get_db()
        try:
            if len(raw) <= 8:
                h32 = f"0x{int(raw, 16):08X}"
                out["joaat32_matches"] = [
                    dict(r)
                    for r in con.execute(
                        "SELECT name, category, joaat32, mm3_64 FROM assets WHERE joaat32 = ? LIMIT 25", (h32,)
                    )
                ]
            else:
                h64 = f"0x{int(raw, 16):016X}"
                out["mm3_64_matches"] = [
                    dict(r)
                    for r in con.execute(
                        "SELECT name, category, joaat32, mm3_64 FROM assets WHERE mm3_64 = ? LIMIT 25", (h64,)
                    )
                ]
                out["native_matches"] = [
                    dict(r)
                    for r in con.execute(
                        "SELECT full_name, hash64, rva, verified_sigs FROM natives WHERE hash64 = ? LIMIT 10", (h64,)
                    )
                ]
        finally:
            con.close()
    else:
        base_mm3 = v.rsplit(".", 1)[0] if ("." in v and "/" not in v.rsplit(".", 1)[1]) else v
        out["joaat32"] = f"0x{joaat32(v):08X}"
        out["mm3_64"] = f"0x{mm3_64(base_mm3):016X}"
    return json.dumps(out, indent=2)


@mcp.tool()
def gtavi_disasm(target: str, count: int = 48) -> str:
    """Disassemble x86-64 instructions directly from game_scarlett_master.exe using Capstone with automatic RIP-relative string and native-call annotation. `target` may be a native name (e.g. 'MISC::_START_POOL_TABLE_SIMULATION') or hex RVA (e.g. '0x0CB5A5B')."""
    t = target.strip()
    rva: int | None = None
    if re.fullmatch(r"(0[xX])?[0-9a-fA-F]{4,10}", t):
        rva = int(t, 16)
    else:
        con = _get_db()
        try:
            row = con.execute(
                "SELECT full_name, rva_int FROM natives WHERE UPPER(full_name) = UPPER(?) OR UPPER(name) = UPPER(?) LIMIT 1",
                (t, t),
            ).fetchone()
            if row:
                rva = int(row["rva_int"])
        finally:
            con.close()
    if rva is None or rva <= 0:
        return json.dumps({"error": f"Could not resolve target '{target}' to a valid RVA."})
    return json.dumps(_disasm_rva_internal(rva, count), indent=2)


@mcp.tool()
def gtavi_aob_scan(pattern: str, section: str = ".text", max_hits: int = 15) -> str:
    """Scan game_scarlett_master.exe for an x86-64 byte pattern with '??' wildcards (e.g. '48 8B 05 ?? ?? ?? ?? 48 85 C0') and return matching RVAs."""
    toks = pattern.strip().split()
    if len(toks) < 3:
        return json.dumps({"error": "Pattern must contain at least 3 bytes."})
    regex_parts = []
    for tok in toks:
        if tok in ("?", "??"):
            regex_parts.append(b".")
        else:
            regex_parts.append(re.escape(bytes([int(tok, 16)])))
    rx = re.compile(b"".join(regex_parts), re.DOTALL)
    secs = _load_pe_sections()
    hits: list[str] = []
    max_hits = max(1, min(max_hits, 60))
    with GAME_EXE.open("rb") as f:
        for name, va, _, roff, rsize in secs:
            if section and name.lower() != section.lower():
                continue
            f.seek(roff)
            buf = f.read(rsize)
            for m in rx.finditer(buf):
                hits.append(f"0x{va + m.start():08X}")
                if len(hits) >= max_hits:
                    break
            if len(hits) >= max_hits:
                break
    return json.dumps({"pattern": pattern, "section": section, "count": len(hits), "rvas": hits}, indent=2)


@mcp.tool()
def gtavi_search_exe_strings(query: str, limit: int = 40) -> str:
    """Search printable ASCII strings inside game_scarlett_master.exe (.rdata/.data) and return matching strings with exact RVAs."""
    if len(query.strip()) < 3:
        return json.dumps({"error": "Query must be at least 3 characters."})
    rx = re.compile(query.encode("ascii", errors="ignore"), re.IGNORECASE)
    secs = _load_pe_sections()
    limit = max(1, min(limit, 100))
    results: list[dict[str, str]] = []
    with GAME_EXE.open("rb") as f:
        for name, va, _, roff, rsize in secs:
            if name.lower() not in (".rdata", ".data", ".text"):
                continue
            f.seek(roff)
            buf = f.read(rsize)
            for m in rx.finditer(buf):
                pos = m.start()
                s0 = pos
                while s0 > 0 and pos - s0 < 120 and 0x20 <= buf[s0 - 1] < 0x7F:
                    s0 -= 1
                s1 = m.end()
                while s1 < len(buf) and s1 - pos < 160 and 0x20 <= buf[s1] < 0x7F:
                    s1 += 1
                text = buf[s0:s1].decode("ascii", "ignore")
                results.append({"rva": f"0x{va + s0:08X}", "section": name, "string": text})
                if len(results) >= limit:
                    break
            if len(results) >= limit:
                break
    return json.dumps({"count": len(results), "hits": results}, indent=2)


@mcp.tool()
def gtavi_inspect_crash(which: str = "latest") -> str:
    """Inspect the latest GTA VI / larp crash (`play.log` + `*.crash.log`) and automatically disassemble top crash stack RVAs with Capstone."""
    lmb = RUNNER_DIR.parent
    play_log = lmb / "logs" / "play.log"
    out: dict[str, Any] = {"play_log": str(play_log)}

    rvas: list[int] = []
    if play_log.is_file():
        lines = play_log.read_text(encoding="utf-8", errors="ignore").splitlines()
        exc_idx = -1
        for i in range(len(lines) - 1, -1, -1):
            if "unhandled exception" in lines[i].lower() or "first-chance exception" in lines[i].lower():
                exc_idx = i
                break
        if exc_idx != -1:
            snippet = lines[max(0, exc_idx - 2) : min(len(lines), exc_idx + 18)]
            out["exception_trace"] = snippet
            for ln in snippet:
                m = re.search(r"larp-image-[0-9a-f]+\.dll\+0x([0-9a-fA-F]+)", ln)
                if m:
                    r = int(m.group(1), 16)
                    if r not in rvas:
                        rvas.append(r)

    crash_dir = lmb / "data" / "7952987A" / "temp"
    if crash_dir.is_dir():
        logs = sorted(crash_dir.glob("*.crash.log"), key=lambda p: p.stat().st_mtime, reverse=True)
        if logs:
            out["latest_crash_log"] = str(logs[0])
            out["crash_summary"] = logs[0].read_text(encoding="utf-8", errors="ignore")[:2400]

    disasms = []
    for r in rvas[:3]:
        disasms.append(_disasm_rva_internal(r, 24))
    out["top_frame_disasm"] = disasms
    return json.dumps(out, indent=2)


@mcp.tool()
def gtavi_inspect_zdr(path: str) -> str:
    """Inspect a RAGE9 RSC8 resource file (.zdr, .ztyp, .zbn, .zmap, .dgtex) returning header flags, page sizes, and bounds when available."""
    p = pathlib.Path(path)
    if not p.is_file():
        return json.dumps({"error": f"File not found: {p}"})
    raw = p.read_bytes()
    if len(raw) < 16:
        return json.dumps({"error": "File smaller than 16 bytes."})
    magic = raw[:4]
    ver, sys_f, gfx_f = struct.unpack_from("<3I", raw, 4)
    info: dict[str, Any] = {
        "file": str(p),
        "bytes": len(raw),
        "magic": magic.decode("ascii", "replace"),
        "version": ver,
        "sys_flags": f"0x{sys_f:08X}",
        "gfx_flags": f"0x{gfx_f:08X}",
    }
    # If RSC8 .zdr/.zbn/.ztyp, also run vise-upstream zmap_inspect if present
    zmi = WORKBENCH_DIR / "vise-upstream" / "scripts" / "stream-map" / "zmap_inspect.py"
    if zmi.is_file() and p.suffix.lower() in (".zdr", ".zbn", ".ztyp", ".zmap"):
        try:
            res = subprocess.run(
                [sys.executable, str(zmi), str(p)],
                capture_output=True,
                text=True,
                timeout=10,
            )
            if res.stdout.strip():
                info["zmap_inspect"] = res.stdout.strip()[:1600]
        except Exception as e:
            info["zmap_inspect_err"] = str(e)
    return json.dumps(info, indent=2)


@mcp.tool()
def gtavi_rizin_cmd(cmd: str, target_rva: str = "", file_path: str = "") -> str:
    """Run a headless Rizin (rizin -q -c ...) analysis command on game_scarlett_master.exe or any extracted binary."""
    rz = shutil.which("rizin")
    if not rz:
        for cand in (
            pathlib.Path(r"C:\Program Files\Rizin\bin\rizin.exe"),
            pathlib.Path(r"C:\Program Files (x86)\Rizin\bin\rizin.exe"),
        ):
            if cand.is_file():
                rz = str(cand)
                break
    if not rz:
        return json.dumps({"error": "rizin executable not found on PATH or standard install locations."})
    target = pathlib.Path(file_path) if file_path else GAME_EXE
    if not target.is_file():
        return json.dumps({"error": f"Target binary not found: {target}"})
    full_cmd = f"s 0x140000000 + {target_rva}; {cmd}" if target_rva else cmd
    res = subprocess.run(
        [rz, "-q", "-e", "bin.relocs.apply=false", "-e", "scr.color=0", "-c", full_cmd, str(target)],
        capture_output=True,
        text=True,
        timeout=30,
    )
    return json.dumps(
        {
            "exit_code": res.returncode,
            "stdout": res.stdout[-8000:],
            "stderr": res.stderr[-2000:],
        },
        indent=2,
    )


def _find_ghidra_headless() -> pathlib.Path | None:
    env_home = os.environ.get("GHIDRA_HOME")
    cands: list[pathlib.Path] = []
    if env_home:
        cands.append(pathlib.Path(env_home) / "support" / "analyzeHeadless.bat")
    gh_root = pathlib.Path(r"C:\tools\ghidra")
    if gh_root.is_dir():
        for d in sorted(gh_root.glob("ghidra_*_PUBLIC"), reverse=True):
            cands.append(d / "support" / "analyzeHeadless.bat")
    for c in cands:
        if c.is_file():
            return c
    return None


@mcp.tool()
def gtavi_ghidra_decompile(target: str, file_path: str = "", run_full_analysis: bool = False) -> str:
    """Decompile a GTA VI 1.0.2.1 native handler or hex RVA straight to C pseudo-code using headless Ghidra (persistent project cached in %LOCALAPPDATA%/ViceFix-Workbench/ghidra_proj)."""
    headless = _find_ghidra_headless()
    if headless is None:
        return json.dumps({"error": "Ghidra analyzeHeadless.bat not found. Set GHIDRA_HOME or install into C:\\tools\\ghidra."})

    t = target.strip()
    rva: int | None = None
    if re.fullmatch(r"(0[xX])?[0-9a-fA-F]{4,10}", t):
        rva = int(t, 16)
    else:
        con = _get_db()
        try:
            row = con.execute(
                "SELECT full_name, rva_int FROM natives WHERE UPPER(full_name) = UPPER(?) OR UPPER(name) = UPPER(?) LIMIT 1",
                (t, t),
            ).fetchone()
            if row:
                rva = int(row["rva_int"])
        finally:
            con.close()
    if rva is None or rva <= 0:
        return json.dumps({"error": f"Could not resolve target '{target}' to a valid RVA."})

    bin_path = pathlib.Path(file_path) if file_path else GAME_EXE
    if not bin_path.is_file():
        return json.dumps({"error": f"Target binary not found: {bin_path}"})

    proj_dir = WORKBENCH_DIR / "ghidra_proj"
    proj_dir.mkdir(parents=True, exist_ok=True)
    proj_name = "vicefix_re"
    prog_name = bin_path.name
    gpr = proj_dir / f"{proj_name}.gpr"
    rep_dir = proj_dir / f"{proj_name}.rep"
    already_imported = gpr.is_file() and rep_dir.is_dir() and any(rep_dir.rglob("*.prp"))

    out_c = proj_dir / f"decomp_{rva:08X}_{uuid.uuid4().hex[:6]}.c"
    argv = [str(headless), str(proj_dir), proj_name]
    if already_imported:
        argv += ["-process", prog_name, "-noanalysis"]
    else:
        argv += ["-import", str(bin_path)]
        if not run_full_analysis:
            argv.append("-noanalysis")
    argv += [
        "-scriptPath", str(HERE),
        "-postScript", "GhidraDecompile.java", f"0x{rva:X}", str(out_c),
    ]

    env = os.environ.copy()
    if "JAVA_HOME" not in env:
        for jdk in sorted(pathlib.Path(r"C:\Program Files\Microsoft").glob("jdk-21*"), reverse=True):
            env["JAVA_HOME"] = str(jdk)
            break

    r = subprocess.run(argv, capture_output=True, text=True, timeout=300, env=env)
    code_c = ""
    if out_c.is_file():
        code_c = out_c.read_text(encoding="utf-8", errors="ignore")
        try:
            out_c.unlink()
        except OSError:
            pass

    return json.dumps(
        {
            "ok": bool(code_c) and r.returncode == 0,
            "rva": f"0x{rva:08X}",
            "target": target,
            "c_code": code_c,
            "exit_code": r.returncode,
            "stderr_tail": r.stderr[-1000:] if not code_c else "",
        },
        indent=2,
    )


@mcp.tool()
def vicefix_build_validate(
    build_plugins: bool = True,
    run_rust_tests: bool = False,
    validate: bool = True,
    deploy: bool = False,
) -> str:
    """Run ViceFix plugin builds, Rust unit tests, 5/5 validation gates, and optional deployment to the local GTA VI runner."""
    steps: list[tuple[str, list[str]]] = []
    if build_plugins:
        steps.append(("build_plugins", ["pwsh", "-ExecutionPolicy", "Bypass", "-File", str(REPO_ROOT / "tools" / "build-plugins.ps1")]))
    if run_rust_tests:
        for crate in ("classic_mode_vise", "native_first_person", "native_quit"):
            manifest = REPO_ROOT / "src" / "plugins" / crate / "Cargo.toml"
            steps.append((f"cargo_test_{crate}", ["cargo", "test", "--manifest-path", str(manifest)]))
    if validate:
        steps.append(("validate", ["pwsh", "-ExecutionPolicy", "Bypass", "-File", str(REPO_ROOT / "tools" / "validate.ps1")]))
    if deploy:
        steps.append(("deploy", ["pwsh", "-ExecutionPolicy", "Bypass", "-File", str(REPO_ROOT / "tools" / "deploy-to-runner.ps1")]))

    report: list[dict[str, Any]] = []
    for name, argv in steps:
        r = subprocess.run(argv, cwd=str(REPO_ROOT), capture_output=True, text=True, timeout=180)
        report.append(
            {
                "step": name,
                "exit_code": r.returncode,
                "stdout": r.stdout[-3500:],
                "stderr": r.stderr[-1500:],
            }
        )
        if r.returncode != 0:
            break
    return json.dumps({"ok": all(x["exit_code"] == 0 for x in report), "steps": report}, indent=2)


def _exec_live_luau(luau_body: str, timeout_s: float = 5.0) -> dict[str, Any]:
    """Run a transient dev Luau snippet via VISE's live directory watcher and return captured log output."""
    scripts_dir = RUNNER_DIR / "scripts"
    vise_log = RUNNER_DIR / "vise.log"
    if not scripts_dir.is_dir():
        return {"error": f"VISE runner scripts directory not found: {scripts_dir}"}
    req_id = uuid.uuid4().hex[:10]
    marker = f"[VF_REPL:{req_id}]"
    start_pos = vise_log.stat().st_size if vise_log.is_file() else 0

    tmp_script = scripts_dir / "_vicefix_live_repl.luau"
    wrapped = (
        "--!strict\n"
        "-- Auto-generated transient ViceFix Live REPL probe (auto-deleted after execution)\n"
        "local _done = false\n"
        "vise.on_tick(function()\n"
        "  if _done then return end\n"
        "  _done = true\n"
        "  local _ok, _res = pcall(function()\n"
        f"{luau_body}\n"
        "  end)\n"
        f'  vise.log("{marker} " .. (if _ok then tostring(_res) else ("ERR:" .. tostring(_res))))\n'
        "end)\n"
    )
    tmp_script.write_text(wrapped, encoding="utf-8")
    deadline = time.time() + max(1.0, min(timeout_s, 15.0))
    found_line: str | None = None
    try:
        while time.time() < deadline:
            if vise_log.is_file():
                with vise_log.open("r", encoding="utf-8", errors="ignore") as f:
                    f.seek(start_pos)
                    for line in f:
                        if marker in line:
                            found_line = line.split(marker, 1)[1].strip()
                            break
            if found_line is not None:
                break
            time.sleep(0.12)
    finally:
        if tmp_script.exists():
            try:
                tmp_script.unlink()
            except OSError:
                pass

    if found_line is None:
        return {"error": "Timed out waiting for GTA VI / VISE live script tick (is GTA VI running and out of loading screen?)."}
    return {"ok": not found_line.startswith("ERR:"), "output": found_line}


@mcp.tool()
def vicefix_live_exec(luau_code: str, timeout_s: float = 5.0) -> str:
    """Execute a transient Luau snippet inside the currently running GTA VI 1.0.2.1 instance and return its return value. Must `return <string>` to report structured data."""
    return json.dumps(_exec_live_luau(luau_code, timeout_s), indent=2)


@mcp.tool()
def vicefix_live_inspect(what: str = "player") -> str:
    """Inspect live state inside running GTA VI: 'player', 'interior', 'robbery_sites', or 'camera'."""
    w = what.strip().lower()
    if w == "player":
        code = """
local ped = vise.native.call("PLAYER::PLAYER_PED_ID", "->h")
local x, y, z = vise.native.call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
local h = vise.native.call("ENTITY::GET_ENTITY_HEADING", "h->f32", ped)
local int_id = vise.native.call("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", ped)
local hp = vise.native.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped)
local bm = vise.native.call("VISE::_ADD_CASH", "u32,i64->i64", 0x545AA73A, 0)
local wl = vise.native.call("VISE::_ADD_CASH", "u32,i64->i64", 0x96F2DE61, 0)
return string.format('{"x":%.3f,"y":%.3f,"z":%.3f,"heading":%.4f,"interior":%d,"health":%d,"buckme":%d,"wallet":%d}',
    x or 0, y or 0, z or 0, h or 0, int_id or 0, hp or 0, bm or 0, wl or 0)
"""
    elif w == "camera":
        code = """
local x, y, z = vise.native.call("CAM::GET_GAMEPLAY_CAM_COORD", "->v3")
local rx, ry, rz = vise.native.call("CAM::GET_GAMEPLAY_CAM_ROT", "i32->v3", 2)
local fov = vise.native.call("CAM::GET_GAMEPLAY_CAM_FOV", "->f32")
return string.format('{"x":%.3f,"y":%.3f,"z":%.3f,"pitch":%.2f,"roll":%.2f,"yaw":%.2f,"fov":%.1f}',
    x or 0, y or 0, z or 0, rx or 0, ry or 0, rz or 0, fov or 0)
"""
    elif w == "robbery_sites":
        code = """
local ok, cnt = pcall(vise.native.call, "SCRIPT::_GET_LOADED_ROBBERY_SITE_COUNT", "->i32")
return string.format('{"ok":%s,"loaded_robbery_sites":%s}', tostring(ok), tostring(cnt))
"""
    elif w == "interior":
        code = """
local ped = vise.native.call("PLAYER::PLAYER_PED_ID", "->h")
local x, y, z = vise.native.call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
local int_e = vise.native.call("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", ped)
local int_c = vise.native.call("INTERIOR::GET_INTERIOR_AT_COORDS", "v3->i32", x, y, z)
local room = vise.native.call("INTERIOR::GET_ROOM_KEY_FROM_ENTITY", "h->u32", ped)
return string.format('{"x":%.2f,"y":%.2f,"z":%.2f,"entity_interior":%d,"coords_interior":%d,"room_key":"0x%08X"}',
    x or 0, y or 0, z or 0, int_e or 0, int_c or 0, room or 0)
"""
    else:
        return json.dumps({"error": "Supported targets: 'player', 'interior', 'camera', 'robbery_sites'."})
    return json.dumps(_exec_live_luau(code, 5.0), indent=2)


@mcp.tool()
def vicefix_live_screenshot(name: str = "capture.png", keys: str = "") -> str:
    """Capture a live screenshot from running GTA VI. Uses zero-focus background pipe (`\\\\.\\pipe\\ViceFixLab`) automatically when lab mode is active; falls back to gta_helper.ps1 only when keys are requested outside lab mode."""
    cap_dir = WORKBENCH_DIR / "captures"
    cap_dir.mkdir(parents=True, exist_ok=True)
    safe_name = re.sub(r"[^A-Za-z0-9._-]", "_", name)
    if not safe_name.lower().endswith(".png"):
        safe_name += ".png"
    out_file = cap_dir / safe_name

    # Prefer zero-focus background capture via ViceFix Lab pipe whenever active!
    if not keys:
        lab_py = REPO_ROOT / "tools" / "lab" / "vicefix_lab.py"
        if lab_py.is_file():
            try:
                sys.path.insert(0, str(lab_py.parent))
                import vicefix_lab  # type: ignore
                r_pipe = vicefix_lab.pipe_rpc({"cmd": "capture", "path": str(out_file)}, timeout_s=2.0)
                if r_pipe.get("ok") and out_file.is_file():
                    return json.dumps({"ok": True, "mode": "background_pipe", "path": str(out_file), "w": r_pipe.get("w"), "h": r_pipe.get("h")}, indent=2)
            except Exception:
                pass

    helper = WORKBENCH_DIR / "bin" / "gta_helper.ps1"
    if not helper.is_file():
        return json.dumps({"error": f"Screenshot helper not found at {helper}"})
    argv = ["pwsh", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(helper), "-Action", "capture" if keys else "capture_bg", "-OutFile", str(out_file)]
    if keys:
        argv += ["-Keys", keys]
    r = subprocess.run(argv, capture_output=True, text=True, timeout=20)
    return json.dumps(
        {
            "ok": r.returncode == 0 and out_file.is_file(),
            "path": str(out_file),
            "stdout": r.stdout.strip(),
            "stderr": r.stderr.strip(),
        },
        indent=2,
    )


@mcp.tool()
def vicefix_lab_headless(rebuild: bool = False, input_mode: str = "kbm") -> str:
    """Run the 100% headless zero-GTA-VI ViceFix UI & Subsystem Lab (`vicefix_headless_lab.exe`). Renders Settings, Achievements, Mods Browser, Discovery Card, and Achievement Toast at 16:9 & 21:9 with automated layout/hardware assertions in ~1.5s."""
    sys.path.insert(0, str(REPO_ROOT / "tools" / "lab"))
    import vicefix_lab  # type: ignore
    return json.dumps(vicefix_lab.run_headless(rebuild=rebuild, input_mode=input_mode), indent=2)


@mcp.tool()
def vicefix_lab_rpc(command_json: str, timeout_s: float = 8.0) -> str:
    """Send a zero-focus programmatic RPC command directly into running GTA VI over `\\\\.\\pipe\\ViceFixLab` (`ping`, `capture`, `ui`, `pause`, `phone`, `control`, `focus`, `discovery`, `world`, `window`)."""
    sys.path.insert(0, str(REPO_ROOT / "tools" / "lab"))
    import vicefix_lab  # type: ignore
    payload = json.loads(command_json)
    return json.dumps(vicefix_lab.pipe_rpc(payload, timeout_s=timeout_s), indent=2)


@mcp.tool()
def vicefix_lab_session(action: str = "run_all_list4", background: bool = True, mute_audio: bool = True) -> str:
    """Control silent zero-focus GTA VI background test sessions: 'run_all_list4' (boot->suite->stop), 'start', 'suite_list4', or 'stop'."""
    sys.path.insert(0, str(REPO_ROOT / "tools" / "lab"))
    import vicefix_lab  # type: ignore
    act = action.strip().lower()
    if act == "run_all_list4":
        return json.dumps(vicefix_lab.run_all_suite("list4", background=background, mute=mute_audio), indent=2)
    if act == "start":
        return json.dumps(vicefix_lab.start_background_game(background=background, mute=mute_audio), indent=2)
    if act == "stop":
        return json.dumps(vicefix_lab.stop_background_game(), indent=2)
    if act == "suite_list4":
        return json.dumps(vicefix_lab.run_suite_list4(), indent=2)
    return json.dumps({"ok": False, "error": "Supported actions: 'run_all_list4', 'start', 'suite_list4', 'stop'"})


if __name__ == "__main__":
    mcp.run()
