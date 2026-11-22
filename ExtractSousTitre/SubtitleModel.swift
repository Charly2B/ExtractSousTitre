// SubtitleModel.swift
import Foundation
import Combine
import Translation

@MainActor
final class SubtitleModel: ObservableObject {

    // MARK: - Fichier source

    @Published var videoURL: URL? = nil

    // URL de destination automatique : même dossier, même nom, extension .srt
    var destSRT: URL? {
        videoURL?.deletingPathExtension().appendingPathExtension("srt")
    }

    // MARK: - État

    enum Etape {
        case idle
        case extraction
        case traduction
        case done(URL)
        case erreur(String)
    }

    @Published var etape: Etape = .idle
    @Published var log: String = ""

    // MARK: - Résultats

    @Published var entries: [SubtitleEntry] = []
    @Published var translatedEntries: [SubtitleEntry] = []
    @Published var progress: Double = 0

    var isProcessing: Bool {
        switch etape {
        case .extraction, .traduction: return true
        default: return false
        }
    }

    // Compteur de génération : incrémenté à chaque reset()
    // Permet de détecter qu'un "Nouveau" a été demandé pendant un traitement en cours
    private var generation = 0

    // MARK: - Extraction

    func extraire() async {
        guard let url = videoURL else { return }
        guard let ffmpeg = SubtitleExtractor.findFFmpeg() else {
            etape = .erreur("ffmpeg introuvable — installe-le via : brew install ffmpeg")
            log   = "❌ ffmpeg introuvable"
            return
        }

        let gen = generation   // capture la génération courante

        etape    = .extraction
        progress = 0.05
        log      = "Extraction des sous-titres EN…"

        do {
            let result = try await SubtitleExtractor.extract(from: url, ffmpegPath: ffmpeg)

            // Si reset() a été appelé pendant l'extraction, on abandonne silencieusement
            guard generation == gen else { return }

            entries           = result
            translatedEntries = []
            progress          = 0.3
            log               = "\(result.count) sous-titres extraits — traduction en cours…"
        } catch {
            guard generation == gen else { return }
            etape = .erreur(error.localizedDescription)
            log   = "❌ \(error.localizedDescription)"
        }
    }

    // MARK: - Traduction + sauvegarde automatique

    @available(macOS 15, *)
    func traduireEtSauvegarder(session: TranslationSession) async {
        guard !entries.isEmpty, let dest = destSRT else { return }

        let gen = generation   // capture la génération courante

        // Vérifie dès le départ qu'on n'a pas été réinitialisé
        guard generation == gen else { return }

        etape    = .traduction
        progress = 0.3
        log      = "Traduction en cours (\(entries.count) entrées)…"

        do {
            let requests = entries.map {
                TranslationSession.Request(sourceText: $0.text, clientIdentifier: "\($0.id)")
            }
            let total = Double(entries.count)

            var map: [Int: String] = [:]
            for try await r in session.translate(batch: requests) {
                // Vérifie après chaque réponse reçue
                guard generation == gen else { return }
                if let idStr = r.clientIdentifier, let id = Int(idStr) {
                    map[id] = r.targetText
                }
                progress = 0.3 + (Double(map.count) / total) * 0.65
            }

            guard generation == gen else { return }

            translatedEntries = entries.map { entry in
                var e = entry
                if let t = map[entry.id] { e.text = t }
                return e
            }

            let contenu = SubtitleExtractor.toSRT(translatedEntries)
            try contenu.write(to: dest, atomically: true, encoding: .utf8)

            guard generation == gen else { return }

            progress = 1.0
            etape    = .done(dest)
            log      = "✅ Sauvegardé : \(dest.lastPathComponent)"

        } catch {
            guard generation == gen else { return }
            etape = .erreur(error.localizedDescription)
            log   = "❌ \(error.localizedDescription)"
        }
    }

    // MARK: - Réinitialisation

    func reset() {
        generation       += 1   // invalide tous les traitements en cours
        videoURL          = nil
        etape             = .idle
        log               = ""
        entries           = []
        translatedEntries = []
        progress          = 0
    }
}
