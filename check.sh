#!/usr/bin/env bash
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

FAIL=0
err() { echo "FAIL: $*"; FAIL=1; }

# 1. settings.json est un JSON valide
python3 -m json.tool claude/settings.json >/dev/null 2>&1 || err "claude/settings.json : JSON invalide"

# 2. chaque hook passe /bin/sh -n (niveau supérieur seulement : un $(...) n'est parsé qu'à l'exécution)
python3 - <<'EOF' || FAIL=1
import json, subprocess, sys, tempfile, os
ok = True
cfg = json.load(open("claude/settings.json"))
for event, groups in cfg.get("hooks", {}).items():
    for g in groups:
        for h in g.get("hooks", []):
            cmd = h.get("command", "")
            with tempfile.NamedTemporaryFile("w", suffix=".sh", delete=False) as f:
                f.write(cmd)
                path = f.name
            r = subprocess.run(["/bin/sh", "-n", path], capture_output=True, text=True)
            os.unlink(path)
            if r.returncode != 0:
                print(f"FAIL: hook {event} : invalide sous /bin/sh — {r.stderr.strip()}")
                ok = False
sys.exit(0 if ok else 1)
EOF

# 3. aucun marqueur de conflit git
CONFLICTS=$(grep -rn '^<<<<<<< \|^>>>>>>> ' claude/ README.md 2>/dev/null || true)
[ -n "$CONFLICTS" ] && err "marqueur de conflit git : $CONFLICTS"

# 4. modèles : alias uniquement, jamais de snapshot daté
BAD_MODELS=$(grep -rn '^model:' claude/ | grep -vE 'model: (opus|sonnet|haiku|fable|inherit)$' || true)
[ -n "$BAD_MODELS" ] && err "modèle non-alias (utiliser opus/sonnet/haiku) : $BAD_MODELS"

# 5. champs frontmatter invalides
BAD_FIELDS=$(grep -rn '^max_turns:' claude/agents/ 2>/dev/null || true)
[ -n "$BAD_FIELDS" ] && err "max_turns n'existe pas (utiliser maxTurns) : $BAD_FIELDS"

# 6. références mortes ou obsolètes connues
DEAD=$(grep -rniE 'serena|superpowers|ERROR_REPORT|mcp__mcp-atlassian|claude-(opus|sonnet|haiku|fable)-[0-9]' claude/ README.md 2>/dev/null || true)
[ -n "$DEAD" ] && err "référence morte/obsolète : $DEAD"

# 7. chaque @agent référencé dans CLAUDE.md / AGENT_STANDARDS.md existe
for a in $(grep -rhoE '@[a-z][a-z-]+' claude/CLAUDE.md claude/AGENT_STANDARDS.md | sort -u | tr -d '@'); do
  [ -f "claude/agents/$a.md" ] || err "agent @$a référencé mais claude/agents/$a.md absent"
done

# 8. chaque `/command` listée dans CLAUDE.md existe
BUILTIN_COMMANDS=" effort compact clear rewind context mcp code-review "
for c in $(grep -oE '`/[a-z][a-z-]+`' claude/CLAUDE.md | tr -d '\`/' | sort -u); do
  case "$BUILTIN_COMMANDS" in *" $c "*) continue ;; esac
  [ -f "claude/commands/$c.md" ] || err "command /$c listée dans CLAUDE.md mais claude/commands/$c.md absent"
done

# 9. chaque skill listée dans CLAUDE.md existe
for s in $(grep -oE '`(verify|retro|create-verification-skill|brainstorming|review-standards|code-quality|db-migration|commit-messages|pr-desc|release-notes)`' claude/CLAUDE.md | tr -d '\`' | sort -u); do
  [ -d "claude/skills/$s" ] || err "skill $s listée dans CLAUDE.md mais claude/skills/$s/ absent"
done

# 10. chaque plugin référencé (`plugin:skill`) est activé dans settings.json
for p in $(grep -rhoE '`/?[a-z][a-z-]+:[a-z][a-z-]+`' claude/CLAUDE.md claude/AGENT_STANDARDS.md claude/agents | grep -v 'file:line' | tr -d '\`/' | cut -d: -f1 | sort -u); do
  grep -qE "\"$p@[a-z-]+\": true" claude/settings.json || err "plugin $p référencé mais non activé dans claude/settings.json"
done

# 11. les hooks bloquent réellement (comportement, pas syntaxe)
python3 test-hooks.py || err "hooks : comportement de blocage cassé (voir test-hooks.py)"

if [ "$FAIL" = "0" ]; then
  echo "OK — config valide"
else
  exit 1
fi
