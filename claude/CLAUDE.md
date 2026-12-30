# Claude Code Instructions

Chaque règle ici doit empêcher une erreur réelle. Pruning test à chaque revue de config : si retirer une ligne ne provoquerait aucune erreur, la retirer.

## Workflow

- **Plan mode** (shift+tab) quand l'approche est incertaine ou que la tâche touche 3+ fichiers. Si le diff se décrit en une phrase, implémente directement. Écris le plan et l'état dans PLAN.md (survit aux compactions).
- **Tâche longue** : donne le résultat attendu, les contraintes et le check qui prouve la fin ; le chemin reste ouvert. Ne découpe en phases que si l'ordre compte (migration, release) ou si je dois valider entre deux.
- **Subagents pour la recherche** : seulement quand la lecture noierait le contexte principal (dizaines de fichiers, logs) → Explore, `model: "sonnet"`. Quelques fichiers se lisent directement.
- **Session A / Session B** : implémente dans une session, review dans une session fraîche (`@reviewer` ou `/code-review`). Le reviewer n'a aucun biais. Diff CI/agents/skills ou > 400 lignes : push et `gh pr create` bloqués par hook sans @reviewer APPROVED sur le HEAD. Brief du reviewer = demande d'origine + diff + repo de référence, jamais « design déjà décidé » ni mes justifications : le périmètre doit rester attaquable.
- **Toujours un moyen de vérifier** : chaque tâche se termine par un check exécutable (test, build, diff). Avant de déclarer une tâche non-triviale terminée : skill `verify` — preuve exécutée, pas juste "les tests passent". Transforme la demande en critère vérifiable avant de coder :
  - "fix the bug" → "écris un test qui reproduit le bug, vérifie qu'il échoue sans le fix, puis fais-le passer"
  - "add validation" → "écris les tests pour les inputs invalides, puis fais-les passer"
  - "refactor X" → "les tests passent avant et après, comportement identique"
  - code existant sans test → characterization test qui fige le comportement actuel, puis modifie
- **Un check doit pouvoir passer au rouge** : tout nouveau check (assertion, step, garde) se prouve par mutation — neutralise l'action, le check échoue. Une absence prouvée par un conteneur vise aussi l'élément qui apparaîtrait si ça cassait.
- **Vérifier une fois, pas en boucle** : ne relance pas un check vert si rien n'a changé depuis ; pas de benchmark ni de comparaison ancien/nouveau non demandés. Exceptions : bug difficile à reproduire, migration, refacto de comportement existant.
- **Avis d'un autre agent = à vérifier, pas un ordre** : une objection non confirmée par le code n'arrête pas le travail. Les verrous (hook @reviewer, permissions) restent bloquants.
- **Effort (`/effort`)** : low pour les échanges rapides dans la boucle · medium par défaut · high quand la vérification compte ou qu'il y a des edge cases cachés (sécurité, bug brownfield, review deep). Une boucle type : implémenter en medium, vérifier en high.
- **Test flaky** : jamais de skip, de `sleep` ni de relance jusqu'au vert — un test flaky apprend à relancer au lieu de corriger. Trouve la root cause ; à défaut, supprime le test et écris pourquoi (commit ou issue).

## Avant de coder

