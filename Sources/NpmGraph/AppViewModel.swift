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

struct InventoryManagementTarget: Identifiable, Equatable {
    let id: String
    let title: String
    let subtitle: String
    let target: PackageInventoryTarget
}

struct InventoryUpdateCheck: Equatable {
    let latestVersion: String
    let checkedAt: Date

    func isUpdateAvailable(currentVersion: String) -> Bool {
        !latestVersion.isEmpty && latestVersion != currentVersion
    }
}

extension LocalPackageRecord {
    var canUpdateToLatestThroughPackageManager: Bool {
        switch source {
        case .globalInstall:
            true
        case .projectInstall:
            usedBy.contains { $0.dependencyType != nil }
        case .manifestDeclaration:
            false
        }
    }
}

private struct InventoryRecordReference {
    let name: String
    let source: LocalPackageSource
    let sourcePath: String

    init(_ record: LocalPackageRecord) {
        name = record.name
        source = record.source
        sourcePath = record.sourcePath
    }

    func matches(_ record: LocalPackageRecord) -> Bool {
        record.name == name
            && record.source == source
            && record.sourcePath == sourcePath
    }
}

@MainActor
final class AppViewModel: ObservableObject {
    @Published var selectedSection: AppSection = .inventory
    @Published private(set) var project: NpmProject?
    @Published var selectedType: DependencyType?
    @Published var dependencySearchText = ""
    @Published var selectedDependencyID: PackageDependency.ID?
    @Published private(set) var inventorySnapshot: LocalInventorySnapshot?
    @Published var inventorySearchText = ""
    @Published var selectedInventorySource: LocalPackageSource?
    @Published var selectedInventoryRecordID: LocalPackageRecord.ID?
    @Published private(set) var inventoryUpdateChecks: [LocalPackageRecord.ID: InventoryUpdateCheck] = [:]
    @Published private(set) var isChecking = false
    @Published private(set) var isScanningInventory = false
    @Published private(set) var isManagingInventory = false
    @Published private(set) var canCancelInventoryOperation = false
    @Published private(set) var activeInventoryOperationRecordID: LocalPackageRecord.ID?
    @Published private(set) var statusMessage = "选择一个含 package.json 的项目目录。"
    @Published private(set) var errorMessage: String?

    private let projectLoader: ProjectLoader
    private let manifestEditor: PackageManifestEditor
    private let inventoryManager: PackageInventoryManager
    private let outdatedService: OutdatedService
    private let inventoryScanner: LocalNpmInventoryScanner
    private var inventoryOperationTask: Task<Result<Void, Error>, Never>?

    init(
        projectLoader: ProjectLoader = ProjectLoader(),
        manifestEditor: PackageManifestEditor = PackageManifestEditor(),
        inventoryManager: PackageInventoryManager = PackageInventoryManager(),
        outdatedService: OutdatedService = OutdatedService(),
        inventoryScanner: LocalNpmInventoryScanner = LocalNpmInventoryScanner()
    ) {
        self.projectLoader = projectLoader
        self.manifestEditor = manifestEditor
        self.inventoryManager = inventoryManager
        self.outdatedService = outdatedService
        self.inventoryScanner = inventoryScanner
    }

    var isBusy: Bool {
        isChecking || isScanningInventory || isManagingInventory
    }

    var filteredDependencies: [PackageDependency] {
        let typeFiltered = if let selectedType {
            project?.dependencies.filter { $0.type == selectedType } ?? []
        } else {
            project?.dependencies ?? []
        }

        let search = dependencySearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !search.isEmpty else {
            return typeFiltered
        }

        return typeFiltered.filter { dependency in
            dependency.name.localizedCaseInsensitiveContains(search)
                || dependency.declaredVersion.localizedCaseInsensitiveContains(search)
                || dependency.type.displayName.localizedCaseInsensitiveContains(search)
                || dependency.type.shortName.localizedCaseInsensitiveContains(search)
                || dependency.status.displayName.localizedCaseInsensitiveContains(search)
        }
    }

    var dependencyCounts: [DependencyType: Int] {
        Dictionary(grouping: project?.dependencies ?? [], by: \.type)
            .mapValues(\.count)
    }

