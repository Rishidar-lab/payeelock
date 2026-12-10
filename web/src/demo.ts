// PayeeLock — web/src/demo.ts — Aevum Testnet config (verified via wiki.qday.info).
// AEVUM TESTNET IS THE ONLY SUPPORTED CHAIN. No mainnet, no production mode (§12).
export const AEVUM_TESTNET = {
  chainId: 44005,
  chainName: 'QDay Aevum Testnet',
  rpcUrl: 'https://rpc-test.qday.info',
  explorer: 'https://explorer-test.qday.info',
  tUsdt8: '0x456569838f1d43009A91ebA4263147Afd7233483',
  tUsdt8Symbol: 'tUSD8',
  tUsdt8Decimals: 6,
  gasToken: 'tQDAY',
  gasTokenDecimals: 18,
  // Demonstration payee fixture (keccak256("PayeeLock-T1-payee-A"), the PayeeLockTestBase fixture payeeId).
  demoPayeeId: '0x987781355c25843e7494eae25686a0d0bd661172c5ea209664b449a2268aeb0c',
} as const;

export const NOTES = {
  networkBanner: 'AEVUM TESTNET — payment receipts are NOT confirmed on mainnet. Real token settlement requires owner approval (see the repo status notes).',
} as const;
