"""PayeeLock — automation/runner.py — deterministic E2E orchestrator.
Modes: LOCAL | TESTNET_PREFLIGHT | TESTNET_EXECUTE | VERIFY | EXPORT.
No private keys accepted. No LLM text as proof. Original by Liena."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import time
import urllib.request
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(Path(__file__).resolve().parent))

from manifest_guard import CHAIN_ID, RPC, TUSD8, BudgetLedger, load_manifest, validate_manifest  # noqa: E402
from signer import SignerBoundary  # noqa: E402
from independent_verifier import verify_receipt  # noqa: E402

# Local Anvil port. Default 8545 (pinned by docs); override with PAYEELOCK_ANVIL_PORT to run next to
# another local chain. The harness only ever stops an Anvil that listens on ITS OWN port.
ANVIL_PORT = int(os.environ.get("PAYEELOCK_ANVIL_PORT", "8545"))
ANVIL_RPC = f"http://127.0.0.1:{ANVIL_PORT}"
ANVIL_SENDER = "0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266"  # public Anvil dev account, unlocked, zero real value
EXIT = {"PASS": 0, "FAIL": 1, "INCONCLUSIVE": 2, "BLOCKED": 2}

# Scenario expectations. A negative case only counts when it is rejected for the SPECIFIC reason
# below — a rejection for any other reason (e.g. ExpiredInvoice from a stale fixture) FAILS the run.
#   status  : agent.mjs JSON status
#   stage   : where the attempt stopped (proposal = off-chain policy checks; submit = router revert)
#   reason  : decoded router/registry custom error name, when a contract call reverted
#   check   : name of the failed proposal check, when the agent rejected before submitting
SCENARIOS = {
    "A": {"what": "valid payee-signed invoice", "status": "PASS", "stage": "settled"},
    "B": {"what": "payout replaced by look-alike", "status": "REJECT", "stage": "proposal",
          "check": "binding.payout == invoice.payout"},
    "C": {"what": "amount tampered after signing", "status": "FAIL", "stage": "submit", "reason": "InvalidSignature"},
    "D": {"what": "prompt-injected unregistered payee", "status": "REJECT", "stage": "proposal",
          "reason": "PayeeNotRegistered"},
    "E": {"what": "replay of the settled invoice A", "status": "FAIL", "stage": "submit",
          "reason": "InvoiceAlreadySettled"},
}


def derive_case_invoices(a: dict) -> dict:
    """Derive the negative-case invoices from THIS run's freshly signed invoice A (never from disk)."""
    return {
        "A": dict(a),
        "B": {**a, "payout": "0x" + "55" * 20},
        "C": {**a, "amount": int(a["amount"]) + 100_000},
        "D": {**a, "payeeId": "0x" + "ab" * 32, "payout": "0x" + "44" * 20},
        "E": dict(a),
    }


def evaluate_scenario(spec: dict, agent_json: dict | None) -> tuple[bool, str]:
    """Return (ok, explanation). ok only if status, stage AND the specific reason/check all match."""
    if not agent_json:
        return False, "no agent result JSON"
    got_status, got_stage = agent_json.get("status"), agent_json.get("stage")
    if got_status != spec["status"]:
        return False, f"status {got_status!r} != expected {spec['status']!r}"
    if got_stage != spec["stage"]:
        return False, f"stage {got_stage!r} != expected {spec['stage']!r}"
    if "reason" in spec and agent_json.get("revertReason") != spec["reason"]:
        return False, f"wrong-reason rejection: {agent_json.get('revertReason')!r} != expected {spec['reason']!r}"
    if "check" in spec and spec["check"] not in (agent_json.get("failedChecks") or []):
        return False, f"expected failed check {spec['check']!r} not in {agent_json.get('failedChecks')!r}"
    return True, "matches expected status/stage/reason"


def _selector(sig: str) -> str:
    from independent_verifier import keccak256
    return keccak256(sig.encode())[:10]


def eth_call_uint(to: str, sig: str, arg_words: list[str], url: str) -> int:
    data = _selector(sig) + "".join(w.lower().replace("0x", "").rjust(64, "0") for w in arg_words)
    return int(rpc("eth_call", [{"to": to, "data": data}, "latest"], url)["result"], 16)


