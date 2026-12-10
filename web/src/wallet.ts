// PayeeLock — web/src/wallet.ts — minimal EIP-1193 wallet integration for MetaMask-style providers (§12).
import type { Address } from 'viem';
import { AEVUM_TESTNET } from './demo';
import { parseChainId, isExpectedChain } from './payflow';

export interface Provider {
  request(args: { method: string; params?: unknown[] }): Promise<unknown>;
  isConnected(): boolean;
}

export function getProvider(): Provider | null {
  const p = (window as unknown as { ethereum?: Provider }).ethereum;
  return p ?? null;
}

export async function connectWallet(): Promise<Address | null> {
  const provider = getProvider();
  if (!provider) return null;
  const accounts = (await provider.request({ method: 'eth_requestAccounts' })) as Address[];
  if (!accounts || accounts.length === 0) return null;
  return accounts[0];
}

/** Chain id the WALLET is on (not the app's read RPC). NaN when the wallet does not answer. */
export async function getWalletChainId(): Promise<number> {
  const provider = getProvider();
  if (!provider) return Number.NaN;
  try { return parseChainId(await provider.request({ method: 'eth_chainId' })); } catch { return Number.NaN; }
}

/** Ask the wallet to switch to Aevum Testnet; if it does not know the chain (4902), offer to add it. */
export async function switchToAevum(): Promise<void> {
  const provider = getProvider();
  if (!provider) throw new Error('No wallet provider connected');
  const chainId = '0x' + AEVUM_TESTNET.chainId.toString(16);
  try {
    await provider.request({ method: 'wallet_switchEthereumChain', params: [{ chainId }] });
  } catch (e: unknown) {
    if ((e as { code?: number })?.code !== 4902) throw e;
    await provider.request({ method: 'wallet_addEthereumChain', params: [{
      chainId, chainName: AEVUM_TESTNET.chainName, rpcUrls: [AEVUM_TESTNET.rpcUrl], blockExplorerUrls: [AEVUM_TESTNET.explorer],
      nativeCurrency: { name: AEVUM_TESTNET.gasToken, symbol: AEVUM_TESTNET.gasToken, decimals: AEVUM_TESTNET.gasTokenDecimals },
    }] });
  }
}

/** Subscribe to wallet chain/account changes. Returns an unsubscribe function. */
export function onWalletChange(cb: () => void): () => void {
  const p = getProvider() as unknown as { on?: (e: string, f: () => void) => void; removeListener?: (e: string, f: () => void) => void } | null;
  if (!p?.on) return () => {};
  p.on('chainChanged', cb); p.on('accountsChanged', cb);
  return () => { p.removeListener?.('chainChanged', cb); p.removeListener?.('accountsChanged', cb); };
}

/**
 * Send a state-changing transaction; returns the tx hash.
 * `from` is REQUIRED by EIP-1193 wallets; it is taken from the connected account. The wallet's chain is
 * checked immediately before sending, so a payment can never be submitted on another network.
 */
export async function walletSendTransaction(tx: { to: Address; data: string; value?: bigint; from?: Address }): Promise<string> {
  const provider = getProvider();
  if (!provider) throw new Error('No wallet provider connected');
  const chain = await getWalletChainId();
  if (!isExpectedChain(chain, AEVUM_TESTNET.chainId)) throw new Error(`WRONG_NETWORK: wallet is on chain ${Number.isNaN(chain) ? 'unknown' : chain}, expected ${AEVUM_TESTNET.chainId}`);
  let from = tx.from;
  if (!from) {
    const accounts = (await provider.request({ method: 'eth_accounts' })) as Address[];
    from = accounts?.[0];
  }
  if (!from) throw new Error('No wallet account connected');
  const params: Record<string, string> = { from, to: tx.to, data: tx.data };
  if (tx.value !== undefined && tx.value !== 0n) params.value = '0x' + BigInt(tx.value).toString(16);
  const hash = await provider.request({ method: 'eth_sendTransaction', params: [params] });
  return hash as string;
}

export const sendTx = walletSendTransaction;

/**
 * Sign a typed (EIP-712) message via the provider.
 * Returns the 65-byte signature (r || s || v). 64-byte wallets are normalized to v=27.
 */
export async function signTypedDataV4(
  provider: Provider | null,
  address: Address,
  domain: { name: string; version: string; chainId: number; verifyingContract: string },
  types: Record<string, Array<{ name: string; type: string }>>,
  message: Record<string, unknown>,
): Promise<string> {
  if (!provider) throw new Error('No wallet provider connected');
  const payload = JSON.stringify({ domain, types, message, primaryType: Object.keys(types)[0] });
  const sig = (await provider.request({ method: 'eth_signTypedData_v4', params: [address, payload] })) as string;
  return normalizeSignature(sig);
}

function normalizeSignature(sigHex: string): string {
  const b = hexToBytes(sigHex);
  if (b.length === 65) return sigHex;
  if (b.length === 64) {
    // Some wallets return r||s only; assume v=27 normalization (router accepts 27/28).
    return sigHex + '1b'; // 27 = 0x1b
  }
  throw new Error(`Unexpected signature length: ${b.length}`);
}

export function hexToBytes(hex: string): Uint8Array {
  const h = hex.replace('0x', '');
  const out = new Uint8Array(h.length / 2);
  for (let i = 0; i < out.length; i++) out[i] = parseInt(h.slice(i * 2, i * 2 + 2), 16);
  return out;
}

export function bytesToHex(bytes: Uint8Array): string {
  return '0x' + Array.from(bytes, (b) => b.toString(16).padStart(2, '0')).join('');
}

export const TESTNET_CONNECT_HINT = 'Connect a testnet wallet (e.g., MetaMask) on the QDay Aevum Testnet chain.';
export const NOT_TESTNET = `A wallet on another chain was detected — please switch to ${AEVUM_TESTNET.chainName}.`;
