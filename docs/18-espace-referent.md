# 18. Espace du référent (bloc 4)

Écrit pour : les membres de l'équipe et le jury qui veulent comprendre comment le référent lit un signalement sans que le serveur ne puisse le lire.

Code : [referent/](../referent/) (pages et chiffrement), [backend/demo_console/](../backend/demo_console/) (serveur web de la démonstration). Contrat avec le serveur : [16-livraison-blocs-2-3.md](16-livraison-blocs-2-3.md) §2.

## 1. Ce qui est livré

| Fonction demandée | Où | État |
|---|---|---|
| Connexion (mot de passe + code TOTP) | `referent/js/app.js`, étapes 1 et 2 | vérifié dans un navigateur contre le serveur Docker |
| Activation d'un compte invité, création de la clé dans le navigateur | `f-activate`, `f-activate2` | écrit et couvert par les routes du serveur (tests existants) ; **non parcouru à l'écran** |
| Liste des dossiers, filtre par statut | colonne de gauche | vérifié |
| Lecture : texte, image, audio, vidéo, document | colonne de droite | texte, document texte et audio vérifiés sur de vrais messages envoyés depuis le téléphone ; image et vidéo : même code que l'audio, non essayés avec un vrai fichier |
| Réponse chiffrée | zone de saisie | vérifié : la réponse écrite dans le navigateur est ouverte par la console Python |
| Changement de statut (transitions autorisées seulement) | liste déroulante | vérifié par l'interface de la console précédente et les tests du serveur ; non rejoué dans la nouvelle page |
| Empreinte de la clé du référent affichée en permanence | badge en haut | vérifié : identique à celle que l'application affiche |
| Verrouillage après 5 minutes sans action, bouton « Verrouiller » | `lock()` | écrit ; efface la clé, les jetons et le contenu de la mémoire ; non chronométré |
| Administration : créer un établissement, inviter un référent, nouveau code | `http://localhost:8080/admin` | API vérifiée ; page non parcourue à l'écran |

## 2. Où est la clé, et pourquoi c'est le point central

Avant ce bloc, la console de démonstration déchiffrait **côté serveur** avec la clé privée du référent de test : une triche assumée, mais une triche. Désormais :

- La page est servie par le conteneur `console`, qui **ne contient aucune clé** et relaie seulement `/v1/referent/*` vers l'API (test `test_relay_only_referent_surface`).
- Le déchiffrement se fait dans le navigateur avec libsodium (X25519, XChaCha20-Poly1305) et `WebCrypto` (HKDF-SHA256). Le même assemblage que l'application : les vecteurs produits par l'application Dart s'ouvrent à l'identique (`node --test referent/tests/crypto.test.mjs`).
- À l'activation, la paire de clés est créée dans le navigateur ; seule la clé publique part au serveur.
- La clé privée est enregistrée chiffrée (PBKDF2‑SHA256 600 000 tours, AES‑GCM, liée à la clé publique) et une copie de sauvegarde est téléchargée. La phrase secrète n'est jamais enregistrée.
- Les jetons de connexion restent en mémoire ; ni cookie ni `localStorage` pour eux.

## 3. Protections de la page

| Menace | Réponse |
|---|---|
| Script injecté (XSS) qui volerait la clé | CSP sans `unsafe-inline`, sans `eval` (seul `wasm-unsafe-eval` pour libsodium) ; aucun script en ligne ; tout contenu inséré par `textContent` ; aucune dépendance chargée depuis Internet |
| Contenu hostile dans un document | un document n'est jamais interprété : texte brut ou téléchargement en `application/octet-stream` ; seuls image, audio et vidéo sont affichés, par URL locale `blob:` |
| Message falsifié par le serveur | l'enveloppe qui ne s'authentifie pas n'est **pas affichée** et un bandeau rouge avertit le référent |
| Page laissée ouverte | verrouillage à 5 minutes, bouton « Verrouiller », déconnexion du serveur à la fermeture |
| Journal d'audit pollué par la page | la liste interroge seulement les métadonnées ; un dossier n'est lu (et journalisé) qu'à l'ouverture |
| Clavardage de la clé vers un tiers | `Referrer-Policy: no-referrer`, `connect-src 'self'`, pas de police ni d'image externe |

## 4. Mode démonstration

`DEMO_MODE=1` (dans `docker-compose.yml`) ajoute un bouton qui charge **en mémoire** la clé du référent de test et préremplit identifiants et code TOTP. Sans ce mode, ces routes répondent 404 (test `test_demo_endpoints_closed_outside_demo_mode`). Il faut le retirer hors démonstration.

## 5. Limites connues

1. Le serveur n'a pas de dépôt de pièce jointe côté référent : le référent **ne peut pas envoyer de fichier** à l'élève, seulement du texte. Le contrat du bloc 3 reste inchangé.
2. La clé enregistrée dans le navigateur dépend de la solidité de la phrase secrète (12 caractères minimum imposés à la création). Un navigateur compromis lit la clé en mémoire pendant une session : c'est la limite de toute application web.
3. `WebCrypto` n'existe que sur `https://` ou `http://localhost` : la page refuse de démarrer ailleurs et le dit.
4. Une clé par établissement, sans rotation ni multi-référents (déjà notés dans le document 16).
5. Pas de lecture des PDF, Word, etc. dans la page : ils sont déchiffrés et proposés au téléchargement.
