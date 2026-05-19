import SwiftUI
import NpmGraphCore

struct ProjectWorkspace: View {
    @ObservedObject var viewModel: AppViewModel
    let onOpenProject: () -> Void

    var body: some View {
        if let project = viewModel.project {
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    ProjectSummary(project: project, dependencyCounts: viewModel.dependencyCounts)
                    Divider()
                    DependencyGraphPanel(project: project, dependencies: viewModel.filteredDependencies)
                }
                .frame(minWidth: 520)

                Divider()

                VStack(spacing: 0) {
                    DependencyFilterPanel(
                        selectedType: $viewModel.selectedType,
                        dependencyCounts: viewModel.dependencyCounts,
                        totalCount: project.dependencies.count
                    )
                    Divider()
                    DependencyListPanel(dependencies: viewModel.filteredDependencies)
                }
                .frame(width: 400)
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
        HStack(alignment: .top, spacing: 26) {
            VStack(alignment: .leading, spacing: 7) {
                Text(project.name)
                    .font(.system(size: 28, weight: .semibold))
                    .lineLimit(1)
                Text(project.version.map { "版本 \($0)" } ?? "未声明版本")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(minWidth: 250, maxWidth: .infinity, alignment: .leading)

            MetricBlock(title: "包管理器", value: project.packageManager.displayName)
            MetricBlock(title: "依赖", value: "\(project.dependencies.count)")
            MetricBlock(title: "可更新", value: "\(outdatedCount)")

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
        .padding(22)
        .background(AppTheme.panel)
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
    let dependencyCounts: [DependencyType: Int]
    let totalCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("依赖列表")
                .font(.headline)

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
        .padding(16)
        .background(AppTheme.canvas)
    }
}

private struct DependencyListPanel: View {
    let dependencies: [PackageDependency]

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
                        DependencyRow(dependency: dependency)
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

    var body: some View {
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

            Spacer(minLength: 8)

            StatusBadge(status: dependency.status)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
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
