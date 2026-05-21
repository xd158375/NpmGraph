import SwiftUI
import NpmGraphCore

struct ProjectWorkspace: View {
    @ObservedObject var viewModel: AppViewModel
    let onOpenProject: () -> Void
    @State private var dependencyEditorMode: DependencyEditorMode?
    @State private var dependencyToDelete: PackageDependency?

    var body: some View {
        Group {
            if let project = viewModel.project {
                GeometryReader { proxy in
                    let sidebarWidth = min(max(proxy.size.width * 0.34, 300), 390)
                    let usesStackedLayout = proxy.size.width < 760

                    if usesStackedLayout {
                        VStack(spacing: 0) {
                            ProjectMainPanel(
                                project: project,
                                dependencies: viewModel.filteredDependencies,
                                dependencyCounts: viewModel.dependencyCounts
                            )
                            .frame(height: max(360, proxy.size.height * 0.58))

                            Divider()

                            ProjectDependencyPanel(
                                selectedType: $viewModel.selectedType,
                                searchText: $viewModel.dependencySearchText,
                                selectedDependency: viewModel.selectedDependency,
                                dependencyCounts: viewModel.dependencyCounts,
                                totalCount: project.dependencies.count,
                                dependencies: viewModel.filteredDependencies,
                                selectedDependencyID: $viewModel.selectedDependencyID,
                                isBusy: viewModel.isBusy,
                                onAdd: {
                                    dependencyEditorMode = .create(defaultType: viewModel.selectedType ?? .production)
                                },
                                onEdit: {
                                    if let dependency = viewModel.selectedDependency {
                                        dependencyEditorMode = .edit(dependency)
                                    }
                                },
                                onDelete: {
                                    dependencyToDelete = viewModel.selectedDependency
                                },
                                onUpdate: {
                                    if let dependency = viewModel.selectedDependency {
                                        Task {
                                            await viewModel.updateProjectDependencyToLatest(dependency)
                                        }
                                    }
                                }
                            )
                        }
                    } else {
                        HStack(spacing: 0) {
                            ProjectMainPanel(
                                project: project,
                                dependencies: viewModel.filteredDependencies,
                                dependencyCounts: viewModel.dependencyCounts
                            )
                            .frame(minWidth: 0, maxWidth: .infinity)

                            Divider()

                            ProjectDependencyPanel(
                                selectedType: $viewModel.selectedType,
                                searchText: $viewModel.dependencySearchText,
                                selectedDependency: viewModel.selectedDependency,
                                dependencyCounts: viewModel.dependencyCounts,
                                totalCount: project.dependencies.count,
                                dependencies: viewModel.filteredDependencies,
                                selectedDependencyID: $viewModel.selectedDependencyID,
                                isBusy: viewModel.isBusy,
                                onAdd: {
                                    dependencyEditorMode = .create(defaultType: viewModel.selectedType ?? .production)
                                },
                                onEdit: {
                                    if let dependency = viewModel.selectedDependency {
                                        dependencyEditorMode = .edit(dependency)
                                    }
                                },
                                onDelete: {
                                    dependencyToDelete = viewModel.selectedDependency
                                },
                                onUpdate: {
                                    if let dependency = viewModel.selectedDependency {
                                        Task {
                                            await viewModel.updateProjectDependencyToLatest(dependency)
                                        }
                                    }
                                }
                            )
                            .frame(width: sidebarWidth)
                        }
                    }
                }
            } else {
                EmptySurfaceView(
                    systemImage: "point.3.connected.trianglepath.dotted",
                    title: "打开一个 NPM 项目",
                    message: "选择含 package.json 的目录后，可以查看项目一层依赖图和版本检查结果。",
                    primaryTitle: "选择项目目录",
                    primaryIcon: "folder.badge.plus",
                    primaryAction: onOpenProject,
                    secondaryTitle: nil,
                    secondaryIcon: nil,
                    secondaryAction: nil
                )
            }
        }
        .sheet(item: $dependencyEditorMode) { mode in
            DependencyEditorSheet(
                title: mode.title,
                saveTitle: mode.saveTitle,
                initialName: mode.initialDependency?.name ?? "",
                initialVersion: mode.initialDependency?.declaredVersion ?? "",
                initialType: mode.initialDependency?.type ?? mode.defaultType
            ) { name, version, type in
                switch mode {
                case .create:
                    viewModel.addDependency(name: name, version: version, type: type)
                case .edit(let dependency):
                    viewModel.updateDependency(dependency, name: name, version: version, type: type)
                }
            }
        }
        .alert("删除依赖", isPresented: isPresentingDeleteAlert, presenting: dependencyToDelete) { dependency in
            Button("删除", role: .destructive) {
                viewModel.removeDependency(dependency)
                dependencyToDelete = nil
            }
            Button("取消", role: .cancel) {
                dependencyToDelete = nil
            }
        } message: { dependency in
            Text("将从 \(dependency.type.displayName) 中移除 \(dependency.name)。")
        }
    }

