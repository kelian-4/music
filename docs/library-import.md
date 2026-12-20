# Import de bibliothèque utilisateur (référence)

But : reprendre la bibliothèque complète d'une autre app de musique (titres aimés, playlists, albums, artistes suivis), pas seulement une playlist par lien. Les liens publics sont déjà faits (voir `import-platforms.md`).

## Pipeline commun
1. **Lire** la bibliothèque source (API officielle avec compte, ou fichier d'export de données).
2. **Normaliser** en `SpotifyTrack { title, artists, durationMs, album }` (type partagé, `Network/SpotifyImport.swift`). Pour les albums et artistes : un titre par entrée de recherche (`MusicRepository.search` avec le filtre albums/artistes).
3. **Associer** chaque titre à YouTube Music avec `SpotifyImport.match` (score titre/artiste/durée, statuts `matched`, `ambiguous`, `missing`). Concurrence 4, annulable.
4. **Écrire** : titres aimés → likes de la bibliothèque Amber ; playlists → `app.createPlaylist(named:songs:)`, une par playlist source ; seuls les titres `matched` sont ajoutés, les `ambiguous` sont proposés à la validation.
5. **Rapport** : compteurs trouvés / à vérifier / introuvables, et liste des introuvables exportable.
Vue réutilisable : `UI/SpotifyImportView.swift` (paramètre `ImportPlatform`).

## Deux chemins par plateforme
- **A. API avec compte** : l'utilisateur se connecte à son compte. Complet et à jour, mais demande une clé développeur de l'éditeur (identifiant d'app, parfois abonnement).
- **B. Fichier d'export de données** : l'utilisateur demande son export à l'éditeur et l'ouvre dans Amber (sélecteur de fichiers). Aucune clé ni compte développeur, fonctionne hors ligne pour l'étape 1. **Chemin recommandé en premier** pour Amber (app non signée, sans compte développeur partagé).

## Spotify
**A. API Web** (`https://api.spotify.com/v1`), OAuth Authorization Code avec PKCE, redirection `amber://spotify-callback` (schéma d'URL à déclarer).
- Portées : `user-library-read` (titres/albums enregistrés), `playlist-read-private` et `playlist-read-collaborative` (playlists), `user-follow-read` (artistes suivis).
- Titres aimés : `GET /me/tracks?limit=50&offset=N` (champ `next` jusqu'à `null`).
- Albums : `GET /me/albums?limit=50`. Artistes suivis : `GET /me/following?type=artist&limit=50&after=<id>` (pagination par curseur).
- Playlists : `GET /me/playlists?limit=50`, puis éléments avec **`GET /playlists/{id}/items`** (l'ancien `/playlists/{id}/tracks` est supprimé ; le champ `tracks` est devenu `items`, l'objet est `item`).
- Changements 2026 (changelogs février et décembre 2026) : `GET /users/{id}/playlists` supprimé ; champs `popularity`, `followers`, `available_markets` retirés puis en partie rétablis ; les apps neuves sont au niveau « Personal » (utilisateurs limités, déclarés dans le tableau de bord) ; le niveau « Business » exige une entreprise vérifiée. Conséquence : une clé Amber partagée ne marche que pour les comptes déclarés. **À vérifier avant d'implémenter** : la limite d'utilisateurs du niveau Personal.
- Lecture seule, un seul appel par page, pause sur `429` selon `Retry-After`.

**B. Export** : Spotify → Compte → Confidentialité → « Télécharger vos données » (archive ZIP par e-mail, délai de quelques jours). Contient les fichiers JSON de bibliothèque et de playlists (noms vus : `YourLibrary.json`, `Playlist1.json`). **Noms et structure exacts à vérifier sur un vrai export** avant d'écrire l'analyseur ; ne pas les supposer.

Existant : lien de playlist publique, sans compte (`SabrBridge/src/spotify.rs`).

## Apple Music
**A. API Apple Music** (`https://api.music.apple.com/v1`). Deux jetons obligatoires :
- `Authorization: Bearer <developer token>` (JWT signé avec une clé MusicKit du programme Apple Developer, durée max 6 mois) ;
- `Music-User-Token: <jeton utilisateur>` (obtenu par MusicKit, qui l'ajoute tout seul sur les plateformes Apple).
- Titres : `GET /v1/me/library/songs?limit=100&offset=N` ; réponse `data[]` avec `attributes.name`, `artistName`, `albumName`, `durationInMillis`, et `next` pour la page suivante, `meta.total`. Albums : `/v1/me/library/albums`. Artistes : `/v1/me/library/artists`. Playlists : `/v1/me/library/playlists`, puis `/v1/me/library/playlists/{id}/tracks`.
- Limite pour Amber : il faut un compte Apple Developer payant et le droit MusicKit pour signer le jeton développeur, et MusicKit demande une app signée avec ce droit. **Probablement incompatible avec l'IPA non signé installé via SideStore** ; à confirmer sur appareil avant de s'y engager.

**B. Export** : privacy.apple.com → « Obtenir une copie de vos données » → « Activité Apple Media Services ». Le résultat contient des fichiers de bibliothèque et d'historique Apple Music (CSV/JSON). **Noms et colonnes à vérifier sur un vrai export.**

Existant : lien de playlist publique (`Network/AppleMusicImport.swift`).

## Discord
Pas une source de bibliothèque. `GET /users/@me/connections` (portée OAuth2 `connections`) ne renvoie que la liste des comptes liés (`type` = `spotify`, `name` = identifiant du compte, `visibility`, `verified`), sans aucun titre ni playlist. Sert au plus à pré-remplir « quel compte Spotify ? ». Rien à importer depuis Discord.
Intégration existante distincte : présence Discord (voir `import-platforms.md`).

## Autres plateformes (même schéma, à documenter avant de coder)
YouTube Music (déjà natif), Deezer (API OAuth `manage_library`/`basic_access`, export RGPD), Tidal, Last.fm (API publique `user.getLovedTracks`, sans OAuth pour la lecture), Amazon Music (export RGPD). Pour chacune : lire la doc officielle à jour, noter portées, pagination, limites, puis ajouter une section ici.

## Ordre de mise en œuvre proposé
1. Import par fichier d'export Spotify (aucune clé requise), avec likes + playlists.
2. Import par fichier d'export Apple Music.
3. Spotify via API (PKCE) si le plafond d'utilisateurs du niveau Personal convient.
4. Apple Music via API seulement si l'app peut être signée avec MusicKit.

## Sources
- Apple : Get All Library Songs ; User Authentication for MusicKit (developer.apple.com/documentation/applemusicapi).
- Spotify : Web API Changelog février 2026 et décembre 2026 ; scopes (developer.spotify.com/documentation/web-api).
- Discord : Resources → User, `GET /users/@me/connections` (docs.discord.com/developers/resources/user).
