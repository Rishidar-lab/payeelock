import { test } from 'node:test';
import assert from 'node:assert/strict';
import { formatUnits, parseChainId, isExpectedChain, classifyWalletError, phaseFromReceipt, createSubmitGuard, reviewInvoice, saveTx, loadTx } from '../src/payflow.ts';

const TOKEN = '0x456569838f1d43009A91ebA4263147Afd7233483';
const A = '0x' + '11'.repeat(20), B = '0x' + '22'.repeat(20), ID = '0x' + 'ab'.repeat(32);
const inv = (o: object = {}) => JSON.stringify({ payeeId: ID, bindingVersion: 1, payout: A, token: TOKEN, amount: 2500000, payer: B, invoiceRef: ID, expiry: 4102444800, nonce: 1, ...o });

test('six-decimal display is exact and never rounds', () => {
  assert.equal(formatUnits(2500000n), '2.50');
  assert.equal(formatUnits('1'), '0.000001');
  assert.equal(formatUnits(999999n), '0.999999');
  assert.equal(formatUnits(1000000n), '1.00');
  assert.equal(formatUnits(0n), '0.00');
  assert.equal(formatUnits(123456789012345678901234567890n), '123456789012345678901234.56789');
  assert.equal(formatUnits(1500000000000000000n, 18), '1.50');
});

test('chain id parsing and the wrong-network decision', () => {
  assert.equal(parseChainId('0xabe5'), 44005);
  assert.equal(parseChainId(44005), 44005);
  assert.ok(isExpectedChain('0xabe5', 44005));
  assert.ok(!isExpectedChain('0x1', 44005));
  assert.ok(!isExpectedChain(undefined, 44005));
  assert.ok(!isExpectedChain('', 44005));
});

test('a wallet rejection is reported as a rejection, not as a revert', () => {
  assert.equal(classifyWalletError({ code: 4001, message: 'MetaMask Tx Signature: User denied transaction signature.' }).phase, 'rejected');
  assert.equal(classifyWalletError(new Error('User rejected the request.')).phase, 'rejected');
  assert.equal(classifyWalletError({ cause: { code: 4001 }, message: 'x' }).phase, 'rejected');
  const f = classifyWalletError(new Error('execution reverted: InvoiceAlreadySettled'));
  assert.equal(f.phase, 'failed'); assert.match(f.message, /InvoiceAlreadySettled/);
});

test('only an explicit success receipt is confirmed', () => {
  assert.equal(phaseFromReceipt('success'), 'confirmed');
  assert.equal(phaseFromReceipt('reverted'), 'failed');
  assert.equal(phaseFromReceipt(undefined), 'failed');
});

test('a second click while a submission is in flight does not submit again', async () => {
  const g = createSubmitGuard(); let calls = 0; let release!: () => void;
  const first = g.run(() => new Promise<void>((r) => { calls++; release = r; }));
  const second = await g.run(async () => { calls++; });
  assert.deepEqual(second, { ran: false }); assert.equal(calls, 1); assert.ok(g.busy);
  release(); await first; assert.ok(!g.busy);
  assert.equal((await g.run(async () => 7) as { ran: true; value: number }).value, 7);
});

test('the guard is released when the submission throws', async () => {
  const g = createSubmitGuard();
  await assert.rejects(g.run(async () => { throw new Error('boom'); }));
  assert.ok(!g.busy);
});

test('invoice review shows the recipient and the exact amount, and flags problems', () => {
  const r = reviewInvoice(inv(), TOKEN, 6, 1796000000);
  assert.equal(r.payout, A); assert.equal(r.amountDisplay, '2.50'); assert.equal(r.amountBase, '2500000');
  assert.ok(r.tokenIsExpected); assert.ok(!r.expired); assert.equal(r.expiryIso, '2100-01-01T00:00:00.000Z');
  assert.ok(reviewInvoice(inv({ expiry: 1 }), TOKEN, 6, 1796000000).expired);
  assert.ok(!reviewInvoice(inv({ token: A }), TOKEN, 6, 1796000000).tokenIsExpected);
  assert.throws(() => reviewInvoice('{', TOKEN, 6, 0), /not valid JSON/);
  assert.throws(() => reviewInvoice(inv({ payout: '0x12' }), TOKEN, 6, 0), /payout/);
  assert.throws(() => reviewInvoice(inv({ amount: 0 }), TOKEN, 6, 0), /greater than zero/);
  assert.throws(() => reviewInvoice(inv({ amount: '2.5' }), TOKEN, 6, 0), /not an integer/);
});

test('a reloaded page never restores an unconfirmed transaction as confirmed', () => {
  const m = new Map<string, string>();
  const store = { getItem: (k: string) => m.get(k) ?? null, setItem: (k: string, v: string) => void m.set(k, v), removeItem: (k: string) => void m.delete(k) };
  const hash = '0x' + 'cd'.repeat(32);
  assert.equal(loadTx(store), null);
  saveTx(store, { kind: 'pay', hash, phase: 'awaiting_wallet' }); assert.equal(loadTx(store)!.phase, 'pending');
  saveTx(store, { kind: 'pay', hash, phase: 'confirmed' }); assert.equal(loadTx(store)!.phase, 'confirmed');
  m.set('payeelock.lastTx.v1', '{"kind":"pay","hash":"nope","phase":"confirmed"}'); assert.equal(loadTx(store), null);
  m.set('payeelock.lastTx.v1', 'garbage'); assert.equal(loadTx(store), null);
  saveTx(store, null); assert.equal(loadTx(store), null);
});
