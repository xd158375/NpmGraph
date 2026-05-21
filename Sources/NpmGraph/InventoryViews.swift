import SwiftUI
import NpmGraphCore

struct InventoryWorkspace: View {
    @ObservedObject var viewModel: AppViewModel
    let onScanFolder: () -> Void

    var body: some View {
        if viewModel.isScanningInventory {
            InventoryLoadingView()
        } else if let snapshot = viewModel.inventorySnapshot {
            VStack(spacing: 0) {
                InventorySummary(snapshot: snapshot, sourceCounts: viewModel.inventorySourceCounts)
                Divider()
                InventoryListWorkspace(
                    viewModel: viewModel,
                    snapshot: snapshot
                )
            }
        } else {
            EmptySurfaceView(
                systemImage: "shippingbox",
                title: "扫描本机 NPM 包",
                message: "读取本机项目和全局 npm 安装目录，生成包名称、ID、版本、来源和使用位置清单。",
                primaryTitle: "扫描代码目录",
                primaryIcon: "house",
                primaryAction: {
                    Task {
                        await viewModel.scanInventory(at: FileManager.default.homeDirectoryForCurrentUser)
                    }
                },
                secondaryTitle: "选择目录扫描",
                secondaryIcon: "folder.badge.gearshape",
                secondaryAction: onScanFolder
            )
        }
    }
}

private struct InventoryListWorkspace: View {
    @ObservedObject var viewModel: AppViewModel
    let snapshot: LocalInventorySnapshot
    @State private var sheetMode: PackageManagementSheetMode?
    @State private var packageToDelete: LocalPackageRecord?
    @State private var packageToUninstall: LocalPackageRecord?

    var body: some View {
        VStack(spacing: 0) {
            InventoryFilterBar(
                searchText: $viewModel.inventorySearchText,
                selectedSource: $viewModel.selectedInventorySource,
                totalCount: snapshot.records.count,
                sourceCounts: viewModel.inventorySourceCounts,
                canInstall: !viewModel.managementTargets.isEmpty,
                isBusy: viewModel.isManagingInventory,
                onInstall: {
                    sheetMode = .install
                },
                onCheckUpdates: {
                    Task {
                        await viewModel.checkInventoryUpdates(records: viewModel.filteredInventoryRecords)
                    }
                },
                onClear: viewModel.clearInventoryFilters
            )
            Divider()
            HStack(spacing: 0) {
                InventoryRecordList(
                    records: viewModel.filteredInventoryRecords,
                    checks: viewModel.inventoryUpdateChecks,
                    selectedID: $viewModel.selectedInventoryRecordID,
                    isBusy: viewModel.isManagingInventory,
                    activeOperationRecordID: viewModel.activeInventoryOperationRecordID,
                    canCancelOperation: viewModel.canCancelInventoryOperation,
                    onUpdate: update,
                    onCheckUpdates: { records in
                        Task {
                            await viewModel.checkInventoryUpdates(records: records)
                        }
                    },
                    onCancelOperation: viewModel.cancelInventoryOperation,
                    onEdit: { sheetMode = .metadata($0) },
                    onUninstall: { packageToUninstall = $0 },
                    onDelete: { packageToDelete = $0 }
                )

                Divider()

                InventoryInspector(record: viewModel.selectedInventoryRecord, warnings: snapshot.warnings)
                    .frame(width: 360)
            }
        }
        .sheet(item: $sheetMode) { mode in
            switch mode {
            case .install:
                PackageInstallSheet(targets: viewModel.managementTargets) { commandLine, target in
                    Task {
                        if await viewModel.installInventoryPackage(
                            commandLine: commandLine,
                            target: target
                        ) {
                            await viewModel.rescanCurrentInventory()
                            sheetMode = nil
                        }
                    }
                }
            case .metadata(let record):
                PackageMetadataSheet(record: record) { name, version, resolvedURL in
                    if viewModel.updateInventoryPackageMetadata(
                        record: record,
                        name: name,
                        version: version,
                        resolvedURL: resolvedURL
                    ) {
                        Task {
                            await viewModel.rescanCurrentInventory()
                            sheetMode = nil
                        }
                    }
                }
            }
        }
        .alert("卸载包", isPresented: isPresentingUninstallAlert, presenting: packageToUninstall) { record in
            Button("卸载", role: .destructive) {
                Task {
                    if await viewModel.uninstallInventoryPackage(record) {
                        await viewModel.rescanCurrentInventory()
                    }
                    packageToUninstall = nil
                }
            }
            Button("取消", role: .cancel) {
                packageToUninstall = nil
            }
        } message: { record in
            Text("将通过包管理器卸载 \(record.name)，可能会同步修改项目 package.json 或全局 npm 安装。")
        }
        .alert("直接删除本地包", isPresented: isPresentingDeleteAlert, presenting: packageToDelete) { record in
            Button("直接删除", role: .destructive) {
                if viewModel.deleteInventoryPackageDirectly(record) {
                    Task {
                        await viewModel.rescanCurrentInventory()
                    }
                }
                packageToDelete = nil
            }
            Button("取消", role: .cancel) {
                packageToDelete = nil
            }
        } message: { record in
            Text("将直接删除 \(record.name) 的本地安装目录。此操作不会经过 npm，也可能让依赖它的项目暂时不可运行。")
        }
    }

