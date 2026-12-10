#!/usr/bin/env python3
"""PayeeLock — web/tests/console_browser_check.py — drives the BUILT Payment Console in headless Chrome
with a FAKE injected wallet and a STUBBED JSON-RPC. No network, no chain, no real wallet: this proves UI
behaviour only (wrong network, rejection, duplicate clicks, pending/failed/confirmed, reload).
Usage: python3 tests/console_browser_check.py <url-of-served-dist>"""
import json, sys
from playwright.sync_api import sync_playwright

BASE = sys.argv[1]
ROUTER = "0x9fE46736679d2D9a65F0992F2272dE9f3c7fa6e0"
PAYER = "0x70997970c51812dc3a010c7d01b50e0d17dc79c8"
PAYOUT = "0x3c44cdddb6a900fa2b585dd299e03d12fa4293bc"
INVOICE = json.dumps({"payeeId": "0x" + "ab" * 32, "bindingVersion": 1, "payout": PAYOUT,
                      "token": "0x456569838f1d43009A91ebA4263147Afd7233483", "amount": 2500000, "payer": PAYER,
                      "invoiceRef": "0x" + "cd" * 32, "expiry": 4102444800, "nonce": 1001, "signature": "0x" + "11" * 65})
WALLET = """(cfg) => { const calls = []; let n = 0; window.__calls = calls;
  window.ethereum = { isConnected: () => true, on() {}, removeListener() {},
    request: async ({ method, params }) => { calls.push({ method, params });
      if (method === 'eth_requestAccounts' || method === 'eth_accounts') return [cfg.payer];
      if (method === 'eth_chainId') return cfg.chain;
      if (method === 'eth_sendTransaction') {
        if (cfg.mode === 'reject') { const e = new Error('User rejected the request.'); e.code = 4001; throw e; }
        await new Promise((r) => setTimeout(r, 400));
        return '0x' + (++n).toString(16).padStart(2, '0').repeat(32); }
      throw new Error('unsupported ' + method); } }; }"""
word = lambda v: hex(v)[2:].rjust(64, "0")

def rpc_handler(state):
    def handle(route):
        body = json.loads(route.request.post_data); many = isinstance(body, list); out = []
        for q in (body if many else [body]):
            m, p = q["method"], q.get("params", [])
            if m == "eth_chainId": r = "0xabe5"
            elif m == "eth_blockNumber":      # the chain advances, so the app's receipt polling keeps running
                state["block"] = state.get("block", 16) + 1; r = hex(state["block"])
            elif m == "eth_call":
                sel = p[0]["data"][:10]
                r = "0x" + {"0x70a08231": word(10_000_000), "0xdd62ed3e": word(state["allowance"]),
                            "0x95d89b41": word(32) + word(5) + "tUSD8".encode().hex().ljust(64, "0")}[sel]
            elif m == "eth_getTransactionReceipt":
                r = None if not state["mined"] else {
                    "transactionHash": p[0], "blockNumber": "0x10", "blockHash": "0x" + "00" * 32, "transactionIndex": "0x0",
                    "from": PAYER, "to": ROUTER, "cumulativeGasUsed": "0x1", "gasUsed": "0x1", "effectiveGasPrice": "0x1",
                    "contractAddress": None, "logs": [], "logsBloom": "0x" + "00" * 256, "type": "0x2", "status": state["status"]}
            elif m == "eth_getTransactionByHash":   # a real node knows the tx; mined once the receipt is due
                mined = state["mined"]
                r = {"hash": p[0], "from": PAYER, "to": ROUTER, "nonce": "0x1", "input": "0x", "value": "0x0", "gas": "0x5208",
                     "gasPrice": "0x1", "type": "0x0", "chainId": "0xabe5", "v": "0x1b", "r": "0x1", "s": "0x1",
                     "blockNumber": "0x10" if mined else None, "blockHash": ("0x" + "00" * 32) if mined else None,
                     "transactionIndex": "0x0" if mined else None}
            elif m == "eth_getBlockByNumber":   # viem scans each new block for a replacement transaction
                r = {"number": p[0] if str(p[0]).startswith("0x") else hex(state.get("block", 16)), "hash": "0x" + "00" * 32, "parentHash": "0x" + "00" * 32,
                     "timestamp": "0x6b0b0b0b", "transactions": [], "gasLimit": "0x1c9c380", "gasUsed": "0x0", "miner": ROUTER, "nonce": "0x0000000000000000",
                     "difficulty": "0x0", "totalDifficulty": "0x0", "extraData": "0x", "size": "0x1", "logsBloom": "0x" + "00" * 256, "sha3Uncles": "0x" + "00" * 32,
                     "stateRoot": "0x" + "00" * 32, "transactionsRoot": "0x" + "00" * 32, "receiptsRoot": "0x" + "00" * 32, "uncles": [], "baseFeePerGas": "0x1", "mixHash": "0x" + "00" * 32}
            else: r = None
            out.append({"jsonrpc": "2.0", "id": q["id"], "result": r})
        route.fulfill(status=200, content_type="application/json", body=json.dumps(out if many else out[0]))
    return handle

