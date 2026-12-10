---
allowed-tools: Bash(git*), Bash(gh*)
description: Crée une branche, commit les changements, et ouvre une PR via gh CLI
disable-model-invocation: true
---
Crée une pull request pour les changements en cours :

$ARGUMENTS

Process :
1. Vérifie qu'on est pas sur main/master — si oui, crée une branche `feat/` ou `fix/` selon le type
2. `git status` — liste les fichiers modifiés
3. `git diff --staged` — si rien de staged, stage par chemin (`git add <fichiers>`) les fichiers pertinents ; un fichier qui mélange plusieurs sujets → demande comment le découper
4. Génère un message de commit conventionnel basé sur le diff
5. `git commit`
6. `git push -u origin <branche>`
7. `gh pr create` avec :
   - Titre : le message de commit (sans le type/scope)
   - Body : au format du skill `pr-desc` (Summary + Test plan)
   - Base : main (ou la branche cible si précisée dans $ARGUMENTS)
8. Affiche l'URL de la PR.

Si la branche existe déjà sur origin, proposer un `git push --force-with-lease` avec confirmation.
