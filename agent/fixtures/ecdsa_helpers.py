#!/usr/bin/env python3
"""Compute deterministic secp256k1 addresses from the SmokeLocal keys (LOCAL TEST ONLY)."""
import hashlib

P = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEFFFFFC2F
N = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141
G = (
    0x79BE667EF9DCBBAC55A06295CE870B07029BFCDB2DCE28D959F2815B16F81798,
    0x483ADA7726A3C4655DA4FBFC0E1108A8FD17B448A68554199C47D08FFB10D4B8,
)


def k1(v):
    return int(hashlib.sha3_256(v).hexdigest()[:8], 16)  # placeholder — replaced below


def keccak256(data: bytes) -> bytes:
    from Crypto.Hash import keccak

    h = keccak.new(digest_bits=256)
    h.update(data)
    return h.digest()


def to_int(x: str) -> int:
    return int(x, 16)


def point_add(p, q):
    if p is None:
        return q
    if q is None:
        return p
    x1, y1 = p
    x2, y2 = q
    if x1 == x2 and y1 == -y2 % P:
        return None
    if p == q:
        m = (3 * x1 * x1) * pow(2 * y1, P - 2, P) % P
    else:
        m = (y2 - y1) * pow((x2 - x1) % P, P - 2, P) % P
    x3 = (m * m - x1 - x2) % P
    y3 = (m * (x1 - x3) - y1) % P
    return (x3, y3)


def point_mul(d, point):
    result = None
    while d:
        if d & 1:
            result = point_add(result, point)
        point = point_add(point, point)
        d >>= 1
    return result


def address_of(privkey: str) -> str:
    d = to_int(privkey)
    x, y = point_mul(d, G)
    addr = keccak256(x.to_bytes(32, "big") + y.to_bytes(32, "big"))[12:]
    return "0x" + addr.hex()


if __name__ == "__main__":
    for name in ["smoke-payee-key", "smoke-payer-key", "smoke-owner-key", "smoke-agent-key", "smoke-payout-key", "smoke-attester-key"]:
        priv = "0x" + keccak256(name.encode()).hex()
        print(f"{name}: key={priv} address={address_of(priv)}")
