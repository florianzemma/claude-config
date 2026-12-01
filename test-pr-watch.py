#!/usr/bin/env python3
"""Test comportemental de claude/skills/pr-watch/pr-watch.sh.

Un faux `gh` sur le PATH sert des réponses d'API GitHub figées : le test vérifie
que seule l'activité d'autrui, hors bots, entre le dernier passage et la marge
d'horloge remonte, qu'un échec d'API fait échouer le passage, et que l'état de
la veille garde l'ID du heartbeat jusqu'à stop, sans réseau.
"""

from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
from datetime import datetime, timedelta, timezone
from pathlib import Path

SCRIPT = Path(__file__).parent / "claude/skills/pr-watch/pr-watch.sh"
PR_HOST = "git.example.com"
PR_URL = f"https://{PR_HOST}/acme/shop/pull/42"
NOT_A_GITHUB_PR = "https://gitlab.example.com/x/y/-/merge_requests/1"
UNTRUSTED_URLS = ["https://attacker.example/acme/shop/pull/7", f"https://{PR_HOST}/acme/shop?x=1/pull/7", f"https://{PR_HOST}/ac%20me/shop/pull/7"]
PATH_TRAVERSAL_URLS = ["https://../../../pull/7", f"https://{PR_HOST}/../shop/pull/7", f"https://{PR_HOST}/acme/../pull/7"]
CLOCK_SKEW_MARGIN_SECONDS = 60
ME = "me"
HEARTBEAT_ID = "hb_123"
USAGE_ERROR = 64
ALREADY_WATCHED = 3

LAST_SEEN = "2026-01-10T00:00:00Z"
BEFORE = "2026-01-09T12:00:00Z"
AFTER = "2026-01-10T08:00:00Z"
FUTURE = "2999-01-01T00:00:00Z"
SECONDS_INSIDE_CLOCK_SKEW_MARGIN = 20
RECENT = (datetime.now(timezone.utc) - timedelta(seconds=SECONDS_INSIDE_CLOCK_SKEW_MARGIN)).strftime("%Y-%m-%dT%H:%M:%SZ")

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
if os.environ.get("FAKE_GH_FAILING_ENDPOINT") in (endpoint, "*"):
    sys.exit("faux gh : HTTP 502")
response = fixtures[endpoint]
if isinstance(response, dict) and "pages" in response:
    if "--paginate" not in sys.argv:
        sys.exit(f"faux gh : liste non paginée {endpoint}")
    sys.stdout.write("".join(json.dumps(page) for page in response["pages"]))
else:
    print(json.dumps(response))
