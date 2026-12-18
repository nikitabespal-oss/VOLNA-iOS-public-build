import SwiftUI
import UIKit

struct PlaybackStatusNotice: View {
    @EnvironmentObject private var playback: PlaybackService
    @State private var copied = false

    var body: some View {
        Group {
            if let loading = playback.loadingPlaybackLabel {
                Text(loading).font(.caption).foregroundStyle(.secondary)
                    .accessibilityIdentifier("player-loading-status")
            } else if let problem = playback.errorMessage {
                VStack(alignment: .leading, spacing: 9) {
                    Label(problem, systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(.secondary)
                        .accessibilityIdentifier("player-error-notice")
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 14) { actions }
                        VStack(alignment: .leading, spacing: 9) { actions }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .onChange(of: playback.playbackDiagnostic) { _, _ in copied = false }
    }

    @ViewBuilder private var actions: some View {
        if playback.offersImmediateRetry { Button("Повторить") { playback.retryCurrent() } }
        Button("Следующий трек") { playback.next() }
        if let info = playback.playbackDiagnostic {
            Button(copied ? "Диагностика скопирована" : "Копировать диагностику") {
                UIPasteboard.general.setItems([["public.utf8-plain-text": info]], options: [.localOnly: true])
                copied = true
            }.accessibilityIdentifier("copy-playback-diagnostics")
        }
    }
}