    private func update(_ record: LocalPackageRecord) {
        Task {
            if await viewModel.updateInventoryPackageToLatest(record) {
                await viewModel.rescanCurrentInventory(rechecking: record)
            }
        }
    }

    private var isPresentingDeleteAlert: Binding<Bool> {
        Binding(
            get: { packageToDelete != nil },
            set: { isPresented in
                if !isPresented {
                    packageToDelete = nil
                }
            }
        )
    }

    private var isPresentingUninstallAlert: Binding<Bool> {
        Binding(
            get: { packageToUninstall != nil },
            set: { isPresented in
                if !isPresented {
                    packageToUninstall = nil
                }
            }
        )
    }
}

struct InventoryLoadingView: View {
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 26) {
                MetricBlock(title: "项目", value: "--", note: "正在发现")
                MetricBlock(title: "包记录", value: "--", note: "正在读取")
                MetricBlock(title: "已安装", value: "--", note: "正在汇总")
                Spacer()
            }
            .padding(22)
            .background(AppTheme.panel)

            Divider()

            SkeletonRows()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(AppTheme.panel)
        }
    }
}

private struct InventorySummary: View {
    let snapshot: LocalInventorySnapshot
    let sourceCounts: [LocalPackageSource: Int]

    var body: some View {
        HStack(alignment: .center, spacing: 22) {
            VStack(alignment: .leading, spacing: 5) {
                Text("资产概览")
                    .font(.headline)
                Text(snapshot.rootURL.path)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(minWidth: 260, maxWidth: .infinity, alignment: .leading)

            MetricBlock(title: "项目", value: "\(snapshot.projectCount)", valueSize: 22, spacing: 4, minWidth: 86)
            MetricBlock(title: "包记录", value: "\(snapshot.records.count)", valueSize: 22, spacing: 4, minWidth: 86)
            MetricBlock(title: "已安装", value: "\(snapshot.installedPackageCount)", valueSize: 22, spacing: 4, minWidth: 86)

            SourceCompositionView(totalCount: snapshot.records.count, sourceCounts: sourceCounts)
                .frame(width: 340, alignment: .leading)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
        .background(AppTheme.panel)
    }
}

private struct SourceCompositionView: View {
    let totalCount: Int
    let sourceCounts: [LocalPackageSource: Int]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("来源构成")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(totalCount) 条")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            GeometryReader { proxy in
                HStack(spacing: 3) {
                    ForEach(LocalPackageSource.allCases, id: \.self) { source in
                        let count = sourceCounts[source, default: 0]
                        RoundedRectangle(cornerRadius: 2.5)
                            .fill(source.displayColor)
                            .frame(width: segmentWidth(for: count, total: totalCount, available: proxy.size.width))
                            .opacity(count == 0 ? 0.18 : 0.92)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 7)
            .background(AppTheme.line.opacity(0.5), in: Capsule())

            HStack(spacing: 12) {
                ForEach(LocalPackageSource.allCases, id: \.self) { source in
                    SourceLegendItem(
                        source: source,
                        count: sourceCounts[source, default: 0],
                        total: totalCount
                    )
                }
            }
        }
    }

    private func segmentWidth(for count: Int, total: Int, available: CGFloat) -> CGFloat {
        guard total > 0, count > 0 else { return 0 }
        let spacing = CGFloat(max(LocalPackageSource.allCases.count - 1, 0)) * 3
        return max(4, (available - spacing) * CGFloat(count) / CGFloat(total))
    }
}

private struct SourceLegendItem: View {
    let source: LocalPackageSource
    let count: Int
    let total: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Circle()
                    .fill(source.displayColor)
                    .frame(width: 6, height: 6)
                Text(source.displayName)
                    .lineLimit(1)
            }
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondary)

            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text("\(count)")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                Text(percentageText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var percentageText: String {
        guard total > 0 else { return "0%" }
        let percentage = Double(count) / Double(total) * 100
        return "\(Int(percentage.rounded()))%"
    }
}

