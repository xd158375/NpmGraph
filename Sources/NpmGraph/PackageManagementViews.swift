import SwiftUI
import NpmGraphCore

enum PackageManagementSheetMode: Identifiable {
    case install
    case metadata(LocalPackageRecord)

    var id: String {
        switch self {
        case .install:
            "install"
        case .metadata(let record):
            "metadata-\(record.id)"
        }
    }
}

struct PackageInstallSheet: View {
    @Environment(\.dismiss) private var dismiss

    let targets: [InventoryManagementTarget]
    let onInstall: (String, InventoryManagementTarget) -> Void

    @State private var commandLine = ""
    @State private var selectedTargetID: InventoryManagementTarget.ID?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("执行安装")
                .font(.title3.weight(.semibold))

            VStack(alignment: .leading, spacing: 8) {
                Text("安装命令")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                TextField("npm install、npm install -D vite、npm install -g npm-check-updates", text: $commandLine)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                Text("会在所选目标目录中执行；全局安装请在命令里写 -g。只接受 npm、pnpm 或 Yarn 的安装命令。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Picker("安装目标", selection: targetSelection) {
                ForEach(targets) { target in
                    Text(target.title).tag(Optional(target.id))
                }
            }
            .pickerStyle(.menu)

            if let selectedTarget {
                Text(selectedTarget.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
            }

            HStack {
                Spacer()
                Button("取消") {
                    dismiss()
                }
                Button("执行") {
                    if let selectedTarget {
                        onInstall(commandLine, selectedTarget)
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(commandLine.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || selectedTarget == nil)
            }
        }
        .padding(22)
        .frame(width: 540)
        .onAppear {
            selectedTargetID = selectedTargetID ?? targets.first?.id
        }
    }

    private var selectedTarget: InventoryManagementTarget? {
        targets.first { $0.id == selectedTargetID }
    }

    private var targetSelection: Binding<InventoryManagementTarget.ID?> {
        Binding(
            get: { selectedTargetID ?? targets.first?.id },
            set: { selectedTargetID = $0 }
        )
    }
}

struct PackageMetadataSheet: View {
    @Environment(\.dismiss) private var dismiss

    let record: LocalPackageRecord
    let onSave: (String, String, String?) -> Void

    @State private var name: String
    @State private var version: String
    @State private var resolvedURL: String

    init(record: LocalPackageRecord, onSave: @escaping (String, String, String?) -> Void) {
        self.record = record
        self.onSave = onSave
        _name = State(initialValue: record.name)
        _version = State(initialValue: record.version)
        _resolvedURL = State(initialValue: record.resolvedURL ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("修改本地包信息")
                .font(.title3.weight(.semibold))

            VStack(alignment: .leading, spacing: 12) {
                TextField("包名", text: $name)
                    .textFieldStyle(.roundedBorder)
                TextField("版本", text: $version)
                    .textFieldStyle(.roundedBorder)
                TextField("远程来源 URL", text: $resolvedURL)
                    .textFieldStyle(.roundedBorder)
            }

            Text("这会修改本地包目录里的 package.json 元信息，不会从 registry 重新下载。")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack {
                Spacer()
                Button("取消") {
                    dismiss()
                }
                Button("保存") {
                    onSave(name, version, resolvedURL.isEmpty ? nil : resolvedURL)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || version.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 460)
    }
}

struct IconManagementButton: View {
    let systemImage: String
    let title: String
    var helpText: String?
    var role: ButtonRole?
    var isDisabled = false
    var onHoverHelp: ((Bool, CGRect) -> Void)?
    let action: () -> Void

    @State private var buttonFrame: CGRect = .zero

    var body: some View {
        Button(role: role) {
            guard !isDisabled else { return }
            action()
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isDisabled ? Color.secondary.opacity(0.45) : Color.primary)
                .frame(width: 28, height: 26)
                .background(AppTheme.canvas, in: RoundedRectangle(cornerRadius: 7))
                .overlay {
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(AppTheme.line, lineWidth: 1)
                }
        }
        .buttonStyle(PressableButtonStyle())
        .help(helpText ?? title)
        .contentShape(Rectangle())
        .onHover { hovering in
            onHoverHelp?(hovering, buttonFrame)
        }
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear {
                        buttonFrame = proxy.frame(in: .named("InventoryManagementHelpSpace"))
                    }
                    .onChange(of: proxy.frame(in: .named("InventoryManagementHelpSpace"))) { _, newFrame in
                        buttonFrame = newFrame
                    }
            }
        }
    }
}
