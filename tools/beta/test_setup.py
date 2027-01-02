"""Exercise the actual embedded setup offline on a disposable Windows runner."""
from pathlib import Path
import hashlib
import json
import os
import struct
import subprocess
import sys
import tempfile
import zipfile


def snapshot(root):
    return {p.relative_to(root).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest()
            for p in root.rglob("*") if p.is_file()}


def test(setup):
    with tempfile.TemporaryDirectory(prefix="VicePlus beta ") as d:
        root = Path(d)
        runner = root / "larp-more-better"
        other = root / "victory"
        game = root / "Game"
        bin_dir = runner / "bin"
        for path in [bin_dir, other / "bin", game]:
            path.mkdir(parents=True)
        (bin_dir / "larp.exe").write_bytes(b"fixture")
        (other / "bin/victory.exe").write_bytes(b"fixture")
        (runner / "lmb.toml").write_text("game_dir = " + json.dumps(str(game)))
        (game / "levels.rpf").write_bytes(b"fixture")
        (game/"data/ttdb/props").mkdir(parents=True)
        (game/"data/ttdb/props/ttdb_props_3_3.ttpf").write_bytes(b"fixture")
        image = game / "game_scarlett_master.exe"
        image.write_bytes(b"not a game")
        save = runner / "data/7952987A/saves/SARC0001/story.sav"
        save.parent.mkdir(parents=True)
        save.write_bytes(os.urandom(512))
        (save.parents[2] / "settings.ini").write_text("keep my graphics")
        (bin_dir / "plugins").mkdir()
        (bin_dir / "plugins/another_mod.asi").write_bytes(b"preexisting")
        receipt = bin_dir / ".vicefix-beta.json"

        def run(*cmd, stdin="", fail=False):
            r = subprocess.run([setup, *cmd], text=True, input=stdin, stdout=subprocess.PIPE,
                               stderr=subprocess.STDOUT, timeout=60, cwd=root, errors="replace",
                               env={**os.environ, "LOCALAPPDATA": d})
            assert (r.returncode != 0) == fail, (cmd, r.stdout)
            return r.stdout

        install = ["install", "--runner", str(runner), "--yes"]
        verify = ["verify", "--runner", str(runner)]
        remove = ["remove", "--runner", str(runner), "--yes"]
        before = snapshot(root)
        run(*install, fail=True)
        assert snapshot(root) == before
        image.write_bytes(b"MZ"+bytes(58)+struct.pack("<I",64)+b"PE\0\0"+bytes(4)
                          +struct.pack("<I",0x6af783d4)+bytes(12))
        before = snapshot(root)
        run(stdin="1\nn\n")
        assert snapshot(root) == before
        wrong = bin_dir / "xinput1_4.dll"
        wrong.write_bytes(b"another loader")
        run(*install, fail=True)
        assert wrong.read_bytes() == b"another loader" and not receipt.exists()
        wrong.unlink()
        assert snapshot(root) == before
        print("PASS invalid game, cancellation, conflicting loader, no partial writes")
        run(stdin="1\ny\n")
        assert receipt.exists()
        assert len(json.loads(receipt.read_text())["created"]) > 400
        for name, digest in before.items():
            assert hashlib.sha256((root / name).read_bytes()).hexdigest() == digest
        backups = list((root/"VicePlus/backups/pre-install-saves").glob("*.zip"))
        assert len(backups) == 1
        with zipfile.ZipFile(backups[0]) as z:
            assert z.read("SARC0001/story.sav") == save.read_bytes()
        assert len(snapshot(other)) == 1
        assert len(snapshot(game)) == 3
        assert (bin_dir / "game-dir.txt").read_text() == str(game)
        config = bin_dir / "plugins/mod_manager_bridge.ini"
        assert "auto_sync_saves = 0" in config.read_text()
        assert not (bin_dir / "scripts/_vicefix_lab_agent.luau").exists()
        assert not any(p.suffix.lower() in {".rpf",".zbn",".zmap",".ttf"} for p in bin_dir.rglob("*"))
        run(*verify)
        print("PASS install, selected runner only, verified backup, no game writes, save sync off")
        cfg = config.read_bytes()
        config.write_bytes(cfg+b"\n; keep me")
        plugin = bin_dir / "plugins/mod_manager_bridge.asi"
        original = plugin.read_bytes()
        plugin.unlink()
        run(*verify, fail=True)
        run(*install)
        assert plugin.read_bytes() == original and config.read_bytes() == cfg+b"\n; keep me"
        run(*verify)
        clean_receipt = receipt.read_bytes()
        invalid = json.loads(clean_receipt)
        invalid["created"].append("../lmb.toml")
        receipt.write_text(json.dumps(invalid))
        run(*remove, fail=True)
        assert plugin.exists() and (runner/"lmb.toml").exists()
        receipt.write_bytes(clean_receipt)
        run(*remove)
        assert not receipt.exists() and not plugin.exists()
        assert config.read_bytes() == cfg+b"\n; keep me"
        config.unlink()
        assert snapshot(runner) == {k.split("/", 1)[1]: v for k, v in before.items()
                                    if k.startswith("larp-more-better/")}
        print("PASS verify, repair, unsafe receipt rejection, uninstall preserves edits and saves")


if __name__ == "__main__":
    test(Path(sys.argv[1]).resolve())
