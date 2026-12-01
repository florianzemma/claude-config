#!/usr/bin/env python3
"""Test comportemental de claude/skills/pr-watch/pr-watch.sh.

Un faux `gh` sur le PATH sert des réponses d'API GitHub figées : le test vérifie
que seule l'activité d'autrui, hors bots, postérieure au dernier passage remonte,
et que l'état de la veille garde l'ID du heartbeat jusqu'à stop.
"""

from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

SCRIPT = Path(__file__).parent / "claude/skills/pr-watch/pr-watch.sh"
PR_HOST = "git.example.com"
PR_URL = f"https://{PR_HOST}/acme/shop/pull/42"
ME = "me"
LAST_SEEN = "2026-01-10T00:00:00Z"
BEFORE = "2026-01-09T12:00:00Z"
AFTER = "2026-01-10T08:00:00Z"
LATER = "2026-01-11T00:00:00Z"
USAGE_ERROR = 64
HEARTBEAT_ID = "hb_123"

HUMAN = {"login": "alice", "type": "User"}
MYSELF = {"login": ME, "type": "User"}
BOT = {"login": "ci[bot]", "type": "Bot"}

FAKE_GH = """#!/usr/bin/env python3
import json, os, sys
fixtures = json.load(open(os.environ["FAKE_GH_FIXTURES"]))
if sys.argv[1:4] != ["api", "--hostname", os.environ["FAKE_GH_HOST"]]:
    sys.exit(f"faux gh : hôte GitHub non transmis {sys.argv[1:]}")
endpoint = sys.argv[-1]
if endpoint not in fixtures:
    sys.exit(f"faux gh : endpoint inattendu {endpoint}")
if endpoint == os.environ.get("FAKE_GH_FAILING_ENDPOINT"):
    sys.exit("faux gh : HTTP 502")
if isinstance(fixtures[endpoint], list) and "--paginate" not in sys.argv:
    sys.exit(f"faux gh : liste non paginée {endpoint}")
print(json.dumps(fixtures[endpoint]))
"""


def comment(url: str, user: dict, at: str | None, **extra: object) -> dict:
    return {"id": url, "user": user, "html_url": url, "body": "texte", **extra, "created_at": at}


def review(url: str, user: dict, at: str | None, body: str = "texte", verdict: str = "COMMENTED") -> dict:
    return {"id": url, "user": user, "html_url": url, "body": body, "state": verdict, "submitted_at": at}


FIXTURES = {
    "user": {"login": ME},
    "repos/acme/shop/pulls/42": {"state": "closed", "merged": True},
    "repos/acme/shop/issues/42/comments": [
        comment("c-alice-after", HUMAN, AFTER),
        comment("c-alice-before", HUMAN, BEFORE),
        comment("c-me-after", MYSELF, AFTER),
        comment("c-bot-after", BOT, AFTER),
    ],
    "repos/acme/shop/pulls/42/reviews": [
        review("r-alice-after", HUMAN, AFTER),
        review("r-pending", HUMAN, None),
        review("r-inline-only", HUMAN, AFTER, body=""),
        review("r-approved-silent", HUMAN, AFTER, body="", verdict="APPROVED"),
    ],
    "repos/acme/shop/pulls/42/comments": [
        comment("rc-alice-reply", HUMAN, AFTER, path="src/a.ts", in_reply_to_id=1),
        comment("rc-me-after", MYSELF, AFTER, path="src/a.ts"),
    ],
}
EXPECTED_ACTIVITY = {"c-alice-after", "r-alice-after", "r-approved-silent", "rc-alice-reply"}
FAILING_ENDPOINTS = ["repos/acme/shop/pulls/42", "repos/acme/shop/issues/42/comments", "repos/acme/shop/pulls/42/reviews", "repos/acme/shop/pulls/42/comments", "user"]
ALREADY_WATCHED = 3


def run(workdir: Path, *args: str, failing_endpoint: str = "") -> subprocess.CompletedProcess[str]:
    env = {
        "FAKE_GH_FAILING_ENDPOINT": failing_endpoint,
        **os.environ,
        "PATH": f"{workdir / 'bin'}:{os.environ['PATH']}",
        "FAKE_GH_FIXTURES": str(workdir / "fixtures.json"),
        "FAKE_GH_HOST": PR_HOST,
        "PR_WATCH_STATE_DIR": str(workdir / "state"),
    }
    return subprocess.run(["bash", str(SCRIPT), *args], capture_output=True, text=True, env=env)


