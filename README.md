# NpmGraph

NpmGraph 是一个 macOS 桌面工具，用来查看本机 Node/NPM 生态里的依赖资产：它可以扫描项目依赖、全局 npm 安装目录，并以清单和依赖图的方式展示包名、版本、来源和更新状态。

这个项目使用 SwiftUI 构建界面，核心解析与扫描逻辑放在独立的 `NpmGraphCore` 模块中，方便测试和维护。

## 功能特性

- 扫描本机目录下的 npm 项目，读取 `package.json` 中声明的依赖。
- 读取项目 `node_modules` 中实际安装的包版本。
- 扫描全局 npm 安装目录，例如 `~/.npm-global/lib/node_modules`。
- 支持识别 `npm`、`pnpm`、`yarn` 项目。
- 调用包管理器的 `outdated --json`，展示依赖是否可更新。
- 按来源区分包记录：全局 npm、项目安装、声明引用。
- 支持搜索包名、版本、来源路径和使用位置。
- 支持直接在本机包清单中执行包管理操作：`npm install` / URL 安装、卸载、直接删除、修改本地包信息、检测新版本并手动更新。
- 支持在项目视图中新增、编辑、删除和搜索 `package.json` 依赖声明。
- 提供 macOS 原生 App 打包脚本，可安装到 `/Applications/NpmGraph.app`。

## 界面概览

NpmGraph 主要包含两个主工作区：

- 本机包清单：扫描个人目录或指定目录，汇总本机项目依赖和全局 npm 包；清单内提供安装、卸载、修改、检测更新和更新操作。
- 项目依赖图：打开单个含 `package.json` 的项目，查看一层依赖关系与版本状态。

## 环境要求

- macOS 14 或更高版本
- Swift 6.0 或更高版本
- Node.js 与 npm
- 可选：pnpm、yarn，用于对应项目的版本检查

## 从源码运行

```bash
cd /Users/xuding/Documents/NpmGraph
swift run NpmGraph
```

如果只是想快速验证核心逻辑，可以运行：

```bash
swift test
swift run NpmGraphChecks
```

## 打包为 macOS App

项目提供了安装脚本，会构建 release 版本、生成 `.app`，并安装到 `/Applications`：

```bash
cd /Users/xuding/Documents/NpmGraph
bash Scripts/install_app.sh
```

安装完成后打开：

```bash
open /Applications/NpmGraph.app
```

脚本会覆盖已有的 `/Applications/NpmGraph.app`。如果旧版本正在运行，建议先退出再执行安装脚本。

## 项目结构

```text
NpmGraph
├── Package.swift
├── Scripts
│   └── install_app.sh
├── Sources
│   ├── NpmGraph
│   │   ├── AppViewModel.swift
│   │   ├── ContentView.swift
│   │   ├── DesignSystem.swift
│   │   ├── InventoryViews.swift
│   │   ├── NpmGraphApp.swift
│   │   └── ProjectViews.swift
│   ├── NpmGraphCore
│   │   ├── CommandRunner.swift
│   │   ├── LocalInventoryScanner.swift
│   │   ├── Models.swift
│   │   ├── OutdatedService.swift
│   │   └── ProjectLoader.swift
│   └── NpmGraphChecks
│       └── main.swift
└── Tests
    └── NpmGraphTests
```

## 核心模块说明

- `ProjectLoader`：读取并解析 `package.json`。
- `PackageManager`：根据 lockfile 识别 npm、pnpm 或 yarn。
- `OutdatedService`：执行 `npm/pnpm/yarn outdated --json` 并解析结果。
- `LocalNpmInventoryScanner`：扫描项目依赖、根目录 `node_modules` 和全局 npm 包。
- `ProcessCommandRunner`：负责安全地查找并执行本机命令。

## 常见问题

### 为什么全局 npm 包没有显示？

NpmGraph 会通过 `npm root -g` 获取全局安装目录。如果你使用了自定义 npm prefix，例如：

```bash
npm config get prefix
```

输出为：

```text
/Users/your-name/.npm-global
```

那么全局包通常位于：

```text
/Users/your-name/.npm-global/lib/node_modules
```

当前版本已经补充了对 `~/.npm-global/bin`、Homebrew 路径和当前 `PATH` 的查找，避免从 macOS 图形界面启动时找不到 npm。

### 源码运行和打包 App 有什么区别？

`swift run NpmGraph` 会直接运行当前源码，是开发和验证时最方便的方式。

`/Applications/NpmGraph.app` 是某一次构建出来的应用副本。修改源码后，需要重新执行 `bash Scripts/install_app.sh`，新的改动才会进入双击打开的 App。

## 开发命令

```bash
# 运行 App
swift run NpmGraph

# 运行单元测试
swift test

# 运行内置检查
swift run NpmGraphChecks

# 构建 release
swift build -c release --product NpmGraph

# 打包并安装到 /Applications
bash Scripts/install_app.sh
```

## 适用场景

- 想快速看清本机装了哪些 npm 包。
- 想检查某个项目的一层依赖和版本状态。
- 想区分依赖是项目声明、项目安装，还是全局安装。
- 想排查全局 npm prefix、PATH 或包管理器环境导致的依赖扫描问题。
