// PayeeLock — web/src/screens/PayeeRegistrationScreen.tsx — Screen 1 (prompt §12).
// Connect wallet, register the demonstration payee via the registry. Original by Liena.
import { useState } from 'react';
import { connectWallet, sendTx, getProvider } from '../wallet';
import { readRegistry, getRegistryAddress, publicClient } from '../chain';
import type { Address } from 'viem';
import { registryAbi } from '../abi/registryAbi';
import { encodeFunctionData } from 'viem';
import { AEVUM_TESTNET } from '../demo';
import type { Binding } from '../types';

const fmt = (v: string | undefined) => (v && v.length > 10 ? v.slice(0, 10) + '…' + v.slice(-6) : v || '');

export default function PayeeRegistrationScreen() {
  const [wallet, setWallet] = useState<Address | null>(null);
  const [binding, setBinding] = useState<Binding | null>(null);
  const [msg, setMsg] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [nameCommitment, setNameCommitment] = useState('0x' + 'a1'.repeat(32));

  const refreshBinding = async () => {
    try {
      const b = await readRegistry<any>('getActiveBinding', [AEVUM_TESTNET.demoPayeeId]);
      setBinding({
        version: Number(b.version),
        payout: b.payout,
        signer: b.signer,
        attester: b.attester,
        nameCommitment: b.nameCommitment,
        assuranceLevel: Number(b.assuranceLevel),
        validFrom: Number(b.validFrom),
        validUntil: Number(b.validUntil),
        active: Boolean(b.active),
        supersededAt: Number(b.supersededAt),
      });
    } catch {
      setBinding(null);
    }
  };

  const register = async () => {
    if (!wallet) return;
    setBusy(true);
    setMsg(null);
    try {
      const registry = await getRegistryAddress();
      const validUntil = Math.floor(Date.now() / 1000) + 7 * 24 * 3600;
      // 1) Attester check (§5). authorizeAttester now requires an ALREADY-authorized caller: a wallet
      //    can no longer authorize itself. The registry deployer is the initial attester and must
      //    authorize any other attester wallet (registry.authorizeAttester(<wallet>)).
      const isAttester = await readRegistry<boolean>('isAttester', [wallet]);
      if (!isAttester) {
        setMsg(
          'Registration blocked: the connected wallet is not an authorized attester. The registry deployer ' +
            '(initial attester) must call authorizeAttester(' + wallet + ') first.',
        );
        return;
      }
      // 2) registerPayee(...) — Appends the initial active binding (§5).
      const data = encodeFunctionData({
        abi: registryAbi,
        functionName: 'registerPayee',
        args: [AEVUM_TESTNET.demoPayeeId, wallet, wallet, 0, nameCommitment, '0x' + 'b2'.repeat(32), 0, validUntil],
      });
      const hash = await sendTx({ to: registry, data });
      setMsg('TX (registerPayee): ' + hash);
      await publicClient.waitForTransactionReceipt({ hash: hash as any });
      await refreshBinding();
      setMsg('Registered. Binding refreshed.');
    } catch (e: unknown) {
      setMsg('Registration failed: ' + ((e as Error)?.message ?? String(e)));
    } finally {
      setBusy(false);
    }
  };

  const provider = getProvider();
  return (
    <section className="screen">
      <h2>1. Payee Registration</h2>
      <p className="muted">
        Connect an <strong>authorized attester</strong> wallet (the registry deployer, or a wallet the deployer
        authorized) and register the demonstration payee. Attestation is required (§5); this is L0
        self-asserted assurance — <strong>not</strong> legal identity verification (§5).
      </p>

      <div className="grid">
        <div className="card">
          <h3>Wallet</h3>
          <p className={`wallet-line ${wallet ? 'green' : 'gray'}`}>
            <span className="dot" />
            {wallet ? fmt(wallet) + ' — connected on Aevum Testnet' : 'Not connected'}
          </p>
          <div className="actions">
            <button onClick={async () => setWallet(await connectWallet())} disabled={busy}>
              {wallet ? 'Connected — switch wallet to Aevum Testnet' : 'Connect testnet wallet'}
            </button>
            {msg && <p className={`msg ${msg.startsWith('TX (registerPayee)') ? 'ok' : ''}`}>{msg}</p>}
          </div>
          <p className="muted small">
            {provider ? 'Wallet provider detected. On Aevum Testnet (chain 44005).' : 'No wallet detected — install a MetaMask-style testnet wallet.'}
          </p>
        </div>

        <div className="card">
          <h3>Demonstration payee identity</h3>
          <div className="field">
            <label>payeeId (fixture: keccak256(&ldquo;PayeeLock-T1-payee-A&rdquo;))</label>
            <code className="code">{AEVUM_TESTNET.demoPayeeId}</code>
          </div>
          <div className="field">
            <label>Name commitment (salted, not a private name)</label>
            <input value={nameCommitment} onChange={(e) => setNameCommitment(e.target.value)} placeholder="0x…" />
          </div>
          <div className="actions">
            <button onClick={register} disabled={!wallet || busy}>Register payee (attester + signer)</button>
          </div>
        </div>
      </div>

      {binding && (
        <div className="card">
          <h3>Current binding (registry state)</h3>
          <table className="kv">
            <tbody>
              <tr><th>Version</th><td className="num">{binding.version}</td></tr>
              <tr><th>Payout</th><td className="code">{fmt(binding.payout)}</td></tr>
              <tr><th>Signer (invoice signer)</th><td className="code">{fmt(binding.signer)}</td></tr>
              <tr><th>Attester</th><td className="code">{fmt(binding.attester)}</td></tr>
              <tr><th>Name commitment</th><td className="code">{fmt(binding.nameCommitment)}</td></tr>
              <tr><th>Assurance level</th><td>{binding.assuranceLevel} ({binding.assuranceLevel === 0 ? 'L0 — self-asserted / key-control demonstration' : 'L' + binding.assuranceLevel})</td></tr>
              <tr><th>Valid from</th><td className="num">{binding.validFrom}</td></tr>
              <tr><th>Valid until</th><td className="num">{binding.validUntil}</td></tr>
              <tr><th>Active</th><td>{binding.active ? 'yes' : 'no'}</td></tr>
              <tr><th>Superseded at</th><td className="num">{binding.supersededAt || 0}</td></tr>
            </tbody>
          </table>
          <div className="actions">
            <button onClick={refreshBinding}>Refresh binding</button>
          </div>
        </div>
      )}
      {binding === null && !msg && <p className="muted">No active binding found for the demonstration payee. Register it to proceed.</p>}
    </section>
  );
}
