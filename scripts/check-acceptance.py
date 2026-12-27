#!/usr/bin/env python3
"""Shrek: warn on missing Intent/GWT; fail on silent production stubs. Free, offline."""
import os, re, subprocess, sys
from pathlib import Path

GWT_HARD = False  # Harden to True after one cool-down.

def git(*a):
    return subprocess.check_output(["git", "-c", "core.quotepath=false", *a], text=True, errors="replace")

def section(body, name):
    m = re.search(r"(?im)^#{1,6}\s*" + name + r"[^\n]*\n(.*?)(?=^#{1,6}\s|\Z)", body, re.S)
    return m.group(1).strip() if m else ""

def empty(t):
    return not re.sub(r"(?i)[\s.*_…:<>\-]|TODO", "", t)

TEST = re.compile(r"\btest_[A-Za-z0-9]\w*|\b[\w./-]*(?:_test|_spec|\.test|\.spec)\.(?:rb|py|js|ts|tsx)\b")
STUB = re.compile(r"\b(?:(?:Stub|Fake|Mock|Dummy)[A-Z]\w*|[A-Z]\w*(?:Stub|Fake|Mock|Dummy))\b|\.(?:stub)\b|\b(?:mock_client|fake_client|stub_client)\b")
MODE = r"""["'](?:stub|fake|mock|offline)["']"""
DEFAULT = re.compile(r"(?i)(?:fetch|get|getenv)\s*\([^)]*,\s*" + MODE + r"|(?:\|\||\?\?|\bor\b)\s*" + MODE + r"""|OFFLINE_MODE["']?\s*[:=]\s*["']?true\b""")
OPT = re.compile(r"(?i)(?:\b(?:when|case)\s+|==\s*)" + MODE + "|" + MODE + r"\s*==|OFFLINE_MODE|USE_(?:STUBS?|MOCKS?|FAKES?)|Rails\.env\.test\?|\b(?:offline|use_mock\w*|use_stub\w*|prefer_mock\w*|stub_enabled|mock_enabled)\??\b")
NEG = re.compile(r"(?i)\b(?:unless|not|else|elif|elsif|rescue|except)\b|!=|!\s*[\w(]")

def production(p):
    return bool(re.match(r"(?:app|lib|config|src|client/src|manifests|bin)/", p)
        and re.search(r"\.(?:rb|rake|py|js|jsx|ts|tsx|sh|ya?ml)$", p)
        and not re.search(r"(?:^|/)(?:tests?|specs?|__tests__|fixtures|e2e)(?:/|$)|(?:_test|_spec|\.test|\.spec)\.\w+$|(?:^|/)test_[^/]+\.py$|^config/environments/(?:test|development)\.rb$", p))

def opted(s):
    return bool(OPT.search(s)) and not NEG.search(s)

def allowed(lines, i):
    line = lines[i]
    if DEFAULT.search(line):
        return False
    m = re.search(r"\b(?:if|when)\b.*", line)
    if m and opted(m.group(0)) and not re.search(r"\belse\b", line):
        return True
    indent = len(line) - len(line.lstrip())
    for parent in reversed(lines[:i]):
        s = parent.strip()
        n = len(parent) - len(parent.lstrip())
        if not s or s.startswith(("#", "//")) or n >= indent:
            continue
        indent = n
        if re.match(r"(?:if|elif|elsif|when|case)\b", s) and opted(s):
            return True
        # Stub factories are checked where their callers use them.
        if re.match(r"(?:def\s+(?:self\.)?(?:stub|mock|fake)\w*|class\s+(?:\w+::)*(?:Stub|Fake|Mock|Dummy)\w*)", s):
            return True
        if re.match(r"(?:async\s+)?(?:def|function)\b|(?:class|module)\b", s):
            return False
    return False