results = []
def check(name, cond, detail=""):
    results.append((name, bool(cond))); print(("PASS " if cond else "FAIL ") + name + (f"  [{detail}]" if detail else ""))

def open_console(browser, chain, mode="ok", state=None, wallet=True):
    state = state if state is not None else {}
    for k, v in {"allowance": 0, "status": "0x1", "mined": True}.items(): state.setdefault(k, v)
    ctx = browser.new_context(viewport={"width": 390, "height": 900}); page = ctx.new_page()
    if wallet: page.add_init_script(f"({WALLET})({json.dumps({'payer': PAYER, 'chain': chain, 'mode': mode})})")
    page.route("**/aevum-testnet-manifest.json", lambda r: r.fulfill(status=200, content_type="application/json", body=json.dumps({"router": ROUTER, "registry": ROUTER, "chainId": 44005})))
    page.route("https://rpc-test.qday.info/**", rpc_handler(state)); page.route("https://rpc-test.qday.info", rpc_handler(state))
    page.goto(BASE, wait_until="load"); page.get_by_role("button", name="3. Payment Console").click()
    return page, state
sends = lambda page: page.evaluate("window.__calls.filter(c => c.method === 'eth_sendTransaction')")
T = lambda page, tid: page.locator(f"[data-testid='{tid}']")