private struct InventoryFilterBar: View {
    @Binding var searchText: String
    @Binding var selectedSource: LocalPackageSource?
    let totalCount: Int
    let sourceCounts: [LocalPackageSource: Int]
    let canInstall: Bool
    let isBusy: Bool
    let onInstall: () -> Void
    let onCheckUpdates: () -> Void
    let onClear: () -> Void

    var body: some View {
        let hasActiveFilter = !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || selectedSource != nil

        HStack(spacing: 14) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                TextField("包名、ID、版本、来源或使用位置", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.callout)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(minWidth: 280, maxWidth: .infinity)
            .background(AppTheme.panel, in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(AppTheme.line, lineWidth: 1)
            }

            HStack(spacing: 4) {
                SourceFilterChip(
                    title: "全部",
                    count: totalCount,
                    isSelected: selectedSource == nil,
                    color: AppTheme.accent,
                    showsCount: false
                ) {
                    selectedSource = nil
                }

                ForEach(LocalPackageSource.allCases, id: \.self) { source in
                    SourceFilterChip(
                        title: source.displayName,
                        count: sourceCounts[source, default: 0],
                        isSelected: selectedSource == source,
                        color: source.displayColor,
                        showsCount: false
                    ) {
                        selectedSource = source
                    }
                }
            }
            .padding(4)
            .background(AppTheme.panel, in: RoundedRectangle(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .stroke(AppTheme.line, lineWidth: 1)
            }

            Button(action: onClear) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 12, weight: .semibold))
                    Text("重置")
                        .font(.caption.weight(.semibold))
                }
                .frame(width: 62, height: 34)
                .foregroundStyle(hasActiveFilter ? .primary : .secondary)
                .background {
                    if hasActiveFilter {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(AppTheme.panel)
                            .overlay {
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(AppTheme.line, lineWidth: 1)
                            }
                    }
                }
            }
            .buttonStyle(PressableButtonStyle())
            .disabled(!hasActiveFilter)
            .help("清除筛选")

            SecondaryActionButton(title: "检测更新", systemImage: "arrow.triangle.2.circlepath", action: onCheckUpdates)
                .disabled(isBusy || totalCount == 0)

            PrimaryActionButton(title: "安装", systemImage: "plus", action: onInstall)
                .disabled(!canInstall || isBusy)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(AppTheme.canvas)
    }
}

private struct InventoryRecordList: View {
    let records: [LocalPackageRecord]
    let checks: [LocalPackageRecord.ID: InventoryUpdateCheck]
    @Binding var selectedID: LocalPackageRecord.ID?
    let isBusy: Bool
    let activeOperationRecordID: LocalPackageRecord.ID?
    let canCancelOperation: Bool
    let onUpdate: (LocalPackageRecord) -> Void
    let onCheckUpdates: ([LocalPackageRecord]) -> Void
    let onCancelOperation: () -> Void
    let onEdit: (LocalPackageRecord) -> Void
    let onUninstall: (LocalPackageRecord) -> Void
    let onDelete: (LocalPackageRecord) -> Void
    @State private var expandedGroupIDs: Set<String> = []
    @State private var hoveredManagementHelp: ManagementHelpPresentation?
    @State private var pendingManagementHelp: ManagementHelpPresentation?

