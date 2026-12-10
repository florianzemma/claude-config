#!/usr/bin/env bash
# stdin : "<ticket> <nb_commits>" par ligne → stdout : "<ticket> <minutes>", somme = 480
set -euo pipefail
sort -k1,1 | awk -v TOTAL_MINUTES=480 -v SLOT_MINUTES=15 '
  { ticket[NR] = $1; commits[NR] = $2; totalCommits += $2 }
  END {
    if (NR == 0) exit 0
    biggest = 1
    for (i = 1; i <= NR; i++) {
      minutes[i] = int(TOTAL_MINUTES * commits[i] / totalCommits / SLOT_MINUTES + 0.5) * SLOT_MINUTES
      if (minutes[i] < SLOT_MINUTES) minutes[i] = SLOT_MINUTES
      allocated += minutes[i]
      if (commits[i] > commits[biggest]) biggest = i
    }
    minutes[biggest] += TOTAL_MINUTES - allocated
    for (i = 1; i <= NR; i++) print ticket[i], minutes[i]
  }'
