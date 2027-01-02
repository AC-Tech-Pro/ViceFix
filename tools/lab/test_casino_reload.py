"""Two cold starts to test legacy casino data and a live cashier exchange.

Run directly with the same prerequisites as the live casino suite. Only
the casino mod's test record is carried between disposable copies.
"""
import json
import time
from unittest.mock import patch

import vicefix_lab as lab


KEY = "vicefix_casino_v1"


def exchange(record: dict) -> dict:
    target = lab.LAB_BIN / "scripts" / ".data" / "leonida_casino.json"
    prepare = lab._patch_vise_ini_for_lab

    def seed_copy():
        prepare()
        if not target.resolve().is_relative_to(lab.LAB_ROOT.resolve()) or lab.LAB_ROOT.is_symlink():
            raise OSError("Casino test requires a plain scratch directory")
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(json.dumps({KEY: record}), encoding="utf-8")

    if lab.LAB_ROOT.exists() or lab.LAB_CFG.exists() or lab._ACTIVE_PROC is not None:
        raise RuntimeError("Another session is active")
    try:
        with patch.object(lab, "_patch_vise_ini_for_lab", seed_copy):
            boot = lab.start_background_game(wait_s=155)
        ping = boot.get("ping", {})
        if not boot.get("ok") or boot.get("already_running") or not ping.get("port_isolation") or (
                ping.get("foreground") is not False or not ping.get("muted")):
            raise RuntimeError("Could not start an isolated, muted test copy")

        x, y, z = lab._casino_local_to_world(5.75, 1.85, .25)
        lab.pipe_rpc({"cmd": "world", "op": "teleport", "x": x, "y": y, "z": z, "heading": 5.94})
        for _ in range(32):
            time.sleep(.5)
            targets = lab.pipe_rpc({"cmd": "focus", "op": "list"}).get("targets") or []
            if any(t["id"] == "casino_cashier_cage" and t.get("dist", 99) <= 2.6
                   and len(t.get("actions") or []) >= 2 for t in targets):
                break
        else:
            raise RuntimeError("Cashier not ready")
        before = lab._casino_ledger()
        if before["balance"] - record["chips"] < 100000:
            raise RuntimeError("The source profile cannot fund the test exchange")
        if before["jackpot_pool"] != record["jackpot_pool"]:
            raise RuntimeError("Incorrect starting ledger")
        lab.pipe_rpc({"cmd": "focus", "op": "trigger", "id": "casino_cashier_cage", "slot": 2})
        expected = dict(record, chips=record["chips"] + 100000)
        for _ in range(20):
            time.sleep(.25)
            try:
                actual = json.loads(target.read_text(encoding="utf-8-sig"))[KEY]
            except (OSError, ValueError, KeyError):
                continue
            if actual.get("chips") == expected["chips"]:
                break
        else:
            raise RuntimeError("Quick purchase did not persist the correct stack")
        if lab._casino_ledger() != before:
            raise RuntimeError("Combined balance or game statistics changed on exchange")
        for k, v in expected.items():
            if k != "vip_tier" and actual.get(k) != v:
                raise RuntimeError("Lost saved field " + k)
        if actual.get("vip_tier") != "gold":
            raise RuntimeError("Incorrect membership after exchange")
        return actual
    finally:
        if lab._ACTIVE_PROC is not None:
            lab.stop_background_game()


if __name__ == "__main__":
    legacy = dict(chips=1735, jackpot_pool=1250190, total_won=475, total_wagered=3850,
                  poker_hands_won=2, hands_played=8, pool_matches_won=1,
                  heists_completed=3, heist_loot_total=12000, rival_bankrolls={"qa": 900})
    first = exchange(legacy)
    print("PASS legacy purchase, cash and saved history", flush=True)
    exchange(first)
    print("PASS second purchase after a cold restart", flush=True)
