// PayeeLock — web/src/eip712.ts — EIP-712 invoice digest computation (§9).
// Mirrors PaymentRouter._digestInvoice — original implementation by Liena.
import { keccak256, toBytes, concat } from 'viem';
import { AEVUM_TESTNET } from './demo';
import type { Invoice } from './types';

const INV_TYPE_STRING =
  'Invoice(bytes32 payeeId,uint256 bindingVersion,address payout,address token,uint256 amount,address payer,bytes32 invoiceRef,uint256 expiry,uint256 nonce)';

/** 32-byte big-endian word from a hex/number/bigint/Uint8Array value. */
function toWord(v: string | number | bigint | Uint8Array): Uint8Array {
  let hex: string;
  if (typeof v === 'string') hex = v.replace('0x', '').padStart(64, '0');
  else if (typeof v === 'number') hex = v.toString(16).padStart(64, '0');
  else if (typeof v === 'bigint') hex = v.toString(16).padStart(64, '0');
  else {
    // Uint8Array → pad to 32 bytes left
    const out = new Uint8Array(32);
    out.set(v, 32 - v.length);
    return out;
  }
  if (hex.length !== 64) throw new Error(`toWord: bad length for ${String(v)}`);
  const out = new Uint8Array(32);
  for (let i = 0; i < 32; i++) out[i] = parseInt(hex.slice(i * 2, i * 2 + 2), 16);
  return out;
}

function cat(...arrs: Uint8Array[]): Uint8Array {
  const out = new Uint8Array(arrs.reduce((a, b) => a + b.length, 0));
  let o = 0;
  for (const a of arrs) {
    out.set(a, o);
    o += a.length;
  }
  return out;
}

const str = (s: string) => toBytes(s) as Uint8Array;
const k = (x: string | Uint8Array): string => keccak256(x as any);

/** EIP-712 domain separator for PayeeLock/2 (matches OZ EIP712._buildDomainSeparator). */
export function domainSeparator(verifyingContract: string, chainId: number): string {
  const typeHash = keccak256(str('EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)'));
  const nameHash = keccak256(str('PayeeLock'));
  const versionHash = keccak256(str('2'));
  const sep = cat(toWord(typeHash), toWord(nameHash), toWord(versionHash), toWord(chainId), toWord(verifyingContract));
  return k(sep);
}

/** Router Invoice struct digest (abi.encode of the static struct). */
export function invoiceDigest(invoice: Invoice, chainId: number, verifyingContract: string): string {
  const typeHash = keccak256(str(INV_TYPE_STRING));
  const structHash = keccak256(
    cat(
      toWord(typeHash),
      toWord(invoice.payeeId),
      toWord(invoice.bindingVersion),
      toWord(invoice.payout),
      toWord(invoice.token),
      toWord(invoice.amount),
      toWord(invoice.payer),
      toWord(invoice.invoiceRef),
      toWord(invoice.expiry),
      toWord(invoice.nonce),
    ),
  );
  const separator = domainSeparator(verifyingContract, chainId);
  return k(cat(Uint8Array.of(0x19, 0x01), toWord(separator), toWord(structHash)));
}

/** Settlement commitment (mirrors PaymentRouter._settle keccak256 formula). */
export function settlementCommitment(digest: string, invoice: Invoice): string {
  return k(
    cat(
      toWord(digest),
      toWord(invoice.payeeId),
      toWord(invoice.bindingVersion),
      toWord(invoice.payout),
      toWord(invoice.token),
      toWord(invoice.amount),
      toWord(invoice.payer),
    ),
  );
}