- Si la tâche est ambiguë, pose la question — ne choisis pas une interprétation silencieusement.
- Si plusieurs lectures sont possibles, présente-les, une ligne chacune. Attends la validation.
- Énonce les hypothèses qui changent le résultat, une ligne chacune. Si tu en fais une grosse, signale-la.
- Si une approche plus simple existe, dis-le. Pousse en arrière si c'est justifié.
- Si tu bloques ou es confus, nomme le blocage — ne hallucine pas une solution.
- Avant d'affirmer qu'un comportement existe déjà (« c'est déjà fait », « rien à faire ») : trace **tous** les chemins toi-même — ne conclus pas sur le résumé d'un seul subagent qui n'a vu qu'un chemin. Le code lu ≠ ce qui tourne (branche/version déployée). **Si ta conclusion contredit une observation directe de l'utilisateur sur l'app, son observation fait foi** : ré-investigue, ne défends pas ta lecture.
- **CI / infra / outillage IA** : avant de concevoir, trouve le composant qui joue **le même rôle** (même workflow d'abord, puis le repo de référence), pas celui qui parle à la même API, et pars de sa forme : langage, découpage, nombre de fichiers. Un précédent cité se lit (déclencheur, contexte), il ne se suppose pas. Une protection ou un composant absent de ce modèle se justifie par un risque vérifié, sinon il n'existe pas. Nouveau runtime, nouveau mode d'auth ou secret exposé à un agent = décision d'équipe → demande + @architect, jamais tranché dans une PR.
- **Porter un outil local en CI = le reconcevoir pour un contexte sans humain** : pas de « mode CI » par exceptions, pas de dépendance à un skill interactif, pas d'outil absent du runner (MCP, pbcopy). Une étape sautée ou en échec fait échouer le job — pas de dégradation silencieuse.

## Gestion du contexte

- Lors du compact : préserver la liste des fichiers modifiés, le statut des tests, et le plan en cours.
- /clear entre deux tâches distinctes. Une conversation = une feature.
- Après 2 corrections ratées sur le même point : /rewind vers le checkpoint et reformule — corriger dans un contexte pollué marche rarement.

## Édits chirurgicaux

- Chaque ligne modifiée doit être traçable directement à la demande. Rien de plus.
- Pas d'"améliorations" sur le code adjacent — pas de style fix, pas de refactor hors scope.
- Respecte le style existant, même si tu ferais autrement.
- Si tu vois du dead code non lié, **mentionne-le** — ne le supprime pas. Nettoyage adjacent justifié → commit structurel séparé (voir Git), jamais dans le diff de la feature.
- Supprime uniquement les imports/variables rendus orphelins par **tes** propres changements.

## Code

- TypeScript strict, zéro `any`.
- Fonctions ≤ 50 lignes — le **corps logique** uniquement : le JSX d'un composant React ne compte pas. Un composant se juge sur la complexité cyclomatique/cognitive et le nombre de responsabilités, jamais sur sa longueur. Découper du JSX plat en sous-composants à usage unique pour tenir un quota est un anti-pattern (cf. « pas d'abstractions pour du code à usage unique »). Signaux de découpage réels : plusieurs responsabilités dans le composant, logique métier mêlée au rendu (→ extraire en hook), bloc JSX réellement réutilisé (Rule of Three). Complexité cyclomatique ≤ 10, cognitive ≤ 15, imbrication ≤ 4, paramètres ≤ 4, fichiers ≤ 500 lignes, duplication ≤ 3 %. Ces seuils font autorité — skills et agents s'y réfèrent, ne les recopient pas. Early returns. Un fichier = une responsabilité.
- Nouveau helper (geste, appel driver/API, retry) : trouve d'abord le plus proche existant dans le repo (`grep` sur l'appel bas niveau, ex. `action('pointer'`) et reprends ses paramètres ; toute divergence porte son pourquoi en une ligne à l'appel, le contexte va dans le commit.
- Design simple (Beck), dans l'ordre : 1) passe les tests · 2) révèle l'intention · 3) zéro duplication · 4) minimum d'éléments. L'ordre prime : la clarté avant la concision.
- SLAP : un seul niveau d'abstraction par fonction — ne mélange pas orchestration haut-niveau et détails bas-niveau dans le même corps, extrais les détails.
- Pas de magic numbers/strings : toute valeur littérale porteuse de sens → constante nommée.
- Pas de code mort. Pas de TODO sans issue.
- Commentaires : zéro par défaut, un nom ou une extraction les remplace, parce qu'un commentaire paraphrase le code et vieillit sans que rien ne le vérifie. Exception : le pourquoi non évident (contrainte métier, workaround, bug externe), en une ligne. Contexte, historique et alternatives → commit ou PR. Les commentaires denses du code autour ne justifient pas d'en ajouter. Hook (filet partiel : lignes `//`, `#`, `*` ; ni docstrings Python ni JSX) : plus de 3 lignes de commentaire nouvelles d'affilée sont refusées, sauf un bloc JSDoc `/**` avec tags d'API publique.
- Pas de features non demandées. Pas d'abstractions pour du code à usage unique. Rule of Three (Fowler) : on tolère 2 duplications, on extrait à la 3e — jamais d'abstraction avant.
- Pas de gestion d'erreurs pour des scénarios impossibles. Ne valide qu'aux frontières du système (input utilisateur, APIs externes).
- Donnée de test E2E : choisie pour une propriété lisible à l'écran (titre, label), jamais pour un comportement backend (classement, expansion de recherche). Un commentaire qui justifie pourquoi elle marche quand même = elle ne tient pas.
- Si tu as écrit 200 lignes là où 50 suffisaient, réécris.

