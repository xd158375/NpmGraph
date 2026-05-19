import Foundation
import NpmGraphCore

enum AppSection: String, CaseIterable {
    case inventory
    case project

    var title: String {
        switch self {
        case .inventory: "本机包清单"
        case .project: "项目依赖图"
        }
    }
}

@MainActor
final class AppViewModel: ObservableObject {
    @Published var selectedSection: AppSection = .inventory
    @Published private(set) var project: NpmProject?
    @Published var selectedType: DependencyType?
    @Published private(set) var inventorySnapshot: LocalInventorySnapshot?
    @Published var inventorySearchText = ""
    @Published var selectedInventorySource: LocalPackageSource?
    @Published var selectedInventoryRecordID: LocalPackageRecord.ID?
    @Published private(set) var isChecking = false
    @Published private(set) var isScanningInventory = false
    @Published private(set) var statusMessage = "选择一个含 package.json 的项目目录。"
    @Published private(set) var errorMessage: String?

    private let projectLoader: ProjectLoader
    private let outdatedService: OutdatedService
    private let inventoryScanner: LocalNpmInventoryScanner

    init(
        projectLoader: ProjectLoader = ProjectLoader(),
        outdatedService: OutdatedService = OutdatedService(),
        inventoryScanner: LocalNpmInventoryScanner = LocalNpmInventoryScanner()
    ) {
        self.projectLoader = projectLoader
        self.outdatedService = outdatedService
        self.inventoryScanner = inventoryScanner
    }

    var isBusy: Bool {
        isChecking || isScanningInventory
    }

    var filteredDependencies: [PackageDependency] {
        guard let selectedType else {
            return project?.dependencies ?? []
        }
        return project?.dependencies.filter { $0.type == selectedType } ?? []
    }

    var dependencyCounts: [DependencyType: Int] {
        Dictionary(grouping: project?.dependencies ?? [], by: \.type)
            .mapValues(\.count)
    }

    var filteredInventoryRecords: [LocalPackageRecord] {
        let records = inventorySnapshot?.records ?? []
        let sourceFiltered = selectedInventorySource.map { source in
            records.filter { $0.source == source }
        } ?? records

        let search = inventorySearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !search.isEmpty else {
            return sourceFiltered
        }

        return sourceFiltered.filter { record in
            record.name.localizedCaseInsensitiveContains(search)
                || record.packageID.localizedCaseInsensitiveContains(search)
                || record.version.localizedCaseInsensitiveContains(search)
                || record.sourcePath.localizedCaseInsensitiveContains(search)
                || (record.resolvedURL?.localizedCaseInsensitiveContains(search) ?? false)
                || record.usedBy.contains {
                    $0.projectName.localizedCaseInsensitiveContains(search)
                        || $0.projectPath.localizedCaseInsensitiveContains(search)
                }
        }
    }

    var inventorySourceCounts: [LocalPackageSource: Int] {
        Dictionary(grouping: inventorySnapshot?.records ?? [], by: \.source)
            .mapValues(\.count)
    }

    var selectedInventoryRecord: LocalPackageRecord? {
        guard let selectedInventoryRecordID else { return nil }
        return filteredInventoryRecords.first { $0.id == selectedInventoryRecordID }
    }

    func loadProject(at directoryURL: URL) {
        do {
            var loadedProject = try projectLoader.loadProject(at: directoryURL)
            loadedProject.dependencies = loadedProject.dependencies.map { dependency in
                var dependency = dependency
                dependency.status = .unknown
                return dependency
            }
            project = loadedProject
            selectedType = nil
            selectedSection = .project
            errorMessage = nil
            statusMessage = "已打开 \(loadedProject.name)，正在检查依赖状态..."
        } catch {
            project = nil
            selectedType = nil
            errorMessage = localizedMessage(for: error)
            statusMessage = "项目读取失败。"
        }
    }

    func refreshOutdatedStatus() async {
        guard var project else {
            return
        }

        isChecking = true
        errorMessage = nil
        statusMessage = "正在运行 \(project.packageManager.displayName) outdated..."

        do {
            let outdated = try await outdatedService.check(project: project)
            project.dependencies = OutdatedService.applying(outdated, to: project.dependencies)
            self.project = project
            statusMessage = outdated.isEmpty ? "依赖状态已检查：没有发现可更新依赖。" : "依赖状态已检查：发现 \(outdated.count) 个可更新依赖。"
        } catch {
            errorMessage = localizedMessage(for: error)
            statusMessage = "依赖状态检查失败，本地依赖信息仍可查看。"
        }

        isChecking = false
    }

    func scanInventory(at rootURL: URL, includeGlobal: Bool = true) async {
        isScanningInventory = true
        selectedSection = .inventory
        errorMessage = nil
        statusMessage = "正在扫描 \(rootURL.path)..."

        let snapshot = await inventoryScanner.scan(rootURL: rootURL, includeGlobal: includeGlobal)
        inventorySnapshot = snapshot
        selectedInventorySource = nil
        inventorySearchText = ""
        selectedInventoryRecordID = nil

        if let warning = snapshot.warnings.first {
            errorMessage = warning
        }

        let warningSuffix = snapshot.warnings.isEmpty ? "" : "，有 \(snapshot.warnings.count) 条提示"
        statusMessage = "扫描完成：发现 \(snapshot.projectCount) 个项目、\(snapshot.records.count) 条包记录\(warningSuffix)。"
        isScanningInventory = false
    }

    func clearInventoryFilters() {
        inventorySearchText = ""
        selectedInventorySource = nil
        selectedInventoryRecordID = nil
    }

    private func localizedMessage(for error: Error) -> String {
        if let localizedError = error as? LocalizedError,
           let description = localizedError.errorDescription {
            return description
        }
        return error.localizedDescription
    }
}
