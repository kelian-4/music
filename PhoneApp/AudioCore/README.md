# Moteur de résolution Android pour iOS

Ce module fabrique un framework Kotlin/Native à partir du même artefact **InnerTubeX v0.7.0** que `Amber/shared/build.gradle.kts`. L’adaptateur reprend les paramètres de `InnerTubeXResolver.kt` : même configuration distante, catalogue, déchiffrement, qualité et désactivation HLS/SABR au profit des plages bornées.

```sh
./gradlew assembleAmberAudioCoreReleaseXCFramework
```

Le résultat est dans `build/XCFrameworks/release/AmberAudioCore.xcframework`. Copier ce dossier vers `AudioCore/AmberAudioCore.xcframework` pour actualiser le framework relié à Xcode, puis régénérer le projet avec `xcodegen generate --spec project.yml`. Il faut construire les deux architectures avant de distribuer une IPA ; une compilation simulateur seule ne valide pas un iPhone physique.

## Parité encore requise

- Fournisseur PoToken de l’hôte : reprendre le fonctionnement Android dans WKWebView.
- Regroupement des résolutions simultanées et validation des changements de session.
- NewPipeExtractor v0.26.3 : dépendance Java/JVM d’Android, non intégrée dans ce framework Kotlin/Native. Ne pas appeler SABR « NewPipe » ni déclarer le repli identique.
- Sondes réseau, sélection de flux stable et lecture intégrale sur les mêmes titres.

Le framework seul n’est pas une validation du fonctionnement ; l’application doit être reliée et les tests réseau doivent passer.

Sources amont : https://github.com/MetrolistGroup/innertubex/tree/v0.7.0
Commit du tag consulté : `cc74e737b6ae2875343fb2e31c7283e39e1cf72e`.

## Validation du 22 octobre 2026

Le framework release des deux architectures a été compilé, copié dans le projet et relié. Les sept tests réseau iOS existants passent avec InnerTubeX. Le test de bascule aperçu/fichier complet qui échouait sous l’ancien résolveur passe également. Ces tests couvrent des titres précis et ne constituent pas une preuve de parité exhaustive.

La configuration distante et les trois scripts EJS les plus récents sont maintenant persistés entre lancements. Un refus de flux est transmis au moteur pour rafraîchir la configuration de déchiffrement, en plus de l’exclusion temporaire du profil côté hôte.

### Fond du lecteur

`ArtworkMesh.kt` et `ColorUtils.kt` reprennent le calcul de `sharedUi/.../ArtworkMeshBackdrop.kt` et `ui/graphics/ColorUtils.kt` Android : grille 6×6 retournée, mélange déterministe des colonnes sous la couture, saturation 1,12, plancher de luminosité 0,045 et interpolation smoothstep vers 32×32. Le pont évite de remplacer le générateur aléatoire Kotlin ou ses arrondis par une approximation Swift. L’entrée provient de la pochette ou d’un échantillon du Canvas toutes les trois secondes. La composition et le flou SwiftUI restent à comparer visuellement aux variantes Android.

### Animation des paroles (23 octobre)

`AndroidLyricLine.kt` reprend les calculs du fichier `shared/.../lyrics/LyricLine.kt` Android. `AndroidLyricAnimation.kt` expose ses valeurs de balayage, croissance des lettres, déplacement, lift/fall et bloom à TextKit. La référence JVM couvre 5 068 instants, 28 combinaisons de longueur/durée/script. L’échantillonnage natif correspond avec une erreur maximale de 0.0. La concordance des nombres ne valide pas le dessin TextKit, le halo ni la cadence ; les captures réelles restent nécessaires.