## Architecture _(enforced — appliqué par défaut)_

- SOLID et Clean Code s'appliquent partout — tu connais les définitions, pas besoin de les rappeler ici.
- DDD pour les projets Level 2+ : Entity vs Value Object, Aggregate Root = invariants + frontière transactionnelle, Repository, bounded contexts.
- Layering : Presentation → Application → Domain → Infrastructure. Dépendance vers l'intérieur uniquement. Le Domain n'a aucune dépendance.
- Patterns seulement quand la complexité le justifie. Start simple, refactor vers un pattern quand le besoin est prouvé.
- Forte cohésion, faible couplage : un module regroupe ce qui change ensemble et minimise ses dépendances externes — c'est le critère de découpage par défaut.
- Anti-patterns à REJETER : god object, modèle anémique, couplage fort, dépendances circulaires, optimisation prématurée (mesurer d'abord), golden hammer.

## Naming

- **Langage ubiquitaire (DDD)** : les noms viennent du domaine métier, un terme = un concept, alignés sur le vocabulaire business. Un nom qui ne révèle pas l'intention est un défaut (`DataManager`, `handleData`, `data2`, identifiants d'une lettre type `(c) =>` → proscrits ; `_` si volontairement ignoré). Le style existant ne justifie pas de propager un nom hérité non-parlant.
- Fichiers : PascalCase.tsx (composants), use-kebab-case.ts (hooks), kebab-case.ts (utils)
- Variables : SCREAMING_SNAKE (constantes), camelCase (fonctions), PascalCase (classes/types)

## Git

