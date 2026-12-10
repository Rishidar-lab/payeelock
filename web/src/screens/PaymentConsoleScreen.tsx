// PayeeLock — web/src/screens/PaymentConsoleScreen.tsx — Screen 3 (prompt §12, §8).
// Payer: approve + payInvoice. Agent: payFor on behalf of an owner who granted this wallet.
// Decisions that do not touch the chain live in ../payflow.ts and are unit-tested (web/tests).
import { useEffect, useMemo, useRef, useState } from 'react';
import { connectWallet, getProvider, walletSendTransaction, getWalletChainId, switchToAevum, onWalletChange } from '../wallet';
import { encodeFunctionData, type Address } from 'viem';
import { readToken, publicClient, getRouterAddress } from '../chain';
import { tokenAbi } from '../abi/tokenAbi';
import { routerAbi } from '../abi/routerAbi';
import { AEVUM_TESTNET } from '../demo';
import { formatUnits, isExpectedChain, classifyWalletError, phaseFromReceipt, createSubmitGuard, reviewInvoice, saveTx, loadTx, type TxPhase, type SavedTx, type InvoiceReview } from '../payflow';

// The router ABI is imported untyped (not `as const`), so its calls are encoded through a loose signature.
const encodeRouter = encodeFunctionData as unknown as (a: { abi: unknown; functionName: string; args: unknown[] }) => `0x${string}`;
const explorer = (txHash: string) => `${AEVUM_TESTNET.explorer}/tx/${txHash}`;
const PHASE_TEXT: Record<TxPhase, string> = {
  idle: '', awaiting_wallet: 'Waiting for you to confirm in your wallet…', pending: 'Submitted. Waiting for the chain to confirm…',
  confirmed: 'Confirmed on chain.', failed: 'Failed.', rejected: 'Rejected in wallet. Nothing was sent.',
};
const KIND_TEXT = { approve: 'Approval', pay: 'Payment', agent: 'Agent payment' } as const;