with sync_playwright() as p:
    b = p.chromium.launch(channel="chrome")   # the system Chrome; no browser download needed
    # 1 no wallet
    page, _ = open_console(b, "0xabe5", wallet=False)
    check("no wallet: connect is disabled and says why", T(page, "connect").is_disabled() and page.get_by_text("No wallet detected").count() == 1)
    # 2 wrong network
    page, _ = open_console(b, "0x1")
    check("wallet present: connect is ENABLED before connecting", T(page, "connect").is_enabled())
    T(page, "connect").click(); T(page, "wrong-network").wait_for(timeout=5000)
    T(page, "invoice").fill(INVOICE); T(page, "confirm-recipient").check()
    check("wrong network: alert shown, approve and pay disabled", "chain 1" in T(page, "wrong-network").inner_text() and T(page, "approve").is_disabled() and T(page, "pay").is_disabled())
    check("wrong network: nothing was sent", len(sends(page)) == 0)
    # 3 happy approve with double click
    page, st = open_console(b, "0xabe5", state={"mined": False})
    T(page, "connect").click(); T(page, "network-ok").wait_for(timeout=5000)
    page.wait_for_function("document.querySelector(\"[data-testid='balance']\").textContent.includes('10.00')", timeout=8000)
    check("six decimals: balance 10000000 base units shows as 10.00 tUSD8", T(page, "balance").inner_text() == "10.00 tUSD8", T(page, "balance").inner_text())
    T(page, "invoice").fill(INVOICE)
    check("recipient review shows exact amount and payout address", T(page, "review-amount").inner_text() == "2.50 tUSD8" and T(page, "review-payout").inner_text().lower() == PAYOUT)
    check("cannot approve or pay before confirming the recipient", T(page, "approve").is_disabled() and T(page, "pay").is_disabled())
    T(page, "confirm-recipient").check()
    check("pay stays disabled until allowance covers the invoice", T(page, "pay").is_disabled() and T(page, "approve").is_enabled())
    page.evaluate("() => { const b = document.querySelector(\"[data-testid='approve']\"); b.click(); b.click(); b.click(); }")
    page.wait_for_function("document.querySelector(\"[data-testid='tx-status']\")?.textContent.includes('Waiting for you')", timeout=5000)
    check("awaiting-wallet state is shown", True)
    page.wait_for_function("document.querySelector(\"[data-testid='tx-status']\")?.textContent.includes('Waiting for the chain')", timeout=8000)
    check("pending state is shown after submission", True)
    st["allowance"] = 2500000; st["mined"] = True     # the test mines the transaction explicitly
    page.wait_for_function("document.querySelector(\"[data-testid='tx-status']\")?.textContent.includes('Confirmed on chain')", timeout=40000)
    s = sends(page)
    check("triple click sent exactly ONE transaction", len(s) == 1, f"sends={len(s)}")
    check("transaction carries from, to=token, no value", s[0]["params"][0].get("from", "").lower() == PAYER and s[0]["params"][0]["to"].lower() == "0x456569838f1d43009a91eba4263147afd7233483" and "value" not in s[0]["params"][0])
    page.wait_for_function("!document.querySelector(\"[data-testid='pay']\").disabled", timeout=8000)
    check("pay becomes available once the allowance is confirmed from chain", True)
    # editing the invoice clears the confirmation
    T(page, "invoice").fill(INVOICE.replace("2500000", "2600000"))
    check("editing the invoice clears the recipient confirmation", not T(page, "confirm-recipient").is_checked() and T(page, "pay").is_disabled())
    # 4 reload while pending
    page, st = open_console(b, "0xabe5", state={"mined": False})
    T(page, "connect").click(); T(page, "network-ok").wait_for(timeout=5000)
    T(page, "invoice").fill(INVOICE); T(page, "confirm-recipient").check(); T(page, "approve").click()
    page.wait_for_function("document.querySelector(\"[data-testid='tx-status']\")?.textContent.includes('Waiting for the chain')", timeout=8000)
    page.reload(wait_until="load"); page.get_by_role("button", name="3. Payment Console").click()
    T(page, "tx-status").wait_for(timeout=5000)
    first = T(page, "tx-status").inner_text()
    check("after reload the transaction is restored as pending (not lost, not assumed confirmed)", "Approval" in first and "0x0101" in first and "Waiting for the chain" in first, first)
    st["mined"] = True
    page.wait_for_function("document.querySelector(\"[data-testid='tx-status']\")?.textContent.includes('Confirmed on chain')", timeout=40000)
    check("restored pending transaction resolves from the chain", True)
    # 5 rejection
    page, _ = open_console(b, "0xabe5", mode="reject")
    T(page, "connect").click(); T(page, "network-ok").wait_for(timeout=5000)
    T(page, "invoice").fill(INVOICE); T(page, "confirm-recipient").check(); T(page, "approve").click()
    page.wait_for_function("document.querySelector(\"[data-testid='tx-status']\")?.textContent.includes('Rejected in wallet')", timeout=8000)
    check("wallet rejection is reported as a rejection, not a revert", "reverted" not in page.locator("main").inner_text().lower())
    check("after a rejection the buttons work again", T(page, "approve").is_enabled())
    # 6 mined but reverted
    page, _ = open_console(b, "0xabe5", state={"status": "0x0"})
    T(page, "connect").click(); T(page, "network-ok").wait_for(timeout=5000)
    T(page, "invoice").fill(INVOICE); T(page, "confirm-recipient").check(); T(page, "approve").click()
    page.wait_for_function("document.querySelector(\"[data-testid='tx-status']\")?.textContent.includes('Failed')", timeout=40000)
    check("a reverted receipt is shown as Failed, never as confirmed", "Confirmed" not in T(page, "tx-status").inner_text())
    # 7 bad invoice
    page, _ = open_console(b, "0xabe5")
    T(page, "invoice").fill('{"payout": "0x12"')
    check("malformed invoice gives a readable error", "not valid JSON" in T(page, "invoice-error").inner_text())
    if len(sys.argv) > 2:
        page, st = open_console(b, "0xabe5"); T(page, "connect").click(); T(page, "network-ok").wait_for(timeout=5000)
        T(page, "invoice").fill(INVOICE); page.wait_for_timeout(500); page.screenshot(path=sys.argv[2], full_page=True)
    b.close()
bad = [n for n, ok in results if not ok]
print(f"\n{len(results) - len(bad)}/{len(results)} checks passed"); sys.exit(1 if bad else 0)
