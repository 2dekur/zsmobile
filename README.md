# Zsound iOS

Lecteur musical natif iOS (SwiftUI + AVPlayer) — interface **Zsound Bleu** & **Noir pur OLED**, barre Liquid Glass, algorithme ZS type Spotify (*Découvertes de la semaine*, *En boucle*, *Mix du moment*, *ZS Mix*), paroles synchronisées et qualité audio adaptative.

## Installation & Mises à jour automatiques (AltStore)

Ajoute la source officielle directement dans **AltStore → Browse → Sources → `+`** :

```text
https://raw.githubusercontent.com/2dekur/zsmobile/main/source.json
```

Ou télécharge le dernier `.ipa` directement (Sideloadly / AltStore) :

- **Dernière release (.ipa)** : https://github.com/2dekur/zsmobile/releases/latest/download/Zsound.ipa

## Compilation automatique

Chaque push sur `main` vérifie les parseurs et l'algorithme (`ios/check/main.swift`), compile l'app pour `arm64-apple-ios16.0`, publie `Zsound.ipa` dans les Releases GitHub et met à jour `source.json`.
