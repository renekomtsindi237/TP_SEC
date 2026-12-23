# 23 — Questions du jury : réponses préparées (4 minutes)

> **Écrit pour** : l'équipe, avant la finale. Chaque réponse tient en 20 à 30 secondes, donne **le fait, la preuve, puis la limite**. Règle d'or : ne jamais promettre ce que nous n'avons pas fait ; dire « voici la limite » est un point fort devant des chercheurs.

## 0. Les chiffres à connaître par cœur

| Fait | Valeur |
|---|---|
| Attaques sur notre serveur en marche | **28 sur 28 repoussées** |
| Tests automatisés | **299** : 156 serveur, 136 mobile, 7 navigateur |
| Dépendances Python vulnérables | **0** (14 avis trouvés dans Starlette, corrigés) |
| Éditions OWASP examinées | Top 10 **2017, 2021, 2025**, API **2023**, Mobile **2024** (pas d'édition 2026 publiée) |
| Primitives | X25519 · HKDF-SHA256 · XChaCha20-Poly1305 · Argon2id (libsodium) |
| Code d'établissement / reçu | 4 mots / 12 mots (128 bits) |
| Effacement de l'application | au 10ᵉ code faux, ou par code de contrainte |
| Serveur | AWS (t3.small), Docker + Caddy, `sentinelle.rene.it.com`, TLS Let's Encrypt |

## 1. Cryptographie et clés

**Un serveur piraté expose quoi ?** Des octets chiffrés et des dates arrondies à l'heure : pas de contenu, pas d'identité, pas d'adresse IP. *Preuve* : test « zero-knowledge » et attaques F1 à F4. *Limite* : le volume et le rythme des dossiers restent visibles.

**Et si le serveur donne une fausse clé au référent ?** C'est l'attaque la plus sérieuse (substitution). Défenses : l'élève voit l'empreinte de la clé et peut la comparer hors bande ; la clé est **épinglée dans le dossier** à sa création ; le serveur refuse une clé inconnue ou détruite. *Limite* : si personne ne compare l'empreinte au premier usage, un serveur malveillant pourrait tricher une fois. Une chaîne de signatures entre clés est prévue.

**Qu'apporte la rotation des clés ?** Chaque dossier est lié à la clé de son époque. Une clé volée n'ouvre que cette époque ; une clé **détruite** n'ouvre plus rien (même pas pour le référent). Rotation et destruction demandent un code TOTP frais, laissent une trace chaînée et sont limitées en débit. *Limite* : ce n'est pas un secret par message ; une clé volée reste utilisable pour son époque tant qu'elle n'est pas détruite.

**Pourquoi pas un cliquet par message (Signal) ?** La clé du dossier côté élève dérive du reçu, pour retrouver son dossier sans compte. Un cliquet symétrique serait recalculable par quiconque détient le reçu, donc n'apporterait rien contre ce risque, et le navigateur n'a pas de stockage d'état fiable. Choix documenté (ADR-004, ADR-014) ; cliquet en feuille de route.

**Pourquoi ne pas avoir fait votre propre chiffrement ?** Le défi l'interdit à juste titre. Nous composons des primitives éprouvées (libsodium) avec des vecteurs de test communs entre le téléphone, le serveur et le navigateur.

**Le référent perd sa clé ?** Les dossiers de cette époque sont illisibles pour lui (c'est le principe zero-knowledge). Parades : phrase secrète + sauvegarde du trousseau exportable ; l'élève, lui, garde son accès. Plusieurs référents : feuille de route.

**Et si l'élève perd son reçu ?** Il perd l'accès à son dossier : compromis assumé pour l'anonymat (aucun compte à récupérer). Il peut refaire un signalement.

## 2. Confiance et limites réelles

**La page du référent est servie par vos soins : vous pourriez la modifier ?** Oui, c'est notre limite principale. Réduite par une CSP stricte, aucun script tiers, une seule origine ; supprimée à terme par une application référent signée (feuille de route). À dire avant qu'on le demande.

**Un administrateur peut-il lire un signalement ?** Non : il n'a aucune clé et ses réponses ne contiennent aucun champ de contenu (garanti par les schémas, testé). Il voit des compteurs, un journal chaîné, et des alertes sur 24 h.

**Un référent malveillant ?** Il lit les dossiers de son établissement : c'est son rôle. Atténuations : lectures consignées au journal d'audit, MFA obligatoire. L'escalade vers un second référent est en feuille de route.

**Le harceleur a le téléphone de la victime.** Application déguisée en calculatrice (icône et nom neutres), coffre derrière un code, effacement au 10ᵉ échec, code de contrainte, capture d'écran interdite, aucune sauvegarde. *Limite* : l'application « existe » sur l'appareil ; nous ne prétendons pas à l'invisibilité totale.

**Photos et documents ?** Photos et vidéos sont **nettoyées** (position GPS, date, modèle) avant chiffrement : fuite trouvée sur un vrai téléphone, corrigée, vérifiée sur les octets reçus. *Limite* : les documents Word ou PDF gardent leurs propriétés.

**Le réseau de l'école voit quoi ?** Une connexion TLS vers un domaine neutre ; pas le contenu. *Limite* : la taille et le rythme des échanges, et l'existence même de la connexion.

**Que se passe-t-il derrière un proxy d'entreprise qui ouvre le TLS ?** L'épinglage de l'autorité fait **échouer** la connexion, volontairement. C'est pourquoi la vidéo de secours existe.

## 3. Sécurité du logiciel

**Avez-vous couvert l'OWASP Top 10 ?** Éditions 2017, 2021 et 2025 examinées catégorie par catégorie, plus API 2023 et Mobile 2024 : [21](21-owasp-top10-2017-2025.md), avec preuve et limite pour chaque ligne. Il n'existe pas d'édition 2026 à notre connaissance. Le Top 10 est une liste de sensibilisation : nous ne disons pas « sans faille ».

**Qu'avez-vous trouvé en vous auditant ?** 14 avis de sécurité dans Starlette (mis à jour, versions épinglées) ; un en-tête qui trahissait le serveur ; un HSTS en double ; une application qui faisait confiance à toutes les autorités du téléphone ; l'absence d'alerte visible pour l'administrateur ; la clé de référent unique et statique ; la fuite EXIF.

**Comment avez-vous testé ?** 28 attaques automatisées sur le serveur en marche (accès croisés, force brute, jetons forgés, injections, zero-knowledge), examen de l'APK, 299 tests, `pip-audit`, `bandit`, essai sur téléphone réel et BlueStacks. *Pas fait* : audit externe, `trivy`, SBOM.

**Injections, XSS ?** Requêtes paramétrées, schémas stricts qui refusent les champs inconnus, aucun contenu inséré en HTML (uniquement en texte), CSP sans script ni style en ligne, parcours navigateur sans aucune erreur CSP.

**Force brute sur les comptes du personnel ?** Argon2id, 12 caractères minimum, verrouillage progressif même avec le bon mot de passe, limitation par IP, TOTP obligatoire et à usage unique, jeton de rafraîchissement à rotation (réutilisation = famille révoquée).

**Anti-spam ?** Preuve de travail à la création, 3 dossiers par heure et par IP, quotas, code d'établissement ; un signalement est un témoignage traité par un humain.

## 4. Vie privée, droit, déploiement

**Données personnelles et mineurs ?** Minimisation : aucun compte élève, aucune adresse IP stockée, dates arrondies, rétention courte ; analyse dans [12](12-vie-privee-et-conformite.md). *Limite* : nous ne sommes pas juristes ; la conformité complète demande l'avis du délégué à la protection des données de l'établissement.

**Danger immédiat ?** La plateforme ne remplace pas les secours : numéros 3020, 3018 et 112 ; écran d'urgence discret en feuille de route.

**Pourquoi AWS et pas un serveur à l'école ?** Démonstration accessible partout ; l'architecture est identique chez un hébergeur de confiance (Docker Compose). Le serveur étant aveugle, l'hébergeur ne change pas la confidentialité du contenu.

**Les identifiants de démonstration sont-ils réels ?** Non : données fictives, à détruire après la finale.

## 5. Pièges à éviter

- Ne pas dire « inviolable », « 100 % sécurisé », « anonyme à coup sûr ».
- Ne pas dire que la rotation donne un secret par message.
- Si une question dépasse ce que nous avons fait : « Ce n'est pas couvert ; voici ce que nous ferions » (chiffrement signé, second référent, audit externe).
- Si la démo en direct tombe : lancer la vidéo de secours (3 min 10, sans son) et commenter.
