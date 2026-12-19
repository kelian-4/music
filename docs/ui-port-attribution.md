# Attribution du portage de l'app iOS

Source : https://github.com/P4mui/BitchPlay_iOS_Source
Commit source : `5e8ec02cc376a461db1cdcb0d0986bf61161c008`
Licence de la source : GPL-3 (`LICENSE`), identique à celle d'Amber. Projet amont de la source : BitChord de Kushagra Singh (GPL-3).

Les fichiers Swift de la source n'ont pas d'en-tête de copyright : l'attribution est portée par le dépôt (`NOTICE`, `LICENSE`).

| Chemin d'origine | Chemin dans Amber | Licence | Modifications |
| --- | --- | --- | --- |
| `BitchPlay/` | `PhoneApp/Amber/` | GPL-3 | Renommage en Amber (types, clés, identifiants, textes visibles). Suppression de la vérification de mise à jour vers le serveur de l'auteur, de la bannière de soutien et du crédit affiché dans les réglages (`UI/FeedViews.swift`, `UI/SettingsView.swift`). `Info.plist` généré par XcodeGen. |
| `BitchPlay/Assets.xcassets` icônes `Android*` | `PhoneApp/Amber/Assets.xcassets` | Apache-2.0 (Material Icons Rounded) | Aucune. Licence dans `Resources/MaterialIcons-LICENSE.txt` et `PhoneApp/LICENSE.Apache-2.0`. |
| `BitchPlay/Assets.xcassets` `Tab*`, `Player*`, `Audio*`, `AndroidGridView`, `AndroidListView`, `AndroidShuffle` | idem | GPL-3 du dépôt source (aucune licence séparée indiquée) | Aucune, repris à la demande de Kelian. |
| `BitchPlay/Assets.xcassets` `AppIcon`, `ReplayAppIcon`, `BrandMark` | `AppIcon` et `ReplayAppIcon` remplacés par l'icône d'Amber, `BrandMark` supprimé | sans objet | Remplacés pour retirer le nom de marque. |
| `AudioCore/` | `PhoneApp/AudioCore/` | GPL-3 ; `LICENSE.InnerTubeX`, `LICENSE.GradleWrapper` conservés | Framework renommé `AmberAudioCore`, textes de journal renommés. Les paquets Kotlin gardent leur nom d'origine. |
| `SabrBridge/` | `PhoneApp/SabrBridge/` | GPL-3 ; `vendor/sabr-rs/LICENSE` conservée | Crate et symboles C renommés `amber_*`. |
| `NOTICE`, `LICENSE.Apache-2.0` | `PhoneApp/NOTICE`, `PhoneApp/LICENSE.Apache-2.0` | | Avis de modification ajouté à `NOTICE`. |
| `project.yml`, `Tools/` | `PhoneApp/project.yml`, `scripts/package-phone-ipa.sh` | GPL-3 | Réécrits pour Amber (iOS 26, identifiant `app.amber.Amber`). |

Non repris : `BitchPlayTests`, `BitchPlayUITests`, `BitchPlay.xcodeproj`.
