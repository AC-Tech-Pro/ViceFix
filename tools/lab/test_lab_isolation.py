"""Regression checks for lab isolation without starting a game."""
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import MagicMock, patch

import vicefix_lab as lab


@unittest.skipUnless(os.name == "nt", "uses the Windows launcher")
class IsolationTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name).resolve()
        self.runner = root / "runner"
        self.work = root / "work"
        self.story = self.runner / "data" / "title" / "saves" / "story"
        self.story.parent.mkdir(parents=True)
        self.story.write_bytes(b"original")
        assets = self.runner / "bin"
        (assets / "scripts").mkdir(parents=True)
        (assets / "larp.exe").touch()
        self.overlay = assets / "mfg" / "MFGUnlocker.dll"
        self.overlay.parent.mkdir()
        self.overlay.write_bytes(b"optional panel")
        (assets / "game.exe").touch()
        self.ini = assets / "vise.ini"
        self.ini.write_bytes(b"auto_skip_intro = false\r\n")
        self.data = assets / "scripts" / ".data" / "test.json"
        self.data.parent.mkdir()
        self.data.write_bytes(b"original")
        profile = self.work / "lab_home"
        scratch = self.work / "lab_runner"
        config = profile / "ViceFix-Workbench" / "lab_mode.json"
        overrides = patch.multiple(
            lab, RUNNER_ROOT=self.runner, RUNNER_DIR=assets, GAME_EXE=assets / "game.exe",
            LAB_HOME=profile, LAB_CFG=config, WORKBENCH=self.work, LAB_ROOT=scratch,
            LAB_BIN=scratch / "bin", LAB_DATA=scratch / "data", VISE_INI=scratch / "bin" / "vise.ini",
            LAB_AGENT_DST=scratch / "bin" / "scripts" / "_vicefix_lab_agent.luau", _ACTIVE_PROC=None)
        overrides.start()
        self.addCleanup(overrides.stop)

    def check_clean(self):
        self.assertEqual(self.story.read_bytes(), b"original")
        self.assertEqual(self.ini.read_bytes(), b"auto_skip_intro = false\r\n")
        self.assertEqual(self.overlay.read_bytes(), b"optional panel")
        self.assertEqual(self.data.read_bytes(), b"original")
        self.assertFalse((self.runner / "bin" / "scripts" / lab.LAB_AGENT_DST.name).exists())
        for path in (lab.LAB_CFG, lab.LAB_AGENT_DST, lab.LAB_ROOT, lab.LAB_DATA):
            self.assertFalse(path.exists(), str(path))

    def test_old_bridge_and_autosave(self):
        proc = MagicMock(pid=88)
        proc.poll.return_value = None

        def launch(*args, **kwargs):
            env = kwargs["env"]
            self.assertEqual(Path(kwargs["cwd"]), lab.LAB_BIN)
            self.assertEqual(Path(args[0][0]), lab.LAB_BIN / "larp.exe")
            self.assertFalse((lab.LAB_BIN / "mfg" / "MFGUnlocker.dll").exists())
            self.assertTrue(lab.LAB_AGENT_DST.is_file())
            self.assertIn("auto_skip_intro = true", lab.VISE_INI.read_text())
            (lab.LAB_BIN / "scripts" / ".data" / "test.json").write_bytes(b"mutated")
            self.assertEqual(env["VICEFIX_LAB_SESSION"], "1")
            self.assertEqual(Path(env["LOCALAPPDATA"]), lab.LAB_HOME)
            copy = Path(env["LARP_DATA_DIR"]) / "title" / "saves" / "story"
            self.assertEqual(copy.read_bytes(), b"original")
            copy.write_bytes(b"lab save")
            self.assertEqual(self.story.read_bytes(), b"original")
            return proc

        with patch.object(lab, "pipe_rpc", side_effect=[{}, {"ok": True, "pid": 88}]), \
                patch.object(lab.subprocess, "Popen", side_effect=launch):
            self.assertFalse(lab.start_background_game()["ok"])
        proc.terminate.assert_called_once()
        self.check_clean()

    def test_standalone_phone_changes_only_the_copy(self):
        plugins = self.runner / "bin" / "plugins"
        plugins.mkdir()
        plugin = plugins / "rgvi-phone.asi"
        plugin.write_bytes(b"plugin")
        index = Path("scripts/real_garages_phone/apps/sunshine/index.html")
        original = self.runner / "bin" / index
        original.parent.mkdir(parents=True)
        original.write_bytes(b"player")

        def launch(*args, **kwargs):
            self.assertFalse((lab.LAB_BIN / "plugins" / plugin.name).exists())
            self.assertNotEqual((lab.LAB_BIN / index).read_bytes(), b"player")
            self.assertEqual(plugin.read_bytes(), b"plugin")
            self.assertEqual(original.read_bytes(), b"player")
            raise OSError("stop test here")

        with patch.object(lab, "pipe_rpc", return_value={}), patch.object(lab.subprocess, "Popen", side_effect=launch):
            with self.assertRaisesRegex(OSError, "stop test here"):
                lab.run_suite_standalone_phone()
        self.check_clean()

    def test_phone_waits_for_real_home(self):
        log = lab.LAB_BIN / "vise.log"
        log.parent.mkdir(parents=True, exist_ok=True)
        log.write_text("registered 3D phone tile 'Sunshine' (sunshine)")
        loading = {"ok": True, "phone_open": True, "h_ok": False}
        ready = {"ok": True, "phone_open": True, "h_ok": True, "apps": [{"id": "0x123"}]}
        samples = iter([{"phone_open": False}, loading, ready, loading, ready, ready])
        ops = []

        def reply(cmd):
            ops.append(cmd["op"])
            return next(samples) if cmd["op"] == "list" else {"ok": True}

        with patch.object(lab, "pipe_rpc", side_effect=reply), patch.object(lab.time, "sleep"):
            self.assertEqual(lab._standalone_home(), ready)
        self.assertEqual(ops.count("open"), 1)
        self.assertEqual(ops.count("list"), 6)

    def test_missing_phone_registration_sends_no_input(self):
        with patch.object(lab, "pipe_rpc") as rpc, patch.object(lab.time, "sleep"):
            self.assertFalse(lab._standalone_home()["ok"])
            rpc.assert_not_called()

    def test_foreign_session(self):
        with patch.object(lab, "pipe_rpc", return_value={"ok": True, "pid": 99}), \
                patch.object(lab.subprocess, "Popen") as launch:
            self.assertFalse(lab.start_background_game()["ok"])
            self.assertFalse(lab._owns_live_session())
            lab.stop_background_game()
            launch.assert_not_called()
        self.check_clean()

    def test_preserve_existing_directory(self):
        lab.LAB_ROOT.mkdir(parents=True)
        stale = lab.LAB_ROOT / "preexisting"
        stale.write_bytes(b"keep")
        with patch.object(lab, "pipe_rpc", return_value={}), patch.object(lab.subprocess, "Popen") as launch:
            self.assertFalse(lab.start_background_game()["ok"])
            lab.stop_background_game()
            launch.assert_not_called()
        self.assertEqual(stale.read_bytes(), b"keep")

    def test_launch_error(self):
        with patch.object(lab, "pipe_rpc", return_value={}), \
                patch.object(lab.subprocess, "Popen", side_effect=OSError("test")):
            with self.assertRaises(OSError):
                lab.start_background_game()
        self.check_clean()


