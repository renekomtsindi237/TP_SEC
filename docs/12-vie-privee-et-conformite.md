# 12 — Vie privée et conformité

> Ce document est une analyse d'ingénierie, **pas un avis juridique**. Les références légales sont à faire valider avant tout usage réel.

## 1. Données traitées

| Donnée | Collectée ? | Où | Sensibilité | Remarque |
|---|---|---|---|---|
| Contenu des signalements | Oui, **chiffré** | Serveur (opaque) | Très élevée (mineurs, violences) | Illisible pour l'hébergeur |
| Identité de l'élève | **Non** | — | — | Aucun compte, e-mail, téléphone |
| IP de l'élève | Non journalisée | Mémoire éphémère (hachée, salée, ≤ 1 h) pour la limitation de débit | Moyenne | Pas de stockage durable |
| Horodatages | Oui, **arrondis à l'heure** | Serveur | Faible | Réduit la corrélation |
| Données du personnel (e-mail, nom, rôle) | Oui | Serveur | Moyenne | Nécessaires à l'authentification |
| Journal d'audit | Oui | Serveur | Moyenne | Actions du personnel seulement |
| Clés de l'élève | Non | Appareil de l'élève | — | Jamais transmises |

## 2. Privacy by design : sept principes appliqués

1. **Proactif, non réactif** : modèle de menace avant le code.
2. **Vie privée par défaut** : pas de compte, pas d'analytique, cache local désactivé.
3. **Intégrée à la conception** : le zero-knowledge est l'architecture, pas une option.
4. **Somme positive** : sécurité *et* utilité (échange bidirectionnel préservé).
5. **Sécurité de bout en bout, sur tout le cycle** : de la saisie à la purge.
6. **Visibilité et transparence** : protocole public, limites documentées.
7. **Respect de l'utilisateur** : l'élève garde le contrôle (retrait, effacement).

## 3. Minimisation et rétention

| Élément | Durée | Mécanisme |
|---|---|---|
| Dossier actif | Tant qu'il est ouvert | — |
| Dossier clos (`RESOLVED`) | 6 mois (paramétrable par l'établissement) | Passage en `ARCHIVED` automatique |
| Dossier archivé | 12 mois maximum | `PURGED` : suppression des enveloppes et blobs |
| Dossier retiré par l'élève | Immédiat | Suppression des octets chiffrés |
| Journal technique | 30 jours | Rotation |
| Audit du personnel | 12 mois | Rotation |

Un travail de purge planifié est une exigence fonctionnelle (US-14), testé.

## 4. Droits des personnes

| Droit | Comment l'honorer sans identifier l'élève |
|---|---|
| Accès / rectification | Possible via le reçu : l'élève consulte et complète son dossier |
| Effacement | `DELETE /cases/{id}` avec le reçu ; effacement local en un geste |
| Opposition / limitation | Retrait du dossier |
| Information | Écran d'aide du coffre expliquant ce qui est collecté et conservé |
| Droits des personnes **mises en cause** | Le référent est tenu de traiter le dossier selon la procédure de l'établissement ; la plateforme n'est pas un registre de culpabilité |

## 5. Mineurs et gouvernance

- Les utilisateurs sont **mineurs** : langage simple, aucune pression, aucun profilage.
- La base légale et la responsabilité de traitement relèvent de **l'établissement** (responsable de traitement) ; la plateforme agit comme **sous-traitant technique**.
- Un **protocole d'établissement** doit préciser : qui est référent, quand l'escalade est obligatoire (danger), qui a le droit d'informer les parents, comment sont traités les faux signalements.
- **Urgence** : la plateforme ne remplace pas les services d'urgence ; numéros locaux fournis par l'établissement.

## 6. Analyse d'impact (PIA) — synthèse

| Risque pour la personne | Gravité | Probabilité | Mesures |
|---|---|---|---|
| Identification du signaleur | Élevée | Moyenne | Anonymat, E2EE, furtivité, minimisation |
| Fuite du contenu | Élevée | Faible | E2EE, durcissement, rotation |
| Mauvais usage par un référent | Élevée | Faible | MFA, audit des lectures, escalade (feuille de route) |
| Faux signalement contre un innocent | Moyenne | Moyenne | Traitement humain, aucune sanction automatique |
| Conservation excessive | Moyenne | Faible | Purge automatique |

## 7. Cadre légal à vérifier

- **Cameroun** : la loi relative à la protection des données à caractère personnel adoptée fin 2024 (n° 2024/017, à vérifier pour le numéro, la date et les obligations exactes), ainsi que les dispositions sur la protection de l'enfant et la cybersécurité.
- **Référence de bonnes pratiques** : principes du **RGPD** (minimisation, limitation des finalités, privacy by design, AIPD) ; norme **ISO/IEC 27001** (cours, chapitre 1) pour la gouvernance de la sécurité ; sensibilité particulière aux **données d'enfants**.
- À formaliser avant déploiement réel : registre de traitement, convention établissement/plateforme, politique de conservation, procédure de violation de données.

## 8. Plan de réponse à incident (esquisse)

| Phase | Action |
|---|---|
| Détection | Alertes (échecs MFA, réutilisation de refresh token, anomalies de taux) |
| Confinement | Révocation de la famille de jetons, désactivation du compte, rotation du code d'établissement |
| Éradication | Correctif, rotation des secrets serveur, rotation de la clé du référent concerné |
| Récupération | Restauration depuis sauvegardes **chiffrées** |
| Communication | Notifier l'établissement ; l'impact confidentialité est limité par le chiffrement, mais les métadonnées sont à évaluer |
| Retour d'expérience | Mise à jour du registre des risques et des ADR |
