import SwiftUI
import AVFoundation

final class PreviewPlayer: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published var playingID: URL?
    @Published var progress: Double = 0

    private var player: AVAudioPlayer?
    private var timer: Timer?

    func toggle(_ item: RecordingItem, monitoring: Bool) {
        if playingID == item.url {
            stop()
            return
        }

        stop()

        let session = AVAudioSession.sharedInstance()
        do {
            if !monitoring {
                try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            }
            try session.setActive(true)

            let audioPlayer = try AVAudioPlayer(contentsOf: item.url)
            audioPlayer.delegate = self
            audioPlayer.prepareToPlay()
            audioPlayer.play()

            player = audioPlayer
            playingID = item.url
            progress = 0

            timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                guard let self, let player = self.player, player.duration > 0 else { return }
                self.progress = min(1, max(0, player.currentTime / player.duration))
            }
        } catch {
            playingID = nil
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        player?.stop()
        player = nil
        playingID = nil
        progress = 0
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        stop()
    }
}

struct RecordingsView: View {
    @EnvironmentObject private var engine: VoiceEngine
    @Environment(\.dismiss) private var dismiss

    @StateObject private var player = PreviewPlayer()

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()

                if engine.recordings.isEmpty {
                    emptyState
                } else {
                    List {
                        ForEach(engine.recordings) { item in
                            row(item)
                                .plainRow(vertical: 5)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .navigationTitle("Grabaciones")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Cerrar") {
                        player.stop()
                        dismiss()
                    }
                    .tint(.white)
                    .fontWeight(.semibold)
                }
            }
        }
        .onAppear { engine.refreshRecordings() }
        .onDisappear { player.stop() }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "waveform.slash")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(.white.opacity(0.3))
            Text("Aún no hay grabaciones")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white.opacity(0.8))
            Text("Pulsa el botón rojo para grabar tu voz con la cadena de efectos. Se guardará aquí y podrás compartirla.")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.45))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 36)
        }
    }

    private func row(_ item: RecordingItem) -> some View {
        HStack(spacing: 12) {
            Button {
                player.toggle(item, monitoring: engine.isMonitoring)
            } label: {
                ZStack {
                    Circle()
                        .fill(AppTheme.accent.opacity(0.16))
                        .frame(width: 40, height: 40)
                    Image(systemName: player.playingID == item.url ? "pause.fill" : "play.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(AppTheme.accent)
                }
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 4) {
                Text(item.name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.middle)

                HStack(spacing: 5) {
                    Text(durationText(item.duration))
                    Text("·")
                    Text(item.createdAt.formatted(date: .abbreviated, time: .shortened))
                }
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.42))

                if player.playingID == item.url {
                    ProgressView(value: player.progress)
                        .progressViewStyle(.linear)
                        .tint(AppTheme.accent)
                        .padding(.top, 2)
                }
            }

            Spacer(minLength: 4)

            ShareLink(item: item.url) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.6))
                    .frame(width: 32, height: 34)
                    .contentShape(Rectangle())
            }

            Button {
                player.stop()
                engine.deleteRecording(item)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AppTheme.record.opacity(0.9))
                    .frame(width: 32, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(AppTheme.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(AppTheme.cardStroke, lineWidth: 1)
        )
    }

    private func durationText(_ duration: TimeInterval) -> String {
        let total = max(0, Int(duration.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
