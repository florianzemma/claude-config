# Claude Code Configuration

Configuration personnelle de Claude Code : agents spécialisés, skills, hooks de sécurité et standards enforced. Alignée sur les best practices officielles 2026 : CLAUDE.md court et prunable, main loop qui orchestre (pas d'agent zoo), hooks déterministes pour tout ce qui doit arriver à 100%, alias de modèles (jamais de snapshots datés).

## Installation

```bash
git clone <repo>
cd claude-config
./install.sh
```

`install.sh` symlinke `claude/` vers `~/.claude/` — le repo devient la source de vérité, un `git pull` met à jour la config globale instantanément. `~/.claude/skills/` reste un vrai dossier où chaque skill versionnée est liée une par une : les skills installées par des outils tiers y atterrissent hors du repo. Nouvelle skill : la créer dans `claude/skills/` du repo, `git add`, puis relancer `install.sh` (seules les skills suivies par git sont liées). **Exception : `settings.json` n'est jamais symlinké ni écrasé** (le fichier global peut contenir des secrets locaux — tokens, env) ; le script affiche un diff pour merger à la main.

## Structure

```
claude-config/
├── claude/
│   ├── CLAUDE.md              # Instructions globales (~100 lignes, pruning test à chaque revue)
│   ├── AGENT_STANDARDS.md     # Standards partagés entre agents
│   ├── agents/                # Subagents (contexte frais isolé)
│   │   ├── architect.md       #   validation archi, veto, read-only
│   │   ├── fullstack-dev.md   #   implémentation TDD, isolé en worktree
│   │   └── reviewer.md        #   review avant merge, read-only
│   ├── skills/                # Skills chargées on-demand
│   ├── templates/             # ADR, PLAN, SCRATCHPAD
│   ├── statusline-command.sh
│   └── settings.json          # Permissions + hooks (versionné, sans secret)
├── check.sh                   # Lint de la config (hooks, modèles, références) — tourne en CI
├── test-hooks.py               # Test comportemental des hooks (le blocage marche vraiment, pas juste la syntaxe)
├── install.sh
└── README.md
```

## Qualité de la config

`./check.sh` (exécuté en GitHub Action sur chaque push/PR) valide : JSON des settings, syntaxe bash de chaque hook, alias de modèles uniquement (jamais de snapshots datés), champs frontmatter valides, absence de marqueurs de conflit git, et que chaque agent, command, skill ou plugin référencé dans CLAUDE.md existe réellement. Il lance aussi `test-hooks.py`, qui simule le JSON envoyé par Claude Code sur stdin et vérifie que chaque hook `PreToolUse` bloque/laisse passer réellement — un lint de syntaxe bash ne voit pas un hook qui lit une variable d'environnement inexistante et laisse tout passer silencieusement (bug réel déjà rencontré). Chaque catégorie de bug déjà rencontrée dans cette config a son check.

## Philosophie d'orchestration

**Le main loop orchestre.** Pas d'agent planner ni orchestrator : la planification passe par le plan mode natif (shift+tab), et c'est la session principale qui dispatche les subagents. Un subagent custom n'existe que pour l'une de ces trois raisons : isoler du contexte verbeux, restreindre les outils, vraie spécialisation.

```
Plan mode ──→ PLAN.md validé
    │
    ▼  (main loop dispatche)
@architect (décision/veto) → @fullstack-dev (implémentation, worktree) → @reviewer (fresh context) → merge
```

Règle de répartition : une **skill** enseigne le comment, un **hook** applique la règle, un **subagent** isole le travail.

## Agents

| Agent | Modèle | Rôle | Quand |
|---|---|---|---|
| `@architect` | opus | Décisions techniques, veto stack, classification Level 1/2/3 — read-only | Changement de stack, nouvelle lib, validation archi |
| `@fullstack-dev` | sonnet | Implémentation TDD, isolé en worktree | Tâche bien scopée avec critères de succès |
| `@reviewer` | opus | Review en contexte frais, sans biais — read-only | Sur le diff fini, avant push/merge |

Pour la recherche/lecture massive : subagent built-in `Explore`.

## Skills

| Skill | Modèle | Usage |
|---|---|---|
| `verify` | — | **Auto-invoquée** avant de déclarer une tâche terminée : tests + typecheck + exercer le comportement réel, verdict avec preuves |
| `create-verification-skill` | — | Génère ou maintient le skill `verify` propre à un projet (launch, doctor, drive, preuves, job CI équivalent, cleanup) et sa feature map ; validé par un run complet |
| `review-standards` | opus | Standards de review lus par `@reviewer` + commentaires inline GitLab. Ne porte pas le nom `code-review`, pour ne pas masquer la version intégrée |
| `db-migration` | — | Schéma Prisma ou migration : expand/migrate/contract, zéro perte de données |

### Maintenu par d'autres

Le repo ne garde que ce qui n'a pas d'équivalent maintenu. Le reste vient de Claude Code ou de plugins, versionnés dans `settings.json` (`enabledPlugins`).

| Besoin | Outil |
|---|---|
| Review de bugs, sécurité, plan | `/code-review`, `/security-review`, `/plan` (intégrés) |
| Debug, TDD, cadrage, rétro | `mattpocock-skills` : `diagnosing-bugs`, `tdd`, `grilling`, `retro` |
| UI | `impeccable`, `unslop` |

Une skill maison ne reprend pas un nom intégré : elle le masquerait. Exception voulue : `verify`, que Claude Code demande alors de lancer avant chaque commit.

## Hooks

Définis dans `settings.json`, exécutés par le harness — déterministes, contrairement aux instructions CLAUDE.md qui sont advisory.

| Hook | Effet |
|---|---|
| `PreToolUse(Bash)` | Bloque `rm -rf`, `DROP TABLE`, `curl \| bash`, `git reset --hard`, force-push sans `--force-with-lease`, push direct vers main/master, lecture de secrets via shell |
| `PreToolUse(Read)` | Bloque la lecture de `.env*`, `*.pem`, `*.key`, `id_rsa`, `secrets.*`, `.npmrc`, `.netrc` (`.env.example` toléré) |
| `PreToolUse(Write\|Edit)` | Bloque l'écriture sur `.env*`, lockfiles, `.git/`, `node_modules/` |
| `PostToolUse(Write\|Edit)` | Prettier auto si présent dans le projet |
| `PreCompact` | Backup git status + PLAN.md dans `~/.claude/backups/` |
| `SessionStart` | Injecte git status + PLAN.md en cours |
| `Notification` | notify-send / notification macOS |

## Modèles

Aucun modèle pinné dans `settings.json` — le modèle principal se choisit via `/model` et n'est pas versionné. Agents et skills utilisent des **alias** (`opus`, `sonnet`, `haiku`) qui suivent automatiquement les dernières versions.

## Standards enforced

Définis dans `CLAUDE.md`, appliqués à chaque session : TypeScript strict zéro `any` · fonctions ≤ 50 lignes, complexité ≤ 10 · SOLID + DDD (Level 2+) · layering avec dépendances vers l'intérieur · commits conventionnels sans attribution AI · jamais de lecture/écriture de secrets (doublé par hooks + permissions deny).

## Licence

MIT
