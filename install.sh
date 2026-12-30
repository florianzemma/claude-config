#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/claude"
TARGET="$HOME/.claude"

mkdir -p "$TARGET"

link() {
  local src="$REPO_DIR/$1"
  local dst="$TARGET/$1"

  if [ -e "$dst" ] && [ ! -L "$dst" ]; then
    mv "$dst" "$dst.bak"
    echo "backup: $dst → $dst.bak"
  fi
  ln -sfn "$src" "$dst"
  echo "linked: $dst → $src"
}

# Skills tierces (plugins, sync, outils) s'installent dans ~/.claude/skills : ce dossier reste
# hors du repo, seules les skills versionnées y sont liées une par une.
link_versioned_skills() {
  local skills_dir="$TARGET/skills"
  if [ -L "$skills_dir" ]; then
    rm "$skills_dir"
    echo "unlinked: $skills_dir (dossier réel désormais)"
  fi
  mkdir -p "$skills_dir"
  git -C "$REPO_DIR" rev-parse --is-inside-work-tree >/dev/null
  for skill in $(git -C "$REPO_DIR" ls-files skills | cut -d/ -f2 | sort -u); do
    if [ -e "$skills_dir/$skill" ] && [ ! -L "$skills_dir/$skill" ]; then
      mkdir -p "$TARGET/skills.bak"
      mv "$skills_dir/$skill" "$TARGET/skills.bak/$skill"
      echo "backup: $skills_dir/$skill → $TARGET/skills.bak/$skill"
    fi
    link "skills/$skill"
  done
  for entry in "$skills_dir"/*; do
    if [ -L "$entry" ] && [ ! -e "$entry" ] && [[ "$(readlink "$entry")" == "$REPO_DIR/skills/"* ]]; then
      rm "$entry"
      echo "pruned: $entry (skill retirée du repo)"
    fi
  done
}

prune_commands_link() {
  local commands_link="$TARGET/commands"
  if [ -L "$commands_link" ] && [ ! -e "$commands_link" ] && [ "$(readlink "$commands_link")" = "$REPO_DIR/commands" ]; then
    rm "$commands_link"
    echo "pruned: $commands_link (commands retirées du repo)"
  fi
}

link CLAUDE.md
link AGENT_STANDARDS.md
link agents
link_versioned_skills
prune_commands_link
link templates
link statusline-command.sh

echo ""
echo "settings.json n'est PAS symlinké (le fichier global peut contenir des secrets locaux)."
if [ -f "$TARGET/settings.json" ]; then
  if diff -q "$REPO_DIR/settings.json" "$TARGET/settings.json" >/dev/null 2>&1; then
    echo "settings.json : identique au repo, rien à faire."
  else
    echo "settings.json : diffère du repo — merger à la main :"
    echo "  diff $REPO_DIR/settings.json $TARGET/settings.json"
  fi
else
  cp "$REPO_DIR/settings.json" "$TARGET/settings.json"
  echo "settings.json : copié (pas de fichier existant)."
fi
