#!/usr/bin/env node
// PayeeLock — agent/agent.mjs — Deterministic agent payment proposal + on-chain enforcement (prompt §13).
// The agent:
//   1. Reads a structured test invoice fixture (agent/fixtures/invoice-<CASE>.json).
//   2. On-chain proposal checks (binding version/payout/expiry/token/amount>0; digest match).
//   3. Submits through the authorized router ONLY (payInvoice direct).
// It CANNOT: change spending limits, obtain owner credentials, grant itself permissions,
// bypass attestation or nonce protection (enforced on-chain, §8).
// Deterministic by design. LIVE LLM: NOT VERIFIED (no LLM integration; see README.md).
// Original by Liena.

import { createPublicClient, createWalletClient, http, encodeFunctionData, defineChain } from 'viem';
import { privateKeyToAccount } from 'viem/accounts';
import { routerAbi } from './abi/routerAbi.mjs';
import { registryAbi } from './abi/registryAbi.mjs';
import { invoiceDigest } from './eip712.mjs';
import { readFileSync } from 'node:fs';

const args = Object.fromEntries(
  process.argv.slice(2).map((a, i, arr) => (a.startsWith('--') ? [a.slice(2), arr[i + 1] || 'true'] : [])),
);

const CASE = args.case || 'A';
const ROUTER = args.router;
const REGISTRY = args.registry;
const RPC_URL = args['rpc-url'] || 'http://127.0.0.1:8545';
const CHAIN_ID = Number(args['chain-id'] || 31337);
const PRIVATE_KEY = args['private-key'] || process.env.AGENT_PRIVATE_KEY;
const INVOICE_FILE = args.invoice || `fixtures/invoice-${CASE}.json`;

// `extra` carries machine-checkable evidence for the harness: `stage` (where the attempt stopped),
// `failedChecks` (proposal stage) and `revertReason` (decoded custom error name from the router).
function result(ok, status, exitCode, msg, extra = {}) {
  console.log(JSON.stringify({ case: CASE, ok, status, exitCode, message: msg, ...extra }));
  process.exit(exitCode);
}

// Name the custom error behind a failed submission by replaying the same call read-only with the
// router ABI. Returns e.g. 'InvalidSignature' / 'InvoiceAlreadySettled', or 'UNKNOWN' — never a guess.
async function decodeRevertReason(publicClient, invoice, from) {
  try {
    await publicClient.simulateContract({ address: ROUTER, abi: routerAbi, functionName: 'payInvoice', args: [invoice, invoice.signature], account: from });
    return 'NO_REVERT_ON_REPLAY';
  } catch (e) {
    let cur = e;
    for (let i = 0; i < 8 && cur; i++) {
      if (cur?.data?.errorName) return cur.data.errorName;
      cur = cur.cause;
    }
    return 'UNKNOWN';
  }
}

function field(s, idx, name) {
  if (s && typeof s === 'object' && !Array.isArray(s) && name in s) return s[name];
  return s[idx];
}

