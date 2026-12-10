// PayeeLock — web/src/chain.ts — viem public client for Aevum Testnet + read/write helpers.
import { createPublicClient, http, getAddress, type Address, type Chain } from 'viem';
import { AEVUM_TESTNET } from './demo';
import { routerAbi } from './abi/routerAbi';
import { registryAbi } from './abi/registryAbi';
import { tokenAbi } from './abi/tokenAbi';
import { walletSendTransaction } from './wallet';

export const AevumTestnetChain: Chain = {
  id: AEVUM_TESTNET.chainId,
  name: AEVUM_TESTNET.chainName,
  nativeCurrency: { name: 'tQDAY', symbol: AEVUM_TESTNET.gasToken, decimals: AEVUM_TESTNET.gasTokenDecimals },
  rpcUrls: { default: { http: [AEVUM_TESTNET.rpcUrl] } },
};

export const publicClient = createPublicClient({
  chain: AevumTestnetChain,
  transport: http(AEVUM_TESTNET.rpcUrl, { timeout: 20000 }),
});

/** Deployment manifest (written by scripts/deploy.sh — approval-gated, see §24). */
export async function loadManifest(): Promise<{ router?: string; registry?: string; chainId?: number }> {
  const res = await fetch('/aevum-testnet-manifest.json', { cache: 'no-store' });
  if (!res.ok) throw new Error(`HTTP ${res.status}`);
  return res.json();
}

export async function getRouterAddress(): Promise<Address> {
  const manifest = await loadManifest();
  if (!manifest.router) throw new Error('ROUTER_NOT_DEPLOYED (manifest.router missing)');
  return getAddress(manifest.router);
}

export async function getRegistryAddress(): Promise<Address> {
  const manifest = await loadManifest();
  if (!manifest.registry) throw new Error('REGISTRY_NOT_DEPLOYED (manifest.registry missing)');
  return getAddress(manifest.registry);
}

export const readRouter = async <T>(functionName: string, args: unknown[] = []): Promise<T> =>
  publicClient.readContract({
    address: await getRouterAddress(),
    abi: routerAbi,
    functionName,
    args,
  }) as Promise<T>;

export const readRegistry = async <T>(functionName: string, args: unknown[] = []): Promise<T> =>
  publicClient.readContract({
    address: await getRegistryAddress(),
    abi: registryAbi,
    functionName,
    args,
  }) as Promise<T>;

export const readToken = async <T>(functionName: string, args: unknown[] = []): Promise<T> =>
  publicClient.readContract({
    address: AEVUM_TESTNET.tUsdt8,
    abi: tokenAbi,
    functionName,
    args,
  }) as Promise<T>;

export const isAevumTestnet = () => publicClient.getChainId().then((c) => c === AEVUM_TESTNET.chainId);

export const sendTx = async (tx: { to: Address; data: string; value?: bigint | string; gas?: bigint }): Promise<string> =>
  walletSendTransaction({ to: tx.to, data: tx.data, value: tx.value as any });

export const getBlockNumber = async () => publicClient.getBlockNumber();

export const getReceipt = async (hash: string) =>
  publicClient.getTransactionReceipt({ hash: hash as `0x${string}` });