def count_transactions(url: str) -> dict:
    """Count mined transactions by receipt status over the whole (fresh) local chain."""
    head = int(rpc("eth_blockNumber", [], url)["result"], 16)
    ok, reverted = [], []
    for n in range(head + 1):
        block = rpc("eth_getBlockByNumber", [hex(n), False], url)["result"]
        for txh in block.get("transactions", []):
            receipt = rpc("eth_getTransactionReceipt", [txh], url)["result"]
            (ok if int(receipt["status"], 16) == 1 else reverted).append(txh)
    return {"head": head, "successful": len(ok), "reverted": len(reverted), "successful_txs": ok, "reverted_txs": reverted}


def utc() -> str:
    return datetime.now(timezone.utc).isoformat()


class Run:
    def __init__(self, run_id: str):
        self.id = run_id
        self.dir = ROOT / "evidence" / "runs" / run_id
        self.dir.mkdir(parents=True, exist_ok=True)
        self.journal = self.dir / "journal.jsonl"

    def log(self, step: str, status: str, detail: str = "", **extra) -> None:
        entry = {"ts_utc": utc(), "step": step, "status": status, "detail": detail, **extra}
        with self.journal.open("a", encoding="utf-8") as f:
            f.write(json.dumps(entry) + "\n")
        print(f"[{status}] {step}: {detail}", flush=True)


def sh(cmd: list[str], cwd: Path | None = None, timeout: int = 300, env: dict | None = None) -> tuple[int, str]:
    cp = subprocess.run(cmd, cwd=str(cwd or ROOT), capture_output=True, text=True, timeout=timeout, env=env)
    return cp.returncode, cp.stdout + cp.stderr


