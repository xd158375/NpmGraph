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
                InventoryFilterBar(
                    searchText: $viewModel.inventorySearchText,
                    selectedSource: $viewModel.selectedInventorySource,
                    totalCount: snapshot.records.count,
                    sourceCounts: viewModel.inventorySourceCounts,
                    onClear: viewModel.clearInventoryFilters
                )
                Divider()
                HStack(spacing: 0) {
                    InventoryRecordList(
                        records: viewModel.filteredInventoryRecords,
                        selectedID: $viewModel.selectedInventoryRecordID
                    )

                    Divider()

                    InventoryInspector(record: viewModel.selectedInventoryRecord, warnings: snapshot.warnings)
                        .frame(width: 360)
                }
            }
        } else {
            EmptySurfaceView(
                systemImage: "shippingbox",
                title: "扫描本机 NPM 包",
                message: "读取本机项目和全局 npm 安装目录，生成包名称、ID、版本、来源和使用位置清单。",
                primaryTitle: "扫描个人目录",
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

private struct InventoryLoadingView: View {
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
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 7) {
                Text("资产概览")
                    .font(.headline)
                Text(snapshot.rootURL.path)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(minWidth: 260, maxWidth: .infinity, alignment: .leading)

            MetricBlock(title: "项目", value: "\(snapshot.projectCount)")
            MetricBlock(title: "包记录", value: "\(snapshot.records.count)")
            MetricBlock(title: "已安装", value: "\(snapshot.installedPackageCount)")

            VStack(alignment: .leading, spacing: 7) {
                Text("来源分布")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(LocalPackageSource.allCases, id: \.self) { source in
                            SourceToken(source: source, count: sourceCounts[source, default: 0])
                        }
                    }
                }
            }
            .frame(width: 310, alignment: .leading)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
        .background(AppTheme.panel)
    }
}

private struct SourceToken: View {
    let source: LocalPackageSource
    let count: Int

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(source.displayColor)
                .frame(width: 7, height: 7)
            Text(source.displayName)
            Text("\(count)")
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(source.displayColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct InventoryFilterBar: View {
    @Binding var searchText: String
    @Binding var selectedSource: LocalPackageSource?
    let totalCount: Int
    let sourceCounts: [LocalPackageSource: Int]
    let onClear: () -> Void

    var body: some View {
        let hasActiveFilter = !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || selectedSource != nil

        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("搜索")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("包名、ID、版本、来源或使用位置", text: $searchText)
                        .textFieldStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(AppTheme.panel, in: RoundedRectangle(cornerRadius: 8))
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(AppTheme.line, lineWidth: 1)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("来源")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        SourceFilterChip(
                            title: "全部",
                            count: totalCount,
                            isSelected: selectedSource == nil,
                            color: AppTheme.accent
                        ) {
                            selectedSource = nil
                        }

                        ForEach(LocalPackageSource.allCases, id: \.self) { source in
                            SourceFilterChip(
                                title: source.displayName,
                                count: sourceCounts[source, default: 0],
                                isSelected: selectedSource == source,
                                color: source.displayColor
                            ) {
                                selectedSource = source
                            }
                        }
                    }
                }
            }
            .frame(width: 430)

            Button(action: onClear) {
                Image(systemName: "xmark.circle")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(PressableButtonStyle())
            .disabled(!hasActiveFilter)
            .opacity(hasActiveFilter ? 1 : 0.38)
            .help("清除筛选")
            .padding(.top, 19)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(AppTheme.canvas)
    }
}

private struct InventoryRecordList: View {
    let records: [LocalPackageRecord]
    @Binding var selectedID: LocalPackageRecord.ID?
    @State private var expandedGroupIDs: Set<String> = []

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
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(groups) { group in
                            InventoryGroupSection(
                                group: group,
                                selectedID: $selectedID,
                                isExpanded: expandedGroupIDs.contains(group.id),
                                onToggle: {
                                    if expandedGroupIDs.contains(group.id) {
                                        expandedGroupIDs.remove(group.id)
                                    } else {
                                        expandedGroupIDs.insert(group.id)
                                    }
                                }
                            ) {
                                selectedID = $0.id
                            }
                            Divider()
                        }
                    }
                }
                .background(AppTheme.panel)
            }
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
    @Binding var selectedID: LocalPackageRecord.ID?
    let isExpanded: Bool
    let onToggle: () -> Void
    let onSelect: (LocalPackageRecord) -> Void

    var body: some View {
        VStack(spacing: 0) {
            Button(action: onToggle) {
                HStack(spacing: 12) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 14)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text(group.title)
                                .font(.callout.weight(.semibold))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            SourceBadge(source: group.source)
                            Text("\(group.records.count) 个包")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(group.source.displayColor)
                                .monospacedDigit()
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(group.source.displayColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
                        }

                        Text(group.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }

                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(isExpanded ? AppTheme.canvas : AppTheme.panel)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                VStack(spacing: 0) {
                    InventoryPackageHeaderRow()
                    Divider()
                    ForEach(group.records) { record in
                        InventoryRecordRow(
                            record: record,
                            isSelected: selectedID == record.id
                        ) {
                            onSelect(record)
                        }
                        Divider()
                    }
                }
                .padding(.leading, 26)
                .background(AppTheme.panel)
            }
        }
    }
}

private struct InventoryPackageHeaderRow: View {
    var body: some View {
        HStack(spacing: 12) {
            Text("软件包")
                .frame(minWidth: 230, maxWidth: .infinity, alignment: .leading)
            Text("ID / 版本")
                .frame(width: 210, alignment: .leading)
            Text("来源")
                .frame(width: 108, alignment: .leading)
            Text("使用位置")
                .frame(width: 180, alignment: .leading)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(AppTheme.panel)
    }
}

private struct InventoryRecordRow: View {
    let record: LocalPackageRecord
    let isSelected: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack(alignment: .top, spacing: 12) {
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

                VStack(alignment: .leading, spacing: 4) {
                    Text(record.packageID)
                        .font(.system(.caption, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(record.version)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(width: 210, alignment: .leading)

                SourceBadge(source: record.source)
                    .frame(width: 108, alignment: .leading)

                UsagePreview(record: record)
                    .frame(width: 180, alignment: .leading)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(isSelected ? AppTheme.accentSoft : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
