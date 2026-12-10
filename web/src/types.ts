// PayeeLock — web/src/types.ts — shared types (Aevum Builder Challenge #1 §12).
export interface Invoice {
  payeeId: string;
  bindingVersion: number;
  payout: string;
  token: string;
  amount: number | string; // 6-decimal amount; JSON round-trips as string in some flows
  payer: string;
  invoiceRef: string;
  expiry: number | string;
  nonce: number | string;
  signature?: string;
}

export interface PaymentSettledEvent {
  invoiceDigest: string;
  payeeId: string;
  payout: string;
  payer: string;
  token: string;
  amount: number;
  bindingVersion: number;
  attester: string;
  settledAt: number;
  settlementCommitment: string;
}

export type PolicyDecision = 'PASS' | 'FAIL' | 'INCONCLUSIVE';

export interface ReceiptVerification {
  status: string;
  receiptBlock: number;
  confirmations: number;
  paymentSettled: PaymentSettledEvent | null;
  transfer: { sender: string; recipient: string; value: number } | null;
  digestMatch: boolean | null;
  commitmentMatch: boolean | null;
  tokenDecimalsOk: boolean | null;
  transferEvidenceOk: boolean;
  settledOk: boolean;
  checks: Array<{ name: string; passed: boolean; detail: string }>;
  decision: PolicyDecision;
  reason: string;
}

export interface Binding {
  version: number;
  payout: string;
  signer: string;
  attester: string;
  nameCommitment: string;
  assuranceLevel: number;
  validFrom: number;
  validUntil: number;
  active: boolean;
  supersededAt: number;
}
