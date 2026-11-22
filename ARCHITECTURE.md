# ARCHITECTURE.md — ExtractSousTitre

> Généré automatiquement. À mettre à jour après chaque modification architecturale importante.

---

## Vue d'ensemble

ExtractSousTitre est une application macOS SwiftUI qui automatise l'extraction et la traduction de sous-titres depuis des fichiers vidéo (MKV, MP4). L'utilisateur dépose un fichier vidéo, l'application lance ffmpeg pour extraire la première piste de sous-titres texte (anglais), la traduit en français via l'API Apple Translation (on-device, macOS 15+), puis sauvegarde le fichier SRT traduit dans le même dossier que la vidéo source.

**Pipeline en 3 étapes :** ffmpeg (extraction SRT) → Apple Translation API (traduction EN→FR en streaming) → écriture fichier `.srt`.

---

## Liste des fichiers et leur rôle

| Fichier | Type | Rôle |
|---|---|---|
| `ExtractSousTitreApp.swift` | `@main App` | Point d'entrée. Crée le `WindowGroup` → `ContentView`. |
| `ContentView.swift` | `View` | Vue principale et orchestrateur du pipeline. Gère le dépôt de fichier (drag & drop + NSOpenPanel), le déclenchement de l'extraction via `onChange`, la session Apple Translation via `.translationTask`, et les quatre états d'affichage (`idle`, `traitement`, `résultat`, `erreur`). |
| `SubtitleModel.swift` | `ViewModel @MainActor ObservableObject` | État et logique métier. Publie `videoURL`, `etape` (enum), `entries`, `translatedEntries`, `progress`, `log`. Coordonne l'appel à `SubtitleExtractor` et à `TranslationSession`. Compteur de génération anti–race condition. |
| `SubtitleExtractor.swift` | `Service statique` | Localise ffmpeg, exécute le processus en async/await, parse le SRT extrait, sérialise en SRT. Définit `SubtitleEntry` et `SubtitleError`. |

---

## Flux de données

```
Utilisateur dépose/choisit une vidéo
        │
        ▼
ContentView.onChange(of: model.videoURL)
   pipelineTask = Task {
        │
        ▼
   SubtitleModel.extraire()
        ├── SubtitleExtractor.findFFmpeg()   → chemin Homebrew ou système
        ├── SubtitleExtractor.extract()
        │     ├── ffmpeg -map 0:s:0 -c:s srt → fichier .srt temporaire
        │     ├── parseSRT() → [SubtitleEntry]
        │     └── defer : supprime le fichier temporaire
        ├── model.entries = [SubtitleEntry]
        └── translationConfig.invalidate()   ← force relance de .translationTask
   }
        │
        ▼
ContentView.translationTask { session in
   SubtitleModel.traduireEtSauvegarder(session:)
        ├── session.translate(batch: requests)  ← streaming EN→FR (on-device)
        ├── for try await r in réponses          ← mise à jour progress au fil de l'eau
        ├── translatedEntries = entries mapped
        └── SubtitleExtractor.toSRT() → write .srt (même dossier, même nom)
        │
        ▼
etape = .done(destURL)   → aperçu des 100 premiers sous-titres traduits
```

---

## Décisions techniques importantes

**1. Apple Translation API (on-device)**
`TranslationSession` (framework Translation, macOS 15+) effectue la traduction sans appel réseau. Aucune clé API, aucun abonnement, confidentialité maximale.

**2. `.translationTask` + `invalidate()` pour déclencher la session**
Apple impose d'utiliser le modificateur `.translationTask` pour obtenir une `TranslationSession` valide. `TranslationSession.Configuration` est maintenue non-nil en permanence ; `invalidate()` force SwiftUI à créer une nouvelle session et à relancer le callback — idiome requis pour re-déclencher sans `nil → valeur`.

**3. Compteur de génération anti–race condition**
`generation: Int` est incrémenté à chaque `reset()`. Chaque tâche capture sa valeur courante au départ et vérifie `generation == gen` après chaque `await`. Si l'utilisateur clique "Nouveau fichier" pendant un traitement, les résultats de l'ancienne tâche sont silencieusement ignorés.

**4. ffmpeg comme dépendance externe**
Le projet ne bundle pas ffmpeg. `findFFmpeg()` sonde 4 chemins Homebrew/système. Si absent, l'erreur indique la commande `brew install ffmpeg`.

**5. Fichier SRT temporaire**
ffmpeg écrit dans `FileManager.temporaryDirectory` (chemin unique via timestamp). Le `defer` garantit la suppression même en cas d'erreur.

**6. `@MainActor ObservableObject`**
`SubtitleModel` est entièrement isolé sur le MainActor. Pas d'acteur secondaire ni de `DispatchQueue.main.async` — toutes les mutations de `@Published` sont sûres.

**7. Streaming de la traduction**
`session.translate(batch:)` est un `AsyncSequence` : les résultats arrivent au fil de l'eau, ce qui permet de mettre à jour `progress` progressivement (30 % → 95 %).

**8. Destination SRT automatique**
`destSRT` est une propriété calculée : même chemin que la vidéo, même nom, extension `.srt`. Pas de panneau de sauvegarde, pas d'interaction supplémentaire.

---

## Logique métier clé

**Localisation ffmpeg**
`findFFmpeg()` teste dans l'ordre : `/opt/homebrew/bin/ffmpeg` (Apple Silicon), `/usr/local/bin/ffmpeg` (Intel Homebrew), un chemin Cellar spécifique (version 8.0.1), `/usr/bin/ffmpeg`. Retourne le premier exécutable trouvé.

**Commande ffmpeg**
`-map 0:s:0` sélectionne la première piste sous-titres, `-c:s srt` force la conversion en SRT texte. Les sous-titres image (PGS, VOBSUB) ne sont pas supportés et produisent une `SubtitleError.aucuneSousTitre`.

**Parseur SRT**
`parseSRT()` normalise les fins de ligne (CRLF/CR → LF), découpe par `\n\n` (blocs SRT), extrait index + timecode + texte multi-lignes. Tolérant aux blocs mal formés (`compactMap`).

**Traduction par lot en streaming**
Les `TranslationSession.Request` sont construites avec `clientIdentifier = String(id)` pour relier chaque réponse à son `SubtitleEntry`. La map `[Int: String]` est peuplée au fil des réponses, puis appliquée sur `entries` en une seule passe.

**Sérialisation SRT**
`toSRT()` reconstruit le fichier SRT : `"<id>\n<timecode>\n<text>\n"` pour chaque entrée, joints par `\n`. Le fichier est écrit atomiquement (`atomically: true`) pour éviter les fichiers partiels.

**États de la vue**
L'enum `Etape` (`idle`, `extraction`, `traduction`, `done(URL)`, `erreur(String)`) pilote entièrement l'affichage via un `switch` dans `ContentView`. La barre de statut reflète l'étape courante et le message de log en temps réel.