"""


def comment(url: str, user: dict, at: str, **extra: object) -> dict:
    return {"id": url, "user": user, "html_url": url, "body": "texte", **extra, "created_at": at}


def review(url: str, user: dict, at: str | None, body: str = "texte", verdict: str = "COMMENTED") -> dict:
    return {"id": url, "user": user, "html_url": url, "body": body, "state": verdict, "submitted_at": at}


def pages(*items_per_page: list[dict]) -> dict:
    return {"pages": list(items_per_page)}


FIXTURES = {
    "user": {"login": ME},
    "repos/acme/shop/pulls/42": {"state": "closed", "merged": True},
    "repos/acme/shop/issues/42/comments": pages([
        comment("c-alice-after", HUMAN, AFTER),
        comment("c-alice-before", HUMAN, BEFORE),
        comment("c-me-after", MYSELF, AFTER),
        comment("c-bot-after", BOT, AFTER),
        comment("c-alice-in-skew-margin", HUMAN, RECENT),
        comment("c-alice-future", HUMAN, FUTURE),
    ]),
    "repos/acme/shop/pulls/42/reviews": pages([
        review("r-alice-after", HUMAN, AFTER),
        review("r-pending", HUMAN, None),
        review("r-inline-only", HUMAN, AFTER, body=""),
        review("r-approved-silent", HUMAN, AFTER, body="", verdict="APPROVED"),
    ]),
    "repos/acme/shop/pulls/42/comments": pages(
        [comment("rc-alice-reply", HUMAN, AFTER, path="src/a.ts", in_reply_to_id=1)],
        [
            comment("rc-me-after", MYSELF, AFTER, path="src/a.ts"),
            comment("rc-drafted-before-submitted-after", HUMAN, BEFORE, path="src/b.ts",
                    pull_request_review_id="r-inline-only"),
        ],
    ),
}
EXPECTED_ACTIVITY = {"c-alice-after", "r-alice-after", "r-approved-silent", "rc-alice-reply",
                     "rc-drafted-before-submitted-after"}
FAILING_ENDPOINTS = list(FIXTURES)


def run(workdir: Path, *args: str, failing_endpoint: str = "") -> subprocess.CompletedProcess[str]:
    env = {
        **os.environ,
        "PATH": f"{workdir / 'bin'}:{os.environ['PATH']}",
        "FAKE_GH_FIXTURES": str(workdir / "fixtures.json"),
        "FAKE_GH_HOST": PR_HOST,
        "FAKE_GH_FAILING_ENDPOINT": failing_endpoint,
        "PR_WATCH_STATE_DIR": str(workdir / "state"),
        "PR_WATCH_HOSTS": f"github.com {PR_HOST}",
    }
    return subprocess.run(["bash", str(SCRIPT), *args], capture_output=True, text=True, env=env)


def prepare(workdir: Path) -> None:
    (workdir / "bin").mkdir()
    fake_gh = workdir / "bin/gh"
    fake_gh.write_text(FAKE_GH)
    fake_gh.chmod(0o755)
    (workdir / "fixtures.json").write_text(json.dumps(FIXTURES))


def unwatched_cases(workdir: Path) -> list[str]:
    failures = []
    not_started = run(workdir, "check", PR_URL)
    if not_started.returncode == 0 or "lance start" not in not_started.stderr:
        failures.append("check sans veille démarrée devrait échouer en disant de lancer start")
    if run(workdir, "check", NOT_A_GITHUB_PR).returncode != USAGE_ERROR:
        failures.append("une URL qui n'est pas une PR GitHub devrait être refusée")
    if run(workdir, "can-start", NOT_A_GITHUB_PR).returncode != USAGE_ERROR:
        failures.append("can-start devrait refuser une URL qui n'est pas une PR GitHub")
    if run(workdir, "can-start", PR_URL).returncode != 0:
        failures.append("can-start sur une PR non veillée devrait réussir")
    if run(workdir, "start", PR_URL).returncode != USAGE_ERROR:
        failures.append("start sans ID de heartbeat devrait être refusé")
    for url in UNTRUSTED_URLS:
        if run(workdir, "can-start", url).returncode != USAGE_ERROR:
            failures.append(f"une URL hors hôtes connus ou hors charset GitHub devrait être refusée : {url}")
    for url in PATH_TRAVERSAL_URLS:
        if run(workdir, "can-start", url).returncode != USAGE_ERROR:
            failures.append(f"une URL qui sort du dossier d'état devrait être refusée : {url}")
    return failures


def start_cases(workdir: Path) -> list[str]:
    start = run(workdir, "start", PR_URL, HEARTBEAT_ID)
    if start.returncode != 0:
        return [f"start a échoué : {start.stderr.strip()}"]
    failures = []
    right_after_start = run(workdir, "check", PR_URL)
    if right_after_start.returncode != 0 or json.loads(right_after_start.stdout)["activity"]:
        return ["juste après start, l'activité antérieure ne doit pas remonter"]
    started_at = datetime.strptime(json.loads(right_after_start.stdout)["since"], "%Y-%m-%dT%H:%M:%SZ")
    if datetime.now(timezone.utc).replace(tzinfo=None) - started_at < timedelta(seconds=CLOCK_SKEW_MARGIN_SECONDS - 5):
        failures.append("start doit appliquer la marge d'horloge, comme check")
    if run(workdir, "ack", PR_URL, "pas-une-date").returncode != USAGE_ERROR:
        failures.append("ack avec une date invalide devrait être refusé")
    if run(workdir, "can-start", PR_URL).returncode != ALREADY_WATCHED:
        failures.append("can-start sur une PR déjà veillée devrait être refusé")
    if run(workdir, "start", PR_URL, "hb_other").returncode != ALREADY_WATCHED:
        failures.append("un second start ne doit pas écraser le heartbeat de la veille")
    return failures


def activity_cases(workdir: Path) -> list[str]:
    run(workdir, "ack", PR_URL, LAST_SEEN)
    result = run(workdir, "check", PR_URL)
    if result.returncode != 0:
        return [f"check a échoué : {result.stderr.strip()}"]
    failures = []
    report = json.loads(result.stdout)
    activity = {item["url"]: item for item in report["activity"]}
    if set(activity) != EXPECTED_ACTIVITY:
        failures.append(f"activité attendue {sorted(EXPECTED_ACTIVITY)}, obtenue {sorted(activity)}")
    if activity.get("rc-drafted-before-submitted-after", {}).get("review_id") != "r-inline-only":
        failures.append("un commentaire de review doit porter le review_id de sa review")
    if any("id" not in item for item in report["activity"]):
        failures.append("chaque élément d'activité doit porter son id (lien avec in_reply_to_id)")
    if report["state"] != "merged":
        failures.append(f"état attendu merged, obtenu {report['state']}")
    if report.get("heartbeatId") != HEARTBEAT_ID:
        failures.append(f"heartbeatId attendu {HEARTBEAT_ID}, obtenu {report.get('heartbeatId')}")
    for endpoint in FAILING_ENDPOINTS:
        if run(workdir, "check", PR_URL, failing_endpoint=endpoint).returncode == 0:
            failures.append(f"un échec de l'API sur {endpoint} doit faire échouer check")
    if json.loads(run(workdir, "check", PR_URL).stdout)["since"] != LAST_SEEN:
        failures.append("check ne doit pas avancer le dernier passage (seul ack le fait)")
    run(workdir, "ack", PR_URL, report["checkedAt"])
    if json.loads(run(workdir, "check", PR_URL).stdout)["activity"]:
        failures.append("après ack, l'activité déjà vue ne doit plus remonter")
    return failures


def stop_cases(workdir: Path) -> list[str]:
    failures = []
    stop = run(workdir, "stop", PR_URL, failing_endpoint="*")
    if stop.returncode != 0 or stop.stdout.strip() != HEARTBEAT_ID:
        failures.append(f"stop doit réussir sans réseau et afficher l'ID du heartbeat : {stop.stderr.strip()}")
    if run(workdir, "check", PR_URL).returncode == 0:
        failures.append("après stop, la veille ne doit plus exister")
    return failures


def main() -> int:
    with tempfile.TemporaryDirectory() as tmp:
        workdir = Path(tmp)
        prepare(workdir)
        failures = unwatched_cases(workdir) + start_cases(workdir) + activity_cases(workdir) + stop_cases(workdir)
    for failure in failures:
        print(f"FAIL: pr-watch : {failure}")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
