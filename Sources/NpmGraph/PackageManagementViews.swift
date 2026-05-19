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
    let onInstall: (String, DependencyType, InventoryManagementTarget) -> Void

    @State private var specifier = ""
    @State private var dependencyType: DependencyType = .production
    @State private var selectedTargetID: InventoryManagementTarget.ID?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("安装包")
                .font(.title3.weight(.semibold))

            VStack(alignment: .leading, spacing: 8) {
                Text("包名、版本或 URL")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                TextField("react、react@latest、https://...tgz 或 git URL", text: $specifier)
                    .textFieldStyle(.roundedBorder)
            }

            Picker("安装目标", selection: targetSelection) {
                ForEach(targets) { target in
                    Text(target.title).tag(Optional(target.id))
                }
            }
            .pickerStyle(.menu)

            Picker("依赖类型", selection: $dependencyType) {
                ForEach(DependencyType.allCases, id: \.self) { type in
                    Text(type.shortName).tag(type)
                }
            }
            .pickerStyle(.segmented)
            .disabled(selectedTarget?.title == "全局 npm")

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
                Button("安装") {
                    if let selectedTarget {
                        onInstall(specifier, dependencyType, selectedTarget)
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(specifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || selectedTarget == nil)
            }
        }
        .padding(22)
        .frame(width: 480)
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
    var role: ButtonRole?
    let action: () -> Void

    var body: some View {
        Button(role: role, action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 28, height: 26)
                .background(AppTheme.canvas, in: RoundedRectangle(cornerRadius: 7))
                .overlay {
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(AppTheme.line, lineWidth: 1)
                }
        }
        .buttonStyle(PressableButtonStyle())
        .help(title)
    }
}