    var body: some View {
        let groups = InventoryGroup.makeGroups(from: records)

        VStack(spacing: 0) {
            InventoryDirectoryHeader(groupCount: groups.count, packageCount: records.count)
            Divider()

            if records.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "tray")
                        .font(.system(size: 34))
                        .foregroundStyle(.secondary)
                    Text("没有匹配的包记录")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(AppTheme.panel)
            } else {
                ZStack(alignment: .topLeading) {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(groups) { group in
                                InventoryGroupSection(
                                    group: group,
                                    checks: checks,
                                    selectedID: $selectedID,
                                    isBusy: isBusy,
                                    activeOperationRecordID: activeOperationRecordID,
                                    canCancelOperation: canCancelOperation,
                                    isExpanded: expandedGroupIDs.contains(group.id),
                                    onToggle: {
                                        if expandedGroupIDs.contains(group.id) {
                                            expandedGroupIDs.remove(group.id)
                                        } else {
                                            expandedGroupIDs.insert(group.id)
                                        }
                                    },
                                    onSelect: {
                                        selectedID = $0.id
                                    },
                                    onUpdate: {
                                        onUpdate($0)
                                    },
                                    onCheckUpdates: {
                                        onCheckUpdates(group.records)
                                    },
                                    onCancelOperation: onCancelOperation,
                                    onEdit: {
                                        onEdit($0)
                                    },
                                    onUninstall: {
                                        onUninstall($0)
                                    },
                                    onDelete: {
                                        onDelete($0)
                                    },
                                    onShowManagementHelp: showManagementHelp,
                                    onHideManagementHelp: hideManagementHelp
                                )
                                Divider()
                            }
                        }
                    }

                    if let hoveredManagementHelp {
                        ManagementHelpOverlay(presentation: hoveredManagementHelp)
                            .transition(.opacity)
                            .allowsHitTesting(false)
                    }
                }
                .coordinateSpace(name: "InventoryManagementHelpSpace")
                .background(AppTheme.panel)
            }
        }
    }

    private func showManagementHelp(_ help: ManagementHelp, anchorFrame: CGRect) {
        let presentation = ManagementHelpPresentation(help: help, anchorFrame: anchorFrame)
        pendingManagementHelp = presentation
        if hoveredManagementHelp != nil {
            withAnimation(.easeInOut(duration: 0.12)) {
                hoveredManagementHelp = presentation
            }
            return
        }

        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            guard pendingManagementHelp == presentation else { return }
            withAnimation(.easeInOut(duration: 0.12)) {
                hoveredManagementHelp = presentation
            }
        }
    }

    private func hideManagementHelp(_ help: ManagementHelp) {
        if pendingManagementHelp?.help == help {
            pendingManagementHelp = nil
        }
        guard hoveredManagementHelp?.help == help else { return }
        withAnimation(.easeInOut(duration: 0.12)) {
            hoveredManagementHelp = nil
        }
    }
}

private struct InventoryGroup: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let source: LocalPackageSource
    let records: [LocalPackageRecord]

    static func makeGroups(from records: [LocalPackageRecord]) -> [InventoryGroup] {
        let grouped = Dictionary(grouping: records, by: groupKey(for:))

        return grouped.map { key, records in
            let first = records[0]
            let parts = key.split(separator: "|", maxSplits: 2).map(String.init)
            let title = parts.count > 1 ? parts[1] : first.source.displayName
            let subtitle = parts.count > 2 ? parts[2] : first.sourcePath

            return InventoryGroup(
                id: key,
                title: title,
                subtitle: subtitle,
                source: first.source,
                records: records.sorted {
                    $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
                }
            )
        }
        .sorted { lhs, rhs in
            let lhsRank = sourceRank(lhs.source)
            let rhsRank = sourceRank(rhs.source)
            if lhsRank != rhsRank {
                return lhsRank < rhsRank
            }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
    }

    private static func groupKey(for record: LocalPackageRecord) -> String {
        switch record.source {
        case .globalInstall:
            return "\(record.source.rawValue)|全局 npm|\(record.sourcePath)"
        case .projectInstall, .manifestDeclaration:
            let usage = record.usedBy.first
            let title = usage?.projectName ?? URL(fileURLWithPath: record.sourcePath).lastPathComponent
            let path = usage?.projectPath ?? record.sourcePath
            return "\(record.source.rawValue)|\(title)|\(path)"
        }
    }

    private static func sourceRank(_ source: LocalPackageSource) -> Int {
        switch source {
        case .projectInstall: 0
        case .manifestDeclaration: 1
        case .globalInstall: 2
        }
    }
}

private struct InventoryDirectoryHeader: View {
    let groupCount: Int
    let packageCount: Int

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("目录")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text("\(groupCount) 个位置，\(packageCount) 个包")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(minWidth: 230, maxWidth: .infinity, alignment: .leading)

            Text("展开位置后查看具体软件包")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(AppTheme.panel)
    }
}

