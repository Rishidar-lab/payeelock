// PayeeLock — web/src/payflow.ts — pure payment-flow logic (no imports, no DOM) so it can be unit-tested
// with `node --test`. Everything the Payment Console decides without touching the chain lives here.

/** Exact base-unit -> display string. Never uses floating point. formatUnits(2500000n, 6) === "2.50". */
export function formatUnits(base: bigint | string | number, decimals = 6, minFraction = 2): string {
  const v = BigInt(base);
  const neg = v < 0n;
  const abs = neg ? -v : v;
  const scale = 10n ** BigInt(decimals);
  const whole = abs / scale;
  let frac = (abs % scale).toString().padStart(decimals, '0').replace(/0+$/, '');
  if (frac.length < minFraction) frac = frac.padEnd(minFraction, '0');
  return `${neg ? '-' : ''}${whole.toString()}${frac ? '.' + frac : ''}`;
}

/** Wallets report chain ids as hex strings ("0xabe5") or numbers. Returns NaN when unreadable. */
export function parseChainId(raw: unknown): number {
  if (typeof raw === 'number') return raw;
  if (typeof raw === 'bigint') return Number(raw);
  if (typeof raw === 'string' && raw.trim() !== '') return Number(raw.startsWith('0x') ? BigInt(raw) : raw);
  return Number.NaN;
}

export const isExpectedChain = (raw: unknown, expected: number): boolean => parseChainId(raw) === expected;

export type TxPhase = 'idle' | 'awaiting_wallet' | 'pending' | 'confirmed' | 'failed' | 'rejected';

/** A wallet refusal is not a contract revert. EIP-1193 code 4001 = user rejected the request. */
export function classifyWalletError(e: unknown): { phase: 'rejected' | 'failed'; message: string } {
  const err = e as { code?: number; message?: string; shortMessage?: string; cause?: { code?: number } } | undefined;
  const code = err?.code ?? err?.cause?.code;
  const message = err?.shortMessage ?? err?.message ?? String(e);
  if (code === 4001 || /user (rejected|denied)|rejected the request|request rejected/i.test(message)) {
    return { phase: 'rejected', message: 'You rejected the request in your wallet. Nothing was sent.' };
  }
  return { phase: 'failed', message };
}

/** Receipt status from the chain -> phase. Anything other than an explicit success is a failure. */
export const phaseFromReceipt = (status: unknown): TxPhase => (status === 'success' || status === 1 || status === '0x1' ? 'confirmed' : 'failed');

/** Refuses a second submission while one is in flight (double click, double tap). */
export function createSubmitGuard() {
  let inFlight = false;
  return {
    get busy() { return inFlight; },
    async run<T>(fn: () => Promise<T>): Promise<{ ran: true; value: T } | { ran: false }> {
      if (inFlight) return { ran: false };
      inFlight = true;
      try { return { ran: true, value: await fn() }; } finally { inFlight = false; }
    },
  };
}

export interface InvoiceReview { payout: string; payeeId: string; payer: string; token: string; amountBase: string; amountDisplay: string; expiryIso: string; expired: boolean; tokenIsExpected: boolean; }

const ADDR = /^0x[0-9a-fA-F]{40}$/;
const B32 = /^0x[0-9a-fA-F]{64}$/;

/** Parses pasted invoice JSON into what the payer must see before paying. Throws a readable Error. */
export function reviewInvoice(json: string, expectedToken: string, decimals: number, nowSeconds: number): InvoiceReview {
  let p: Record<string, unknown>;
  try { p = JSON.parse(json); } catch { throw new Error('Invoice is not valid JSON.'); }
  if (!p || typeof p !== 'object') throw new Error('Invoice is not a JSON object.');
  for (const k of ['payout', 'payer', 'token']) if (!ADDR.test(String(p[k] ?? ''))) throw new Error(`Invoice field "${k}" is not an address.`);
  if (!B32.test(String(p.payeeId ?? ''))) throw new Error('Invoice field "payeeId" is not a 32-byte value.');
  let amount: bigint, expiry: bigint;
  try { amount = BigInt(p.amount as string | number); expiry = BigInt(p.expiry as string | number); } catch { throw new Error('Invoice amount or expiry is not an integer.'); }
  if (amount <= 0n) throw new Error('Invoice amount must be greater than zero.');
  const exp = Number(expiry);
  return {
    payout: String(p.payout), payeeId: String(p.payeeId), payer: String(p.payer), token: String(p.token),
    amountBase: amount.toString(), amountDisplay: formatUnits(amount, decimals),
    expiryIso: Number.isFinite(exp) && exp < 8.64e12 ? new Date(exp * 1000).toISOString() : 'invalid',
    expired: expiry <= BigInt(nowSeconds),
    tokenIsExpected: String(p.token).toLowerCase() === expectedToken.toLowerCase(),
  };
}

export interface SavedTx { kind: 'approve' | 'pay' | 'agent'; hash: string; phase: TxPhase; }
const KEY = 'payeelock.lastTx.v1';
type Store = { getItem(k: string): string | null; setItem(k: string, v: string): void; removeItem(k: string): void };

/** Survives a page reload: a pending hash is restored and re-read from the chain, never assumed confirmed. */
export function saveTx(store: Store, tx: SavedTx | null): void {
  if (!tx) store.removeItem(KEY); else store.setItem(KEY, JSON.stringify(tx));
}
export function loadTx(store: Store): SavedTx | null {
  try {
    const t = JSON.parse(store.getItem(KEY) ?? 'null');
    if (!t || !/^0x[0-9a-fA-F]{64}$/.test(t.hash) || !['approve', 'pay', 'agent'].includes(t.kind)) return null;
    // A restored transaction is only ever "pending" until the chain says otherwise.
    return { kind: t.kind, hash: t.hash, phase: t.phase === 'confirmed' || t.phase === 'failed' ? t.phase : 'pending' };
  } catch { return null; }
}