    private var isPresentingDeleteAlert: Binding<Bool> {
        Binding(
            get: { dependencyToDelete != nil },
            set: { isPresented in
                if !isPresented {
                    dependencyToDelete = nil
                }
            }
        )
    }
}

private struct ProjectMainPanel: View {
    let project: NpmProject
    let dependencies: [PackageDependency]
    let dependencyCounts: [DependencyType: Int]

    var body: some View {
        VStack(spacing: 0) {
            ProjectSummary(project: project, dependencyCounts: dependencyCounts)
            Divider()
            DependencyGraphPanel(project: project, dependencies: dependencies)
        }
    }
}

private struct ProjectDependencyPanel: View {
    @Binding var selectedType: DependencyType?
    @Binding var searchText: String
    let selectedDependency: PackageDependency?
    let dependencyCounts: [DependencyType: Int]
    let totalCount: Int
    let dependencies: [PackageDependency]
    @Binding var selectedDependencyID: PackageDependency.ID?
    let isBusy: Bool
    let onAdd: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void
    let onUpdate: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            DependencyFilterPanel(
                selectedType: $selectedType,
                searchText: $searchText,
                selectedDependency: selectedDependency,
                dependencyCounts: dependencyCounts,
                totalCount: totalCount,
                isBusy: isBusy,
                onAdd: onAdd,
                onEdit: onEdit,
                onDelete: onDelete,
                onUpdate: onUpdate
            )
            Divider()
            DependencyListPanel(
                dependencies: dependencies,
                selectedID: $selectedDependencyID
            )
        }
    }
}

private enum DependencyEditorMode: Identifiable {
    case create(defaultType: DependencyType)
    case edit(PackageDependency)

    var id: String {
        switch self {
        case .create(let defaultType):
            "create-\(defaultType.rawValue)"
        case .edit(let dependency):
            "edit-\(dependency.id)"
        }
    }

    var title: String {
        switch self {
        case .create:
            "新增依赖"
        case .edit:
            "编辑依赖"
        }
    }

    var saveTitle: String {
        switch self {
        case .create:
            "新增"
        case .edit:
            "保存"
        }
    }

    var initialDependency: PackageDependency? {
        switch self {
        case .create:
            nil
        case .edit(let dependency):
            dependency
        }
    }

    var defaultType: DependencyType {
        switch self {
        case .create(let defaultType):
            defaultType
        case .edit(let dependency):
            dependency.type
        }
    }
}

private struct ProjectSummary: View {
    let project: NpmProject
    let dependencyCounts: [DependencyType: Int]

    var outdatedCount: Int {
        project.dependencies.filter {
            if case .outdated = $0.status {
                true
            } else {
                false
            }
        }.count
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            wideLayout
            compactLayout
        }
        .padding(20)
        .background(AppTheme.panel)
    }

    private var wideLayout: some View {
        HStack(alignment: .top, spacing: 24) {
            projectIdentity
                .frame(minWidth: 210, maxWidth: .infinity, alignment: .leading)

            metrics
            typeTokens
        }
    }

    private var compactLayout: some View {
        VStack(alignment: .leading, spacing: 16) {
            projectIdentity
            metrics
            typeTokens
        }
    }

    private var projectIdentity: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(project.name)
                .font(.system(size: 26, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.middle)
            Text(project.version.map { "版本 \($0)" } ?? "未声明版本")
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private var metrics: some View {
        HStack(spacing: 18) {
            MetricBlock(title: "包管理器", value: project.packageManager.displayName, valueSize: 22, minWidth: 78)
            MetricBlock(title: "依赖", value: "\(project.dependencies.count)", valueSize: 22, minWidth: 62)
            MetricBlock(title: "可更新", value: "\(outdatedCount)", valueSize: 22, minWidth: 68)
        }
    }

    private var typeTokens: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("类型")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                ForEach(DependencyType.allCases, id: \.self) { type in
                    DependencyToken(type: type, count: dependencyCounts[type, default: 0])
                }
            }
        }
    }
}

