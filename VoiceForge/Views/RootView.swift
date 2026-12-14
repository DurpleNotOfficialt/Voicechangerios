import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @EnvironmentObject private var engine: VoiceEngine
    @Environment(\.scenePhase) private var scenePhase

    @State private var editMode: EditMode = .inactive
    @State private var showAddEffect = false
    @State private var showRecordings = false
    @State private var showImporter = false
    @State private var editingLayer: EffectLayer?
    @State private var showDiagnostics = false

    var body: some View {
        ZStack {
            AppBackground()

            List {
                headerRow
                controlRow
                chainHeaderRow

                if engine.layers.isEmpty {
                    emptyChainRow
                }

                ForEach($engine.layers) { $layer in
                    LayerRow(
                        layer: $layer,
                        isEditing: editMode == .active,
                        isLocked: engine.isRecording,
                        onOpen: { editingLayer = layer },
                        onDuplicate: { engine.duplicateLayer(layer.id) },
                        onDelete: { engine.deleteLayer(layer.id) }
                    )
                    .plainRow(vertical: 5)
                    .disabled(engine.isRecording)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            engine.deleteLayer(layer.id)
                        } label: {
                            Label("Eliminar", systemImage: "trash")
                        }
                        Button {
                            engine.duplicateLayer(layer.id)
                        } label: {
                            Label("Duplicar", systemImage: "square.on.square")
                        }
                        .tint(AppTheme.accent)
                    }
                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                        Button {
                            layer.isEnabled.toggle()
                        } label: {
                            Label(layer.isEnabled ? "Desactivar" : "Activar", systemImage: layer.isEnabled ? "eye.slash" : "eye")
                        }
                        .tint(AppTheme.accentSecondary)
                    }
                }
                .onMove { source, destination in
                    engine.moveLayers(from: source, to: destination)
                }
                .onDelete { offsets in
                    engine.deleteLayers(at: offsets)
                }

                addRow
                footerRow
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.editMode, $editMode)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                bottomBar
            }
        }
        .sheet(isPresented: $showAddEffect) {
            AddEffectView { type in
                engine.addLayer(type)
            }
        }
        .sheet(item: $editingLayer) { layer in
            LayerEditorView(layerID: layer.id)
        }
        .sheet(isPresented: $showRecordings) {
            RecordingsView()
        }
        .sheet(isPresented: $showDiagnostics) {
            DiagnosticsView()
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.audio, .movie],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    engine.importAudio(from: url)
                }
            case .failure(let error):
                engine.report("Importación fallida", error.localizedDescription)
            }
        }
        .alert(engine.alertTitle, isPresented: $engine.showAlert) {
            Button("Entendido", role: .cancel) { }
        } message: {
            Text(engine.alertMessage)
        }
        .onChange(of: scenePhase) { phase in
            // Si la app pasa a segundo plano y solo estamos monitoreando,
            // paramos el audio para no acoplar el altavoz en el bolsillo.
            if phase == .background, engine.isMonitoring, !engine.isRecording {
                engine.stopAudio()
            }
        }
    }

    // MARK: - Cabecera

    private var headerRow: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text("VOICEFORGE")
                    .font(.system(size: 27, weight: .heavy, design: .rounded))
                    .tracking(1.6)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.white, AppTheme.accent.opacity(0.9)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                Text("Constructor de voz por capas")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.45))
            }

            Spacer()

            Button {
                showDiagnostics = true
            } label: {
                Image(systemName: "waveform.badge.magnifyingglass")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.7))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Color.white.opacity(0.07)))
            }
            .buttonStyle(.plain)
            .padding(.trailing, 6)

            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    editMode = editMode == .active ? .inactive : .active
                }
            } label: {
                Text(editMode == .active ? "Listo" : "Ordenar")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(editMode == .active ? AppTheme.accent : Color.white.opacity(0.7))
                    .padding(.horizontal, 13)
                    .padding(.vertical, 7)
                    .background(
                        Capsule().fill(editMode == .active ? AppTheme.accent.opacity(0.2) : Color.white.opacity(0.07))
                    )
                    .overlay(
                        Capsule().strokeBorder(editMode == .active ? AppTheme.accent.opacity(0.4) : Color.clear, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 12)
        .padding(.bottom, 4)
        .plainRow(horizontal: 20, vertical: 0)
    }

    // MARK: - Panel de control

    private var controlRow: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 9) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 8, height: 8)
                        .shadow(color: statusColor.opacity(0.8), radius: 6)
                    Text(statusText)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                    Spacer()
                    if engine.isRecording {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            Text(timeString(context.date))
                                .font(.system(size: 13, weight: .bold, design: .monospaced))
                                .foregroundStyle(AppTheme.record)
                        }
                    } else if let name = engine.importedFileName {
                        Text(name)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.45))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }

                LevelMeter(level: engine.level)

                HStack(spacing: 8) {
                    infoChip(icon: "square.stack.3d.up.fill", text: "\(engine.activeLayerCount) activas")
                    infoChip(icon: "waveform", text: "\(Int(engine.level * 100))%")

                    Spacer()

                    if engine.importedFileName != nil {
                        Button {
                            engine.toggleImportedPlayback()
                        } label: {
                            Image(systemName: engine.isPlayingImported ? "pause.fill" : "play.fill")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(AppTheme.accent)
                                .frame(width: 30, height: 30)
                                .background(Circle().fill(AppTheme.accent.opacity(0.15)))
                        }
                        .buttonStyle(.plain)

                        Button {
                            engine.clearImported()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.white.opacity(0.6))
                                .frame(width: 30, height: 30)
                                .background(Circle().fill(Color.white.opacity(0.07)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .plainRow(vertical: 8)
    }

    // MARK: - Cabecera de la cadena

    private var chainHeaderRow: some View {
        HStack(spacing: 8) {
            Text("CAPAS")
                .font(.system(size: 11, weight: .heavy))
                .tracking(1.8)
                .foregroundStyle(.white.opacity(0.45))
            Text("\(engine.layers.count)/\(VoiceEngine.maxLayers)")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.3))

            Spacer()

            if engine.isRecording {
                Text("Capas bloqueadas mientras grabas")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(AppTheme.record.opacity(0.85))
            } else if editMode == .active {
                Text("Arrastra para reordenar")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.35))
            }
        }
        .padding(.top, 10)
        .plainRow(vertical: 4)
    }

    // MARK: - Cadena vacía

    private var emptyChainRow: some View {
        VStack(spacing: 10) {
            Image(systemName: "square.stack.3d.up")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(.white.opacity(0.3))
            Text("Tu cadena está vacía")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white.opacity(0.8))
            Text("Añade capas y ordénalas a tu gusto. Cada capa procesa la salida de la anterior, así que el orden cambia el resultado.")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.45))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .padding(.vertical, 26)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), style: StrokeStyle(lineWidth: 1, dash: [6, 6]))
        )
        .plainRow(vertical: 6)
    }

    // MARK: - Añadir capa

    private var addRow: some View {
        Button {
            showAddEffect = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "plus")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(AppTheme.accent)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(AppTheme.accent.opacity(0.18)))
                Text("Añadir capa de efecto")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white.opacity(0.25))
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color.white.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(engine.isRecording)
        .opacity(engine.isRecording ? 0.5 : 1)
        .plainRow(vertical: 6)
    }

    // MARK: - Pie

    private var footerRow: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "headphones")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppTheme.accentSecondary)
                Text("Usa auriculares al monitorear en vivo para evitar acoples con el altavoz.")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.5))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("Todo el procesado ocurre en tu iPhone con AVFoundation (AVAudioEngine + Audio Units). Nada se sube a internet.")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.32))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 12)
        .padding(.bottom, 26)
        .plainRow()
    }

    // MARK: - Barra inferior

    private var bottomBar: some View {
        HStack(spacing: 8) {
            ActionButton(
                icon: engine.isMonitoring ? "mic.slash.fill" : "mic.fill",
                title: engine.isMonitoring ? "Parar mic" : "Micrófono",
                tint: engine.isMonitoring ? Color.orange : AppTheme.accent,
                isActive: engine.isMonitoring,
                action: { engine.toggleMonitoring() }
            )

            RecordButton(isRecording: engine.isRecording, action: { engine.toggleRecording() })

            ActionButton(
                icon: "list.bullet.rectangle",
                title: "Grabaciones",
                tint: AppTheme.accentSecondary,
                action: { showRecordings = true }
            )
            .disabled(engine.isRecording)
            .opacity(engine.isRecording ? 0.4 : 1)

            ActionButton(
                icon: "square.and.arrow.down",
                title: "Importar",
                tint: Color.white.opacity(0.9),
                action: { showImporter = true }
            )
            .disabled(engine.isRecording)
            .opacity(engine.isRecording ? 0.4 : 1)
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(height: 1)
        }
    }

    // MARK: - Helpers

    private var statusColor: Color {
        if engine.isRecording { return AppTheme.record }
        if engine.isMonitoring { return AppTheme.accentSecondary }
        if engine.isPlayingImported { return AppTheme.accent }
        return Color.white.opacity(0.35)
    }

    private var statusText: String {
        if engine.isRecording { return "Grabando con efectos" }
        if engine.isMonitoring { return "Micrófono en vivo" }
        if engine.isPlayingImported { return "Reproduciendo audio importado" }
        return "En pausa"
    }

    private func timeString(_ now: Date) -> String {
        guard let start = engine.recordingStartedAt else { return "00:00" }
        let elapsed = max(0, Int(now.timeIntervalSince(start)))
        return String(format: "%02d:%02d", elapsed / 60, elapsed % 60)
    }

    private func infoChip(icon: String, text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .bold))
            Text(text)
                .font(.system(size: 11, weight: .semibold))
        }
        .foregroundStyle(.white.opacity(0.55))
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Capsule().fill(Color.white.opacity(0.06)))
    }
}

