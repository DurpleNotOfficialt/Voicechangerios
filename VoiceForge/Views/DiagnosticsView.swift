import SwiftUI
import UIKit

/// Panel de diagnóstico: muestra el estado real del motor, la sesión y el grafo,
/// y permite probar AudioKit o reconstruir la cadena sin cerrar la app.
struct DiagnosticsView: View {
    @EnvironmentObject private var engine: VoiceEngine
    @Environment(\.dismiss) private var dismiss

    @State private var refreshToken = 0
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        actionsCard

                        Text(engine.diagnosticsReport())
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.72))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(Color.black.opacity(0.35))
                            )
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Diagnóstico")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cerrar") { dismiss() }
                        .tint(.white)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    ShareLink(item: engine.diagnosticsReport()) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .tint(AppTheme.accent)
                }
            }
        }
        .onAppear { refreshToken += 1 }
    }

    private var actionsCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 14) {
                Toggle(isOn: $engine.audioKitEnabled) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Efectos de AudioKit")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                        Text("Desactívalo para comprobar si el problema viene de los nodos externos.")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.45))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(AppTheme.accent)

                HStack(spacing: 10) {
                    Button {
                        AudioKitCatalog.probe()
                        refreshToken += 1
                    } label: {
                        Text("Probar AudioKit")
                            .font(.system(size: 12, weight: .bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.08)))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    .buttonStyle(.plain)

                    Button {
                        engine.restartChain()
                        refreshToken += 1
                    } label: {
                        Text("Reiniciar cadena")
                            .font(.system(size: 12, weight: .bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AppTheme.accent.opacity(0.18)))
                            .foregroundStyle(AppTheme.accent)
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    engine.playTestTone()
                    refreshToken += 1
                } label: {
                    Label("Reproducir tono de prueba", systemImage: "waveform.path")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppTheme.accent)
                }
                .buttonStyle(.plain)

                Button {
                    UIPasteboard.general.string = engine.diagnosticsReport()
                    copied = true
                } label: {
                    Label(copied ? "Copiado" : "Copiar diagnóstico", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))
                }
                .buttonStyle(.plain)

                Text("Si algo no suena: activa el micrófono, añade una capa y comparte este texto.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.35))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