private struct DependencyToken: View {
    let type: DependencyType
    let count: Int

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(type.displayColor)
                .frame(width: 7, height: 7)
            Text(type.shortName)
            Text("\(count)")
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(type.displayColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct DependencyFilterPanel: View {
    @Binding var selectedType: DependencyType?
    @Binding var searchText: String
    let selectedDependency: PackageDependency?
    let dependencyCounts: [DependencyType: Int]
    let totalCount: Int
    let isBusy: Bool
    let onAdd: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void
    let onUpdate: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                filterHeader

                VStack(alignment: .leading, spacing: 10) {
                    Text("依赖管理")
                        .font(.headline)
                    HStack(spacing: 8) {
                        filterActions
                    }
                }
            }

            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                TextField("依赖名、版本或状态", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.callout)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(AppTheme.panel, in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(AppTheme.line, lineWidth: 1)
            }

            Picker("依赖类型", selection: Binding(
                get: { selectedType?.rawValue ?? "all" },
                set: { value in
                    selectedType = DependencyType(rawValue: value)
                }
            )) {
                Text("全部 \(totalCount)").tag("all")
                ForEach(DependencyType.allCases, id: \.self) { type in
                    Text("\(type.shortName) \(dependencyCounts[type, default: 0])").tag(type.rawValue)
                }
            }
            .pickerStyle(.segmented)
        }
        .padding(14)
        .background(AppTheme.canvas)
    }

    private var filterHeader: some View {
        HStack(spacing: 8) {
            Text("依赖管理")
                .font(.headline)

            Spacer()

            filterActions
        }
    }

    private var filterActions: some View {
        HStack(spacing: 8) {
            SecondaryActionButton(title: "更新", systemImage: "arrow.up.circle", action: onUpdate)
                .disabled(!canUpdateSelectedDependency || isBusy)
                .help("将选中的依赖更新到最新版本")
            SecondaryActionButton(title: "编辑", systemImage: "pencil", action: onEdit)
                .disabled(selectedDependency == nil || isBusy)
            SecondaryActionButton(title: "删除", systemImage: "trash", action: onDelete)
                .disabled(selectedDependency == nil || isBusy)
            PrimaryActionButton(title: "新增", systemImage: "plus", action: onAdd)
                .disabled(isBusy)
        }
    }

    private var canUpdateSelectedDependency: Bool {
        guard let selectedDependency else {
            return false
        }

        if case .outdated = selectedDependency.status {
            return true
        }

        return false
    }
}

private struct DependencyListPanel: View {
    let dependencies: [PackageDependency]
    @Binding var selectedID: PackageDependency.ID?

    var body: some View {
        if dependencies.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "tray")
                    .font(.system(size: 32))
                    .foregroundStyle(.secondary)
                Text("没有依赖")
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppTheme.panel)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(dependencies) { dependency in
                        DependencyRow(
                            dependency: dependency,
                            isSelected: selectedID == dependency.id
                        ) {
                            selectedID = dependency.id
                        }
                        Divider()
                    }
                }
            }
            .background(AppTheme.panel)
        }
    }
}