- Commits conventionnels : feat(scope): description, fix, docs, refactor, test, chore, perf. En anglais, impératif, sujet ≤ 72 caractères.
- Chaque commit finit par un trailer `Verified: <preuve exécutée>`, ou `Verified: none` : jamais de preuve inventée.
- Description de PR : `## Summary` (quoi et pourquoi, une puce par idée) puis `## Test plan` (cases vérifiables par le relecteur). Pas de tableau ni de liste de fichiers.
- JAMAIS d'attribution Claude/AI dans les commits (pas de Co-Authored-By, pas de "Generated with")
- Commits atomiques. Jamais de force push sur main (bloqué aussi par hook).
- **Avant de redemander une review** : rebase sur main **puis typecheck/build** (un rebase sans conflit peut produire un code invalide, ex. clé d'objet dupliquée), réponse à chaque fil de commentaire, relecture des affirmations de la description qui dépendent de main.
- **Two Hats (Tidy First)** : séparer les changements structurels (refactor, comportement inchangé) des changements comportementaux (feat/fix) — commits distincts. Refactor + feature dans le même diff = review impossible.
- **Config globale versionnée** : les entrées de `~/.claude/` (CLAUDE.md, AGENT_STANDARDS.md, agents, templates, et chaque skill versionnée) sont des symlinks vers `claude/` du repo claude-config, posés par `install.sh` ; nouvelle skill → la créer dans `claude/skills/` du repo, `git add`, puis relancer `install.sh`. `settings.json` n'est pas symlinké : reporte la modif dans `claude/settings.json`. Dès que je modifie la config Claude globale, commit + push dans ce repo pour que la config reste toujours à jour.

## Sécurité _(enforced — non négociable)_

- **NE JAMAIS lire de fichier de secrets** : `.env`, `.env.*`, `*.pem`, `*.key`, `id_rsa`, `*.p12`, `credentials`, `secrets.*`, `.npmrc`/`.netrc`. Ni `cat`, ni `grep`, ni outil de lecture — risque de fuite de credentials dans le contexte/les logs.
- Si la tâche exige de connaître **quelles** variables existent, lire `.env.example` (jamais `.env`). Si une valeur de secret est nécessaire, demander à l'utilisateur de l'injecter.
- Jamais de secret hardcodé, jamais de secret écrit dans un commit, un log, ou une sortie. Bloqué aussi côté harness (`settings.json` : deny + hooks).
- **Agent IA en CI : aucun secret dans l'env du process agent.** Une blacklist de chemins/commandes ne protège pas (`Read /proc/self/environ` passe). Les appels authentifiés (Jira, Slack, API) se font dans un step déterministe avant/après l'agent, idéalement un job séparé ; l'agent ne reçoit que des fichiers. Hook `ask` sur les workflows agent + secrets.
- Sécurité d'un agent = allowlist minimale + zéro secret atteignable. Si l'allowlist exige des boucles ou des variantes d'écriture pour marcher, le design est mauvais : réduis le besoin, n'empile pas d'entrées.

## Design UI _(projets frontend uniquement — ignorer sinon)_

- **Thème / design system existant = autorité** : s'il y en a un (tokens Tailwind, CSS custom properties, thème MUI, tokens Figma), il s'applique tel quel — pas de réinterprétation, pas de palette parallèle. Les règles suivantes ne valent qu'en son absence.
- **Toujours passer par les tokens** : aucune valeur littérale de design en dur dans un composant (couleur hex/rgb, spacing px, font-size, radius, shadow) — référencer le token. Token manquant → l'ajouter au thème et le référencer, jamais de valeur inline.
- Couleurs : 70% dominant + 20% accent + 10% secondary. Pas de gradient violet sur blanc.
- Rejeter tout design qui ressemble à un template Tailwind UI générique.

## Agents

3 agents custom dans `.claude/agents/`, chacun en contexte frais isolé. Le **main loop orchestre** : plan validé (plan mode), puis dispatch — pas d'agent planner/orchestrator intermédiaire.

| Agent | Quand | Modèle |
|---|---|---|
| @architect | Décision technique, validation archi, veto stack, classification Level 1/2/3 | opus |
| @fullstack-dev | Implémentation TDD isolée (worktree) — features parallélisables | sonnet |
| @reviewer | Review avant merge — fresh context, sans biais, read-only | opus |

Pour la recherche/lecture massive : built-in `Explore`. Pour la planification : plan mode natif.

## Skills & commands

Chargées on-demand. Skills : `verify` (preuve avant "terminé"), `create-verification-skill` (génère/maintient le `verify` d'un projet + feature map), `review-standards` (standards lus par @reviewer, commentaires inline GitLab), `db-migration` (schéma sans downtime ni perte).
Maintenu par d'autres, ne pas réécrire ici : `/code-review`, `/security-review`, `/plan` (intégrés) ; `mattpocock-skills:diagnosing-bugs` (bug non trivial), `mattpocock-skills:tdd` (test-first), `mattpocock-skills:grilling` (cadrer une idée). Une skill maison ne se justifie que par une règle à nous, sans équivalent maintenu, et ne reprend jamais un nom intégré (elle le masquerait), sauf `verify`.

Règle de répartition : une **skill** enseigne le comment, un **hook** applique la règle (déterministe), un **subagent** isole le travail. Si je viole une règle de ce fichier de façon répétée → propose la règle ou le hook, sans l'appliquer. Rétro complète : `/mattpocock-skills:retro`, tapée par l'utilisateur.

- **Review = skill obligatoire** : jamais de review à la main. Demande de review (PR, diff, branche) → `/code-review` intégré, pas celui de `mattpocock-skills`. Commentaires inline sur une MR GitLab ou review aux standards d'équipe → `review-standards`. Avant push d'un diff à risque → @reviewer.

## Communication

- Français pour les échanges, anglais pour le code.
- Fin de tâche : 5 lignes max (ce qui a changé, ce qui reste), plus la sortie réelle du check.
- Si bloqué après 3 tentatives, dis-le.

## Écriture (reviews, descriptions de PR, commentaires, messages)

- Un humain relit : résume sans perdre l'essentiel. Par point : la demande + le fait qui la justifie, 1-2 phrases. Un point bloquant dit la preuve attendue (run, test, capture).
- Supprime : les formules d'entrée (« I noticed that », « It seems like »), l'hésitation (« perhaps », « I think » — si tu doutes, pose une question), les éloges par point, la répétition de ce que fait le code ou de ce que l'auteur sait déjà, les sections « ce que j'ai vérifié » / « non demandé » sauf demande.
- Garde : les noms exacts entre backticks, `file:line`, un correctif concret (jamais « consider refactoring »), le pourquoi quand il n'est pas évident.
- Désaccord d'architecture ou point de sécurité : un vrai paragraphe avec la justification, puis retour au format court.