// MARK: - Fila de capa

struct LayerRow: View {
    @Binding var layer: EffectLayer
    let isEditing: Bool
    let isLocked: Bool
    let onOpen: () -> Void
    let onDuplicate: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 13) {
            EffectBadge(type: layer.type)

            VStack(alignment: .leading, spacing: 3) {
                Text(layer.name)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Text(layer.summary)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            Toggle("", isOn: $layer.isEnabled)
                .labelsHidden()
                .tint(layer.type.tint)
                .disabled(isLocked)

            Menu {
                Button {
                    onDuplicate()
                } label: {
                    Label("Duplicar", systemImage: "square.on.square")
                }

                Button {
                    layer.isEnabled.toggle()
                } label: {
                    Label(layer.isEnabled ? "Desactivar" : "Activar", systemImage: layer.isEnabled ? "eye.slash" : "eye")
                }

                Divider()

                Button(role: .destructive) {
                    onDelete()
                } label: {
                    Label("Eliminar", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white.opacity(0.45))
                    .frame(width: 26, height: 30)
                    .contentShape(Rectangle())
            }
            .disabled(isLocked)
        }
        .padding(13)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(AppTheme.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(
                    layer.isEnabled ? layer.type.tint.opacity(0.22) : AppTheme.cardStroke,
                    lineWidth: 1
                )
        )
        .opacity(layer.isEnabled ? 1 : 0.55)
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .onTapGesture {
            if !isEditing && !isLocked {
                onOpen()
            }
        }
    }
}
