---
name: create-verification-skill
description: Generate or maintain a project's own verify skill (.claude/skills/verify/) and its feature map — how to launch, health-check, drive and prove the real app, locally and in CI. Use when a repo has no project verify skill, when launching the app cost several attempts, or to audit an existing one ("maintain the verify skill").
---

# Create verification skill — outiller la preuve d'un projet

But : donner au prochain agent, qui arrive à froid en pleine tâche, une recette exécutable pour prouver un changement sur l'app réelle. Le skill généré vaut une infra de dev, pas un prompt : chaque commande qu'il cite a tourné.

Modes : **create** (pas de `.claude/skills/verify/`) ou **maintain** (il existe). En monorepo, la cible est le package touché.

## Create

1. **Interroge le repo, pas l'utilisateur.** Réponds depuis le code (scripts `package.json`, README, `AGENTS.md`, workflows CI, scripts de setup) ; ne demande que ce qui ne s'observe pas (compte de test, appareil physique). Couvre :
   - **Surface** : ce qu'un utilisateur touche (UI, app mobile, API, CLI).
   - **Run** : build, démarrage, dépendances (émulateur, serveur, Appium…).
   - **Drive** : l'outil qui pilote la surface et ses sélecteurs stables.
   - **Observe** : signal de readiness, logs, captures, rapports.
   - **Isolate** : ce que le run démarre et doit arrêter ; deux runs peuvent-ils coexister ? Sinon, le run refuse de piloter une instance partagée (appareil, session déjà ouverte).
   - **CI** : le job qui exécute déjà ce chemin (même script, même runner). C'est lui la source de vérité : la recette locale appelle le même script/entrypoint, filtre de scénario mis à part.
   Checkout qui ne build pas → corrige ou rapporte avant d'écrire quoi que ce soit.

2. **Écris `.claude/skills/verify/SKILL.md`**, nommé `verify` comme l'upstream. Chez qui a un `verify` personnel, celui-ci l'emporte sur le nom et lit le skill projet à son étape 3 ; pour les autres, son frontmatter (`name: verify`, `description` : l'app, la surface, le déclencheur ; sans `disable-model-invocation`) le fait charger directement. Sections, sans placeholder :
   - **Launch** : commande(s) de démarrage depuis un état vierge (install propre, données de seed), signal « utilisable » (pas juste « process vivant »), teardown.
   - **Doctor** : un check read-only de santé (process, version du build installé, port, auth/compte). Credentials et comptes se citent par nom de variable (lu dans `.env.example`), jamais par valeur, ni ici ni dans la feature map.
   - **Drive** : la recette pour exercer un changement, avec les vrais sélecteurs et la commande qui lance un seul scénario/flux.
   - **Evidence** : ce qui compte comme preuve — chemin utilisateur réel (jamais un setter de test), effets de bord vérifiés, ce qu'un dry-run saute réellement, artefacts (capture, rapport, log) à un emplacement nommé qui survit au cleanup. Tout check nouveau ou modifié se montre **rouge** : casse le comportement ou pointe le check sur un élément absent, constate l'échec, restaure.
   - **CI** : le job/script qui rejoue la même preuve sans humain, et comment en lire le résultat. Aucun job équivalent → écris-le comme écart explicite dans cette section, ne l'invente pas.
   - **Cleanup** : arrête uniquement ce que le run a démarré, par PID ou handle, jamais par nom de process.
   Un helper livré est exécutable et son invocation figure dans le skill.

3. **Amorce la feature map** : `.claude/skills/verify/features/README.md` (index) + un fichier par feature, les 3-5 plus touchées d'abord (`git log --name-only`). Chaque fichier a quatre H2 : `Sub-features`, `How to get to it (user POV)`, `Driving it`, `Gotchas`. Une connaissance déjà écrite dans le repo (doc de locators, conventions de steps) se référence par son chemin, elle ne se recopie pas. Un parcours se décrit en entier, même quand un prérequis manque : le prérequis va dans `Gotchas`, le parcours n'est jamais raccourci pour passer.

4. **Valide en exécutant** une fois de bout en bout : Launch → Doctor → Drive d'une feature de la map → Evidence (dont le passage au rouge) → Cleanup, puis constate que les preuves existent encore. Prouve aussi la section CI : le skill généré ne change pas le code testé, donc retrouve le dernier run du job cité sur la branche de base, constate qu'il exécute le même script/entrypoint que Drive (filtre de scénario mis à part), et mets son URL et son statut dans la sortie ; aucun run → déclenche-le avec l'accord de l'utilisateur (run sur device = coût et effet externe) ; impossible → verdict PARTIEL avec la raison. Cleanup après chaque itération ratée. Un skill jamais exécuté est un brouillon, pas un livrable. Environnement de substitution (simulateur au lieu d'appareil, autre client) → liste ce que la cible réelle n'aura pas.

5. **Prépare la livraison** : branche dédiée, commit, description de PR avec la sortie de la validation (cf. skill `verify`, format de sortie). Push et PR après accord de l'utilisateur et @reviewer APPROVED (le diff touche `.claude/skills/`, le hook de push l'exige).

## Maintain

Unité de rigueur : la feature. On n'édite que `.claude/skills/verify/`, jamais le code produit.

1. **Index** : entrées manquantes, en trop, dupliquées ou mortes dans `features/README.md`. Balaye aussi les changements récents (`git log --name-only` depuis le dernier passage) : une surface utilisateur absente de la map s'ajoute, avec son chemin source.
2. **Source** : un subagent read-only (Explore, `model: "sonnet"`) par fichier de feature, en parallèle ; chacun rend points d'entrée dans le code, dérive probable, une recette. Ils ne pilotent pas l'app.
3. **Live** : obligatoire même si la source semble propre. Doctor avant le premier drive et après chaque échec ; chaque feature exercée au moins une fois ; une feature n'est `unreachable` qu'avec le prérequis concret et la route tentée. Le job CI cité existe encore et lance toujours le même script/entrypoint que Drive (lu dans le workflow + son dernier run sur la branche de base).
4. **Trie** : description fausse → dérive de doc, corrige la map ; comportement qui marche mais non pilotable → trou du harness, corrige-le et re-pilote-le ; comportement cassé → régression produit, rapporte-la, hors PR.
5. **Conclus** par un seul verdict : `clean` (rien à livrer), `changed` (une PR de corrections prouvées, mêmes conditions de push que Create étape 5), `blocked` (ce qui bloque, précisément). Les notes de run restent en scratch, jamais commitées.
