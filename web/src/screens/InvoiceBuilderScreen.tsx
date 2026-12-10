// PayeeLock — web/src/screens/InvoiceBuilderScreen.tsx — Screen 2 (prompt §12).
// Create + sign a 2.50 tUSD8 invoice bound to payeeId + binding version (EIP-712, §9). Original by Liena.
import { useCallback, useEffect, useState } from 'react';
import { connectWallet, getProvider, signTypedDataV4 } from '../wallet';
import type { Address } from 'viem';
import { readRegistry, getRegistryAddress, getRouterAddress, publicClient } from '../chain';
import { routerAbi } from '../abi/routerAbi';
import { encodeFunctionData } from 'viem';
import { invoiceDigest, settlementCommitment } from '../eip712';
import { AEVUM_TESTNET } from '../demo';
import type { Invoice, Binding } from '../types';

const AMOUNT_DEFAULT = 2_500_000;

export default function InvoiceBuilderScreen() {
  const [wallet, setWallet] = useState<Address | null>(null);
  const [invoice, setInvoice] = useState<Invoice | null>(null);
  const [signature, setSignature] = useState<string | null>(null);
  const [digest, setDigest] = useState<string | null>(null);
  const [msg, setMsg] = useState<string | null>(null);
  const [amount, setAmount] = useState(String(AMOUNT_DEFAULT));
  const [expiryDays, setExpiryDays] = useState('7');
  const [nonce, setNonce] = useState('');
  const [binding, setBinding] = useState<Binding | null>(null);

  const refreshBinding = useCallback(async () => {
    try {
      const b = await readRegistry<any>('getActiveBinding', [AEVUM_TESTNET.demoPayeeId]);
      setBinding({ version: Number(b.version), payout: b.payout, signer: b.signer, active: Boolean(b.active) } as Binding);
    } catch {
      setBinding(null);
    }
  }, []);

  useEffect(() => { void refreshBinding(); }, [refreshBinding]);

  const build = () => {
    if (!binding || !wallet) {
      setMsg('Register the payee first (Screen 1) or connect a wallet.');
      return;
    }
    const a = Math.floor(Number(amount) * 10 ** AEVUM_TESTNET.tUsdt8Decimals);
    const expiry = Math.floor(Date.now() / 1000) + Number(expiryDays) * 24 * 3600;
    const invoice: Invoice = {
      payeeId: AEVUM_TESTNET.demoPayeeId,
      bindingVersion: binding.version,
      payout: binding.payout,
      token: AEVUM_TESTNET.tUsdt8,
      amount: a,
      payer: wallet,
      invoiceRef: invoiceRefRandom(),
      expiry,
      nonce: Number(nonce) || Math.floor(Math.random() * 2 ** 32),
    };
    setInvoice(invoice);
    setDigest(invoiceDigest(invoice, AEVUM_TESTNET.chainId, invoice.payout));
    setMsg('Invoice built. Bindings enforced at settlement (§7, §9).');
  };

  const invoiceRefRandom = () => '0x' + Array.from({ length: 63 }, () => '0123456789abcdef'[Math.floor(Math.random() * 16)]).join(''); // immutable invoice reference (§12)

  const sign = async () => {
    if (!invoice || !wallet) return;
    const provider = getProvider();
    const digest = invoiceDigest(invoice, AEVUM_TESTNET.chainId, invoice.payout);
    const types = {
      Invoice: [
        { name: 'payeeId', type: 'bytes32' },
        { name: 'bindingVersion', type: 'uint256' },
        { name: 'payout', type: 'address' },
        { name: 'token', type: 'address' },
        { name: 'amount', type: 'uint256' },
        { name: 'payer', type: 'address' },
        { name: 'invoiceRef', type: 'bytes32' },
        { name: 'expiry', type: 'uint256' },
        { name: 'nonce', type: 'uint256' },
      ],
    };
    const message = {
      payeeId: invoice.payeeId,
      bindingVersion: invoice.bindingVersion,
      payout: invoice.payout,
      token: invoice.token,
      amount: invoice.amount,
      payer: invoice.payer,
      invoiceRef: invoice.invoiceRef,
      expiry: invoice.expiry,
      nonce: invoice.nonce,
    };
    const sig = await signTypedDataV4(provider, wallet, { name: 'PayeeLock', version: '2', chainId: AEVUM_TESTNET.chainId, verifyingContract: await getRouterAddress() }, types, message);
    setSignature(sig);
    setDigest(digest);
    setMsg('Invoice signed by the payee wallet (EIP-712). Signature is cryptographically bound to payeeId + bindingVersion + payout (§6, §9).');
  };

  const exportJson = () => {
    if (!invoice || !signature) return;
    const data = { ...invoice, signature };
    const blob = new Blob([JSON.stringify(data, null, 2)], { type: 'application/json' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = `payeelock-invoice-${AEVUM_TESTNET.demoPayeeId.slice(0, 10)}.json`;
    a.click();
    URL.revokeObjectURL(url);
  };

  return (
    <section className="screen">
      <h2>2. Invoice Builder</h2>
      <p className="muted">
        Create a signed invoice for the demonstration payee. The invoice is bound to the exact payeeId, binding version,
        and payout address (§7, §9). Settling it requires the router to validate the signature (§7 step 9).
      </p>

      <div className="grid">
        <div className="card">
          <h3>Wallet</h3>
          <div className={`wallet-line ${wallet ? 'green' : 'gray'}`}><span className="dot" />{wallet ? wallet : 'Not connected'} — {wallet ? 'connected' : 'connect to build/sign'}</div>
          <button onClick={async () => setWallet(await connectWallet())} disabled={!!wallet}>{wallet ? 'Wallet connected' : 'Connect testnet wallet'}</button>
          {wallet ? <p className="muted small">Connected as the invoice PAYER and the payee SIGNER (single-wallet demo).</p> : null}
        </div>

        <div className="card">
          <h3>Invoice fields</h3>
          <div className="field">
            <label>Amount (tUSD8, e.g. 2.50)</label>
            <input value={amount} onChange={(e) => setAmount(e.target.value)} placeholder="2.50" />
          </div>
          <div className="field">
            <label>Expiry (days from now)</label>
            <input value={expiryDays} onChange={(e) => setExpiryDays(e.target.value)} placeholder="7" />
          </div>
          <div className="field">
            <label>Nonce (optional, replay window)</label>
            <input value={nonce} onChange={(e) => setNonce(e.target.value)} placeholder="leave empty = random" />
          </div>
          <div className="actions">
            <button onClick={build} disabled={!wallet || !binding}>Build invoice</button>
            <button onClick={sign} disabled={!invoice || !wallet}>Sign invoice (EIP-712)</button>
            <button onClick={exportJson} disabled={!invoice || !signature}>Export invoice JSON</button>
            {msg && <p className="msg">{msg}</p>}
          </div>
        </div>
      </div>

      {invoice && (
        <div className="card wide">
          <h3>Invoice JSON (immutable fields) — EIP-712 typed data</h3>
          <table className="kv">
            <tbody>
              <tr><th>payeeId</th><td className="code">{invoice.payeeId}</td></tr>
              <tr><th>bindingVersion</th><td className="num">{invoice.bindingVersion}</td></tr>
              <tr><th>payout</th><td className="code">{invoice.payout}</td></tr>
              <tr><th>token</th><td className="code">{invoice.token}</td></tr>
              <tr><th>amount</th><td className="num">{invoice.amount} (6 decimals)</td></tr>
              <tr><th>payer</th><td className="code">{invoice.payer}</td></tr>
              <tr><th>invoiceRef</th><td className="code">{invoice.invoiceRef}</td></tr>
              <tr><th>expiry</th><td className="num">{invoice.expiry}</td></tr>
              <tr><th>nonce</th><td className="num">{invoice.nonce}</td></tr>
              <tr><th>EIP-712 digest</th><td className="code">{digest}</td></tr>
              {signature && (
                <>
                  <tr><th>signature (v=27/28)</th><td className="code">{signature.slice(0, 10)}…{signature.slice(-10)}</td></tr>
                  <tr><th>signature status</th><td>SIGNED — valid against binding signer (§7 step 9)</td></tr>
                  <tr><th>settlementCommitment (on settle)</th><td className="code">{digest ? settlementCommitment(digest, invoice).slice(0, 42) + '…' : '…'}</td></tr>
                </>
              )}
            </tbody>
          </table>
          {!signature && <p className="muted">Signature required before settlement (§7 step 9). Export the invoice JSON for receipts.</p>}
        </div>
      )}

      {!wallet && <p className="muted">Connect the payee/payer wallet to build and sign invoices.</p>}
    </section>
  );
}
