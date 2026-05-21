# NpmGraph

NpmGraph 是一个 macOS 桌面工具，用来扫描和管理本机 Node/npm 依赖资产。它可以汇总项目依赖、项目 `node_modules` 和全局 npm 安装目录，并展示包名、版本、来源、使用位置和更新状态。

界面使用 SwiftUI 构建，核心扫描、解析和命令执行逻辑放在 `NpmGraphCore` 模块中，便于测试和维护。

## 主要功能

- 扫描个人目录或指定目录下的 npm 项目。
- 读取 `package.json` 依赖声明和 `node_modules` 实际安装版本。
- 扫描全局 npm 包目录。
- 识别 npm、pnpm 和 Yarn 项目。
- 按来源区分全局安装、项目安装和依赖声明。
- 搜索包名、版本、来源路径和使用位置。
- 检测包更新，支持按全部结果、筛选结果、单个项目或单个包检查。
- 在本机包清单中安装、卸载、删除、编辑本地包信息，并更新到最新版本。
- 在项目依赖图中查看、搜索、新增、编辑和删除依赖声明。

## 环境要求

- macOS 14 或更高版本
- Swift 6.0 或更高版本
- Node.js 与 npm
- 可选：pnpm、Yarn

## 从源码运行

```bash
swift run NpmGraph
```

## 验证

```bash
swift test
swift run NpmGraphChecks
```

## 打包安装

项目提供了 macOS App 安装脚本，会构建 release 版本并安装到 `/Applications/NpmGraph.app`：

```bash
bash Scripts/install_app.sh
```

安装后打开：

```bash
open /Applications/NpmGraph.app
```

如果旧版本正在运行，建议先退出再执行安装脚本。

## 开发说明

常用源码目录：

- `Sources/NpmGraph`：SwiftUI 应用界面与状态管理。
- `Sources/NpmGraphCore`：项目解析、包扫描、版本检测和包管理命令。
- `Sources/NpmGraphChecks`：轻量级端到端检查程序。
- `Tests/NpmGraphTests`：核心逻辑测试。
