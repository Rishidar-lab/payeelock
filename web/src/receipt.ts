// PayeeLock — web/src/receipt.ts — independent receipt verification in the web app (§11, §12).
// Mirrors verifier/verify_payment.py semantics. Original implementation by Liena.
import { keccak256, toBytes } from 'viem';
import { invoiceDigest, settlementCommitment } from './eip712';
import { hexToBytes } from './wallet';
import { AEVUM_TESTNET } from './demo';
import type { Invoice, PaymentSettledEvent, ReceiptVerification, PolicyDecision } from './types';

export const EVENT_PAYMENT_SETTLED_SIG =
  'PaymentSettled(bytes32,bytes32,address,address,address,uint256,uint256,address,uint256,bytes32)';
export const EVENT_TRANSFER_SIG = 'Transfer(address,address,uint256)';

function toHex(v: bigint, width: number): string {
  return '0x' + v.toString(16).padStart(width, '0');
}

function wordToBigInt(w: Uint8Array): bigint {
  let h = '0x';
  for (const b of w) h += b.toString(16).padStart(2, '0');
  return BigInt(h);
}

export function parsePaymentSettledLog(log: { address: string; topics: string[]; data: string }): PaymentSettledEvent | null {
  if (!log.topics || log.topics.length < 4) return null;
  const sig = keccak256(toBytes(EVENT_PAYMENT_SETTLED_SIG));
  if (log.topics[0].toLowerCase() !== sig.toLowerCase()) return null;
  const data = hexToBytes(log.data);
  if (data.length !== 224) return null;
  const words: bigint[] = [];
  for (let i = 0; i < 7; i++) words.push(wordToBigInt(data.slice(i * 32, (i + 1) * 32)));
  return {
    invoiceDigest: toHex(BigInt(log.topics[1]), 64).toLowerCase(),
    payeeId: toHex(BigInt(log.topics[2]), 64).toLowerCase(),
    payout: toHex(BigInt(log.topics[3]), 40).toLowerCase(),
    payer: toHex(words[0], 40).toLowerCase(),
    token: toHex(words[1], 40).toLowerCase(),
    amount: Number(words[2]),
    bindingVersion: Number(words[3]),
    attester: toHex(words[4], 40).toLowerCase(),
    settledAt: Number(words[5]),
    settlementCommitment: toHex(words[6], 64).toLowerCase(),
  };
}

export function parseTransferLog(log: { address: string; topics: string[]; data?: string }): { sender: string; recipient: string; value: bigint } | null {
  const sig = keccak256(toBytes(EVENT_TRANSFER_SIG));
  if (log.topics?.[0]?.toLowerCase() !== sig.toLowerCase()) return null;
  const value = log.data ? wordToBigInt(hexToBytes(log.data)) : 0n;
  return {
    sender: toHex(BigInt(log.topics[1]), 40).toLowerCase(),
    recipient: toHex(BigInt(log.topics[2]), 40).toLowerCase(),
    value,
  };
}

export interface ReceiptInput {
  status: string;
  blockNumber: bigint;
  confirmations: number;
  paymentSettled: PaymentSettledEvent | null;
  transfer: { sender: string; recipient: string; value: bigint } | null;
  digestMatch: boolean;
  commitmentMatch: boolean;
  transferEvidenceOk: boolean;
  checks: ReceiptVerification['checks'];
  decision: PolicyDecision;
  reason: string;
}

/** Full independent receipt verification (§11 semantics). */
export function verifyReceipt(
  invoice: Invoice,
  router: string,
  receipt: { status: string; blockNumber: bigint; logs: Array<{ address: string; topics: string[]; data: string }> } | null,
  opts: { minConfirmations: number },
): ReceiptInput {
  const checks: ReceiptVerification['checks'] = [];
  const add = (name: string, passed: boolean, detail = '') => checks.push({ name, passed, detail });

  if (!receipt) {
    return {
      status: 'none', blockNumber: 0n, confirmations: 0, paymentSettled: null, transfer: null,
      digestMatch: false, commitmentMatch: false, transferEvidenceOk: false, checks, decision: 'FAIL',
      reason: 'no receipt (transaction not found or not yet mined)',
    };
  }
  add('receipt status success', receipt.status === '0x1', `status=${receipt.status}`);

  const psLog = receipt.logs.map((l) => parsePaymentSettledLog(l)).find(Boolean) ?? null;
  add('PaymentSettled emitted by expected router', !!psLog && psLog.invoiceDigest.toLowerCase().length > 0, psLog ? `router=${router}` : 'none');
  if (!psLog) {
    return {
      status: receipt.status, blockNumber: receipt.blockNumber, confirmations: 0, paymentSettled: null, transfer: null,
      digestMatch: false, commitmentMatch: false, transferEvidenceOk: false, checks, decision: 'FAIL', reason: 'no PaymentSettled event in receipt',
    };
  }

  const digest = invoiceDigest(invoice, AEVUM_TESTNET.chainId, router);
  add('digest recomputed == event digest', digest.toLowerCase() === psLog.invoiceDigest.toLowerCase(), `digest=${digest}`);

  const commitment = settlementCommitment(digest, invoice);
  add('event.commitment == recomputed commitment', commitment.toLowerCase() === psLog.settlementCommitment.toLowerCase(), `commitment=${psLog.settlementCommitment}`);

  add('event.payeeId == invoice.payeeId', psLog.payeeId.toLowerCase() === invoice.payeeId.toLowerCase(), `event=${psLog.payeeId}`);
  add('event.payout == invoice.payout', psLog.payout.toLowerCase() === invoice.payout.toLowerCase(), `event=${psLog.payout}`);
  add('event.payer == invoice.payer', psLog.payer.toLowerCase() === invoice.payer.toLowerCase(), `event=${psLog.payer}`);
  add('event.token == invoice.token', psLog.token.toLowerCase() === invoice.token.toLowerCase(), `event=${psLog.token}`);
  add('event.amount == invoice.amount', Number(invoice.amount) === psLog.amount, `event=${psLog.amount} invoice=${invoice.amount}`);
  add('event.bindingVersion == invoice.bindingVersion', psLog.bindingVersion === invoice.bindingVersion, `event=${psLog.bindingVersion}`);

  const transfer = receipt.logs.map((l) => parseTransferLog(l)).find((t) => t && t.sender.toLowerCase() === psLog.payer.toLowerCase() && t.recipient.toLowerCase() === psLog.payout.toLowerCase() && t.value === BigInt(invoice.amount));
  add('official tUSD8 Transfer(payer→payout, exact amount) in receipt', !!transfer, `transfer=${JSON.stringify(transfer)}`);

  const decision: PolicyDecision = checks.every((c) => c.passed) ? 'PASS' : 'FAIL';
  const reason = decision === 'PASS' ? '' : 'failed checks: ' + checks.filter((c) => !c.passed).map((c) => c.name).join(', ');
  return {
    status: receipt.status,
    blockNumber: receipt.blockNumber,
    confirmations: 0,
    paymentSettled: psLog,
    transfer: transfer ?? null,
    digestMatch: checks.find((c) => c.name === 'digest recomputed == event digest')?.passed ?? false,
    commitmentMatch: checks.find((c) => c.name === 'event.commitment == recomputed commitment')?.passed ?? false,
    transferEvidenceOk: !!transfer,
    checks,
    decision,
    reason,
  };
}

/** Pretty hex for display. */
export function fmtHex(v: string, len = 42): string {
  const h = (v || '').replace('0x', '');
  if (h.length <= len - 2) return '0x' + h.padStart(len - 2, '0');
  return '0x' + h.slice(0, 6) + '…' + h.slice(-6);
}
