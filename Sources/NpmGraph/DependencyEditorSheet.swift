import SwiftUI
import NpmGraphCore

struct DependencyEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    let title: String
    let saveTitle: String
    let onSave: (String, String, DependencyType) -> Bool

    @State private var name: String
    @State private var version: String
    @State private var type: DependencyType

    init(
        title: String,
        saveTitle: String,
        initialName: String,
        initialVersion: String,
        initialType: DependencyType,
        onSave: @escaping (String, String, DependencyType) -> Bool
    ) {
        self.title = title
        self.saveTitle = saveTitle
        self.onSave = onSave
        _name = State(initialValue: initialName)
        _version = State(initialValue: initialVersion)
        _type = State(initialValue: initialType)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(title)
                .font(.title3.weight(.semibold))

            VStack(alignment: .leading, spacing: 12) {
                TextField("包名，例如 react 或 @scope/pkg", text: $name)
                    .textFieldStyle(.roundedBorder)
                TextField("版本范围，例如 ^18.2.0", text: $version)
                    .textFieldStyle(.roundedBorder)

                Picker("类型", selection: $type) {
                    ForEach(DependencyType.allCases, id: \.self) { type in
                        Text(type.shortName).tag(type)
                    }
                }
                .pickerStyle(.segmented)
            }

            if let validationMessage {
                Text(validationMessage)
                    .font(.caption)
                    .foregroundStyle(AppTheme.danger)
            }

            HStack {
                Spacer()
                Button("取消") {
                    dismiss()
                }
                Button(saveTitle) {
                    if onSave(name, version, type) {
                        dismiss()
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(validationMessage != nil)
            }
        }
        .padding(22)
        .frame(width: 430)
    }

    private var validationMessage: String? {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedVersion = version.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmedName.isEmpty {
            return "依赖名称不能为空。"
        }

        if trimmedName.rangeOfCharacter(from: .whitespacesAndNewlines) != nil {
            return "依赖名称不能包含空白字符。"
        }

        if trimmedVersion.isEmpty {
            return "依赖版本不能为空。"
        }

        return nil
    }
}
