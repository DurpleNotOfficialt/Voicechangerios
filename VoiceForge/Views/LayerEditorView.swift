import SwiftUI

struct LayerEditorView: View {
    @EnvironmentObject private var engine: VoiceEngine
    @Environment(\.dismiss) private var dismiss

    let layerID: UUID

    private var navigationTitle: String {
        engine.layers.first(where: { $0.id == layerID })?.name ?? "Capa"
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()

                if let index = engine.layers.firstIndex(where: { $0.id == layerID }) {
                    editor(layer: $engine.layers[index])
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "questionmark.circle")
                            .font(.system(size: 26))
                            .foregroundStyle(.white.opacity(0.3))
                        Text("Esta capa ya no existe")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
            }
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .bold))
                    }
                    .tint(.white)
                }

                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            engine.duplicateLayer(layerID)
                        } label: {
                            Label("Duplicar capa", systemImage: "square.on.square")
                        }
                        .disabled(engine.isRecording)

                        Button {
                            engine.resetLayerParameters(layerID)
                        } label: {
                            Label("Restablecer parámetros", systemImage: "arrow.counterclockwise")
                        }

                        Divider()

                        Button(role: .destructive) {
                            engine.deleteLayer(layerID)
                            dismiss()
                        } label: {
                            Label("Eliminar capa", systemImage: "trash")
                        }
                        .disabled(engine.isRecording)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .tint(.white)
                }
            }
        }
    }

    // MARK: - Contenido

    private func editor(layer: Binding<EffectLayer>) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                headerCard(layer: layer)
                controlsCard(layer: layer)

                Text("El orden importa: cada capa procesa la salida de la anterior. Vuelve a la lista y arrastra las capas para cambiar el resultado.")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.38))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 6)
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func headerCard(layer: Binding<EffectLayer>) -> some View {
        GlassCard {
            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    EffectBadge(type: layer.wrappedValue.type, size: 48)

                    VStack(alignment: .leading, spacing: 4) {
                        TextField("Nombre de la capa", text: layer.name)
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .tint(layer.wrappedValue.type.tint)
                            .textInputAutocapitalization(.words)
                            .submitLabel(.done)

                        Text(layer.wrappedValue.type.summary)
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.42))
                            .lineLimit(2)

                        Text(layer.wrappedValue.type.nativeUnitName)
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(layer.wrappedValue.type.tint.opacity(0.75))
                    }

                    Spacer(minLength: 0)
                }

                Divider().overlay(Color.white.opacity(0.08))

                Toggle(isOn: layer.isEnabled) {
                    Text("Capa activa")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.8))
                }
                .tint(layer.wrappedValue.type.tint)
                .disabled(engine.isRecording)
            }
        }
    }

    private func controlsCard(layer: Binding<EffectLayer>) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 18) {
                switch layer.wrappedValue.type {
                case .pitch:
                    pitchControls(layer: layer)
                case .speed:
                    speedControls(layer: layer)
                case .reverb:
                    reverbControls(layer: layer)
                case .delay:
                    delayControls(layer: layer)
                case .distortion:
                    distortionControls(layer: layer)
                case .equalizer:
                    equalizerControls(layer: layer)
                case .reverbVintage:
                    reverbVintageControls(layer: layer)
                case .filter:
                    filterControls(layer: layer)
                case .compressor:
                    compressorControls(layer: layer)
                case .limiter:
                    limiterControls(layer: layer)
                }
            }
        }
    }

    // MARK: - Pitch

    @ViewBuilder
    private func pitchControls(layer: Binding<EffectLayer>) -> some View {
        let tint = layer.wrappedValue.type.tint

        ParamSlider(
            title: "Tono (cents)",
            valueText: String(format: "%+.0f cents", layer.wrappedValue.pitchCents),
            value: layer.pitchCents,
            range: -1200...1200,
            tint: tint
        )

        HStack(spacing: 6) {
            ForEach([-1200.0, -600.0, 0.0, 600.0, 1200.0], id: \.self) { cents in
                Button {
                    withAnimation(.easeOut(duration: 0.15)) {
                        layer.wrappedValue.pitchCents = cents
                    }
                } label: {
                    Text(centsLabel(cents))
                        .font(.system(size: 11, weight: .bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(abs(layer.wrappedValue.pitchCents - cents) < 1 ? tint.opacity(0.22) : Color.white.opacity(0.05))
                        )
                        .foregroundStyle(abs(layer.wrappedValue.pitchCents - cents) < 1 ? tint : Color.white.opacity(0.55))
                }
                .buttonStyle(.plain)
            }
        }

        ParamSlider(
            title: "Overlap (suavidad)",
            valueText: String(format: "%.0f", layer.wrappedValue.overlap),
            value: layer.overlap,
            range: 3...32,
            tint: tint
        )

        Text("+1200 cents = una octava arriba (chipmunk). −1200 = una octava abajo (voz cavernosa). Un overlap alto suaviza más el resultado a costa de CPU.")
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(0.36))
            .fixedSize(horizontal: false, vertical: true)
    }

    private func centsLabel(_ cents: Double) -> String {
        if cents == 0 { return "0" }
        let octaves = cents / 1200
        if abs(octaves) == 1 { return octaves > 0 ? "+1 oct" : "−1 oct" }
        return octaves > 0 ? "+½ oct" : "−½ oct"
    }

    // MARK: - Velocidad

    @ViewBuilder
    private func speedControls(layer: Binding<EffectLayer>) -> some View {
        let tint = layer.wrappedValue.type.tint

        ParamSlider(
            title: "Velocidad",
            valueText: String(format: "x%.2f", layer.wrappedValue.rate),
            value: layer.rate,
            range: 0.25...3.0,
            tint: tint
        )

        HStack(spacing: 6) {
            ForEach([0.5, 0.75, 1.0, 1.5, 2.0], id: \.self) { rate in
                Button {
                    withAnimation(.easeOut(duration: 0.15)) {
                        layer.wrappedValue.rate = rate
                    }
                } label: {
                    Text(rateLabel(rate))
                        .font(.system(size: 11, weight: .bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(abs(layer.wrappedValue.rate - rate) < 0.01 ? tint.opacity(0.22) : Color.white.opacity(0.05))
                        )
                        .foregroundStyle(abs(layer.wrappedValue.rate - rate) < 0.01 ? tint : Color.white.opacity(0.55))
                }
                .buttonStyle(.plain)
            }
        }

        Text("AVAudioUnitVarispeed altera velocidad y tono a la vez, como una cinta o un vinilo. Para cambiar solo el tono usa una capa de Pitch.")
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(0.36))
            .fixedSize(horizontal: false, vertical: true)
    }

    private func rateLabel(_ rate: Double) -> String {
        switch rate {
        case 0.5: return "x0.5"
        case 0.75: return "x0.75"
        case 1.0: return "x1"
        case 1.5: return "x1.5"
        case 2.0: return "x2"
        default: return String(format: "x%.2f", rate)
        }
    }

    // MARK: - Reverb

    @ViewBuilder
    private func reverbControls(layer: Binding<EffectLayer>) -> some View {
        let tint = layer.wrappedValue.type.tint

        PresetPicker(
            title: "Espacio",
            options: PresetNames.reverb,
            selection: layer.reverbPreset,
            tint: tint
        )

        ParamSlider(
            title: "Mezcla húmeda",
            valueText: String(format: "%.0f%%", layer.wrappedValue.wetDry),
            value: layer.wetDry,
            range: 0...100,
            tint: tint
        )

        Text("Combina una sala pequeña con un delay corto para voces íntimas, o una catedral con pitch abajo para algo monstruoso.")
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(0.36))
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Delay

    @ViewBuilder
    private func delayControls(layer: Binding<EffectLayer>) -> some View {
        let tint = layer.wrappedValue.type.tint

        ParamSlider(
            title: "Tiempo de retardo",
            valueText: String(format: "%.2f s", layer.wrappedValue.delayTime),
            value: layer.delayTime,
            range: 0.02...1.5,
            tint: tint
        )

        ParamSlider(
            title: "Feedback (repeticiones)",
            valueText: String(format: "%.0f%%", layer.wrappedValue.feedback),
            value: layer.feedback,
            range: 0...90,
            tint: tint
        )

        ParamSlider(
            title: "Filtro paso bajo",
            valueText: String(format: "%.0f Hz", layer.wrappedValue.cutoff),
            value: layer.cutoff,
            range: 400...20000,
            tint: tint
        )

        ParamSlider(
            title: "Mezcla húmeda",
            valueText: String(format: "%.0f%%", layer.wrappedValue.wetDry),
            value: layer.wetDry,
            range: 0...100,
            tint: tint
        )

        Text("Feedback alto = ecos que se repiten mucho tiempo. Baja el filtro para ecos más oscuros, como en un pasillo.")
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(0.36))
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Distorsión

    @ViewBuilder
    private func distortionControls(layer: Binding<EffectLayer>) -> some View {
        let tint = layer.wrappedValue.type.tint

        PresetPicker(
            title: "Carácter",
            options: PresetNames.distortion,
            selection: layer.distortionPreset,
            tint: tint
        )

        ParamSlider(
            title: "Mezcla húmeda",
            valueText: String(format: "%.0f%%", layer.wrappedValue.wetDry),
            value: layer.wetDry,
            range: 0...100,
            tint: tint
        )

        ParamSlider(
            title: "Pre-ganancia",
            valueText: String(format: "%+.0f dB", layer.wrappedValue.preGain),
            value: layer.preGain,
            range: -30...20,
            tint: tint
        )

        Text("Los presets \"Speech…\" están pensados para voz: prueba Radio Tower, Alien Chatter o Cosmic Interference. Sube la mezcla poco a poco.")
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(0.36))
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Ecualizador

    @ViewBuilder
    private func equalizerControls(layer: Binding<EffectLayer>) -> some View {
        let tint = layer.wrappedValue.type.tint

        ParamSlider(
            title: "Graves (180 Hz)",
            valueText: String(format: "%+.0f dB", layer.wrappedValue.lowGain),
            value: layer.lowGain,
            range: -24...24,
            tint: tint
        )

        ParamSlider(
            title: "Medios (1.1 kHz)",
            valueText: String(format: "%+.0f dB", layer.wrappedValue.midGain),
            value: layer.midGain,
            range: -24...24,
            tint: tint
        )

        ParamSlider(
            title: "Agudos (4.2 kHz)",
            valueText: String(format: "%+.0f dB", layer.wrappedValue.highGain),
            value: layer.highGain,
            range: -24...24,
            tint: tint
        )

        HStack(spacing: 8) {
            Button {
                withAnimation(.easeOut(duration: 0.15)) {
                    layer.wrappedValue.lowGain = 8
                    layer.wrappedValue.midGain = -6
                    layer.wrappedValue.highGain = 4
                }
            } label: {
                eqChip("Cálido", tint: tint)
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(.easeOut(duration: 0.15)) {
                    layer.wrappedValue.lowGain = -10
                    layer.wrappedValue.midGain = 6
                    layer.wrappedValue.highGain = 8
                }
            } label: {
                eqChip("Radio", tint: tint)
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(.easeOut(duration: 0.15)) {
                    layer.wrappedValue.lowGain = 0
                    layer.wrappedValue.midGain = 0
                    layer.wrappedValue.highGain = 0
                }
            } label: {
                eqChip("Plano", tint: tint)
            }
            .buttonStyle(.plain)
        }

        Text("Un corte de medios y más graves da una voz profunda de locutor. Más agudos y menos graves suena a radio antigua o intercomunicador.")
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(0.36))
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Reverb vintage

    @ViewBuilder
    private func reverbVintageControls(layer: Binding<EffectLayer>) -> some View {
        let tint = layer.wrappedValue.type.tint

        ParamSlider(
            title: "Mezcla húmeda",
            valueText: String(format: "%.0f%%", layer.wrappedValue.wetDry),
            value: layer.wetDry,
            range: 0...100,
            tint: tint
        )

        ParamSlider(
            title: "Cola en graves",
            valueText: String(format: "%.1f s", layer.wrappedValue.reverbDecay),
            value: layer.reverbDecay,
            range: 0.1...10,
            tint: tint
        )

        ParamSlider(
            title: "Cola en agudos",
            valueText: String(format: "%.1f s", layer.wrappedValue.reverbDamping),
            value: layer.reverbDamping,
            range: 0.1...10,
            tint: tint
        )

        ParamSlider(
            title: "Aleatoriedad",
            valueText: String(format: "%.0f", layer.wrappedValue.reverbRandomize),
            value: layer.reverbRandomize,
            range: 0...100,
            tint: tint
        )

        ParamSlider(
            title: "Ganancia",
            valueText: String(format: "%+.0f dB", layer.wrappedValue.makeupGain),
            value: layer.makeupGain,
            range: -12...12,
            tint: tint
        )

        Text("Reverb algorítmica clásica de Apple (Reverb2): cola más larga y brillante que los presets de AVAudioUnitReverb. Bajar la cola en agudos la oscurece.")
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(0.36))
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Filtro

    @ViewBuilder
    private func filterControls(layer: Binding<EffectLayer>) -> some View {
        let tint = layer.wrappedValue.type.tint

        PresetPicker(
            title: "Tipo de filtro",
            options: PresetNames.filters,
            selection: layer.filterMode,
            tint: tint
        )

        ParamSlider(
            title: "Frecuencia de corte",
            valueText: String(format: "%.0f Hz", layer.wrappedValue.cutoff),
            value: layer.cutoff,
            range: 80...12000,
            tint: tint
        )

        ParamSlider(
            title: "Resonancia",
            valueText: String(format: "%.2f", layer.wrappedValue.resonance),
            value: layer.resonance,
            range: 0.1...3,
            tint: tint
        )

        Text("Paso banda estrecho = teléfono o radio. Paso bajo profundo = voz detrás de una pared. Resonante añade un pico metálico en la frecuencia de corte.")
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(0.36))
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Compresor

    @ViewBuilder
    private func compressorControls(layer: Binding<EffectLayer>) -> some View {
        let tint = layer.wrappedValue.type.tint

        ParamSlider(
            title: "Umbral",
            valueText: String(format: "%.0f dB", layer.wrappedValue.threshold),
            value: layer.threshold,
            range: -40...0,
            tint: tint
        )

        ParamSlider(
            title: "Knee (headroom)",
            valueText: String(format: "%.1f dB", layer.wrappedValue.headroom),
            value: layer.headroom,
            range: 0.1...20,
            tint: tint
        )

        ParamSlider(
            title: "Ataque",
            valueText: String(format: "%.0f ms", layer.wrappedValue.attackTime * 1000),
            value: layer.attackTime,
            range: 0.001...0.1,
            tint: tint
        )

        ParamSlider(
            title: "Liberación",
            valueText: String(format: "%.0f ms", layer.wrappedValue.releaseTime * 1000),
            value: layer.releaseTime,
            range: 0.01...1.0,
            tint: tint
        )

        ParamSlider(
            title: "Ganancia de salida",
            valueText: String(format: "%+.0f dB", layer.wrappedValue.makeupGain),
            value: layer.makeupGain,
            range: -12...12,
            tint: tint
        )

        Text("Compresión suave para que gritos y susurros queden al mismo nivel. Umbral bajo = comprime antes; ataques rápidos controlan mejor las consonantes.")
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(0.36))
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Limitador

    @ViewBuilder
    private func limiterControls(layer: Binding<EffectLayer>) -> some View {
        let tint = layer.wrappedValue.type.tint

        ParamSlider(
            title: "Pre-ganancia",
            valueText: String(format: "%+.0f dB", layer.wrappedValue.limiterPreGain),
            value: layer.limiterPreGain,
            range: -12...20,
            tint: tint
        )

        ParamSlider(
            title: "Ataque",
            valueText: String(format: "%.0f ms", layer.wrappedValue.limiterAttack * 1000),
            value: layer.limiterAttack,
            range: 0.001...0.03,
            tint: tint
        )

        ParamSlider(
            title: "Decaimiento",
            valueText: String(format: "%.0f ms", layer.wrappedValue.limiterDecay * 1000),
            value: layer.limiterDecay,
            range: 0.001...0.06,
            tint: tint
        )

        Text("Coloca el limitador al final de la cadena para que nada sature al grabar. Sube la pre-ganancia para empujar la señal de forma controlada.")
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(0.36))
            .fixedSize(horizontal: false, vertical: true)
    }

    private func eqChip(_ title: String, tint: Color) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .bold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.white.opacity(0.05))
            )
            .foregroundStyle(tint.opacity(0.9))
    }
}