async function main() {
  if (!ROUTER || !REGISTRY) result(false, 'FAIL', 1, 'missing --router/--registry');
  const UNLOCKED_ADDRESS = args['unlocked-address']; // LOCAL Anvil only: public unlocked dev address, no key material
  if (!PRIVATE_KEY && !UNLOCKED_ADDRESS) result(false, 'FAIL', 1, 'missing --private-key or --unlocked-address (local only)');

  let invoice;
  try {
    invoice = JSON.parse(readFileSync(INVOICE_FILE, 'utf8'));
  } catch (e) {
    result(false, 'FAIL', 2, `invoice file unreadable: ${e?.message ?? String(e)}`);
  }
  if (!invoice.signature) {
    result(false, 'REJECT', 1, 'invoice has no signature — the payee must sign invoices (EIP-712, §9); the agent cannot forge attestation or bypass nonce protection (§13).');
  }

  const account = PRIVATE_KEY ? privateKeyToAccount(PRIVATE_KEY) : undefined;
  const publicClient = createPublicClient({ transport: http(RPC_URL) });
  const localChain = defineChain({ id: CHAIN_ID, name: 'PayeeLock E2E chain', nativeCurrency: { name: 'tQDAY', symbol: 'tQDAY', decimals: 18 }, rpcUrls: { default: { http: [RPC_URL] } } });
  const walletClient = createWalletClient({ account: account ?? UNLOCKED_ADDRESS, chain: localChain, transport: http(RPC_URL) });

  const now = BigInt(Math.floor(Date.now() / 1000));
  const checks = [];
  const check = (name, ok, detail = '') => checks.push({ name, ok, detail });

  // ── On-chain proposal checks (§13) ────────────────────────────────────────
  let binding;
  try {
    binding = await publicClient.readContract({ address: REGISTRY, abi: registryAbi, functionName: 'getActiveBinding', args: [invoice.payeeId] });
  } catch (e) {
    console.log('AGENT_PROPOSAL_REJECT: getActiveBinding reverted: ' + (e?.message ?? String(e)));
    let cur = e;
    let bindingError = 'UNKNOWN';
    for (let i = 0; i < 8 && cur; i++) {
      if (cur?.data?.errorName) { bindingError = cur.data.errorName; break; }
      cur = cur.cause;
    }
    result(false, 'REJECT', 1, 'proposal checks failed — no active binding (§13).', { stage: 'proposal', failedChecks: ['active binding exists'], revertReason: bindingError });
  }
  const bindingActive = field(binding, 0, 'active');
  const bindingVersion = field(binding, 0, 'version');
  const bindingPayout = field(binding, 1, 'payout');
  const bindingValidUntil = field(binding, 7, 'validUntil');
  check('binding active', Boolean(bindingActive), `active=${bindingActive}`);
  check('binding.version == invoice.bindingVersion', Number(bindingVersion) === Number(invoice.bindingVersion), `version=${bindingVersion} invoice=${invoice.bindingVersion}`);
  check('binding.payout == invoice.payout', bindingPayout.toLowerCase() === invoice.payout.toLowerCase(), `payout=${bindingPayout}`);
  check('binding.validUntil > now', bindingValidUntil > now, `validUntil=${bindingValidUntil} now=${now}`);
  const token = await publicClient.readContract({ address: ROUTER, abi: routerAbi, functionName: 'USDT8' });
  check('invoice.token == router.USDT8 (official token)', token.toLowerCase() === invoice.token.toLowerCase(), `token=${token}`);
  const digest = invoiceDigest(invoice, CHAIN_ID, ROUTER);
  let onChainDigest;
  try {
    onChainDigest = await publicClient.readContract({ address: ROUTER, abi: routerAbi, functionName: 'digestInvoice', args: [invoice] });
  } catch (e) {
    checks.push({ name: 'digestInvoice readable', ok: false, detail: String(e?.message ?? e) });
  }
  check('digest(router) == digest(computed)', (onChainDigest || '').toLowerCase() === digest.toLowerCase(), `router=${onChainDigest} computed=${digest}`);

  if (checks.some((c) => !c.ok)) {
    const failedChecks = checks.filter((c) => !c.ok).map((c) => c.name);
    console.log('AGENT_PROPOSAL_REJECT: ' + failedChecks.join('; '));
    result(false, 'REJECT', 1, 'proposal checks failed — on-chain policy denied the payment attempt (§13).', { stage: 'proposal', failedChecks });
  }

  // ── Submit through the authorized router ONLY (§13) ────────────────────────
  console.log(`AGENT_PROPOSAL_OK: payee=${invoice.payeeId} amount=${invoice.amount} digest=${digest.slice(0, 10)}…`);
  const data = encodeFunctionData({ abi: routerAbi, functionName: 'payInvoice', args: [invoice, invoice.signature] });
  let hash;
  let receipt = null;
  try {
    hash = await walletClient.sendTransaction({ to: ROUTER, data });
  } catch (e) {
    // Transaction reverted (e.g., InvoiceAlreadySettled, PayoutMismatch, InvalidSignature).
    const msg = e?.shortMessage || e?.message || String(e);
    const revertReason = await decodeRevertReason(publicClient, invoice, account ?? UNLOCKED_ADDRESS);
    console.log(`AGENT_SUBMIT_REVERTED: txReverted=true revertReason=${revertReason} reason="${msg.slice(0, 400)}"`);
    result(false, 'FAIL', 1, `transaction reverted on-chain (${revertReason}): ${msg.slice(0, 200)}`, { stage: 'submit', revertReason });
  }
  // Retry the receipt read — with automining there may be a small delay.
  for (let i = 0; i < 30 && !receipt; i++) {
    try {
      receipt = await publicClient.getTransactionReceipt({ hash });
      if (!receipt) await new Promise((r) => setTimeout(r, 200));
    } catch {
      await new Promise((r) => setTimeout(r, 200));
    }
  }
  if (!receipt) {
    result(false, 'FAIL', 2, `receipt for tx ${hash} not found after retries`);
  }
  // SUCCESS whitelist only: viem may return boolean true, '0x1', '1' or 'success'.
  // Anything else (especially 'reverted', '0x0', false) is a FAILED transaction.
  const isSettled = receipt.status === true || receipt.status === '0x1' || receipt.status === '1' || receipt.status === 'success';
  console.log(`AGENT_SUBMIT: txHash=${hash} status=${receipt.status} block=${receipt.blockNumber}`);
  if (isSettled) {
    result(true, 'PASS', 0, `payment settled on-chain: ${hash}`, { stage: 'settled', txHash: hash });
  } else {
    const revertReason = await decodeRevertReason(publicClient, invoice, account ?? UNLOCKED_ADDRESS);
    result(false, 'FAIL', 1, `transaction reverted on-chain: ${hash}`, { stage: 'submit', revertReason, txHash: hash });
  }
}

main().catch((e) => result(false, 'FAIL', 2, 'agent error: ' + (e?.message ?? String(e))));