private struct DependencyRow: View {
    let dependency: PackageDependency
    let isSelected: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack(alignment: .center, spacing: 12) {
                Circle()
                    .fill(dependency.type.displayColor)
                    .frame(width: 9, height: 9)

                VStack(alignment: .leading, spacing: 5) {
                    Text(dependency.name)
                        .font(.system(.body, design: .monospaced).weight(.semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)

                    HStack(spacing: 8) {
                        Text(dependency.declaredVersion)
                        Text(dependency.type.shortName)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Spacer(minLength: 8)

                StatusBadge(status: dependency.status)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(isSelected ? AppTheme.accentSoft : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct StatusBadge: View {
    let status: DependencyStatus

    var body: some View {
        Text(label)
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
            .help(detail)
    }

    private var label: String {
        switch status {
        case .outdated(_, _, let latest):
            latest.map { "可更新 \($0)" } ?? status.displayName
        default:
            status.displayName
        }
    }

    private var detail: String {
        switch status {
        case .outdated(let current, let wanted, let latest):
            "当前 \(current ?? "-")，期望 \(wanted ?? "-")，最新 \(latest ?? "-")"
        case .error(let message):
            message
        default:
            status.displayName
        }
    }

    private var color: Color {
        switch status {
        case .unknown: .secondary
        case .current: AppTheme.accent
        case .outdated: AppTheme.warning
        case .missing, .error: AppTheme.danger
        }
    }
}

private struct DependencyGraphPanel: View {
    let project: NpmProject
    let dependencies: [PackageDependency]

    var body: some View {
        GeometryReader { proxy in
            Canvas { context, size in
                drawGraph(in: &context, size: size)
            }
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("一级依赖图")
                        .font(.headline)
                    Text("最多显示前 80 个节点")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(18)
            }
            .overlay {
                if dependencies.isEmpty {
                    Text("当前筛选没有依赖")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .background(AppTheme.canvas)
    }

    private func drawGraph(in context: inout GraphicsContext, size: CGSize) {
        let center = CGPoint(x: size.width * 0.48, y: size.height * 0.54)
        let centerRadius: CGFloat = 58
        let maxNodes = min(dependencies.count, 80)
        let visibleDependencies = Array(dependencies.prefix(maxNodes))
        let radius = max(150, min(size.width, size.height) * 0.34)

        for (index, dependency) in visibleDependencies.enumerated() {
            let angle = (Double(index) / Double(max(visibleDependencies.count, 1))) * .pi * 2 - .pi / 2
            let node = CGPoint(
                x: center.x + CGFloat(cos(angle)) * radius,
                y: center.y + CGFloat(sin(angle)) * radius
            )

            var path = Path()
            path.move(to: center)
            path.addLine(to: node)
            context.stroke(path, with: .color(dependency.type.displayColor.opacity(0.34)), lineWidth: 1.15)
        }

        for (index, dependency) in visibleDependencies.enumerated() {
            let angle = (Double(index) / Double(max(visibleDependencies.count, 1))) * .pi * 2 - .pi / 2
            let node = CGPoint(
                x: center.x + CGFloat(cos(angle)) * radius,
                y: center.y + CGFloat(sin(angle)) * radius
            )

            let nodeRadius: CGFloat = 22
            let rect = CGRect(x: node.x - nodeRadius, y: node.y - nodeRadius, width: nodeRadius * 2, height: nodeRadius * 2)
            context.fill(Path(ellipseIn: rect), with: .color(dependency.type.displayColor.opacity(0.12)))
            context.stroke(Path(ellipseIn: rect), with: .color(dependency.type.displayColor.opacity(0.82)), lineWidth: 1.4)

            let shortName = dependency.name.split(separator: "/").last.map(String.init) ?? dependency.name
            context.draw(
                Text(shortName)
                    .font(.caption2.weight(.medium))
                    .foregroundColor(.primary),
                at: CGPoint(x: node.x, y: node.y + nodeRadius + 10),
                anchor: .top
            )
        }

        let centerRect = CGRect(x: center.x - centerRadius, y: center.y - centerRadius, width: centerRadius * 2, height: centerRadius * 2)
        context.fill(Path(ellipseIn: centerRect), with: .color(AppTheme.accentSoft))
        context.stroke(Path(ellipseIn: centerRect), with: .color(AppTheme.accent), lineWidth: 2)
        context.draw(
            Text(project.name)
                .font(.headline)
                .foregroundColor(.primary),
            at: center,
            anchor: .center
        )
    }
}
