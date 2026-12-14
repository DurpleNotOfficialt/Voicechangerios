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
                default:
                    audioKitControls(layer: layer)
                }
            }
        }
    }

    // MARK: - Efectos de AudioKit

    @ViewBuilder
    private func audioKitControls(layer: Binding<EffectLayer>) -> some View {
        let tint = layer.wrappedValue.type.tint

        ForEach(AudioKitCatalog.parameters(for: layer.wrappedValue.type)) { spec in
            ParamSlider(
                title: spec.label,
                valueText: spec.format(layer.wrappedValue.nodeParams[spec.id] ?? spec.defaultValue),
                value: Binding(
                    get: { layer.wrappedValue.nodeParams[spec.id] ?? spec.defaultValue },
                    set: { layer.wrappedValue.nodeParams[spec.id] = $0 }
                ),
                range: spec.range,
                tint: tint
            )
        }

        Text("DSP de AudioKit / Soundpipe. Puedes combinar esta capa con las nativas: el orden manda.")
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(0.36))
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - MultiPitch

    @ViewBuilder
    private func pitchControls(layer: Binding<EffectLayer>) -> some View {
        let tint = layer.wrappedValue.type.tint

        HStack(spacing: 10) {
            Text("Voces")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
            Text("\(layer.wrappedValue.voices.count)/\(VoiceEngine.maxVoices)")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.35))
            Spacer()
            Button {
                addVoice(to: layer)
            } label: {
                Label("Añadir voz", systemImage: "plus")
                    .font(.system(size: 11, weight: .bold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(tint.opacity(0.18)))
                    .foregroundStyle(tint)
            }
            .buttonStyle(.plain)
            .disabled(layer.wrappedValue.voices.count >= VoiceEngine.maxVoices)
        }

        ParamSlider(
            title: "Voz original",
            valueText: layer.wrappedValue.dryLevel < 0.01
                ? "0% · solo voces"
                : String(format: "%.0f%%", layer.wrappedValue.dryLevel * 100),
            value: layer.dryLevel,
            range: 0...1,
            tint: tint
        )

        ForEach(layer.voices) { $voice in
            voiceEditor(voice: $voice, tint: tint) {
                removeVoice(voice.id, from: layer)
            }
        }

        Text("Cada voz afina tu voz en paralelo y suena a la vez, con su propio motor de pitch. «Voz original» al 0 % deja solo las voces transformadas: súbela si quieres oír también tu voz sin procesar.")
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(0.36))
            .fixedSize(horizontal: false, vertical: true)
    }

    private func voiceEditor(voice: Binding<PitchVoice>, tint: Color, onRemove: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(semitonesLabel(voice.wrappedValue.semitones))
                    .font(.system(size: 13, weight: .heavy, design: .monospaced))
                    .foregroundStyle(tint)

                engineMenu(voice: voice, tint: tint)

                Spacer()

                Button(action: onRemove) {
                    Image(systemName: "minus.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(.white.opacity(0.3))
                }
                .buttonStyle(.plain)
            }

            ParamSlider(
                title: "Afinación",
                valueText: semitonesLabel(voice.wrappedValue.semitones),
                value: voice.semitones,
                range: -24...24,
                tint: tint
            )

            ParamSlider(
                title: "Nivel",
                valueText: String(format: "%.0f%%", voice.wrappedValue.level * 100),
                value: voice.level,
                range: 0...1,
                tint: tint
            )

            ParamSlider(
                title: "Paneo",
                valueText: panLabel(voice.wrappedValue.pan),
                value: voice.pan,
                range: -1...1,
                tint: tint
            )

            engineConfig(voice: voice, tint: tint)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.white.opacity(0.06), lineWidth: 1)
        )
    }

    /// Selector de motor de pitch para esta voz.
    private func engineMenu(voice: Binding<PitchVoice>, tint: Color) -> some View {
        Menu {
            ForEach(PitchEngine.allCases) { engine in
                Button {
                    voice.wrappedValue.engine = engine
                    voice.wrappedValue.config = PitchEngineCatalog.defaults(for: engine)
                } label: {
                    if voice.wrappedValue.engine == engine {
                        Label(PitchEngineCatalog.spec(for: engine).title, systemImage: "checkmark")
                    } else {
                        Text(PitchEngineCatalog.spec(for: engine).title)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(PitchEngineCatalog.spec(for: voice.wrappedValue.engine).shortTitle)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .bold))
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Capsule().fill(tint.opacity(0.15)))
        }
        .menuStyle(.button)
    }

    /// Configuración propia del motor elegido.
    @ViewBuilder
    private func engineConfig(voice: Binding<PitchVoice>, tint: Color) -> some View {
        let spec = PitchEngineCatalog.spec(for: voice.wrappedValue.engine)

        Divider().overlay(Color.white.opacity(0.06))

        ForEach(spec.parameters) { parameter in
            ParamSlider(
                title: parameter.label,
                valueText: parameter.format(voice.wrappedValue.config[parameter.id] ?? parameter.defaultValue),
                value: Binding(
                    get: { voice.wrappedValue.config[parameter.id] ?? parameter.defaultValue },
                    set: { voice.wrappedValue.config[parameter.id] = $0 }
                ),
                range: parameter.range,
                tint: tint
            )
        }

        Text(spec.detail)
            .font(.system(size: 10.5))
            .foregroundStyle(.white.opacity(0.32))
            .fixedSize(horizontal: false, vertical: true)
    }

    private func addVoice(to layer: Binding<EffectLayer>) {
        guard layer.wrappedValue.voices.count < VoiceEngine.maxVoices else { return }
        let ladder: [Double] = [12, -12, 7, -5, 9, 4, 19, -19]
        let next = ladder[layer.wrappedValue.voices.count % ladder.count]
        withAnimation(.easeOut(duration: 0.18)) {
            layer.wrappedValue.voices.append(PitchVoice(semitones: next, level: 0.55, pan: 0))
        }
    }

    private func removeVoice(_ id: UUID, from layer: Binding<EffectLayer>) {
        guard layer.wrappedValue.voices.count > 1 else { return }
        withAnimation(.easeOut(duration: 0.18)) {
            layer.wrappedValue.voices.removeAll { $0.id == id }
        }
    }

    private func semitonesLabel(_ semitones: Double) -> String {
        let rounded = semitones.rounded()
        let value = abs(rounded) < 0.5 ? 0.0 : rounded
        return String(format: "%+.0f st", value)
    }

    private func panLabel(_ pan: Double) -> String {
        if abs(pan) < 0.05 { return "Centro" }
        return String(format: "%@ %.0f%%", pan < 0 ? "Izq" : "Der", abs(pan) * 100)
    }

    private func voiceName(_ semitones: Double) -> String {
        switch Int(semitones.rounded()) {
        case 0: return "unísono"
        case 12, -12: return "octava"
        case 7, -5: return "quinta"
        case 4, -9: return "tercera"
        case 9, -3: return "sexta"
        default: return "armónico"
        }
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