def gwt(body, changed_prod):
    body = re.sub(r"<!--.*?-->", "", body.replace("\r\n", "\n"), flags=re.S)
    w = ["Missing Intent."] if empty(section(body, r"Intent\b")) else []
    acc = section(body, r"(?:Acceptance|Given\s*/\s*When\s*/\s*Then)")
    if re.search(r"(?i)\bN/A\s*[—–-]+\s*docs(?:/chore)?\b", acc):
        return w + (["Docs/chore exception used with production code changes."] if changed_prod else [])
    scenarios = re.split(r"(?i)(?=\bGiven\b)", acc)[1:]
    if not scenarios:
        w.append("Missing Given/When/Then acceptance scenarios.")
    seen = set()
    for k, sc in enumerate(scenarios, 1):
        m = re.search(r"(?is)\bGiven\b(.*?)\bWhen\b(.*?)\bThen\b(.*)", sc)
        if not m or any(empty(x) for x in (*m.groups()[:2], re.split(r"(?i)\bTest\s*:", m.group(3))[0])):
            w.append(f"Scenario {k} needs a complete Given/When/Then.")
            continue
        refs = re.findall(r"::(test_[A-Za-z0-9]\w*)", sc) or TEST.findall(sc)
        refs = [r for r in refs if r.startswith("test_")] or refs
        if not refs:
            w.append(f"Scenario {k} has no mapped automated test.")
            continue
        ref = refs[0]
        if ref in seen:
            w.append(f"Scenario {k} reuses a test; map each scenario to its own test.")
        seen.add(ref)
        if not Path(ref).is_file() and subprocess.run(["git", "grep", "-q", "-F", "-e", ref, "HEAD", "--"], capture_output=True).returncode:
            w.append(f"Scenario {k} names a test that was not found in the repository.")
    return w

def main():
    os.chdir(git("rev-parse", "--show-toplevel").strip())
    base = os.environ.get("BASE_REF") or os.environ.get("DIFF_BASE") or "origin/main"
    mb = git("merge-base", "HEAD", base).strip()
    added, path, left = {}, None, 0
    for line in git("diff", "-U0", "--no-color", "--no-ext-diff", "--no-renames", mb, "HEAD").splitlines():
        if left and line.startswith("+"):
            if path:
                added.setdefault(path, []).append(num)
            num += 1
            left -= 1
        elif line.startswith("+++ "):
            path = line[6:] if line.startswith("+++ b/") else None
        elif line.startswith("@@"):
            m = re.search(r"\+(\d+)(?:,(\d+))?", line)
            num, left = int(m[1]), int(m[2] or 1)
    errors = []
    for path, nums in sorted(added.items()):
        if production(path) and Path(path).is_file():
            lines = Path(path).read_text(errors="replace").splitlines()
            for n in nums:
                line = lines[n - 1]
                if re.match(r"\s*(?:#|//|\*|import\s|from\s|require\b|class\s|module\s|def\s[^:]*(?:\([^)]*\))?\s*:?\s*$|raise\b|logger\.|Rails\.logger\.|logging\.|print\(|console\.)", line):
                    continue
                if (STUB.search(line) or DEFAULT.search(line)) and not allowed(lines, n - 1):
                    errors.append(f"{path}:{n}: production path uses a stub without explicit opt-in")
    warnings = gwt(os.environ["PR_BODY"], any(production(p) for p in added)) if "PR_BODY" in os.environ else []
    for kind, items in (("warning", warnings), ("error", errors)):
        for item in items:
            print(f"::{kind}::{item}")
    if os.environ.get("GITHUB_OUTPUT"):
        with open(os.environ["GITHUB_OUTPUT"], "a") as f:
            f.write("warnings<<SHREK_END\n" + "\n".join("- [WARN] " + w for w in warnings) + "\nSHREK_END\n")
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as f:
            f.write("### Acceptance and stub checks\n\n" + "\n".join([f"- FLAG: {e}" for e in errors] + [f"- WARN: {w}" for w in warnings] or ["- No findings"]) + "\n")
    return int(bool(errors or (GWT_HARD and warnings)))

if __name__ == "__main__":
    sys.exit(main())
