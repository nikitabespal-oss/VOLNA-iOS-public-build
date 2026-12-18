import SwiftUI
import UIKit

/// A status-only row. The original player layout remains unchanged when idle.
struct PlaybackStatusNotice: View {
    @EnvironmentObject private var playback: PlaybackService
    @Environment(\.dynamicTypeSize) private var dynamicType
    @State private var copied = false

    private var allowsNext: Bool {
        let queue = playback.queue
        return playback.isWave || queue.entries.indices.contains(queue.index + 1)
            || (queue.repeatMode == .all && queue.entries.count > 1)
    }

    var body: some View {
        Group {
            if let loading = playback.loadingPlaybackLabel {
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    ProgressView().controlSize(.small).tint(.white.opacity(0.65))
                        .accessibilityHidden(true)
                    Text(loading)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.white.opacity(0.76))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("player-loading-status")
                }.frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
            } else if let problem = playback.errorMessage, !playback.busy {
                errorPanel(problem)
            }
        }
        .onChange(of: playback.playbackDiagnostic) { _, _ in copied = false }
        .onChange(of: playback.track?.id) { _, _ in copied = false }
    }

    private func errorPanel(_ problem: String) -> some View {
        let diagnostics = playback.playbackDiagnostic
        let retry = playback.offersImmediateRetry
        return VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: "exclamationmark.circle")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.75))
                    .padding(.top, 2)
                    .accessibilityHidden(true)
                Text(problem)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.92))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("player-error-notice")
            }.padding(.top, 1)
            if retry || allowsNext || diagnostics != nil {
                if dynamicType.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 0) { actions(retry: retry, diagnostics: diagnostics) }
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 17) { actions(retry: retry, diagnostics: diagnostics) }.fixedSize(horizontal: true, vertical: false)
                        VStack(alignment: .leading, spacing: 0) { actions(retry: retry, diagnostics: diagnostics) }
                    }
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12).padding(.top, 11)
            .padding(.bottom, retry || allowsNext || diagnostics != nil ? 3 : 11)
            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(.white.opacity(0.11), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .padding(.top, 5)
    }

    @ViewBuilder private func actions(retry: Bool, diagnostics: String?) -> some View {
        if retry {
            Button { playback.retryCurrent() } label: {
                Label("Повторить", systemImage: "arrow.clockwise")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
        if allowsNext {
            Button { playback.next() } label: {
                Label("Следующий", systemImage: "forward.end.fill")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.white.opacity(0.76))
                    .frame(minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Следующий трек")
        }
        if let diagnostics {
            Button {
                UIPasteboard.general.setItems([["public.utf8-plain-text": diagnostics]], options: [.localOnly: true])
                copied = true
                UIAccessibility.post(notification: .announcement, argument: "Диагностика скопирована")
            } label: {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.footnote.weight(.medium)).foregroundStyle(.white.opacity(0.76))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityLabel(copied ? "Диагностика скопирована" : "Копировать диагностику")
                .accessibilityIdentifier("copy-playback-diagnostics")
        }
    }
}