def prepare(workdir: Path) -> None:
    (workdir / "bin").mkdir()
    fake_gh = workdir / "bin/gh"
    fake_gh.write_text(FAKE_GH)
    fake_gh.chmod(0o755)
    (workdir / "fixtures.json").write_text(json.dumps(FIXTURES))


def invalid_input_cases(workdir: Path) -> list[str]:
    failures = []
    not_started = run(workdir, "check", PR_URL)
    if not_started.returncode == 0 or "lance start" not in not_started.stderr:
        failures.append("check sans veille démarrée devrait échouer en disant de lancer start")
    if run(workdir, "check", "https://gitlab.example.com/x/y/-/merge_requests/1").returncode != USAGE_ERROR:
        failures.append("une URL qui n'est pas une PR GitHub devrait être refusée")
    if run(workdir, "start", PR_URL).returncode != USAGE_ERROR:
        failures.append("start sans ID de heartbeat devrait être refusé")
    if run(workdir, "can-start", PR_URL).returncode != 0:
        failures.append("can-start sur une PR non veillée devrait réussir")
    if run(workdir, "can-start", "https://gitlab.example.com/x/y/-/merge_requests/1").returncode != USAGE_ERROR:
        failures.append("can-start devrait refuser une URL qui n'est pas une PR GitHub")
    return failures


def watch_lifecycle_cases(workdir: Path) -> list[str]:
    failures = []
    start = run(workdir, "start", PR_URL, HEARTBEAT_ID)
    if start.returncode != 0:
        return [f"start a échoué : {start.stderr.strip()}"]
    if run(workdir, "ack", PR_URL, "pas-une-date").returncode != USAGE_ERROR:
        failures.append("ack avec une date invalide devrait être refusé")
    if run(workdir, "can-start", PR_URL).returncode != ALREADY_WATCHED:
        failures.append("can-start sur une PR déjà veillée devrait être refusé")
    if run(workdir, "start", PR_URL, "hb_other").returncode != ALREADY_WATCHED:
        failures.append("un second start ne doit pas écraser le heartbeat de la veille")

    run(workdir, "ack", PR_URL, LAST_SEEN)
    result = run(workdir, "check", PR_URL)
    if result.returncode != 0:
        return [f"check a échoué : {result.stderr.strip()}"]
    report = json.loads(result.stdout)
    activity = {item["url"] for item in report["activity"]}
    if activity != EXPECTED_ACTIVITY:
        failures.append(f"activité attendue {sorted(EXPECTED_ACTIVITY)}, obtenue {sorted(activity)}")
    if report["state"] != "merged":
        failures.append(f"état attendu merged, obtenu {report['state']}")
    if report.get("heartbeatId") != HEARTBEAT_ID:
        failures.append(f"heartbeatId attendu {HEARTBEAT_ID}, obtenu {report.get('heartbeatId')}")

    for endpoint in FAILING_ENDPOINTS:
        if run(workdir, "check", PR_URL, failing_endpoint=endpoint).returncode == 0:
            failures.append(f"un échec de l'API sur {endpoint} doit faire échouer check")
    if json.loads(run(workdir, "check", PR_URL).stdout)["since"] != LAST_SEEN:
        failures.append("check ne doit pas avancer le dernier passage (seul ack le fait)")
    if any("id" not in item for item in report["activity"]):
        failures.append("chaque élément d'activité doit porter son id (lien avec in_reply_to_id)")
    run(workdir, "ack", PR_URL, LATER)
    if json.loads(run(workdir, "check", PR_URL).stdout)["activity"]:
        failures.append("après ack, l'activité déjà vue ne doit plus remonter")

    run(workdir, "stop", PR_URL)
    if run(workdir, "check", PR_URL).returncode == 0:
        failures.append("après stop, la veille ne doit plus exister")
    return failures


def main() -> int:
    with tempfile.TemporaryDirectory() as tmp:
        workdir = Path(tmp)
        prepare(workdir)
        failures = invalid_input_cases(workdir) + watch_lifecycle_cases(workdir)
    for failure in failures:
        print(f"FAIL: pr-watch : {failure}")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
