# Portage iOS : interface et moteur de Source dans Amber

Stratégie retenue : la cible iOS de `PhoneApp/` repose sur l'interface SwiftUI et le moteur de Source (`AudioCore` Kotlin + `SabrBridge` Rust, couche réseau Innertube identique à l'upstream). `AppleApp` reste utilisé pour macOS. iOS minimum : 26.

## Fait
- Import de Source dans `PhoneApp/`, renommage complet en Amber (types, identifiants, packages Kotlin, symboles C), icône d'app d'Amber, marque retirée de l'interface.
- Section « Fichiers locaux » dans Bibliothèque.
- Live Activities (paroles et téléchargements), en Liquid Glass.
- Onglet Podcasts (bibliothèque YouTube Music, connexion requise).
- Version `MARKETING_VERSION` incrémentée à chaque push pour SideStore.

## À valider sur appareil
- Lancement de l'IPA, lecture, Live Activities, ouverture d'une fiche podcast (le parseur de détail n'a pas été vérifié sur les pages de podcasts).

## Fonctions d'Amber absentes de Source (nombre de fichiers Swift concernés côté Amber)
WebDAV (24), Automix (38), Dolby / spatial (24 / 15), Listen Together (16), Spotify import (16), Discord (12), widgets (13), égaliseur (7), nouvelles sorties (6), sauvegarde des réglages (2), diagnostics de crash (4), cache de réponses, message VPN (`YouTubeReachability`), `PlaybackFailure` avec relance, onboarding, Siri / App Intents, CarPlay.

Ces fonctions dépendent du moteur d'Amber (`PlaybackController`, `DownloadStore`, etc.). Les reprendre sur le moteur de Source demande une réécriture par fonction, pas un copier-coller.

## Réglages
La page Réglages d'Amber (~3900 lignes) est liée à ces fonctions. Options à trancher :
1. Garder les Réglages de Source et y ajouter les sections d'Amber au fur et à mesure que chaque fonction est portée.
2. Reprendre l'organisation d'Amber dès maintenant avec uniquement les lignes que le moteur de Source sait honorer.
3. Rapatrier le moteur d'Amber sur iOS (abandon du choix « moteur de Source »).
