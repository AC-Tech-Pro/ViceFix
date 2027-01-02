"""Build an offline Windows preview from tracked runtime sources and original add-ons only."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import struct
import subprocess
import urllib.request
import zipfile

ROOT = Path(__file__).resolve().parents[2]
VISE = "VISE-Runner-Bundle-1.3.0-windows-x64"
SHA = "49ea7d9f6d7b7adf117540a9e1c7b546777c50f61d78fe4215be695ae043d5cf"
RUNTIME = {"xinput1_4.dll", "ViceHook.dll", "vise_core.dll", "vise-bundle.json", "vise.ini",
           "plugins/vise-luau.asi", "plugins/vise-vfs.asi", "plugins/vise-menu.asi",
           "plugins/vise-textures.asi", "plugins/vise-mnk.asi", "plugins/vise_table_merge.dll",
           "profiles/1.0.2.1.json", "profiles/natives.1.0.2.1.json"}
PLUGINS = ("NativeQuit.asi", "NativeFirstPerson.asi", "classic_mode_vise.asi",
           "boat-dealer-helper.asi", "mod_manager_bridge.asi", "vicefix_coop.asi",
           "vicefix_phone.asi", "vicefix_phone_host.exe")


def require(ok, why):
    if not ok:
        raise ValueError(why)


def types(raw, models):
    """Write a fresh CMapTypes with only our archetypes, no unreferenced stock blocks."""
    base = 0x50000000
    s = raw[16:]
    def u16(at): return struct.unpack_from("<H", s, at)[0]
    def ptr(at): return struct.unpack_from("<Q", s, at)[0]
    def locate(p):
        block = (p & 0xfffff) - 1
        require(0 <= block < u16(76), "bad block")
        return ptr(ptr(56) - base + 16 * block + 8) - base + (p >> 20)

    a = locate(ptr(32)) + 24
    count = u16(a + 8)
    require(count == len(models), "type count mismatch")
    items = bytearray()
    seen = set()
    for i in range(count):
        at = locate(ptr(locate(ptr(a)) + 8 * i))
        name = ptr(at + 8)
        require(name in models and name not in seen and ptr(at + 32) == name, "foreign archetype")
        require(s[at+144:at+160] == bytes(16), "unexpected extensions")
        seen.add(name)
        items.extend(s[at:at+184])

    # Page descriptor, two format declarations and three blocks (root, list, items).
    root, arch = 0xd98bb561, 0x82d6fc83
    out = bytearray(240)
    struct.pack_into("<Q8s", out, 8, base+96, b"0DRPz\0\0\0")
    struct.pack_into("<QQQQ", out, 32, 1, base+128, 0, base+192)
    struct.pack_into("<HHH", out, 72, 2, 0, 3)
    out[104] = 1
    for i, kind in enumerate((root, arch)):
        meta = next(q for q in range(ptr(40)-base, ptr(40)-base + u16(72)*32, 32)
                    if struct.unpack_from("<I", s, q)[0] == kind)
        pos = 128 + 32*i
        out[pos:pos+32] = s[meta:meta+32]
        desc = ptr(meta+16)-base
        struct.pack_into("<Q", out, pos+16, base+len(out))
        out.extend(s[desc:desc+16*u16(meta+30)])
    header = bytearray(80)
    struct.pack_into("<QHH", header, 24, 2, count, count)
    indices = b"".join(struct.pack("<Q", 3 | (i*184 << 20)) for i in range(count))
    for i, (kind, data) in enumerate([(root, header), (7, indices), (arch, items)]):
        struct.pack_into("<IIQ", out, 192+16*i, kind, len(data), base+len(out))
        out.extend(data)
        out.extend(bytes(-len(out) % 16))
    require(len(out) < 65536, "unexpected type page count")
    return struct.pack("<4I", 0x38435352, 0x1f03, len(out), 3) + out


def add_stream(files, subdir, label, prefix, expected):
    path = ROOT / "build" / subdir
    meta = json.loads((path / "manifest.json").read_bytes())
    models = meta["models"]
    require(len(models) == expected and (label != "casino" or meta.get("pier")), "wrong stream")
    tex = list((path / "textures" / ("vicefix_" + label)).glob("*.dgtex"))
    require(len(tex) == meta["textures"], "wrong texture set")
    for file in tex:
        require(re.fullmatch(r"vf_" + prefix + r"_[a-z_0-9]+\.dgtex", file.name), "unknown texture")
        files["mods/textures/vicefix_" + label + "/" + file.name] = file.read_bytes()
    addon = path / "stream/addon"
    groups = {}
    for name, item in models.items():
        m_pref = {"casino": "cas", "boards": "board", "offices": "off"}[label]
        require(re.fullmatch(r"vf_" + m_pref + r"_[a-z0-9_]+", name), "unknown model")
        data = (addon / (name + ".zdr")).read_bytes()
        require(data[:4] == b"RSC8" and len(data) == item["bytes"], "wrong mesh")
        # Replace the compiler's diagnostic template label in the format header.
        for old in (b"prop_am_sign_no_smoking_01a.#dr", b"prefab_am_concrete_base_01.#dr"):
            data = data.replace(old, (name.encode()[:len(old)-5]+b".#dr").ljust(len(old), b"\0"))
        files["mods/stream/addon/" + name + ".zdr"] = data
        if label == "offices":
            group = {"visual": "vf_off_vis", "collision": "vf_off_col"}[item.get("kind")]
        else:
            group = {"visual": "vf_cas_vis", "collision": "vf_cas_col", None: "vf_boards"}[item.get("kind")]
        groups.setdefault(group, set()).add(int(item["hash64"], 16))
    for group, hashes in groups.items():
        name = group + "_types.ztyp"
        files["mods/stream/addon/" + name] = types((addon / name).read_bytes(), hashes)


def pack(vise, out):
    if not vise.exists():
        url = f"https://github.com/letilav0/VISE/releases/download/v1.3.0/{VISE}.zip"
        with urllib.request.urlopen(url, timeout=90) as response:
            vise.write_bytes(response.read())
    require(hashlib.sha256(vise.read_bytes()).hexdigest() == SHA, "VISE archive SHA-256 mismatch")
    files = {}
    with zipfile.ZipFile(vise) as z:
        for entry in z.namelist():
            name = entry.removeprefix(VISE + "/")
            if name in RUNTIME or re.fullmatch(r"(scripts/lib/[\w.-]+\.(luau|png)|plugins/locales/[\w-]+\.json|licenses/[\w.-]+\.txt)", name):
                files[name] = z.read(entry)
    require(RUNTIME <= files.keys(), "VISE incomplete")
    files["vise.ini"] += b"\r\n[luau]\r\nmax_scripts = 64\r\n"
    for name in PLUGINS:
        files["plugins/" + name] = (ROOT / "build/plugins" / name).read_bytes()

    # No runner input or broad release_out/build copy. Only versioned, player-facing sources.
    tracked = subprocess.check_output(["git", "ls-files", "-z", "src"], cwd=ROOT).decode().split("\0")
    for source in tracked:
        target = None
        if source.startswith("src/scripts/") and source.endswith(".luau"):
            target = source[4:]
        elif source.startswith("src/configs/") and source.endswith((".ini", ".json")):
            target = "plugins/" + source[12:]
        elif source.startswith("src/assets/icons/") and source.endswith(".png"):
            target = "scripts/leonida_icons/" + Path(source).name
        elif source.startswith("src/assets/voices/") and source.endswith(".wav"):
            target = "scripts/leonida_voices/" + Path(source).name
        elif re.fullmatch(r"src/phone/apps/(sunshine|leonida-(realty|motors|aviation|marine))/[\w./-]+\.(png|html|json|jpg)", source):
            target = "scripts/real_garages_phone/" + source[10:]
        if target:
            require(target not in files, "collision " + target)
            data = (ROOT / source).read_bytes()
            if target.endswith("/leonida_casino_catalog.luau"):
                require(data.count(b"CasinoCatalog.PIER = false") == 1, "venue configuration")
                data = data.replace(b"CasinoCatalog.PIER = false", b"CasinoCatalog.PIER = true")
            files[target] = data
    for doc in ("LICENSE", "THIRD_PARTY_NOTICES.md", "third_party/vise-sdk/LICENSE",
                "src/plugins/native_first_person/LICENSE", "src/plugins/native_quit/LICENSE",
                "src/plugins/native_quit/THIRD-PARTY.txt", "src/plugins/classic_mode_vise/LICENSE"):
        files["licenses/VicePlus/" + doc] = (ROOT / doc).read_bytes()
    for must in ["plugins/approved_sources.json", "scripts/real_garages_phone/apps/sunshine/index.html",
                 "scripts/real_garages_phone/apps/leonida-realty/index.html",
                 "scripts/leonida_casino.luau", "scripts/lib/leonida_storage.luau", "scripts/lib/ui_kit.luau"]:
        require(must in files, "missing " + must)
    add_stream(files, "pier", "casino", "cas", 134)
    add_stream(files, "board_stream", "boards", "brd", 3)
    add_stream(files, "office_stream", "offices", "off", 12)
    require(len(files) == len(set(k.lower() for k in files)), "case collision")
    with zipfile.ZipFile(out, "w") as z:
        for name, data in sorted(files.items()):
            require(not re.search(r"(\.\.|\.data/|\.rpf|\.zmap|\.zbn|lab_agent|~|:|\\)", name, re.I), "unsafe path " + name)
            require(not re.search(rb"[A-Z]:[\\/]Users[\\/](?!Public|Default|<)", data, re.I), "personal path in " + name)
            z.writestr(zipfile.ZipInfo(name), data, compress_type=zipfile.ZIP_DEFLATED, compresslevel=6)
    print(f"Packed {len(files)} files ({out.stat().st_size:,} bytes)")


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("--vise", type=Path, default=ROOT / "build" / (VISE + ".zip"))
    p.add_argument("--out", type=Path, default=ROOT / "build/preview.zip")
    args = p.parse_args()
    pack(args.vise, args.out)
