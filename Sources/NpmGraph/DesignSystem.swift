import SwiftUI
import NpmGraphCore

enum AppTheme {
    static let accent = Color(red: 0.18, green: 0.52, blue: 0.92)
    static let accentSoft = Color(red: 0.18, green: 0.52, blue: 0.92).opacity(0.12)
    static let canvas = Color(nsColor: .windowBackgroundColor)
    static let panel = Color(nsColor: .textBackgroundColor)
    static let rail = Color(red: 0.965, green: 0.975, blue: 0.992)
    static let line = Color(nsColor: .separatorColor).opacity(0.42)
    static let muted = Color.secondary
    static let warning = Color(red: 0.66, green: 0.38, blue: 0.12)
    static let danger = Color(red: 0.68, green: 0.16, blue: 0.13)
}

struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.spring(response: 0.18, dampingFraction: 0.82), value: configuration.isPressed)
    }
}

struct PrimaryActionButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.callout.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .foregroundStyle(.white)
                .background(AppTheme.accent, in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(PressableButtonStyle())
    }
}

struct SecondaryActionButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.callout.weight(.medium))
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(AppTheme.panel, in: RoundedRectangle(cornerRadius: 8))
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(AppTheme.line, lineWidth: 1)
                }
        }
        .buttonStyle(PressableButtonStyle())
    }
}

struct MetricBlock: View {
    let title: String
    let value: String
    let note: String?
    let valueSize: CGFloat
    let spacing: CGFloat
    let minWidth: CGFloat

    init(
        title: String,
        value: String,
        note: String? = nil,
        valueSize: CGFloat = 24,
        spacing: CGFloat = 5,
        minWidth: CGFloat = 96
    ) {
        self.title = title
        self.value = value
        self.note = note
        self.valueSize = valueSize
        self.spacing = spacing
        self.minWidth = minWidth
    }

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: valueSize, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
            if let note {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(minWidth: minWidth, alignment: .leading)
    }
}

struct SourceFilterChip: View {
    let title: String
    let count: Int
    let isSelected: Bool
    let color: Color
    let showsCount: Bool
    let action: () -> Void

    init(
        title: String,
        count: Int,
        isSelected: Bool,
        color: Color,
        showsCount: Bool = true,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.count = count
        self.isSelected = isSelected
        self.color = color
        self.showsCount = showsCount
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Circle()
                    .fill(isSelected ? .white : color)
                    .frame(width: 7, height: 7)
                Text(title)
                    .lineLimit(1)
                if showsCount {
                    Text("\(count)")
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? .white.opacity(0.78) : .secondary)
                }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(isSelected ? .white : .primary)
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(isSelected ? color : color.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(PressableButtonStyle())
    }
}

struct EmptySurfaceView: View {
    let systemImage: String
    let title: String
    let message: String
    let primaryTitle: String
    let primaryIcon: String
    let primaryAction: () -> Void
    let secondaryTitle: String?
    let secondaryIcon: String?
    let secondaryAction: (() -> Void)?

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 20) {
                Image(systemName: systemImage)
                    .font(.system(size: 52, weight: .regular))
                    .foregroundStyle(AppTheme.accent)
                    .symbolRenderingMode(.hierarchical)

                VStack(alignment: .leading, spacing: 8) {
                    Text(title)
                        .font(.system(size: 30, weight: .semibold))
                    Text(message)
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .frame(maxWidth: 560, alignment: .leading)
                }

                HStack(spacing: 10) {
                    PrimaryActionButton(title: primaryTitle, systemImage: primaryIcon, action: primaryAction)
                    if let secondaryTitle, let secondaryIcon, let secondaryAction {
                        SecondaryActionButton(title: secondaryTitle, systemImage: secondaryIcon, action: secondaryAction)
                    }
                }
            }
            Spacer(minLength: 80)
        }
        .padding(42)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(AppTheme.panel)
    }
}

struct StatusStrip: View {
    let message: String
    let errorMessage: String?
    let isBusy: Bool
    var canCancel = false
    var onCancel: (() -> Void)?

    var body: some View {
        HStack(spacing: 9) {
            if isBusy {
                ActivityBar()
                    .frame(width: 42, height: 10)
            } else {
                Image(systemName: errorMessage == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(errorMessage == nil ? AppTheme.accent : AppTheme.warning)
            }

            Text(errorMessage ?? message)
                .font(.caption)
                .foregroundStyle(errorMessage == nil ? .secondary : .primary)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer()

            if canCancel, let onCancel {
                Button(role: .cancel, action: onCancel) {
                    Label("取消", systemImage: "xmark.circle")
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(AppTheme.panel, in: RoundedRectangle(cornerRadius: 7))
                        .overlay {
                            RoundedRectangle(cornerRadius: 7)
                                .stroke(AppTheme.line, lineWidth: 1)
                        }
                }
                .buttonStyle(PressableButtonStyle())
                .help("中断当前包管理命令")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(AppTheme.rail)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(AppTheme.line)
                .frame(height: 1)
        }
    }
}

struct ActivityBar: View {
    @State private var offset: CGFloat = -18

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule()
                .fill(AppTheme.accentSoft)
            Capsule()
                .fill(AppTheme.accent)
                .frame(width: 16)
                .offset(x: offset)
        }
        .clipped()
        .onAppear {
            withAnimation(.easeInOut(duration: 0.86).repeatForever(autoreverses: true)) {
                offset = 44
            }
        }
    }
}

struct SkeletonRows: View {
    @State private var phase = false

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<8, id: \.self) { index in
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(AppTheme.accentSoft)
                        .frame(width: 150 + CGFloat((index % 3) * 34), height: 12)
                    Spacer()
                    RoundedRectangle(cornerRadius: 4)
                        .fill(AppTheme.accentSoft)
                        .frame(width: 130, height: 12)
                    RoundedRectangle(cornerRadius: 4)
                        .fill(AppTheme.accentSoft)
                        .frame(width: 92, height: 12)
                }
                .opacity(phase ? 0.42 : 0.82)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                Divider()
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 0.95).repeatForever(autoreverses: true)) {
                phase.toggle()
            }
        }
    }
}

extension DependencyType {
    var displayColor: Color {
        switch self {
        case .production: AppTheme.accent
        case .development: Color.secondary
        case .peer: AppTheme.warning
        case .optional: Color(nsColor: .tertiaryLabelColor)
        }
    }
}

extension LocalPackageSource {
    var displayColor: Color {
        switch self {
        case .globalInstall: AppTheme.accent
        case .projectInstall: Color(red: 0.34, green: 0.38, blue: 0.45)
        case .manifestDeclaration: AppTheme.warning
        }
    }
}
