import AppKit
import SwiftUI
import NpmGraphCore

struct ContentView: View {
    @StateObject private var viewModel = AppViewModel()

    var body: some View {
        HStack(spacing: 0) {
            AppSidebar(
                selectedSection: $viewModel.selectedSection,
                project: viewModel.project,
                snapshot: viewModel.inventorySnapshot,
                isBusy: viewModel.isBusy
            )

            Divider()

            VStack(spacing: 0) {
                WorkspaceHeader(
                    section: viewModel.selectedSection,
                    isBusy: viewModel.isBusy,
                    onScanFolder: openInventoryRoot,
                    onScanHome: scanHomeDirectory,
                    onOpenProject: openProject,
                    onRefreshProject: refreshStatus
                )

                Divider()

                Group {
                    switch viewModel.selectedSection {
                    case .inventory:
                        InventoryWorkspace(viewModel: viewModel, onScanFolder: openInventoryRoot)
                    case .project:
                        ProjectWorkspace(viewModel: viewModel, onOpenProject: openProject)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                StatusStrip(
                    message: viewModel.statusMessage,
                    errorMessage: viewModel.errorMessage,
                    isBusy: viewModel.isBusy,
                    canCancel: viewModel.canCancelInventoryOperation,
                    onCancel: viewModel.cancelInventoryOperation
                )
            }
        }
        .background(AppTheme.canvas)
    }

    private func openProject() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "打开"
        panel.message = "选择含 package.json 的项目目录"

        guard panel.runModal() == .OK, let url = panel.url else {
            return
        }

        viewModel.loadProject(at: url)
        Task {
            await viewModel.refreshOutdatedStatus()
        }
    }

    private func refreshStatus() {
        Task {
            await viewModel.refreshOutdatedStatus()
        }
    }

    private func openInventoryRoot() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "扫描"
        panel.message = "选择要扫描的目录"

        guard panel.runModal() == .OK, let url = panel.url else {
            return
        }

        Task {
            await viewModel.scanInventory(at: url)
        }
    }

    private func scanHomeDirectory() {
        Task {
            await viewModel.scanInventory(at: FileManager.default.homeDirectoryForCurrentUser)
        }
    }
}

private struct AppSidebar: View {
    @Binding var selectedSection: AppSection
    let project: NpmProject?
    let snapshot: LocalInventorySnapshot?
    let isBusy: Bool

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(AppTheme.accent)
                Image(systemName: "shippingbox.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 42, height: 42)
            .padding(.top, 16)
            .help("NpmGraph")

            VStack(spacing: 10) {
                SidebarIconButton(
                    title: snapshot.map { "本机包清单，\($0.records.count) 条记录" } ?? "本机包清单",
                    icon: "list.bullet.rectangle",
                    isSelected: selectedSection == .inventory
                ) {
                    selectedSection = .inventory
                }

                SidebarIconButton(
                    title: project.map { "项目依赖图，\($0.name)" } ?? "项目依赖图",
                    icon: "point.3.connected.trianglepath.dotted",
                    isSelected: selectedSection == .project
                ) {
                    selectedSection = .project
                }
            }

            Spacer()

            if isBusy {
                ActivityBar()
                    .frame(width: 34, height: 8)
                    .padding(.bottom, 14)
                    .help("正在处理")
            }
        }
        .padding(.horizontal, 10)
        .frame(width: 76)
        .background(AppTheme.rail)
    }
}

private struct SidebarIconButton: View {
    let title: String
    let icon: String
    var isSelected = false
    var isDisabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 0) {
                Capsule()
                    .fill(isSelected ? AppTheme.accent : Color.clear)
                    .frame(width: 3, height: 20)

                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(isSelected ? AppTheme.accent : .secondary)
                    .frame(width: 41, height: 40)
            }
            .frame(width: 44, height: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .disabled(isDisabled)
        .help(title)
    }
}

private struct WorkspaceHeader: View {
    let section: AppSection
    let isBusy: Bool
    let onScanFolder: () -> Void
    let onScanHome: () -> Void
    let onOpenProject: () -> Void
    let onRefreshProject: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(section.title)
                    .font(.system(size: 22, weight: .semibold))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if section == .inventory {
                SecondaryActionButton(title: "扫描目录", systemImage: "magnifyingglass", action: onScanFolder)
                    .disabled(isBusy)
                PrimaryActionButton(title: "扫描代码目录", systemImage: "house", action: onScanHome)
                    .disabled(isBusy)
            } else {
                SecondaryActionButton(title: "刷新状态", systemImage: "arrow.clockwise", action: onRefreshProject)
                    .disabled(isBusy)
                PrimaryActionButton(title: "打开项目", systemImage: "folder", action: onOpenProject)
                    .disabled(isBusy)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 10)
        .background(AppTheme.panel)
    }

    private var subtitle: String {
        switch section {
        case .inventory:
            "扫描本机安装包、项目引用和全局 npm 目录。"
        case .project:
            "查看单个项目的一层依赖关系与版本状态。"
        }
    }
}
