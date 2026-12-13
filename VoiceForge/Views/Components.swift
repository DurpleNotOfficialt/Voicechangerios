import SwiftUI

// MARK: - Filas de lista

extension View {
    func plainRow(horizontal: CGFloat = 16, vertical: CGFloat = 6) -> some View {
        self
            .listRowInsets(EdgeInsets(top: vertical, leading: horizontal, bottom: vertical, trailing: horizontal))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

// MARK: - Badge de efecto

struct EffectBadge: View {
    let type: EffectType
    var size: CGFloat = 44

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
                .fill(type.tint.opacity(0.16))
            RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
                .strokeBorder(type.tint.opacity(0.35), lineWidth: 1)
            Image(systemName: type.icon)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(type.tint)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Medidor de nivel

struct LevelMeter: View {
    let level: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.07))
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [AppTheme.accentSecondary, AppTheme.accent],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(6, proxy.size.width * min(1, max(0, level))))
                    .shadow(color: AppTheme.accent.opacity(0.55), radius: 6)
            }
        }
        .frame(height: 8)
        .animation(.easeOut(duration: 0.08), value: level)
    }
}

// MARK: - Slider de parámetro

struct ParamSlider: View {
    let title: String
    let valueText: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var tint: Color = AppTheme.accent

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.65))
                Spacer()
                Text(valueText)
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(tint)
            }
            Slider(value: $value, in: range)
                .tint(tint)
        }
    }
}

// MARK: - Selector de presets

struct PresetPicker: View {
    let title: String
    let options: [String]
    @Binding var selection: Int
    var tint: Color = AppTheme.accent

    var body: some View {
        Menu {
            ForEach(options.indices, id: \.self) { index in
                Button {
                    selection = index
                } label: {
                    if selection == index {
                        Label(options[index], systemImage: "checkmark")
                    } else {
                        Text(options[index])
                    }
                }
            }
        } label: {
            HStack(spacing: 10) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7))
                Spacer(minLength: 6)
                Text(options[safe: selection] ?? "—")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.4))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(0.05))
            )
        }
    }
}

// MARK: - Botón de acción inferior

struct ActionButton: View {
    let icon: String
    let title: String
    var tint: Color = AppTheme.accent
    var isActive: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .foregroundStyle(isActive ? tint : Color.white.opacity(0.65))
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isActive ? tint.opacity(0.16) : Color.white.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(isActive ? tint.opacity(0.35) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Botón de grabación

struct RecordButton: View {
    let isRecording: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                ZStack {
                    Circle()
                        .fill(AppTheme.record.opacity(0.16))
                        .frame(width: 34, height: 34)
                    if isRecording {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(AppTheme.record)
                            .frame(width: 14, height: 14)
                    } else {
                        Circle()
                            .fill(AppTheme.record)
                            .frame(width: 24, height: 24)
                    }
                }
                Text(isRecording ? "Detener" : "Grabar")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(isRecording ? AppTheme.record : Color.white.opacity(0.65))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isRecording ? AppTheme.record.opacity(0.14) : Color.white.opacity(0.04))
            )
        }
        .buttonStyle(.plain)
    }
}
