#!/usr/bin/env python3
"""Deterministic Carnelian Shrek invariant scanner. No network, no LLM."""
from __future__ import annotations

import os, re, subprocess, sys
from pathlib import Path

ROOT = Path(subprocess.check_output(["git", "rev-parse", "--show-toplevel"], text=True).strip())


def git(*a: str) -> str:
    return subprocess.check_output(["git", *a], cwd=ROOT, text=True).strip()


def base() -> str:
    env = os.environ.get("BASE_REF", "").strip()
    if env:
        subprocess.check_call(["git", "rev-parse", "--verify", "--quiet", env], cwd=ROOT)
        return env
    for r in ("main", "master", "origin/main", "origin/master"):
        if subprocess.call(["git", "rev-parse", "--verify", "--quiet", r], cwd=ROOT) == 0:
            return r
    sys.exit("error: could not resolve base ref")


BASE, out = base(), []
MB = git("merge-base", "HEAD", BASE)
files = [p for p in git("diff", "--name-only", f"{MB}...HEAD").splitlines() if p]
FORBIDDEN = re.compile(r"^(config/master\.key|.*\.(pem|p12)|.*credentials\.yml\.enc)$", re.I)
RULES = [
    ("BLOCKER", re.compile(r"""(?:execute|exec_query|where|find_by_sql|select_all)\s*\(?\s*['"`].*?\#\{"""), "raw SQL with interpolation"),
    ("BLOCKER", re.compile(r"Rails\.logger.*(?:access_token|refresh_token|client_secret|master\.key)", re.I), "token/secret logged"),
    ("BLOCKER", re.compile(r"(?:https?://)?(?:192\.168\.\d{1,3}\.\d{1,3}|10\.\d{1,3}\.\d{1,3}\.\d{1,3}|172\.(?:1[6-9]|2\d|3[0-1])\.\d{1,3}\.\d{1,3})(?::\d+)?"), "hardcoded private LAN host/IP"),
    ("HIGH", re.compile(r"\.(?:update|update!|create|create!|assign_attributes|build)\s*\(\s*params(?:\[|\.to_unsafe)"), "mass-assign from unfiltered params"),
    ("BLOCKER", re.compile(r"""(?:access_token|refresh_token|client_secret)\s*[:=]\s*['"][^'"]{12,}['"]"""), "literal OAuth/token secret"),
]
SKIP_LAN = re.compile(r"(mock_|fixtures/|sample_|seeds/)")
SCAN = re.compile(r"\.(rb|rake|yml|yaml|env|sh)$", re.I)

print(f"Shrek invariant scan · base={BASE} · merge-base={MB[:12]} · files={len(files)}")
for rel in files:
    if FORBIDDEN.match(rel):
        out.append(("BLOCKER", rel, "forbidden credential/PII path in diff"))
    path = ROOT / rel
    if not path.is_file() or not (SCAN.search(rel) or rel.startswith(("app/", "lib/", "config/", "script", "db/"))):
        continue
    text, lan = path.read_text(encoding="utf-8", errors="replace"), not SKIP_LAN.search(rel)
    for n, line in enumerate(text.splitlines(), 1):
        if line.lstrip().startswith("#"):
            continue
        for sev, rx, msg in RULES:
            if msg.endswith("LAN host/IP") and not lan:
                continue
            if rx.search(line):
                out.append((sev, f"{rel}:{n}", msg))
    if (
        rel.startswith("app/jobs/") and rel.endswith(".rb") and "application_job.rb" not in rel
        and re.search(r"def\s+perform\b", text) and not re.search(r"\b(?:retry_on|discard_on)\b", text)
    ):
        out.append(("MED", rel, "job perform without retry_on/discard_on (check idempotency)"))

if not out:
    print("OK — no mechanical invariant findings"); raise SystemExit(0)
for row in out:
    print("|".join(row))
print(f"FLAGGED — {len(out)} finding(s)"); raise SystemExit(1)