private struct InventoryGroupSection: View {
    let group: InventoryGroup
    let checks: [LocalPackageRecord.ID: InventoryUpdateCheck]
    @Binding var selectedID: LocalPackageRecord.ID?
    let isBusy: Bool
    let activeOperationRecordID: LocalPackageRecord.ID?
    let canCancelOperation: Bool
    let isExpanded: Bool
    let onToggle: () -> Void
    let onSelect: (LocalPackageRecord) -> Void
    let onUpdate: (LocalPackageRecord) -> Void
    let onCheckUpdates: () -> Void
    let onCancelOperation: () -> Void
    let onEdit: (LocalPackageRecord) -> Void
    let onUninstall: (LocalPackageRecord) -> Void
    let onDelete: (LocalPackageRecord) -> Void
    let onShowManagementHelp: (ManagementHelp, CGRect) -> Void
    let onHideManagementHelp: (ManagementHelp) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button(action: onToggle) {
                    HStack(spacing: 12) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 14)

                        VStack(alignment: .leading, spacing: 4) {
                            Text(group.title)
                                .font(.callout.weight(.semibold))
                                .lineLimit(1)
                                .truncationMode(.middle)

                            Text(group.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
                    GroupUpdateCheckButton(isDisabled: isBusy || group.records.isEmpty, action: onCheckUpdates)
                    SourceBadge(source: group.source)
                    PackageCountBadge(count: group.records.count, color: group.source.displayColor)
                }
                .layoutPriority(1)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(isExpanded ? AppTheme.canvas : AppTheme.panel)

            if isExpanded {
                VStack(spacing: 0) {
                    InventoryPackageHeaderRow()
                    Divider()
                    ForEach(group.records) { record in
                        InventoryRecordRow(
                            record: record,
                            check: checks[record.id],
                            isSelected: selectedID == record.id,
                            isBusy: isBusy,
                            isActiveOperation: activeOperationRecordID == record.id,
                            canCancelOperation: canCancelOperation,
                            onSelect: {
                                onSelect(record)
                            },
                            onUpdate: {
                                onUpdate(record)
                            },
                            onCancelOperation: onCancelOperation,
                            onEdit: {
                                onEdit(record)
                            },
                            onUninstall: {
                                onUninstall(record)
                            },
                            onDelete: {
                                onDelete(record)
                            },
                            onShowManagementHelp: onShowManagementHelp,
                            onHideManagementHelp: onHideManagementHelp
                        )
                        Divider()
                    }
                }
                .padding(.leading, 26)
                .background(AppTheme.panel)
            }
        }
    }
}

private struct GroupUpdateCheckButton: View {
    let isDisabled: Bool
    let action: () -> Void

    var body: some View {
        Button {
            guard !isDisabled else { return }
            action()
        } label: {
            Label("检测更新", systemImage: "arrow.triangle.2.circlepath")
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .foregroundStyle(isDisabled ? Color.secondary.opacity(0.55) : AppTheme.accent)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(AppTheme.accent.opacity(isDisabled ? 0.05 : 0.10), in: RoundedRectangle(cornerRadius: 7))
                .overlay {
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(isDisabled ? AppTheme.line.opacity(0.55) : AppTheme.accent.opacity(0.18), lineWidth: 1)
                }
        }
        .buttonStyle(PressableButtonStyle())
        .disabled(isDisabled)
        .help("检测这个位置下所有包的最新版本")
    }
}

private struct PackageCountBadge: View {
    let count: Int
    let color: Color

    var body: some View {
        Text("\(count) 个包")
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
            .monospacedDigit()
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
    }
}

private struct InventoryPackageHeaderRow: View {
    var body: some View {
        HStack(spacing: 12) {
            Text("软件包")
                .frame(minWidth: 230, maxWidth: .infinity, alignment: .leading)
            Text("版本")
                .frame(width: 175, alignment: .leading)
            Text("使用位置")
                .frame(width: 180, alignment: .leading)
            Text("管理")
                .frame(width: 150, alignment: .trailing)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(AppTheme.panel)
    }
}

private enum ManagementHelp: Equatable {
    case update
    case edit
    case uninstall
    case delete

    var title: String {
        switch self {
        case .update:
            "更新"
        case .edit:
            "修改信息"
        case .uninstall:
            "卸载"
        case .delete:
            "直接删除"
        }
    }

