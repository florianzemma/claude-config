#!/usr/bin/env bash
# Veille d'une PR GitHub : état local + activité d'autrui depuis le dernier passage.
#   can-start <pr-url>             réussit si l'URL est valide et la PR pas encore veillée
#   start <pr-url> <heartbeat-id>  démarre la veille (dernier passage = maintenant)
#   check <pr-url>                 JSON {pr, state, heartbeatId, since, checkedAt, activity[]} ; n'écrit rien
#   ack   <pr-url> <checkedAt>     avance le dernier passage, une fois l'activité traitée
#   stop  <pr-url>                 supprime l'état de la veille
set -euo pipefail

readonly STATE_DIR="${PR_WATCH_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/pr-watch}"
readonly PR_URL_PATTERN='^https://([^/]+)/([^/]+)/([^/]+)/pull/([0-9]+)'
readonly TIMESTAMP_PATTERN='^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$'
readonly CLOCK_SKEW_MARGIN_SECONDS=60
readonly USAGE_ERROR=64
readonly ALREADY_WATCHED=3

fail_usage() { echo "$1" >&2; exit "$USAGE_ERROR"; }

parse_pr_url() {
  [[ "$1" =~ $PR_URL_PATTERN ]] || fail_usage "URL de PR GitHub invalide : $1"
  HOST="${BASH_REMATCH[1]}"
  REPO="${BASH_REMATCH[2]}/${BASH_REMATCH[3]}"
  NUMBER="${BASH_REMATCH[4]}"
  STATE_FILE="$STATE_DIR/$HOST/${BASH_REMATCH[2]}/${BASH_REMATCH[3]}/$NUMBER.json"
}

github_api() { gh api --hostname "$HOST" "$@"; }

utc_seconds_ago() { jq -nr --argjson seconds "$1" 'now - $seconds | strftime("%Y-%m-%dT%H:%M:%SZ")'; }

read_watch() {
  [ -f "$STATE_FILE" ] || { echo "aucune veille démarrée pour $REPO#$NUMBER : lance start" >&2; exit 1; }
  cat "$STATE_FILE"
}

ensure_not_watched() {
  [ ! -f "$STATE_FILE" ] && return
  echo "veille déjà active pour $REPO#$NUMBER (heartbeat $(jq -r .heartbeatId "$STATE_FILE")) : lance stop d'abord" >&2
  exit "$ALREADY_WATCHED"
}

start_watch() {
  [ -n "$1" ] || fail_usage "usage : pr-watch.sh start <pr-url> <heartbeat-id>"
  ensure_not_watched
  mkdir -p "$(dirname "$STATE_FILE")"
  jq -n --arg heartbeatId "$1" --arg lastSeen "$(utc_seconds_ago 0)" \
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

all_pr_activity() {
  github_api --paginate "repos/$REPO/issues/$NUMBER/comments" \
    | jq -c '.[] | {kind: "comment", id, user, at: .created_at, url: .html_url, body}' || return
  github_api --paginate "repos/$REPO/pulls/$NUMBER/reviews" \
    | jq -c '.[] | select(.body != "" or .state != "COMMENTED")
             | {kind: "review", id, user, at: .submitted_at, url: .html_url, body, verdict: .state}' || return
  github_api --paginate "repos/$REPO/pulls/$NUMBER/comments" \
    | jq -c '.[] | {kind: "review_comment", id, user, at: .created_at, url: .html_url, body, path, in_reply_to_id}'
}

activity_from_others_since() {
  local me="$1" since="$2"
  all_pr_activity | jq -s --arg me "$me" --arg since "$since" '
    map(select(.user.login != $me and .user.type != "Bot" and .at > $since)
        | .author = .user.login | del(.user))
    | sort_by(.at)'
}

check_watch() {
  local watch since checked_at me state activity
  watch=$(read_watch)
  since=$(jq -r .lastSeen <<< "$watch")
  checked_at=$(utc_seconds_ago "$CLOCK_SKEW_MARGIN_SECONDS")
  me=$(github_api user | jq -r .login)
  state=$(pr_state)
  activity=$(activity_from_others_since "$me" "$since")
  jq --arg pr "$1" --arg state "$state" --arg checkedAt "$checked_at" --argjson activity "$activity" \
    '{pr: $pr, state: $state, heartbeatId, since: .lastSeen, checkedAt: $checkedAt, activity: $activity}' <<< "$watch"
}

main() {
  [ $# -ge 2 ] || fail_usage "usage : pr-watch.sh can-start|start|check|ack|stop <pr-url> [heartbeat-id|checkedAt]"
  parse_pr_url "$2"
  case "$1" in
    can-start) ensure_not_watched ;;
    start) start_watch "${3:-}" ;;
    check) check_watch "$2" ;;
    ack) ack_watch "${3:-}" ;;
    stop) rm -f "$STATE_FILE" ;;
    *) fail_usage "commande inconnue : $1" ;;
  esac
}

main "$@"