class CasinoReceiptTests(unittest.TestCase):
    def setUp(self):
        self.start = dict(balance=10000, total_wagered=0, hands_played=0,
                          poker_hands_won=0, pool_matches_won=0, jackpot_pool=1250000)
        self.rows = [dict(id=key, delta=100, wager=25, hands=0, wins=0, pool=False, jackpot=0)
                     for key in ["poker_public", "pool_wager", "bj_public", "roulette_eu",
                                 "roulette_us", "craps_main", "baccarat_main", "slot_6", "slot_8"]]
        self.rows[0].update(hands=3, wins=2)
        self.rows[1].update(pool=True)
        self.rows[-2].update(jackpot=1250095)
        self.rows[-1].update(jackpot=1250120)
        self.end = dict(balance=10900, total_wagered=225, hands_played=11,
                        poker_hands_won=2, pool_matches_won=1, jackpot_pool=1250120)

    def test_receipts_cover_every_table_once(self):
        passed, detail = lab._casino_reconcile(self.start, self.end, self.rows)
        self.assertTrue(passed, detail)
        duplicate = self.rows[:]
        duplicate[4] = self.rows[3]
        self.assertFalse(lab._casino_reconcile(self.start, self.end, duplicate)[0])

    def test_changed_total_is_reported_without_printing_balance(self):
        for field in self.end:
            changed = self.end.copy()
            changed[field] -= 1
            passed, detail = lab._casino_reconcile(self.start, changed, self.rows)
            self.assertFalse(passed)
            self.assertEqual(detail["differences"], {field: -1})
            self.assertNotIn("balance", detail)

    def test_round_check_catches_balanced_but_wrong_results(self):
        rounds = {
            "bj_public": dict(hands=[dict(cards=["as", "kh"])], dealer=["5h", "6h", "10c"]),
            "roulette_eu": dict(num=36), "roulette_us": dict(num=37),
            "craps_main": dict(net=-100), "baccarat_main": dict(p=["ah", "3c"], b=["kd", "4d"], winner="T"),
            "slot_6": dict(nr=3, a0=22.5, a1=67.5, a2=112.5, win=100),
            "slot_8": dict(nr=5, a0=22.5, a1=112.5, a2=112.5, a3=112.5, a4=67.5, win=800),
        }
        for row, sc, delta in zip(self.rows[2:], rounds.values(), (150, 100, -100, -100, 0, 0, 700)):
            row.update(wager=100, delta=delta)
            sc.update(wagered=100)
        check = lambda: lab._casino_round_differences(rounds, self.rows, 1250000)
        self.assertEqual(check(), [])
        self.rows[3]["delta"], self.rows[4]["delta"] = -100, 100
        self.assertEqual(check(), ["roulette_eu", "roulette_us"])
        rounds["slot_6"]["a2"] = 22.5
        self.assertIn("slot_6 payline", check())
        rounds["slot_6"]["a2"] = 25
        self.assertIn("slot_6 alignment", check())

    def test_wilds_and_progressives(self):
        for symbols, expected in [([7, 7, 7], 25000), ([6, 6, 6], 1300000), ([6, 7, 6], 500),
                                  ([1, 7, 1], 1200), ([4, 4, 2], 300), ([6, 6, 6, 6, 1], 1300000),
                                  ([7, 7, 7, 7, 7], 48000), ([5, 5, 7, 2, 1], 1200)]:
            self.assertEqual(lab._payline_value(symbols, 100, 1300000), expected)

    def test_chip_exchange_is_not_a_win(self):
        import json
        with tempfile.TemporaryDirectory() as work, patch.object(lab, "LAB_BIN", Path(work)), \
                patch.object(lab, "pipe_rpc") as inspect:
            p = lab.LAB_BIN / "scripts" / ".data" / "leonida_casino.json"
            p.parent.mkdir(parents=True)
            inspect.return_value = {"buckme": 4000, "wallet": 1000}
            before = lab._casino_ledger()
            p.write_text(json.dumps({"vicefix_casino_v1": {"chips": 8000}}))
            inspect.return_value = {"buckme": 1000, "wallet": 1000}
            self.assertEqual(before, lab._casino_ledger())


class DealerPositionsTests(unittest.TestCase):
    def test_positions_come_from_runner_catalog(self):
        catalog = lab.REPO_ROOT / "src" / "scripts" / "lib" / "leonida_catalog.luau"
        positions = lab._showroom_positions(catalog)
        self.assertEqual(len(positions), 9)
        self.assertIn("key_lento_boatworks", positions)
        self.assertIn("vice_dock_yachts", positions)

    def test_ambiguous_showroom_location_is_rejected(self):
        row = 'id = "boat",\nseller = { x = 15, y = 9, z = 1, h = 0 },\n'
        with tempfile.TemporaryDirectory() as work:
            catalog = Path(work) / "test.luau"
            catalog.write_text("Catalog.SHOWROOMS = {\n" + row * 2 + "} :: { ShowroomSpec }")
            with self.assertRaises(ValueError):
                lab._showroom_positions(catalog)


if __name__ == "__main__":
    unittest.main()