    var message: String {
        switch self {
        case .update:
            "通过包管理器把这个包更新到可用的最新版本。仅适用于全局包或 package.json 中的直接依赖。"
        case .edit:
            "编辑本地 package.json 里的包名、版本或来源记录，不会重新下载包。"
        case .uninstall:
            "通过 npm、pnpm 或 Yarn 卸载该包，通常会同步更新项目依赖声明和锁文件。"
        case .delete:
            "跳过包管理器，直接删除本地安装目录；不会修改 package.json 或锁文件。"
        }
    }
}

private struct ManagementHelpPresentation: Equatable {
    let help: ManagementHelp
    let anchorFrame: CGRect
}

private struct ManagementHelpOverlay: View {
    private let tooltipWidth: CGFloat = 260
    private let estimatedTooltipHeight: CGFloat = 76
    private let margin: CGFloat = 10

    let presentation: ManagementHelpPresentation

    var body: some View {
        GeometryReader { proxy in
            ManagementHelpPopover(help: presentation.help)
                .position(position(in: proxy.size))
                .allowsHitTesting(false)
        }
    }

    private func position(in size: CGSize) -> CGPoint {
        let frame = presentation.anchorFrame
        let leftX = frame.minX - margin - tooltipWidth / 2
        let rightX = frame.maxX + margin + tooltipWidth / 2
        let unclampedX = leftX >= margin + tooltipWidth / 2 ? leftX : rightX
        let x = min(
            max(unclampedX, margin + tooltipWidth / 2),
            max(margin + tooltipWidth / 2, size.width - margin - tooltipWidth / 2)
        )
        let y = min(
            max(frame.midY, margin + estimatedTooltipHeight / 2),
            max(margin + estimatedTooltipHeight / 2, size.height - margin - estimatedTooltipHeight / 2)
        )

        return CGPoint(x: x, y: y)
    }
}

private struct ManagementHelpPopover: View {
    let help: ManagementHelp

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(help.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
            Text(help.message)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(width: 260, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(AppTheme.line, lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.12), radius: 10, x: 0, y: 4)
    }
}

private struct InventoryRecordRow: View {
    let record: LocalPackageRecord
    let check: InventoryUpdateCheck?
    let isSelected: Bool
    let isBusy: Bool
    let isActiveOperation: Bool
    let canCancelOperation: Bool
    let onSelect: () -> Void
    let onUpdate: () -> Void
    let onCancelOperation: () -> Void
    let onEdit: () -> Void
    let onUninstall: () -> Void
    let onDelete: () -> Void
    let onShowManagementHelp: (ManagementHelp, CGRect) -> Void
    let onHideManagementHelp: (ManagementHelp) -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(record.name)
                        .font(.system(.body, design: .monospaced).weight(.semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(record.resolvedURL ?? record.sourcePath)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .frame(minWidth: 230, maxWidth: .infinity, alignment: .leading)

                InventoryVersionStatus(record: record, check: check)
                    .frame(width: 175, alignment: .leading)

                UsagePreview(record: record)
                    .frame(width: 180, alignment: .leading)

                HStack(spacing: 6) {
                    if isActiveOperation && canCancelOperation {
                        IconManagementButton(
                            systemImage: "xmark.circle",
                            title: "取消",
                            helpText: "中断当前包管理命令。",
                            role: .cancel,
                            action: onCancelOperation
                        )
                    } else {
                        IconManagementButton(
                            systemImage: "arrow.up.circle",
                            title: ManagementHelp.update.title,
                            helpText: ManagementHelp.update.message,
                            isDisabled: !isUpdateAvailable || isBusy,
                            onHoverHelp: { updateManagementHelp(.update, isHovering: $0, anchorFrame: $1) },
                            action: onUpdate
                        )
                    }
                    IconManagementButton(
                        systemImage: "pencil",
                        title: ManagementHelp.edit.title,
                        helpText: ManagementHelp.edit.message,
                        onHoverHelp: { updateManagementHelp(.edit, isHovering: $0, anchorFrame: $1) },
                        action: onEdit
                    )
                    IconManagementButton(
                        systemImage: "minus.circle",
                        title: ManagementHelp.uninstall.title,
                        helpText: ManagementHelp.uninstall.message,
                        role: .destructive,
                        isDisabled: isBusy,
                        onHoverHelp: { updateManagementHelp(.uninstall, isHovering: $0, anchorFrame: $1) },
                        action: onUninstall
                    )
                    IconManagementButton(
                        systemImage: "trash",
                        title: ManagementHelp.delete.title,
                        helpText: ManagementHelp.delete.message,
                        role: .destructive,
                        onHoverHelp: { updateManagementHelp(.delete, isHovering: $0, anchorFrame: $1) },
                        action: onDelete
                    )
                }
                .frame(width: 150, alignment: .trailing)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(isSelected ? AppTheme.accentSoft : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var isUpdateAvailable: Bool {
        record.canUpdateToLatestThroughPackageManager
            && (check?.isUpdateAvailable(currentVersion: record.version) ?? false)
    }

    private func updateManagementHelp(_ help: ManagementHelp, isHovering: Bool, anchorFrame: CGRect) {
        if isHovering {
            onShowManagementHelp(help, anchorFrame)
        } else {
            onHideManagementHelp(help)
        }
    }
}

private struct InventoryVersionStatus: View {
    let record: LocalPackageRecord
    let check: InventoryUpdateCheck?

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Circle()
                .fill(statusColor)
                .frame(width: 9, height: 9)
                .padding(.top, 4)

            VStack(alignment: .leading, spacing: 4) {
                Text(record.version)
                    .font(.system(.caption, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(statusText)
                    .font(.caption2)
                    .foregroundStyle(statusColor)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
    }

    private var statusColor: Color {
        if record.source == .manifestDeclaration {
            return AppTheme.danger
        }

        guard let check else {
            return .secondary
        }

        if check.isUpdateAvailable(currentVersion: record.version) {
            return record.canUpdateToLatestThroughPackageManager ? AppTheme.warning : .secondary
        }

        return AppTheme.accent
    }

    private var statusText: String {
        if record.source == .manifestDeclaration {
            return "不可用"
        }

        guard let check else {
            return "未检测"
        }

        if check.isUpdateAvailable(currentVersion: record.version) {
            if !record.canUpdateToLatestThroughPackageManager {
                return "随依赖更新 \(check.latestVersion)"
            }
            return "可更新 \(check.latestVersion)"
        }

        return "最新版"
    }
}

private struct UsagePreview: View {
    let record: LocalPackageRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if record.usedBy.isEmpty {
                Text("全局安装")
                    .foregroundStyle(.secondary)
            } else {
                Text(record.usedBy[0].displayName)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if record.usedBy.count > 1 {
                    Text("另有 \(record.usedBy.count - 1) 处")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .font(.caption)
    }
}

private struct SourceBadge: View {
    let source: LocalPackageSource

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(source.displayColor)
                .frame(width: 8, height: 8)
            Text(source.displayName)
                .lineLimit(1)
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(source.displayColor)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(source.displayColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct InventoryInspector: View {
    let record: LocalPackageRecord?
    let warnings: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let record {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("包详情")
                                .font(.headline)
                            Text(record.name)
                                .font(.system(size: 20, weight: .semibold, design: .monospaced))
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                            SourceBadge(source: record.source)
                        }

                        InspectorField(title: "软件包ID", value: record.packageID)
                        InspectorField(title: "版本", value: record.version)
                        InspectorField(title: "来源路径", value: record.sourcePath)
                        InspectorField(title: "远程来源", value: record.resolvedURL ?? "未记录")

                        VStack(alignment: .leading, spacing: 10) {
                            Text("用在哪些地方")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)

                            if record.usedBy.isEmpty {
                                Text("全局安装，未关联到具体项目声明。")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                            } else {
                                ForEach(record.usedBy, id: \.self) { usage in
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(usage.displayName)
                                            .font(.callout.weight(.semibold))
                                        Text(usage.projectPath)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                            .truncationMode(.middle)
                                    }
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(AppTheme.canvas, in: RoundedRectangle(cornerRadius: 8))
                                }
                            }
                        }

                        if !warnings.isEmpty {
                            WarningPanel(warnings: warnings)
                        }
                    }
                    .padding(18)
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Image(systemName: "sidebar.right")
                        .font(.system(size: 28))
                        .foregroundStyle(.secondary)
                    Text("选择一条包记录")
                        .font(.headline)
                    Text("这里会显示版本、来源路径和使用位置。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .padding(18)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .background(AppTheme.canvas)
    }
}

private struct InspectorField: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .lineLimit(6)
                .truncationMode(.middle)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct WarningPanel: View {
    let warnings: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("扫描提示", systemImage: "exclamationmark.triangle.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.warning)

            ForEach(Array(warnings.prefix(3).enumerated()), id: \.offset) { _, warning in
                Text(warning)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
        }
        .padding(12)
        .background(AppTheme.warning.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }
}