    var selectedDependency: PackageDependency? {
        guard let selectedDependencyID else { return nil }
        return project?.dependencies.first { $0.id == selectedDependencyID }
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

    var managementTargets: [InventoryManagementTarget] {
        guard let snapshot = inventorySnapshot else { return [] }

        var targets: [InventoryManagementTarget] = []
        var seen = Set<String>()

        func appendProject(name: String, path: String) {
            let directoryURL = URL(fileURLWithPath: path)
            let id = "project|\(directoryURL.standardizedFileURL.path)"
            guard !seen.contains(id) else { return }
            seen.insert(id)
            targets.append(InventoryManagementTarget(
                id: id,
                title: name,
                subtitle: path,
                target: .project(
                    directoryURL: directoryURL,
                    packageManager: PackageManager.detect(in: directoryURL)
                )
            ))
        }

        for record in snapshot.records {
            for usage in record.usedBy {
                appendProject(name: usage.projectName, path: usage.projectPath)
            }

            if record.source == .projectInstall, record.usedBy.isEmpty {
                appendProject(
                    name: URL(fileURLWithPath: record.sourcePath).lastPathComponent,
                    path: record.sourcePath
                )
            }
        }

        if let globalRootURL = snapshot.globalRootURL {
            let id = "global|\(globalRootURL.standardizedFileURL.path)"
            if !seen.contains(id) {
                targets.append(InventoryManagementTarget(
                    id: id,
                    title: "全局 npm",
                    subtitle: globalRootURL.path,
                    target: .global(nodeModulesURL: globalRootURL)
                ))
            }
        }

        return targets.sorted {
            if $0.title == "全局 npm" { return false }
            if $1.title == "全局 npm" { return true }
            return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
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
            dependencySearchText = ""
            selectedDependencyID = nil
            selectedSection = .project
            errorMessage = nil
            statusMessage = "已打开 \(loadedProject.name)，正在检查依赖状态..."
        } catch {
            project = nil
            selectedType = nil
            dependencySearchText = ""
            selectedDependencyID = nil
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

    @discardableResult
    func addDependency(name: String, version: String, type: DependencyType) -> Bool {
        guard let project else {
            errorMessage = "请先打开一个项目。"
            return false
        }

        let dependency = PackageDependency(name: name, declaredVersion: version, type: type)
        do {
            try manifestEditor.addDependency(dependency, to: project.directoryURL)
            reloadProjectAfterManifestEdit(selecting: dependency.id)
            if selectedType != nil {
                selectedType = dependency.type
            }
            statusMessage = "已新增 \(dependency.name)，可刷新状态重新检查版本。"
            errorMessage = nil
            return true
        } catch {
            errorMessage = localizedMessage(for: error)
            statusMessage = "新增依赖失败。"
            return false
        }
    }

    @discardableResult
    func updateDependency(
        _ originalDependency: PackageDependency,
        name: String,
        version: String,
        type: DependencyType
    ) -> Bool {
        guard let project else {
            errorMessage = "请先打开一个项目。"
            return false
        }

        let updatedDependency = PackageDependency(name: name, declaredVersion: version, type: type)
        do {
            try manifestEditor.updateDependency(
                originalName: originalDependency.name,
                originalType: originalDependency.type,
                with: updatedDependency,
                in: project.directoryURL
            )
            reloadProjectAfterManifestEdit(selecting: updatedDependency.id)
            if selectedType != nil {
                selectedType = updatedDependency.type
            }
            statusMessage = "已更新 \(updatedDependency.name)，可刷新状态重新检查版本。"
            errorMessage = nil
            return true
        } catch {
            errorMessage = localizedMessage(for: error)
            statusMessage = "更新依赖失败。"
            return false
        }
    }

    func updateProjectDependencyToLatest(_ dependency: PackageDependency) async -> Bool {
        guard let project else {
            errorMessage = "请先打开一个项目。"
            return false
        }

        isManagingInventory = true
        errorMessage = nil
        statusMessage = "正在更新 \(dependency.name) 到最新版本..."

        do {
            try await inventoryManager.updateToLatest(
                name: dependency.name,
                dependencyType: dependency.type,
                target: .project(
                    directoryURL: project.directoryURL,
                    packageManager: project.packageManager
                )
            )
            reloadProjectAfterManifestEdit(selecting: dependency.id)
            statusMessage = "已更新 \(dependency.name)，正在重新检查依赖状态..."
            isManagingInventory = false
            await refreshOutdatedStatus()
            return true
        } catch {
            errorMessage = localizedMessage(for: error)
            statusMessage = "更新失败。"
            isManagingInventory = false
            return false
        }
    }

    @discardableResult
    func removeDependency(_ dependency: PackageDependency) -> Bool {
        guard let project else {
            errorMessage = "请先打开一个项目。"
            return false
        }

        do {
            try manifestEditor.removeDependency(
                name: dependency.name,
                type: dependency.type,
                from: project.directoryURL
            )
            reloadProjectAfterManifestEdit(selecting: nil)
            statusMessage = "已删除 \(dependency.name)，可刷新状态重新检查版本。"
            errorMessage = nil
            return true
        } catch {
            errorMessage = localizedMessage(for: error)
            statusMessage = "删除依赖失败。"
            return false
        }
    }

    @discardableResult
    func addInventoryDependency(
        name: String,
        version: String,
        type: DependencyType,
        projectPath: String,
        projectName: String
    ) -> Bool {
        let dependency = PackageDependency(name: name, declaredVersion: version, type: type)
        do {
            try manifestEditor.addDependency(dependency, to: URL(fileURLWithPath: projectPath))
            reloadOpenProjectIfNeeded(projectPath: projectPath, selecting: dependency.id)
            statusMessage = "已在 \(projectName) 中新增 \(dependency.name)。"
            errorMessage = nil
            return true
        } catch {
            errorMessage = localizedMessage(for: error)
            statusMessage = "新增依赖失败。"
            return false
        }
    }

    @discardableResult
    func updateInventoryDependency(
        record: LocalPackageRecord,
        usage: LocalPackageUsage,
        name: String,
        version: String,
        type: DependencyType
    ) -> Bool {
        guard let originalType = usage.dependencyType else {
            errorMessage = "这条记录不是 package.json 中的直接依赖声明。"
            return false
        }

        let updatedDependency = PackageDependency(name: name, declaredVersion: version, type: type)
        do {
            try manifestEditor.updateDependency(
                originalName: record.name,
                originalType: originalType,
                with: updatedDependency,
                in: URL(fileURLWithPath: usage.projectPath)
            )
            reloadOpenProjectIfNeeded(projectPath: usage.projectPath, selecting: updatedDependency.id)
            statusMessage = "已更新 \(usage.projectName) 中的 \(updatedDependency.name)。"
            errorMessage = nil
            return true
        } catch {
            errorMessage = localizedMessage(for: error)
            statusMessage = "更新依赖失败。"
            return false
        }
    }

    @discardableResult
    func removeInventoryDependency(record: LocalPackageRecord, usage: LocalPackageUsage) -> Bool {
        guard let dependencyType = usage.dependencyType else {
            errorMessage = "这条记录不是 package.json 中的直接依赖声明。"
            return false
        }

        do {
            try manifestEditor.removeDependency(
                name: record.name,
                type: dependencyType,
                from: URL(fileURLWithPath: usage.projectPath)
            )
            reloadOpenProjectIfNeeded(projectPath: usage.projectPath, selecting: nil)
            statusMessage = "已从 \(usage.projectName) 中删除 \(record.name)。"
            errorMessage = nil
            return true
        } catch {
            errorMessage = localizedMessage(for: error)
            statusMessage = "删除依赖失败。"
            return false
        }
    }

    func scanInventory(at rootURL: URL, includeGlobal: Bool = true, preservingUpdateChecks: Bool = false) async {
        isScanningInventory = true
        selectedSection = .inventory
        errorMessage = nil
        statusMessage = "正在扫描 \(rootURL.path)..."

        let previousUpdateChecks = preservingUpdateChecks ? inventoryUpdateChecks : [:]
        let snapshot = await inventoryScanner.scan(rootURL: rootURL, includeGlobal: includeGlobal)
        inventorySnapshot = snapshot
        selectedInventorySource = nil
        inventorySearchText = ""
        selectedInventoryRecordID = nil
        inventoryUpdateChecks = preservedUpdateChecks(previousUpdateChecks, for: snapshot.records)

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

    func rescanCurrentInventory(rechecking record: LocalPackageRecord? = nil) async {
        guard let inventorySnapshot else { return }
        let reference = record.map(InventoryRecordReference.init)
        await scanInventory(
            at: inventorySnapshot.rootURL,
            includeGlobal: inventorySnapshot.globalRootURL != nil,
            preservingUpdateChecks: true
        )

        guard let reference, let refreshedSnapshot = self.inventorySnapshot else { return }
        let refreshedRecords = refreshedSnapshot.records.filter(reference.matches)
        if !refreshedRecords.isEmpty {
            selectedInventoryRecordID = refreshedRecords.first?.id
            _ = await checkInventoryUpdates(records: refreshedRecords)
        }
    }

    private func preservedUpdateChecks(
        _ checks: [LocalPackageRecord.ID: InventoryUpdateCheck],
        for records: [LocalPackageRecord]
    ) -> [LocalPackageRecord.ID: InventoryUpdateCheck] {
        let recordIDs = Set(records.map(\.id))
        return checks.filter { recordIDs.contains($0.key) }
    }

    func installInventoryPackage(commandLine: String, target: InventoryManagementTarget) async -> Bool {
        let commandLine = commandLine.trimmingCharacters(in: .whitespacesAndNewlines)
        return await runInventoryManagement(status: "正在执行 \(commandLine)...", failureStatus: "安装失败。") {
            try await self.inventoryManager.install(commandLine: commandLine, target: target.target)
            self.statusMessage = "已在 \(target.title) 执行 \(commandLine)。"
        }
    }

    func checkInventoryUpdates(records: [LocalPackageRecord]) async -> Bool {
        let uniqueRecords = Array(Dictionary(grouping: records, by: \.id).compactMap { $0.value.first })
        guard !uniqueRecords.isEmpty else { return false }

        isManagingInventory = true
        errorMessage = nil
        statusMessage = "正在检测 \(uniqueRecords.count) 个包的最新版本..."

        var successCount = 0
        var updateCount = 0
        var firstError: String?

        for record in uniqueRecords {
            do {
                let latest = try await inventoryManager.latestVersion(
                    for: record.name,
                    workingDirectory: inventoryWorkingDirectory(for: record)
                )
                let check = InventoryUpdateCheck(latestVersion: latest, checkedAt: Date())
                inventoryUpdateChecks[record.id] = check
                successCount += 1
                if check.isUpdateAvailable(currentVersion: record.version),
                   record.canUpdateToLatestThroughPackageManager {
                    updateCount += 1
                }
            } catch {
                if firstError == nil {
                    firstError = localizedMessage(for: error)
                }
            }
        }

        if let firstError, successCount == 0 {
            errorMessage = firstError
            statusMessage = "版本检测失败。"
            isManagingInventory = false
            return false
        }

        errorMessage = firstError
        statusMessage = updateCount == 0 ? "版本检测完成：没有发现可更新包。" : "版本检测完成：发现 \(updateCount) 个可更新包。"
        isManagingInventory = false
        return true
    }

    func updateInventoryPackageToLatest(_ record: LocalPackageRecord) async -> Bool {
        await runInventoryManagement(status: "正在更新 \(record.name)...", failureStatus: "更新失败。", recordID: record.id) {
            try await self.inventoryManager.updateToLatest(
                name: record.name,
                dependencyType: self.primaryUsage(for: record)?.dependencyType,
                target: self.inventoryTarget(for: record)
            )
            self.statusMessage = "已更新 \(record.name)。"
        }
    }

    func uninstallInventoryPackage(_ record: LocalPackageRecord) async -> Bool {
        await runInventoryManagement(status: "正在卸载 \(record.name)...", failureStatus: "卸载失败。", recordID: record.id) {
            try await self.inventoryManager.uninstall(
                name: record.name,
                target: self.inventoryTarget(for: record)
            )
            self.statusMessage = "已卸载 \(record.name)。"
        }
    }

    func deleteInventoryPackageDirectly(_ record: LocalPackageRecord) -> Bool {
        do {
            if record.source == .manifestDeclaration, let usage = primaryUsage(for: record) {
                return removeInventoryDependency(record: record, usage: usage)
            }

            try inventoryManager.deleteInstalledPackage(record: record)
            statusMessage = "已直接删除 \(record.name) 的本地安装目录。"
            errorMessage = nil
            return true
        } catch {
            errorMessage = localizedMessage(for: error)
            statusMessage = "删除失败。"
            return false
        }
    }

    func updateInventoryPackageMetadata(
        record: LocalPackageRecord,
        name: String,
        version: String,
        resolvedURL: String?
    ) -> Bool {
        do {
            if record.source == .manifestDeclaration, let usage = primaryUsage(for: record) {
                return updateInventoryDependency(
                    record: record,
                    usage: usage,
                    name: name,
                    version: version,
                    type: usage.dependencyType ?? .production
                )
            }

            try inventoryManager.updateInstalledPackageMetadata(
                record: record,
                name: name,
                version: version,
                resolvedURL: resolvedURL
            )
            statusMessage = "已修改 \(record.name) 的本地包信息。"
            errorMessage = nil
            return true
        } catch {
            errorMessage = localizedMessage(for: error)
            statusMessage = "修改信息失败。"
            return false
        }
    }

    func cancelInventoryOperation() {
        guard let inventoryOperationTask else { return }
        statusMessage = "正在取消当前操作..."
        inventoryOperationTask.cancel()
    }

    private func reloadProjectAfterManifestEdit(selecting selectedID: PackageDependency.ID?) {
        guard let directoryURL = project?.directoryURL else { return }

        do {
            var loadedProject = try projectLoader.loadProject(at: directoryURL)
            loadedProject.dependencies = loadedProject.dependencies.map { dependency in
                var dependency = dependency
                dependency.status = .unknown
                return dependency
            }
            project = loadedProject
            selectedDependencyID = selectedID
        } catch {
            self.project = nil
            selectedDependencyID = nil
            errorMessage = localizedMessage(for: error)
            statusMessage = "项目重新读取失败。"
        }
    }

    private func reloadOpenProjectIfNeeded(projectPath: String, selecting selectedID: PackageDependency.ID?) {
        guard project?.directoryURL.standardizedFileURL.path == URL(fileURLWithPath: projectPath).standardizedFileURL.path else {
            return
        }

        reloadProjectAfterManifestEdit(selecting: selectedID)
    }

    private func primaryUsage(for record: LocalPackageRecord) -> LocalPackageUsage? {
        record.usedBy.first ?? (record.source == .projectInstall ? LocalPackageUsage(
            projectName: URL(fileURLWithPath: record.sourcePath).lastPathComponent,
            projectPath: record.sourcePath,
            dependencyType: nil
        ) : nil)
    }

    private func inventoryTarget(for record: LocalPackageRecord) -> PackageInventoryTarget {
        if record.source == .globalInstall {
            return .global(nodeModulesURL: URL(fileURLWithPath: record.sourcePath))
        }

        let projectPath = primaryUsage(for: record)?.projectPath ?? record.sourcePath
        let directoryURL = URL(fileURLWithPath: projectPath)
        return .project(directoryURL: directoryURL, packageManager: PackageManager.detect(in: directoryURL))
    }

    private func inventoryWorkingDirectory(for record: LocalPackageRecord) -> URL {
        switch inventoryTarget(for: record) {
        case .project(let directoryURL, _):
            directoryURL
        case .global:
            FileManager.default.homeDirectoryForCurrentUser
        }
    }

    private func runInventoryManagement(
        status: String,
        failureStatus: String,
        recordID: LocalPackageRecord.ID? = nil,
        operation: @escaping () async throws -> Void
    ) async -> Bool {
        guard inventoryOperationTask == nil else {
            errorMessage = "已有包管理操作正在执行。"
            return false
        }

        isManagingInventory = true
        canCancelInventoryOperation = true
        activeInventoryOperationRecordID = recordID
        errorMessage = nil
        statusMessage = status

        let task = Task { @MainActor in
            do {
                try Task.checkCancellation()
                try await operation()
                try Task.checkCancellation()
                return Result<Void, Error>.success(())
            } catch {
                return .failure(error)
            }
        }

        inventoryOperationTask = task
        let result = await task.value
        inventoryOperationTask = nil
        canCancelInventoryOperation = false
        activeInventoryOperationRecordID = nil
        isManagingInventory = false

        switch result {
        case .success:
            return true
        case .failure(_ as CancellationError):
            errorMessage = nil
            statusMessage = "已取消当前操作。"
            return false
        case .failure(let error):
            errorMessage = localizedMessage(for: error)
            statusMessage = failureStatus
            return false
        }
    }

    private func localizedMessage(for error: Error) -> String {
        if let localizedError = error as? LocalizedError,
           let description = localizedError.errorDescription {
            return description
        }
        return error.localizedDescription
    }
}
