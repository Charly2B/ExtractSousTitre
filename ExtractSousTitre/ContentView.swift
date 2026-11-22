// ContentView.swift
import SwiftUI
import UniformTypeIdentifiers
import Translation

struct ContentView: View {
    @StateObject private var model = SubtitleModel()
    // Config toujours non-nil : on utilise invalidate() pour relancer, jamais nil→valeur
    @State private var translationConfig = TranslationSession.Configuration(
        source: Locale.Language(identifier: "en"),
        target: Locale.Language(identifier: "fr")
    )
    @State private var pipelineTask: Task<Void, Never>? = nil

    var body: some View {
        VStack(spacing: 0) {
            contenuPrincipal
            Divider()
            barreStatut
        }
        .frame(minWidth: 480, minHeight: 360)
        .onChange(of: model.videoURL) { _, newURL in
            guard newURL != nil else { return }
            pipelineTask?.cancel()
            pipelineTask = Task {
                await model.extraire()
                guard !Task.isCancelled, !model.entries.isEmpty else { return }
                // invalidate() force .translationTask à créer une nouvelle session et relancer
                translationConfig.invalidate()
            }
        }
        .translationTask(translationConfig) { session in
            // Garde contre le premier déclenchement au lancement (entries vide)
            guard !model.entries.isEmpty else { return }
            await model.traduireEtSauvegarder(session: session)
        }
    }

    // MARK: - Contenu principal

    @ViewBuilder
    var contenuPrincipal: some View {
        switch model.etape {
        case .idle:
            zoneDepot
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .extraction, .traduction:
            traitementEnCours
                .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .done:
            resultat
                .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .erreur(let msg):
            erreurView(msg)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Zone de dépôt

    var zoneDepot: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14)
                .fill(Color.primary.opacity(0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .strokeBorder(Color.purple.opacity(0.4),
                                      style: StrokeStyle(lineWidth: 1.5, dash: [7]))
                )

            VStack(spacing: 14) {
                Image(systemName: "film.stack")
                    .font(.system(size: 48))
                    .foregroundStyle(.purple.opacity(0.85))

                VStack(spacing: 6) {
                    Text("Déposer une vidéo")
                        .font(.title2.weight(.semibold))
                    Text("MKV ou MP4 — les sous-titres EN sont extraits,\ntraduits en FR et sauvegardés automatiquement")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                Button("Choisir un fichier…") { choisirFichier() }
                    .buttonStyle(.borderedProminent)
                    .tint(.purple)
                    .padding(.top, 4)
            }
            .padding(24)
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            providers.first?.loadItem(forTypeIdentifier: "public.file-url") { item, _ in
                if let data = item as? Data,
                   let url = URL(dataRepresentation: data, relativeTo: nil) {
                    DispatchQueue.main.async { model.videoURL = url }
                }
            }
            return true
        }
    }

    // MARK: - Traitement en cours

    var traitementEnCours: some View {
        VStack(spacing: 20) {
            if let url = model.videoURL {
                Text(url.lastPathComponent)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
            }

            // Barre de progression
            VStack(spacing: 8) {
                ProgressView(value: model.progress)
                    .progressViewStyle(.linear)
                    .tint(.purple)
                    .frame(maxWidth: 340)

                HStack {
                    Text(model.log)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int(model.progress * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: 340)
            }
        }
        .padding(32)
    }

    // MARK: - Résultat

    var resultat: some View {
        VStack(spacing: 0) {
            // En-tête succès
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.title3)
                VStack(alignment: .leading, spacing: 2) {
                    if let url = model.videoURL {
                        Text(url.lastPathComponent)
                            .font(.callout.weight(.medium))
                            .lineLimit(1)
                    }
                    if let dest = model.destSRT {
                        Text("→ \(dest.lastPathComponent)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button("Nouveau fichier") {
                    pipelineTask?.cancel()
                    pipelineTask = nil
                    model.reset()
                }
                    .buttonStyle(.bordered)
            }
            .padding(14)
            .background(.ultraThinMaterial)

            Divider()

            // Aperçu des sous-titres traduits
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(model.translatedEntries.prefix(100)) { entry in
                        HStack(alignment: .top, spacing: 8) {
                            Text("\(entry.id)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.tertiary)
                                .frame(width: 32, alignment: .trailing)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.timecode)
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                Text(entry.text)
                                    .font(.caption)
                                    .lineLimit(3)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 5)
                        .padding(.horizontal, 10)
                        Divider()
                    }
                }
            }
        }
    }

    // MARK: - Erreur

    func erreurView(_ message: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 40))
                .foregroundStyle(.red)

            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            Button("Réessayer") {
                pipelineTask?.cancel()
                pipelineTask = nil
                model.reset()
            }
                .buttonStyle(.borderedProminent)
        }
        .padding(32)
    }

    // MARK: - Barre de statut

    var barreStatut: some View {
        HStack(spacing: 8) {
            switch model.etape {
            case .extraction, .traduction:
                ProgressView().scaleEffect(0.65)
            case .done:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            case .erreur:
                Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
            case .idle:
                Image(systemName: "arrow.down.circle").foregroundStyle(.secondary)
            }

            Text(model.log.isEmpty ? "Dépose une vidéo MKV/MP4 pour commencer" : model.log)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
    }

    // MARK: - Helpers

    private func choisirFichier() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [
            .mpeg4Movie,
            .quickTimeMovie,
            .init(filenameExtension: "mkv")!,
            .init(filenameExtension: "m4v")!
        ]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            model.videoURL = url
        }
    }
}
