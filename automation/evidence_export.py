"""PayeeLock — automation/evidence_export.py — sanitized evidence archive + SHA-256 manifest.
Exports PUBLIC artifacts only. No keys, no env files, no private data."""
from __future__ import annotations

import hashlib
import json
import tarfile
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
EXPORT_DIR = ROOT.parent  # outside the repository


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(65536), b""):
            h.update(block)
    return "0x" + h.hexdigest()


def export_bundle(run_id: str) -> str:
    run_dir = ROOT / "evidence" / "runs" / run_id
    if not run_dir.exists():
        # export all evidence if no specific run exists
        run_dir = ROOT / "evidence"
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    out = EXPORT_DIR / f"payeelock-evidence-{run_id}-{stamp}.tar.gz"
    allowed_suffixes = {".json", ".jsonl", ".txt", ".md", ".png", ".sh", ".py"}
    with tarfile.open(out, "w:gz") as tf:
        for p in sorted(run_dir.rglob("*")):
            if p.is_file() and p.suffix.lower() in allowed_suffixes and not any(k in str(p).lower() for k in ("keystore","wallet","secret","private")):
                tf.add(p, arcname=str(p.relative_to(ROOT)))
        for name in ("PAYEELOCK_EXECUTION_REPORT_20261123.md", "PAYEELOCK_SECURITY_GATE.md",
                     "PAYEELOCK_TESTNET_PREFLIGHT.md", "PAYEELOCK_SUBMISSION_READINESS.md",
                     "LICENSE", "NOTICE.md", "README.md"):
            p = ROOT / name
            if p.exists():
                tf.add(p, arcname=name)
        manifest = {"archive": out.name, "generated_utc": datetime.now(timezone.utc).isoformat(),
                    "source_run": run_id, "files": {}, "note": "PUBLIC artifacts only; no keys or credentials"}
        # checksums computed on source files before archiving
        for p in sorted(run_dir.rglob("*")):
            if p.is_file() and p.suffix.lower() in allowed_suffixes and not any(k in str(p).lower() for k in ("keystore","wallet","secret","private")):
                manifest["files"][str(p.relative_to(ROOT))] = sha256(p)
        mf = EXPORT_DIR / f"payeelock-evidence-{run_id}-{stamp}.SHA256SUMS.json"
        mf.write_text(json.dumps(manifest, indent=2))
        tf.add(mf, arcname=mf.name)
    instructions = EXPORT_DIR / f"payeelock-evidence-{run_id}-{stamp}.TRANSFER.txt"
    instructions.write_text(
        "PayeeLock evidence bundle — prepared for transfer.\n"
        f"SOURCE: {out}\n"
        f"CHECKSUM: {mf}\n"
        "Verify on destination: sha256sum <archive> | diff - <(jq -r .archive <checksum>)\n"
        "Transfer (existing SCP/Tailscale workflow; destination details NOT assumed):\n"
        "  scp <SOURCE> <user>@<verified-host>:~/\n"
        "Do NOT guess the phone IP, SSH port or credentials. Confirm the destination first.\n"
    )
    return str(out)