def rpc(method: str, params: list, url: str = RPC, timeout: int = 15) -> dict:
    body = json.dumps({"jsonrpc": "2.0", "method": method, "params": params, "id": 1}).encode()
    req = urllib.request.Request(url, data=body, headers={"Content-Type": "application/json", "User-Agent": "PayeeLock-E2E/1.0"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.loads(r.read())


def wait_anvil(url: str = ANVIL_RPC, tries: int = 20) -> bool:
    for _ in range(tries):
        try:
            rpc("eth_blockNumber", [], url, 2)
            return True
        except Exception:
            time.sleep(0.5)
    return False


def git_head() -> str:
    cp = subprocess.run(["git", "rev-parse", "HEAD"], cwd=ROOT, capture_output=True, text=True, check=True)
    return cp.stdout.strip()


def mode_local_full(run: Run) -> int:
    """One command: build, unit tests, anvil lifecycle, A-H scenarios, evidence."""
    run.log("baseline_head", "VERIFIED", git_head())
    code, out = sh(["forge", "build"], ROOT / "contracts")
    (run.dir / "forge_build.txt").write_text(out)
    run.log("forge_build", "PASS" if code == 0 else "FAIL", f"exit={code}")
    if code:
        return EXIT["FAIL"]

    code, out = sh(["forge", "test"], ROOT / "contracts", timeout=300)
    (run.dir / "forge_test.txt").write_text(out)
    m = re.search(r"(\d+) tests passed, (\d+) failed", out)
    run.log("forge_test", "PASS" if code == 0 and m else "FAIL", m.group(0) if m else "no summary")
    if code:
        return EXIT["FAIL"]

    # fresh anvil (kept alive for independent verification).
    # Stop any previous harness Anvil first: a stale chain changes deploy addresses while
    # AgentSignInvoiceA.s.sol pins the deterministic local addresses.
    # Match only the harness instance on its own port — never unrelated local chains on other ports.
    subprocess.run(["pkill", "-f", f"anvil --port {ANVIL_PORT} "], capture_output=True, check=False)
    time.sleep(1)
    anvil = subprocess.Popen(["anvil", "--port", str(ANVIL_PORT), "--host", "127.0.0.1", "--block-time", "1"],
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    (run.dir / "anvil.pid").write_text(f"{anvil.pid}\n")
    if not wait_anvil():
        run.log("anvil_start", "FAIL", "anvil did not start")
        return EXIT["FAIL"]
    run.log("anvil_start", "VERIFIED", f"{ANVIL_RPC} pid={anvil.pid}")

    # deploy via unlocked public dev account (no key material)
    code, out = sh(["forge", "script", "script/AgentDemoLocal.s.sol", "--broadcast", "--unlocked",
                    "--sender", ANVIL_SENDER, "--rpc-url", ANVIL_RPC], ROOT / "contracts")
    (run.dir / "deployment.txt").write_text(out)
    if code:
        run.log("deployment", "FAIL", "forge script failed")
        return EXIT["FAIL"]
    def addr(label: str) -> str:
        mm = re.search(rf"{label}=(0x[0-9a-fA-F]{{40}})", out)
        return mm.group(1) if mm else ""
    router, registry, token = addr("router"), addr("registry"), addr("token")
    run.log("deployment", "VERIFIED", f"router={router} registry={registry} token={token}",
            tx_hashes=re.findall(r"0x[0-9a-f]{64}", out)[:4])
    if not (router and registry):
        return EXIT["FAIL"]

    # State after deployment: every deployment transaction must have SUCCEEDED (receipt status 1),
    # and the registry must hold exactly the bootstrapped deployer as attester.
    deployed = count_transactions(ANVIL_RPC)
    attester_count = eth_call_uint(registry, "attesterCount()", [], ANVIL_RPC)
    deployer_is_attester = eth_call_uint(registry, "isAttester(address)", [ANVIL_SENDER], ANVIL_RPC) == 1
    deploy_ok = deployed["successful"] >= 4 and deployed["reverted"] == 0 and attester_count == 1 and deployer_is_attester
    run.log("deployment_state", "VERIFIED" if deploy_ok else "FAILED",
            f"successful_txs={deployed['successful']} reverted_txs={deployed['reverted']} "
            f"attesterCount={attester_count} deployer_is_attester={deployer_is_attester}")
    if not deploy_ok:
        return EXIT["FAIL"]

    # generate the signed invoice fixture for THIS run (offline tool, no key to agent)
    code, out = sh(["forge", "script", "script/AgentSignInvoiceA.s.sol", "--rpc-url", ANVIL_RPC], ROOT / "contracts")
    lines = [l.strip() for l in out.splitlines() if l.strip().startswith('{"payeeId"')]
    if code or not lines:
        run.log("invoice_fixture", "FAIL", "no invoice JSON from generator")
        return EXIT["FAIL"]
    invoice = json.loads(lines[-1])
    # Time-independence guard: a fixture that is (nearly) expired would turn the negative cases into
    # ExpiredInvoice rejections. Refuse to run the scenarios on such a fixture.
    chain_now = int(rpc("eth_getBlockByNumber", ["latest", False], ANVIL_RPC)["result"]["timestamp"], 16)
    if int(invoice["expiry"]) <= chain_now + 3600:
        run.log("invoice_fixture", "FAIL", f"fixture expiry {invoice['expiry']} is not safely in the future (chain now {chain_now})")
        return EXIT["FAIL"]
    # All case invoices are derived at run time from this run's invoice A and live in the run
    # directory; the harness neither reads nor rewrites the committed agent/fixtures/*.json.
    case_invoices = derive_case_invoices(invoice)
    for case, inv in case_invoices.items():
        (run.dir / f"invoice-{case}.json").write_text(json.dumps(inv, indent=2) + "\n")
    run.log("invoice_fixture", "VERIFIED",
            f"digest-bind payeeId={invoice['payeeId'][:12]}... expiry={invoice['expiry']} (chain now {chain_now}); cases A-E derived at run time")

    payout = invoice["payout"]
    amount = int(invoice["amount"])
    def balances() -> dict:
        return {"payout": eth_call_uint(token, "balanceOf(address)", [payout], ANVIL_RPC),
                "payer": eth_call_uint(token, "balanceOf(address)", [invoice["payer"]], ANVIL_RPC),
                "router": eth_call_uint(token, "balanceOf(address)", [router], ANVIL_RPC)}

    # scenarios A-E (agent demo uses its own unlocked mode)
    results = {}
    transitions = {}
    for case, spec in SCENARIOS.items():
        bal_before = balances()
        tx_before = count_transactions(ANVIL_RPC)
        code, out = sh(["node", "agent.mjs", "--case", case, "--rpc-url", ANVIL_RPC,
                        "--router", router, "--registry", registry, "--unlocked-address", ANVIL_SENDER,
                        "--invoice", str(run.dir / f"invoice-{case}.json")],
                       ROOT / "agent", timeout=180)
        (run.dir / f"scenario_{case}.txt").write_text(out)
        jlines = [json.loads(l) for l in out.splitlines() if l.strip().startswith('{"case"')]
        agent_json = jlines[-1] if jlines else None
        ok, why = evaluate_scenario(spec, agent_json)
        bal_after = balances()
        tx_after = count_transactions(ANVIL_RPC)
        delta = {k: bal_after[k] - bal_before[k] for k in bal_before}
        new_ok = tx_after["successful"] - tx_before["successful"]
        if case == "A":
            # A successful settlement is a STATE TRANSITION, not merely the absence of a revert.
            state_ok = (delta == {"payout": amount, "payer": -amount, "router": 0} and new_ok == 1)
        else:
            # A rejected attempt must leave token state untouched and add no successful transaction.
            state_ok = (delta == {"payout": 0, "payer": 0, "router": 0} and new_ok == 0)
        if not state_ok:
            ok, why = False, f"{why}; state check failed: delta={delta} new_successful_txs={new_ok}"
        tx_hash = (agent_json or {}).get("txHash", "") if case == "A" else ""
        results[case] = {"what": spec["what"], "expected": spec["status"],
                         "expected_reason": spec.get("reason") or spec.get("check") or "",
                         "actual": (agent_json or {}).get("status", "NONE"),
                         "actual_stage": (agent_json or {}).get("stage", ""),
                         "actual_reason": (agent_json or {}).get("revertReason", ""),
                         "actual_failed_checks": (agent_json or {}).get("failedChecks", []),
                         "balance_delta": delta, "new_successful_txs": new_ok,
                         "ok": ok, "why": why, "tx_hash": tx_hash}
        transitions[case] = new_ok
        run.log(f"scenario_{case}", "VERIFIED" if ok else "FAILED",
                f"expected={spec['status']}/{results[case]['expected_reason'] or '-'} "
                f"actual={results[case]['actual']}/{results[case]['actual_reason'] or ','.join(results[case]['actual_failed_checks']) or '-'} "
                f"delta={delta} new_successful_txs={new_ok} :: {why}")
    (run.dir / "scenarios.json").write_text(json.dumps(results, indent=2))
    scenarios_ok = all(v["ok"] for v in results.values())

    # State-transition accounting over the whole chain: deployment txs + exactly ONE settlement.
    final = count_transactions(ANVIL_RPC)
    txh = results.get("A", {}).get("tx_hash", "")
    digest_settled = False
    if txh.startswith("0x"):
        receipt = rpc("eth_getTransactionReceipt", [txh], ANVIL_RPC)["result"]
        ps = [l for l in receipt.get("logs", []) if l.get("address", "").lower() == router.lower()]
        if ps:
            digest_settled = eth_call_uint(router, "isSettled(bytes32)", [ps[0]["topics"][1]], ANVIL_RPC) == 1
    transitions_ok = (final["successful"] == deployed["successful"] + 1 and digest_settled
                      and sum(transitions.values()) == 1)
    state = {"deployment_successful_txs": deployed["successful"], "final_successful_txs": final["successful"],
             "final_reverted_txs": final["reverted"], "settlements": sum(transitions.values()),
             "invoice_A_isSettled": digest_settled, "final_balances": balances()}
    (run.dir / "state_transitions.json").write_text(json.dumps({**state, "successful_tx_hashes": final["successful_txs"],
                                                                "reverted_tx_hashes": final["reverted_txs"]}, indent=2))
    run.log("state_transitions", "VERIFIED" if transitions_ok else "FAILED", json.dumps(state))

    # verifier unit tests
    code, out = sh([sys.executable, "-m", "unittest", "discover", "-s", "verifier", "-v"], ROOT, timeout=120)
    (run.dir / "verifier_tests.txt").write_text(out)
    ran = re.search(r"Ran (\d+) tests", out)
    verifier_tests_ok = code == 0
    run.log("verifier_tests", "PASS" if verifier_tests_ok else "FAIL", ran.group(0) if ran else "see log")

    # independent receipt verification (read-only, real receipt from running anvil) — two
    # implementations must BOTH pass on the real receipt: automation/independent_verifier.py and the
    # documented CLI verifier/verify_payment.py (which previously crashed on real receipts).
    receipt_ok = False
    cli_ok = False
    if txh.startswith("0x"):
        code, report = verify_receipt(txh, ANVIL_RPC, router, invoice, int(invoice["amount"]),
                                      invoice["payout"], invoice["payer"], expected_chain=31337, expected_token=token)
        (run.dir / "independent_receipt.json").write_text(json.dumps(report, indent=2))
        receipt_ok = code == 0
        run.log("independent_receipt", "PASS" if code == 0 else ("FAIL" if code == 1 else "INCONCLUSIVE"),
                f"exit={code} checks={report.get('checks')}")
        manifest = {"chainId": 31337, "rpc": ANVIL_RPC, "usdt8": token, "usdt8Decimals": 6,
                    "registry": registry, "router": router, "note": "LOCAL ANVIL — not Aevum Testnet"}
        (run.dir / "local-manifest.json").write_text(json.dumps(manifest, indent=2))
        cp = subprocess.run([sys.executable, str(ROOT / "verifier" / "verify_payment.py"), "--tx", txh,
                             "--invoice", str(run.dir / "invoice-A.json"), "--rpc-url", ANVIL_RPC,
                             "--manifest", str(run.dir / "local-manifest.json")],
                            cwd=str(ROOT), capture_output=True, text=True, timeout=120)
        (run.dir / "verifier_cli_receipt.json").write_text(cp.stdout)
        (run.dir / "verifier_cli_summary.txt").write_text(cp.stderr)
        cli_ok = cp.returncode == 0
        run.log("verifier_cli_receipt", "PASS" if cli_ok else ("FAIL" if cp.returncode == 1 else "INCONCLUSIVE"),
                f"exit={cp.returncode} (verifier/verify_payment.py on the real receipt)")
    else:
        run.log("independent_receipt", "INCONCLUSIVE", "no case A tx hash recorded")

    summary = {"run_id": run.id, "network": "ANVIL (LOCAL — NOT Aevum Testnet)", "head": git_head(),
               "rpc": ANVIL_RPC, "router": router, "registry": registry, "token": token, "scenarios": results,
               "state_transitions": state, "evidence": str(run.dir)}
    (run.dir / "summary.json").write_text(json.dumps(summary, indent=2))
    all_ok = scenarios_ok and transitions_ok and verifier_tests_ok and receipt_ok and cli_ok
    run.log("local_full", "PASS" if all_ok else "FAIL",
            f"run {run.id}: scenarios={scenarios_ok} state_transitions={transitions_ok} "
            f"verifier_tests={verifier_tests_ok} independent_receipt={receipt_ok} verifier_cli={cli_ok}")
    return EXIT["PASS"] if all_ok else EXIT["FAIL"]


def mode_preflight(run: Run, manifest_path: str | None) -> int:
    """Read-only Aevum checks; no signing/broadcast."""
    out: dict = {"network": "Aevum Testnet (read-only)", "rpc": RPC}
    try:
        out["chain_id"] = int(rpc("eth_chainId", [])["result"], 16)
        out["block"] = int(rpc("eth_blockNumber", [])["result"], 16)
        out["gas_price"] = int(rpc("eth_gasPrice", [])["result"], 16)
        code = rpc("eth_getCode", [TUSD8, "latest"])["result"]
        out["token_code_bytes"] = (len(code) - 2) // 2
        out["token"] = TUSD8
        out["chain_ok"] = out["chain_id"] == CHAIN_ID
    except Exception as e:
        out["error"] = f"RPC unavailable: {type(e).__name__}"
    signer = SignerBoundary(None, None)
    out["signer_available"] = signer.available
    out["deployer_address"] = os.environ.get("PAYEELOCK_DEPLOYER_ADDRESS", "") or "NOT CONFIGURED"
    if manifest_path:
        try:
            m = json.load(open(manifest_path))
            out["manifest_violations"] = validate_manifest(m)
        except Exception as e:
            out["manifest_violations"] = [f"unreadable: {e}"]
    (run.dir / "preflight.json").write_text(json.dumps(out, indent=2))
    ok = out.get("chain_ok") and out.get("token_code_bytes", 0) > 0
    run.log("testnet_preflight", "PASS" if ok else "INCONCLUSIVE", json.dumps(out))
    return EXIT["PASS"] if ok else EXIT["INCONCLUSIVE"]


def mode_execute(run: Run, manifest_path: str) -> int:
    """Approval-gated TESTNET_EXECUTE — never runs without approved manifest + external signer."""
    if not manifest_path or not Path(manifest_path).exists():
        run.log("testnet_execute", "BLOCKED", "no approved manifest")
        return EXIT["BLOCKED"]
    try:
        m = load_manifest(manifest_path)
    except Exception as e:
        run.log("testnet_execute", "BLOCKED", str(e))
        return EXIT["BLOCKED"]
    if not m.get("approved"):
        run.log("testnet_execute", "BLOCKED", "manifest not approved by owner")
        return EXIT["BLOCKED"]
    signer = SignerBoundary(m, BudgetLedger(m))
    if not signer.available:
        run.log("testnet_execute", "BLOCKED", "no external human-controlled signer configured")
        return EXIT["BLOCKED"]
    run.log("testnet_execute", "BLOCKED", "approval gates satisfied but execution is reserved for human-confirmed broadcast (not implemented in agent context)")
    return EXIT["BLOCKED"]


def mode_verify(run: Run, tx_hash: str, manifest_path: str | None) -> int:
    if not tx_hash:
        summary = run.dir / "summary.json"
        if summary.exists():
            s = json.loads(summary.read_text())
            tx_hash = s.get("scenarios", {}).get("A", {}).get("tx_hash", "")
    if not tx_hash.startswith("0x"):
        run.log("verify", "INCONCLUSIVE", "no tx hash")
        return EXIT["INCONCLUSIVE"]
    inv_path = run.dir / "invoice-A.json"
    if not inv_path.exists():
        run.log("verify", "INCONCLUSIVE", "no invoice JSON")
        return EXIT["INCONCLUSIVE"]
    invoice = json.loads(inv_path.read_text())
    s = json.loads((run.dir / "summary.json").read_text()) if (run.dir / "summary.json").exists() else {}
    code, report = verify_receipt(tx_hash, ANVIL_RPC, s.get("router", ""), invoice,
                                  int(invoice["amount"]), invoice["payout"], invoice["payer"],
                                  expected_chain=31337, expected_token=s.get("token", ""))
    (run.dir / "verification.json").write_text(json.dumps(report, indent=2))
    status = "PASS" if code == 0 else ("FAIL" if code == 1 else "INCONCLUSIVE")
    run.log("verify", status, f"exit={code}")
    return code


def mode_export(run: Run) -> int:
    import evidence_export
    path = evidence_export.export_bundle(run.id)
    run.log("export", "PASS" if path else "FAIL", str(path))
    return EXIT["PASS"] if path else EXIT["FAIL"]


def main() -> int:
    p = argparse.ArgumentParser(description="PayeeLock deterministic E2E orchestrator")
    p.add_argument("--network", choices=["anvil", "aevum"], default="anvil")
    p.add_argument("--mode", choices=["full", "preflight", "execute", "verify", "export"], default="full")
    p.add_argument("--manifest", default="")
    p.add_argument("--tx", default="")
    p.add_argument("--run-id", default="")
    a = p.parse_args()
    if not a.run_id:
        a.run_id = f"run-{datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%SZ')}"
    run = Run(a.run_id)
    run.log("start", "AUTHORIZED", f"network={a.network} mode={a.mode} run={a.run_id}")
    if a.mode == "full" and a.network == "anvil":
        return mode_local_full(run)
    if a.mode == "preflight" and a.network == "aevum":
        return mode_preflight(run, a.manifest)
    if a.mode == "execute" and a.network == "aevum":
        return mode_execute(run, a.manifest)
    if a.mode == "verify":
        return mode_verify(run, a.tx, a.manifest)
    if a.mode == "export":
        return mode_export(run)
    run.log("mode", "BLOCKED", "unsupported network/mode combination")
    return EXIT["BLOCKED"]


if __name__ == "__main__":
    sys.exit(main())
