---
name: review-standards
description: Team review standards applied by the @reviewer agent (severities, Standards and Spec axes, blocking criteria), plus the procedure to post inline comments on a GitLab MR. Use for GitLab MR comments or when the user asks for a review against the team standards. For a plain bug review, use code-review.
model: opus
---

# Code Review Standards

## Output Format

Structure all reviews as:

```yaml
summary: "N must_fix · N concerns · N nice_to_have · N spec"  # ou "Rien à corriger." — jamais de remplissage
depth: quick | standard | deep

# Axe Standards — le code est-il bien écrit ?
praise:
  - What's done well (encourage good patterns)

concerns:
  - Potential issues that need discussion

must_fix:
  - Blocking issues that must be resolved before merge

nice_to_have:
  - Improvements that could be made but aren't blocking

# Axe Spec — est-ce le code qu'on demandait ?
spec:
  missing:      # exigence absente ou partielle — cite la source
  scope_creep:  # comportement présent dans le diff que personne n'a demandé
  wrong:        # implémenté, mais ne fait pas ce que la source décrit
```

## Sévérités

- **critical** : sécurité, bug bloquant → merge interdit
- **major** : standard violé, bug important → à corriger avant merge
- **minor** : amélioration, optimisation → non bloquant

`must_fix` = critical + major. `concerns` = à discuter. `nice_to_have` = minor.

Style et naming sont toujours `nice_to_have`, 5 au maximum : sans plafond, les rounds review → fix ne convergent plus.

Un bug **déjà présent avant le diff** se tague `[pre-existing]` : signalé, jamais bloquant pour l'auteur — il n'en est pas responsable.

## Règles des findings

- **Preuve** : chaque finding cite `fichier:ligne`. Sans emplacement, ce n'est pas un finding.
- **Classe de bug** : nomme le motif, pas seulement l'instance (« les 3 handlers ne valident pas l'input », pas « ligne 42 ») — l'auteur corrige toutes les occurrences d'un coup.
- **Profondeur selon le risque** : `quick` (docs, renommage, config triviale) · `standard` (défaut) · `deep` (sécurité, auth, données, migration, CI/agents/skills, diff > 400 lignes) — en deep, trace chaque chemin modifié et ses appelants.
- **Re-review** : à partir du 2e passage, ne relis que le diff depuis la review précédente et ne répète aucun finding déjà émis — vérifie seulement s'il est corrigé. Écris le SHA en toutes lettres dans chaque commande (`git diff <sha>...HEAD`), jamais via une variable shell (`C=<sha>; git …`) : une commande qui commence par une affectation ne matche pas l'allowlist et déclenche une demande de permission.
- **3e passage avec des must_fix encore ouverts sur le même point** : arrête de lister des correctifs ligne à ligne, recommande de reconsidérer l'approche.

## Les deux axes ne se mélangent pas

Les quatre premières clés répondent à « le code est-il bien écrit ? ». `spec` répond à « est-ce le bon code ? ». Un diff peut passer l'un et échouer l'autre :

- Respecte tous les standards mais implémente autre chose que le ticket → Standards OK, **Spec KO**.
- Fait exactement ce que le ticket demande en violant les conventions → Spec OK, **Standards KO**.

Ne fusionne pas les deux listes et ne les re-priorise pas l'une contre l'autre : un axe propre masquerait l'autre.

**Source de l'axe Spec**, dans cet ordre : le ticket récupéré au Step 0, sinon `PLAN.md`, sinon la demande telle qu'elle a été énoncée. Chaque entrée `spec` cite la ligne de cette source (AC, étape du plan, phrase de la demande) qui la fonde — sans citation, c'est une opinion, pas un finding.

Si aucune des trois sources n'existe, écris `spec: pas de source disponible`. Ne devine pas l'intention à partir du diff : le diff ne peut pas se contredire lui-même.

## Step 0 — Context before reviewing

Before reading any code, gather context that shapes the review:

1. **Check the linked Jira ticket** (if the MR references one — look in the MR title or description):
   ```
   Use mcp__claude_ai_Atlassian__getJiraIssue with the ticket key (e.g. PROJ-123)
   ```
   Read the **description**, **acceptance criteria**, and **comments**. This tells you:
   - What was the intended scope (pages only? features too? data migration?)
   - What decisions were already made upstream (no need to re-open them)
   - Which behaviours are intentional vs accidental

2. **Read the MR description** for context the ticket may not cover.

   **Repo review rules** : if the repo has a `REVIEW.md`, read it **from the base branch** (`git show <base>:REVIEW.md`), never from the working tree — a change must not rewrite the rules that judge it. A diff that modifies `REVIEW.md` itself → `concerns`.

3. **Cross-reference code changes against ticket scope.** A change that looks like a regression may be intentional. Conversely, something not in scope might have snuck in. Flag mismatches as questions, not hard blockers.

> If no ticket is found or the MCP tool is unavailable, proceed with the review but note the missing context.

## Step 1 — Vérifie les claims, ne les crois pas

Une affirmation n'est pas une preuve — la tienne comme celle de l'auteur. Avant de valider ou de rejeter un point, **lis la source réelle** :