export default function PaymentConsoleScreen() {
  const [payer, setPayer] = useState<Address | null>(null);
  const [walletChain, setWalletChain] = useState<number>(Number.NaN);
  const [balance, setBalance] = useState<bigint | null>(null);
  const [allowance, setAllowance] = useState<bigint | null>(null);
  const [symbol, setSymbol] = useState<string | null>(null);
  const [invoiceJson, setInvoiceJson] = useState('');
  const [recipientConfirmed, setRecipientConfirmed] = useState(false);
  const [agentOwner, setAgentOwner] = useState('');
  const [tx, setTxState] = useState<SavedTx | null>(() => loadTx(window.sessionStorage));
  const [msg, setMsg] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const guard = useRef(createSubmitGuard()).current;

  const setTx = (t: SavedTx | null) => { saveTx(window.sessionStorage, t); setTxState(t); };
  const onAevum = isExpectedChain(walletChain, AEVUM_TESTNET.chainId);

  let review: InvoiceReview | null = null; let reviewError: string | null = null;
  if (invoiceJson.trim()) {
    try { review = reviewInvoice(invoiceJson, AEVUM_TESTNET.tUsdt8, AEVUM_TESTNET.tUsdt8Decimals, Math.floor(Date.now() / 1000)); }
    catch (e) { reviewError = (e as Error).message; }
  }
  const invoiceOk = !!review && review.tokenIsExpected && !review.expired;
  const payerMatches = !!review && !!payer && review.payer.toLowerCase() === payer.toLowerCase();

  const refresh = async (who = payer) => {
    if (!who) return;
    try {
      const router = await getRouterAddress();
      const [b, a, s] = await Promise.all([readToken<bigint>('balanceOf', [who]), readToken<bigint>('allowance', [who, router]), readToken<string>('symbol')]);
      setBalance(b); setAllowance(a); setSymbol(s);
    } catch (e) { setMsg('Could not read token state: ' + ((e as Error)?.message ?? String(e))); }
  };

  const connect = async () => {
    try {
      const a = await connectWallet();
      setPayer(a); setWalletChain(await getWalletChainId());
      if (a) await refresh(a); else setMsg('No wallet account was returned.');
    } catch (e) { setMsg(classifyWalletError(e).message); }
  };

  useEffect(() => onWalletChange(async () => { setWalletChain(await getWalletChainId()); setPayer(null); setRecipientConfirmed(false); }), []);
  // The recipient confirmation belongs to one exact invoice text; any edit clears it.
  useEffect(() => { setRecipientConfirmed(false); }, [invoiceJson]);
  // After a reload, a restored pending transaction is re-read from the chain; it is never assumed confirmed.
  useEffect(() => {
    if (!tx || tx.phase !== 'pending') return;
    let live = true;
    publicClient.waitForTransactionReceipt({ hash: tx.hash as `0x${string}` })
      .then((r) => { if (live) setTx({ ...tx, phase: phaseFromReceipt(r.status) }); })
      .catch((e) => { if (live) setMsg('Still pending or not found: ' + ((e as Error)?.message ?? String(e))); });
    return () => { live = false; };
  }, [tx?.hash, tx?.phase]);

  const submit = async (kind: SavedTx['kind'], build: () => Promise<{ to: Address; data: string }>) => {
    const res = await guard.run(async () => {
      setBusy(true); setMsg(null);
      try {
        const call = await build();
        setTxState({ kind, hash: '', phase: 'awaiting_wallet' });
        const hash = await walletSendTransaction({ ...call, from: payer! });
        setTx({ kind, hash, phase: 'pending' });
        const receipt = await publicClient.waitForTransactionReceipt({ hash: hash as `0x${string}` });
        const phase = phaseFromReceipt(receipt.status);
        setTx({ kind, hash, phase });
        if (phase === 'failed') setMsg(`${KIND_TEXT[kind]} was mined but reverted.`);
        await refresh();
      } catch (e) {
        const c = classifyWalletError(e);
        setTxState((prev) => (prev && prev.hash ? { ...prev, phase: 'failed' } : { kind, hash: '', phase: c.phase }));
        setMsg(c.phase === 'rejected' ? c.message : `${KIND_TEXT[kind]} failed: ${c.message}`);
        if (/WRONG_NETWORK/.test(c.message)) setWalletChain(await getWalletChainId());
      } finally { setBusy(false); }
    });
    if (!res.ran) setMsg('A request is already in progress. Wait for it to finish.');
  };

  const parsed = useMemo(() => { try { return JSON.parse(invoiceJson); } catch { return null; } }, [invoiceJson]);
  const invoiceArg = () => ({ ...parsed, amount: BigInt(parsed.amount), expiry: BigInt(parsed.expiry), nonce: BigInt(parsed.nonce), bindingVersion: Number(parsed.bindingVersion) });

  const approve = () => submit('approve', async () => ({
    to: AEVUM_TESTNET.tUsdt8 as Address,
    data: encodeFunctionData({ abi: tokenAbi, functionName: 'approve', args: [await getRouterAddress(), BigInt(review!.amountBase)] }),
  }));
  const payDirect = () => submit('pay', async () => ({
    to: await getRouterAddress(),
    data: encodeRouter({ abi: routerAbi, functionName: 'payInvoice', args: [invoiceArg(), parsed.signature ?? '0x'] }),
  }));
  const agentPay = () => submit('agent', async () => ({
    to: await getRouterAddress(),
    data: encodeRouter({ abi: routerAbi, functionName: 'payFor', args: [agentOwner, invoiceArg(), parsed.signature ?? '0x'] }),
  }));

  const canAct = !!payer && onAevum && !busy;
  const canPay = canAct && invoiceOk && recipientConfirmed;
  const needsApproval = !!review && allowance !== null && allowance < BigInt(review.amountBase);
  const ownerOk = /^0x[0-9a-fA-F]{40}$/.test(agentOwner);
  const provider = getProvider();
  const fmt = (v: bigint | null) => (v === null ? '…' : `${formatUnits(v, AEVUM_TESTNET.tUsdt8Decimals)} ${symbol ?? AEVUM_TESTNET.tUsdt8Symbol}`);

  return (
    <section className="screen">
      <h2>3. Payment Console</h2>
      <p className="muted">
        Approve bounded tUSD8 spending and pay the signed invoice. <strong>AEVUM TESTNET ONLY</strong>. Transaction
        status is read from the chain, not inferred from submission.
      </p>

      <div className="grid">
        <div className="card">
          <h3>Payer wallet</h3>
          <div className={`wallet-line ${payer ? 'green' : 'gray'}`} data-testid="wallet-line"><span className="dot" />{payer ?? 'Not connected'}</div>
          <button onClick={connect} disabled={!provider || !!payer || busy} data-testid="connect">{payer ? 'Wallet connected' : 'Connect payer wallet'}</button>
          {!provider && <p className="muted small">No wallet detected. Install a wallet such as MetaMask to continue.</p>}
          {payer && onAevum && <p className="msg ok small" data-testid="network-ok">Wallet is on {AEVUM_TESTNET.chainName} (chain {AEVUM_TESTNET.chainId}).</p>}
          {payer && !onAevum && (
            <div className="msg warn" role="alert" data-testid="wrong-network">
              Wrong network: your wallet is on chain {Number.isNaN(walletChain) ? 'unknown' : walletChain}. Payments are disabled until it is on{' '}
              {AEVUM_TESTNET.chainName} (chain {AEVUM_TESTNET.chainId}).{' '}
              <button onClick={async () => { try { await switchToAevum(); setWalletChain(await getWalletChainId()); } catch (e) { setMsg(classifyWalletError(e).message); } }}>Switch network</button>
            </div>
          )}
        </div>

        <div className="card">
          <h3>tUSD8 token state</h3>
          <table className="kv">
            <tbody>
              <tr><th>Balance</th><td className="num" data-testid="balance">{fmt(balance)}</td></tr>
              <tr><th>Allowance on router</th><td className="num" data-testid="allowance">{fmt(allowance)}</td></tr>
            </tbody>
          </table>
          <p className="muted small">Amounts are shown in whole tUSD8 ({AEVUM_TESTNET.tUsdt8Decimals} decimal places). 1 tUSD8 = 1,000,000 base units.</p>
          <div className="actions">
            <button onClick={() => refresh()} disabled={!payer || busy}>Refresh state</button>
          </div>
        </div>

        <div className="card">
          <h3>Invoice JSON</h3>
          <textarea
            className="codearea"
            rows={10}
            data-testid="invoice"
            placeholder='{"payeeId":"0x…","bindingVersion":1,"payout":"0x…","token":"0x456569838f1d43009A91ebA4263147Afd7233483","amount":2500000,"payer":"0x…","invoiceRef":"0x…","expiry":1764012345,"nonce":1001,"signature":"0x…"}'
            value={invoiceJson}
            onChange={(e) => setInvoiceJson(e.target.value)}
          />
          {reviewError && <p className="msg warn" role="alert" data-testid="invoice-error">{reviewError}</p>}
        </div>

        <div className="card">
          <h3>Confirm the recipient</h3>
          {!review && <p className="muted">Paste a signed invoice to see who will be paid and how much.</p>}
          {review && (
            <>
              <table className="kv" data-testid="review">
                <tbody>
                  <tr><th>You pay</th><td className="num"><strong data-testid="review-amount">{review.amountDisplay} {AEVUM_TESTNET.tUsdt8Symbol}</strong> <span className="muted small">({review.amountBase} base units)</span></td></tr>
                  <tr><th>To (payout address)</th><td className="code" data-testid="review-payout">{review.payout}</td></tr>
                  <tr><th>Registered payee id</th><td className="code">{review.payeeId}</td></tr>
                  <tr><th>Invoice is addressed to</th><td className="code">{review.payer}</td></tr>
                  <tr><th>Expires</th><td>{review.expiryIso}</td></tr>
                </tbody>
              </table>
              {!review.tokenIsExpected && <p className="msg warn" role="alert">This invoice is for a different token than official tUSD8. Paying is disabled.</p>}
              {review.expired && <p className="msg warn" role="alert">This invoice has expired. Paying is disabled.</p>}
              {payer && !payerMatches && <p className="msg warn small">The connected wallet is not the payer named in the invoice. A direct payment will be rejected by the contract; use the agent path only if the owner has granted this wallet.</p>}
              <label className="check">
                <input type="checkbox" data-testid="confirm-recipient" checked={recipientConfirmed} disabled={!invoiceOk} onChange={(e) => setRecipientConfirmed(e.target.checked)} />{' '}
                I have checked the payout address and the amount above.
              </label>
              <div className="actions">
                <button onClick={approve} disabled={!canPay} data-testid="approve">Approve {review.amountDisplay} {AEVUM_TESTNET.tUsdt8Symbol}</button>
                <button onClick={payDirect} disabled={!canPay || needsApproval} data-testid="pay">Pay invoice</button>
              </div>
              {needsApproval && canPay && <p className="muted small">Approve the exact invoice amount first; then pay.</p>}
              <details>
                <summary>Pay as an agent for another owner</summary>
                <p className="muted small">The connected wallet pays from the owner's balance. This only works if that owner has granted this wallet on the router.</p>
                <input className="codearea" placeholder="Owner address 0x…" value={agentOwner} onChange={(e) => setAgentOwner(e.target.value.trim())} />
                <button onClick={agentPay} disabled={!canPay || !ownerOk}>Pay via agent</button>
              </details>
            </>
          )}
        </div>

        <div className="card">
          <h3>Transaction status (from chain)</h3>
          {!tx && <p className="muted">Nothing submitted yet.</p>}
          {tx && (
            <p className={`msg ${tx.phase === 'confirmed' ? 'ok' : tx.phase === 'failed' || tx.phase === 'rejected' ? 'warn' : ''}`} data-testid="tx-status" role="status">
              {KIND_TEXT[tx.kind]}: {PHASE_TEXT[tx.phase]}{' '}
              {tx.hash && <a href={explorer(tx.hash)} target="_blank" rel="noopener noreferrer" className="code">{tx.hash.slice(0, 14)}…</a>}
            </p>
          )}
          {msg && <p className="msg" data-testid="msg">{msg}</p>}
          {tx && (tx.phase === 'confirmed' || tx.phase === 'failed' || tx.phase === 'rejected') && <button onClick={() => { setTx(null); setMsg(null); }}>Clear</button>}
        </div>
      </div>
    </section>
  );
}
