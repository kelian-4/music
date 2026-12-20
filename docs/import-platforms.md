# Plateformes d'import et intégrations

## Import de playlists (Bibliothèque → menu « + »)
- **Spotify** : playlists publiques par lien, sans compte. Lecture de la page d'intégration publique, pagination par jeton de session au-delà de 100 titres (code Rust, `SabrBridge/src/spotify.rs`). Chaque titre est associé à un morceau YouTube Music (score titre/artiste/durée). Seuls les titres trouvés sont ajoutés. Fragile : Spotify peut changer ses pages.
- **Apple Music** : playlists publiques par lien `music.apple.com`. Lecture de la page web (données sérialisées, repli JSON-LD), puis même association que Spotify (`Network/AppleMusicImport.swift`). Non testé contre le vrai site depuis l'environnement de build ; fragile.
- **WebDAV** : source de fichiers audio distante (Bibliothèque → WebDAV), exploration PROPFIND en Rust. Lecture : le fichier est téléchargé en entier. Les serveurs http:// peuvent être bloqués par ATS.
- **Fichiers locaux** : section de la Bibliothèque.
- **Sauvegarde/restauration** : réglages en JSON (Réglages → Vos données). L'historique d'écoute n'est pas inclus.

## Intégrations
- **Discord Rich Presence** : connexion par jeton utilisateur (technique non officielle, Discord peut suspendre le compte). Réglages → Compte.
- **Siri / Raccourcis** : lecture/pause, suivant, précédent, jouer un titre.
- **Live Activities** : paroles et téléchargements.

Import de bibliothèque complète : voir `library-import.md`. Pas d'import depuis Discord (il ne fournit aucune bibliothèque).
