// PayeeLock — web/src/screens/PaymentReceiptScreen.tsx — Screen 4 (prompt §12, §11, §10).
// Verify actual receipt from the chain and display policy decision (§11 semantics in-app). Original by Liena.
import { useState } from 'react';
import { getReceipt } from '../chain';
import { parsePaymentSettledLog, verifyReceipt, parseTransferLog } from '../receipt';
import { getRouterAddress } from '../chain';
import { AEVUM_TESTNET } from '../demo';
import type { Invoice } from '../types';

export default function PaymentReceiptScreen() {
  const [txHash, setTxHash] = useState('');
  const [invoiceJson, setInvoiceJson] = useState('');
  const [receipt, setReceipt] = useState<Awaited<ReturnType<typeof getReceipt>> | null>(null);
  const [verdict, setVerdict] = useState<ReturnType<typeof verifyReceipt> | null>(null);
  const [msg, setMsg] = useState<string | null>(null);

  const explorer = (hash: string) => `${AEVUM_TESTNET.explorer}/tx/${hash}`;

  const verify = async () => {
    setMsg(null);
    const trimmed = txHash.trim();
    if (!trimmed) { setMsg('Enter a transaction hash.'); return; }
    try {
      const [r, router] = await Promise.all([getReceipt(trimmed), getRouterAddress()]);
      setReceipt(r);
      const invoice = JSON.parse(invoiceJson) as Invoice;
      // Keep legacy numeric fields as strings where the verifier expects numbers:
      invoice.amount = Number(invoice.amount);
      invoice.expiry = Number(invoice.expiry);
      invoice.nonce = Number(invoice.nonce);
      invoice.bindingVersion = Number(invoice.bindingVersion);
      invoice.amount = BigInt(invoice.amount).toString();
      invoice.expiry = BigInt(invoice.expiry).toString();
      invoice.nonce = BigInt(invoice.nonce).toString();
      const transfers = (r?.logs ?? []).map((l) => parseTransferLog(l)).filter(Boolean);
      const transfer = transfers[0] ?? null;
      const v = verifyReceipt(invoice, router as any, r as any, { minConfirmations: 1 });
      setVerdict(v);
    } catch (e: unknown) {
      setVerdict(null);
      setMsg('Verification failed: ' + ((e as Error)?.message ?? String(e)) + ' — is the RPC reachable? INCONCLUSIVE per §11.');
    }
  };

  const exportEvidence = () => {
    if (!verdict?.paymentSettled) { setMsg('Nothing to export — verify a receipt first.'); return; }
    const blob = new Blob([JSON.stringify(verdict.paymentSettled, null, 2)], { type: 'application/json' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = `payeelock-receipt-evidence-${verdict.paymentSettled.invoiceDigest.slice(0, 10)}.json`;
    a.click();
    URL.revokeObjectURL(url);
  };

  return (
    <section className="screen">
      <h2>4. Payment Receipt — Independent Verification</h2>
      <p className="muted">
        Verify the actual receipt on-chain: emits from the expected router, correct event arguments, official tUSD8
        Transfer evidence, settlement commitment (§11, §10). A verification result is NEVER inferred from transaction
        submission.
      </p>

      <div className="grid">
        <div className="card">
          <h3>Inputs</h3>
          <div className="field">
            <label>Transaction hash</label>
            <input value={txHash} onChange={(e) => setTxHash(e.target.value)} placeholder="0x…" />
          </div>
          <div className="field">
            <label>Invoice JSON (from the builder)</label>
            <textarea className="codearea" rows={8} placeholder='{"payeeId":"0x…","bindingVersion":1,"payout":"0x…","token":"0x456569838f1d43009A91ebA4263147Afd7233483","amount":2500000,"payer":"0x…","invoiceRef":"0x…","expiry":1764012345,"nonce":1001,"signature":"0x…"}' value={invoiceJson} onChange={(e) => setInvoiceJson(e.target.value)} />
          </div>
          <div className="actions">
            <button onClick={verify}>Verify receipt</button>
            <button onClick={exportEvidence} disabled={!verdict?.paymentSettled}>Export evidence JSON</button>
            {msg && <p className="msg">{msg}</p>}
          </div>
        </div>

        <div className="card">
          <h3>Receipt (from RPC)</h3>
          <table className="kv">
            <tbody>
              <tr><th>Status</th><td>{receipt?.status ?? '…'}</td></tr>
              <tr><th>Block number</th><td className="num">{receipt ? Number(receipt.blockNumber) : '…'}</td></tr>
              <tr><th>Confirmations</th><td className="num">{verdict?.confirmations ?? 0}</td></tr>
              <tr><th>Transaction hash</th><td className="code">{receipt?.transactionHash?.slice(0, 14) ?? '…'}</td></tr>
            </tbody>
          </table>
          {receipt?.transactionHash && (
            <p className="muted small">
              <a href={explorer(receipt.transactionHash)} target="_blank" rel="noopener noreferrer">Open on {AEVUM_TESTNET.explorer}</a>
            </p>
          )}
        </div>
      </div>

      {verdict && (
        <div className={`card ${verdict.decision === 'PASS' ? 'ok' : 'bad'}`}>
          <h3>Verification result — {verdict.decision}</h3>
          <p>{verdict.reason || 'All checks passed (§11).'}</p>
          <table className="kv">
            <tbody>
              {verdict.paymentSettled && (
                <>
                  <tr><th>invoiceDigest</th><td className="code">{verdict.paymentSettled.invoiceDigest}</td></tr>
                  <tr><th>payeeId</th><td className="code">{verdict.paymentSettled.payeeId}</td></tr>
                  <tr><th>bindingVersion</th><td className="num">{verdict.paymentSettled.bindingVersion}</td></tr>
                  <tr><th>payout</th><td className="code">{verdict.paymentSettled.payout}</td></tr>
                  <tr><th>payer</th><td className="code">{verdict.paymentSettled.payer}</td></tr>
                  <tr><th>token</th><td className="code">{verdict.paymentSettled.token}</td></tr>
                  <tr><th>amount</th><td className="num">{verdict.paymentSettled.amount}</td></tr>
                  <tr><th>attester</th><td className="code">{verdict.paymentSettled.attester}</td></tr>
                  <tr><th>settledAt</th><td className="num">{verdict.paymentSettled.settledAt}</td></tr>
                  <tr><th>settlementCommitment</th><td className="code">{verdict.paymentSettled.settlementCommitment}</td></tr>
                  <tr><th>digestMatch</th><td>{verdict.digestMatch ? 'yes' : 'no'}</td></tr>
                  <tr><th>commitmentMatch</th><td>{verdict.commitmentMatch ? 'yes' : 'no'}</td></tr>
                  <tr><th>transferEvidenceOk</th><td>{verdict.transferEvidenceOk ? 'yes' : 'no'}</td></tr>
                </>
              )}
            </tbody>
          </table>
          {verdict.checks && (
            <ul className="checks">
              {verdict.checks.map((c) => (
                <li key={c.name}>
                  <span className={`check-dot ${c.passed ? 'yes' : 'no'}`} />
                  <span>{c.name}{c.detail ? ` — ${c.detail}` : ''}</span>
                </li>
              ))}
            </ul>
          )}
        </div>
      )}
    </section>
  );
}
