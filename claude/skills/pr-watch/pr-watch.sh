#!/usr/bin/env bash
# Veille d'une PR GitHub : état local + activité d'autrui depuis le dernier passage.
#   can-start <pr-url>             réussit si l'URL est valide et la PR pas encore veillée
#   start <pr-url> <heartbeat-id>  démarre la veille (dernier passage = maintenant)
#   check <pr-url>                 JSON {pr, state, heartbeatId, since, checkedAt, activity[]} ; n'écrit rien
#   ack   <pr-url> <checkedAt>     avance le dernier passage, une fois l'activité traitée
#   stop  <pr-url>                 affiche l'ID du heartbeat et supprime l'état (sans réseau)
set -euo pipefail

readonly KNOWN_GITHUB_HOSTS="${PR_WATCH_HOSTS:-github.com github.m6web.fr}"
readonly STATE_DIR="${PR_WATCH_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/pr-watch}"
readonly PR_URL_PATTERN='^https://([A-Za-z0-9.-]+)/([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+)/pull/([0-9]+)'
readonly DOTS_ONLY_PATTERN='^\.+$'
readonly TIMESTAMP_PATTERN='^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$'
readonly CLOCK_SKEW_MARGIN_SECONDS=60
readonly USAGE_ERROR=64
readonly ALREADY_WATCHED=3

fail_usage() { echo "$1" >&2; exit "$USAGE_ERROR"; }

parse_pr_url() {
  [[ "$1" =~ $PR_URL_PATTERN ]] || fail_usage "URL de PR GitHub invalide : $1"
  HOST="${BASH_REMATCH[1]}"
  NUMBER="${BASH_REMATCH[4]}"
  case " $KNOWN_GITHUB_HOSTS " in
    *" $HOST "*) ;;
    *) fail_usage "hôte GitHub inconnu : $HOST (connus : $KNOWN_GITHUB_HOSTS)" ;;
  esac
  local owner="${BASH_REMATCH[2]}" name="${BASH_REMATCH[3]}" segment
  for segment in "$owner" "$name"; do
    [[ "$segment" =~ $DOTS_ONLY_PATTERN ]] && fail_usage "URL de PR GitHub invalide : $1"
  done
  REPO="$owner/$name"
  STATE_FILE="$STATE_DIR/$HOST/$owner/$name/$NUMBER.json"
}

github_api() { gh api --hostname "$HOST" "$@"; }

utc_seconds_ago() { jq -nr --argjson seconds "$1" 'now - $seconds | strftime("%Y-%m-%dT%H:%M:%SZ")'; }

read_watch() {
  [ -f "$STATE_FILE" ] || { echo "aucune veille démarrée pour $REPO#$NUMBER : lance start" >&2; exit 1; }
  cat "$STATE_FILE"
}

ensure_not_watched() {
  [ ! -f "$STATE_FILE" ] && return
  echo "veille déjà active pour $REPO#$NUMBER (heartbeat $(jq -r .heartbeatId "$STATE_FILE")) : heartbeat expiré ou agent archivé ? lance stop" >&2
  exit "$ALREADY_WATCHED"
}

start_watch() {
  [ -n "$1" ] || fail_usage "usage : pr-watch.sh start <pr-url> <heartbeat-id>"
  ensure_not_watched
  mkdir -p "$(dirname "$STATE_FILE")"
  jq -n --arg heartbeatId "$1" --arg lastSeen "$(utc_seconds_ago "$CLOCK_SKEW_MARGIN_SECONDS")" \
    '{heartbeatId: $heartbeatId, lastSeen: $lastSeen}' > "$STATE_FILE"
}

ack_watch() {
  [[ "$1" =~ $TIMESTAMP_PATTERN ]] || fail_usage "date invalide (attendu AAAA-MM-JJTHH:MM:SSZ) : $1"
  local watch
  watch=$(read_watch)
  jq --arg lastSeen "$1" '.lastSeen = $lastSeen' <<< "$watch" > "$STATE_FILE"
}

pr_state() {
  github_api "repos/$REPO/pulls/$NUMBER" | jq -r 'if .merged then "merged" else .state end'
}

pr_discussion() {
  local endpoint pages
  for endpoint in "issues/$NUMBER/comments" "pulls/$NUMBER/reviews" "pulls/$NUMBER/comments"; do
    pages=$(github_api --paginate "repos/$REPO/$endpoint") || return
    jq -c -s 'add // []' <<< "$pages"
  done
}

readonly CHECK_REPORT='
  . as [$watch, $comments, $reviews, $reviewComments]
  | ($reviews | map({key: (.id | tostring), value: .submitted_at}) | from_entries) as $reviewSubmittedAt
  | [ ($comments[] | {kind: "comment", id, user, at: .created_at, url: .html_url, body}),
      ($reviews[] | select(.body != "" or .state != "COMMENTED")
        | {kind: "review", id, user, at: .submitted_at, url: .html_url, body, verdict: .state}),
      ($reviewComments[]
        | {kind: "review_comment", id, review_id: .pull_request_review_id, user,
           at: ($reviewSubmittedAt[.pull_request_review_id | tostring] // .created_at),
           url: .html_url, body, path, in_reply_to_id}) ]
  | map(select(.user.login != $me and .user.type != "Bot" and .at > $watch.lastSeen and .at <= $checkedAt)
        | .author = .user.login | del(.user))
  | {pr: $pr, state: $state, heartbeatId: $watch.heartbeatId, since: $watch.lastSeen,
     checkedAt: $checkedAt, activity: sort_by(.at)}'

check_watch() {
  local watch checked_at me state discussion
  watch=$(read_watch)
  checked_at=$(utc_seconds_ago "$CLOCK_SKEW_MARGIN_SECONDS")
  me=$(github_api user | jq -r .login)
  state=$(pr_state)
  discussion=$(pr_discussion)
  printf '%s\n%s\n' "$watch" "$discussion" \
    | jq -s --arg pr "$1" --arg state "$state" --arg me "$me" --arg checkedAt "$checked_at" "$CHECK_REPORT"
}

stop_watch() {
  local watch
  watch=$(read_watch)
  jq -r .heartbeatId <<< "$watch"
  rm "$STATE_FILE"
}

main() {
  [ $# -ge 2 ] || fail_usage "usage : pr-watch.sh can-start|start|check|ack|stop <pr-url> [heartbeat-id|checkedAt]"
  parse_pr_url "$2"
  case "$1" in
    can-start) ensure_not_watched ;;
    start) start_watch "${3:-}" ;;
    check) check_watch "$2" ;;
    ack) ack_watch "${3:-}" ;;
    stop) stop_watch ;;
    *) fail_usage "commande inconnue : $1" ;;
  esac
}

main "$@"