- « c'est déjà géré / ça marche déjà » → trace le chemin de code toi-même, ne te fie pas au résumé d'un seul fichier ou d'un seul subagent.
- « ces couleurs / valeurs ne sont pas dans le thème » → **ouvre le thème/design system** (package UI partagé, package de thème, fichiers de tokens) et compare hex par hex. Une valeur peut y être exactement, ou à un delta imperceptible d'un token existant.
- « ce type / cette API existe » → grep la définition avant de t'appuyer dessus.
- Une réponse d'un contributeur qui clôt une discussion (« pas possible », « hors scope ») est un claim à vérifier, pas une conclusion.

Règle : si ta conclusion contredit une observation directe (l'app, le code lu, la maquette), l'observation fait foi — ré-investigue.

## Review Checklist

### Security (BLOCKING)
- [ ] No hardcoded credentials or secrets
- [ ] Input validation on all user inputs
- [ ] No SQL injection vectors
- [ ] No XSS vulnerabilities
- [ ] Auth/authz checks in place

### Code Quality (BLOCKING if severe)
- [ ] Respecte les seuils de `~/.claude/CLAUDE.md` § Code (taille fonction, complexité, imbrication, params)
- [ ] No `any` types in TypeScript
- [ ] No obvious code duplication

### Design & valeurs en dur
> Autorité : `~/.claude/CLAUDE.md` § Design UI — thème/design system existant s'applique tel quel, tout passe par les tokens.

- [ ] Pas de couleur hex / magic value inline : vérifier qu'un token du thème/DS existe (cf. Step 1) et l'utiliser
- [ ] Une valeur hardcodée répétée ≥ 2 fois → constante nommée a minima
- [ ] Une teinte absente du thème n'excuse pas le hardcode : soit l'ajouter au thème, soit constante + ticket d'alignement DS ; challenger une valeur hors design system

### Lisibilité
- [ ] Les conditions de sortie sautent aux yeux : guard clause / early return en bloc, pas de sortie noyée en fin de ternaire ni de `if (cond) return` sur une ligne
- [ ] Cohérence de forme à l'intérieur d'une même fonction/fichier (ne pas mélanger deux styles de guard)

### Testing
- [ ] Tests cover happy path
- [ ] Tests cover edge cases
- [ ] Tests cover error cases
- [ ] Coverage meets project threshold

### Documentation
- [ ] No comment that paraphrases the code; a non-obvious WHY fits in one line (flag added blocks, never ask for more comments)
- [ ] README updated if needed

## Review Tone

- Be specific: "Line 42: this could be simplified" > "code is messy"
- Explain why: "This creates a race condition because..."
- Offer alternatives: "Consider using X instead because..."
- Acknowledge good work: "Nice use of early returns here"

## When to Block

- Security vulnerabilities
- Obvious bugs
- Missing tests for critical paths
- Breaking changes without migration plan

## When NOT to Block

- Style preferences (that's what linters are for)
- Minor improvements
- "I would have done it differently"

## Posting Inline Comments on GitLab MRs

When the user asks to post review comments directly on a GitLab MR ("fait les commentaires sur la MR"), use this method.

### 1. Get MR metadata

```bash
glab api "projects/<PROJECT>/merge_requests/<IID>" | python3 -c "
import sys,json; d=json.load(sys.stdin); refs=d['diff_refs']
print('base:', refs['base_sha'])
print('head:', refs['head_sha'])
print('start:', refs['start_sha'])
"
```

### 2. Find exact line numbers in the new file

**Never use diff line offsets.** Always fetch the real file at HEAD to get the exact line number:

```bash
HEAD="<head_sha>"
glab api "projects/<PROJECT>/repository/files/<URL_ENCODED_PATH>/raw?ref=${HEAD}" | grep -n "<pattern>"
```

URL-encode the path: `/` → `%2F`, `(` → `%28`, `)` → `%29`.

### 3. Post inline comment via JSON (required — `-f` flags don't work for nested objects)

```bash
BASE="<base_sha>"
HEAD="<head_sha>"

python3 -c "
import json
print(json.dumps({
  'body': 'comment text here',
  'position': {
    'position_type': 'text',
    'base_sha': '${BASE}',
    'head_sha': '${HEAD}',
    'start_sha': '${BASE}',
    'old_path': 'path/to/file.ts',
    'new_path': 'path/to/file.ts',
    'new_line': 42
  }
}))
" | glab api "projects/<PROJECT>/merge_requests/<IID>/discussions" \
  -X POST \
  -H "Content-Type: application/json" \
  --input - | python3 -c "
import sys,json
d=json.load(sys.stdin)
pos=d.get('notes',[{}])[0].get('position') or {}
print(f'line={pos.get(\"new_line\")} file={pos.get(\"new_path\",\"?\")}')
"
```

### Key rules

- **Only changed lines can be commented** — context lines (unchanged) return `400 Bad request - line_code can't be blank`. Find the nearest changed line (`+` in the diff) to anchor the comment.
- **`old_path` and `new_path` must both be set** even for same-name files.
- **`-f` flags for nested objects silently drop position** — always use `--input -` with JSON and `-H "Content-Type: application/json"`.
- **Verify positioning**: check `new_line` in the response — if it's `None`, the position was rejected and the comment became a general MR comment.
