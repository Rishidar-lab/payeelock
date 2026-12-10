// PayeeLock — agent/eip712.mjs — EIP-712 invoice digest (port of web/src/eip712.ts, §9). Original by Liena.
import { keccak256, toBytes } from 'viem';

const INV_TYPE_STRING =
  'Invoice(bytes32 payeeId,uint256 bindingVersion,address payout,address token,uint256 amount,address payer,bytes32 invoiceRef,uint256 expiry,uint256 nonce)';
const DOMAIN_TYPE_HASH = keccak256(toBytes('EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)'));

function toWord(v) {
  let hex;
  if (typeof v === 'string') hex = v.replace('0x', '').padStart(64, '0');
  else if (typeof v === 'number') hex = BigInt(v).toString(16).padStart(64, '0');
  else if (typeof v === 'bigint') hex = v.toString(16).padStart(64, '0');
  else {
    const out = new Uint8Array(32);
    out.set(v, 32 - v.length);
    return out;
  }
  const out = new Uint8Array(32);
  for (let i = 0; i < 32; i++) out[i] = parseInt(hex.slice(i * 2, i * 2 + 2), 16);
  return out;
}
function cat(...arrs) {
  const out = new Uint8Array(arrs.reduce((a, b) => a + b.length, 0));
  let o = 0;
  for (const a of arrs) { out.set(a, o); o += a.length; }
  return out;
}
const str = (s) => toBytes(s);
const k = (x) => keccak256(x);

export function domainSeparator(verifyingContract, chainId) {
  return k(cat(toWord(DOMAIN_TYPE_HASH), toWord(keccak256(str('PayeeLock'))), toWord(keccak256(str('2'))), toWord(chainId), toWord(verifyingContract)));
}

export function invoiceDigest(invoice, chainId, verifyingContract) {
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
  return k(cat(Uint8Array.of(0x19, 0x01), toWord(domainSeparator(verifyingContract, chainId)), toWord(structHash)));
}
