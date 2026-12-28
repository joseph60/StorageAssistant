# Storage Assistant — 多业务方向收纳/养护 monorepo 📦

*这是一个练习项目*
*除了这句和上一句，所有内容（代码 + 文档）都由 AI 辅助生成*

基于 Flutter 的智能收纳 / 养护管理应用，通过 NFC 识别"容器"，向容器存取物品，
支持物品类别、业务模块（养花/收纳/工具）、附图、履历、全局搜索，本地 SQLite 存储，无后端。

## 仓库结构（monorepo）

```
StorageAssistant/
├── shared/storage_core/     # 共享底座：容器/物品/类别/履历/NFC/DB 纯数据+服务层
│                             #   （被所有 app 依赖，绝不反向依赖）
├── packages/                # 业务领域逻辑包（纯 Dart，不碰 Flutter widget）
│   ├── plant_care/          #   养花种草模块（占位骨架，待实现）
│   └── storage_daily/       #   日常收纳模块（占位骨架，待实现）
├── apps/
│   └── storage_assistant/   # 收纳 App（当前唯一实体 app）
│       ├── lib/             #   app 壳 + UI
│       ├── android|ios|web|… # 平台目录
│       └── pubspec.yaml     #   依赖 storage_core + packages/*
├── docs/                    # 数据字典 / 系统设计 / 需求规格 / 开发日志 / 交接文档
├── melos.yaml               # melos 工作区（统一 pub get / analyze / test）
└── test/ test_disabled/     # 已移入 apps/storage_assistant/（模型层 + DB 测试）
```

**依赖方向（不可逆）**：`apps/*` → `packages/*` → `shared/storage_core`。

**数据共享 + 逻辑隔离**：各 app 共享同一份 `storage_assistant.db`（同手机、同用户），
按 `DataManager(activeDomains: {...})` 注入的"激活业务模块"做逻辑隔离——
养花 app 只见 `plant` 域物品，收纳 app 只见 `storage` 域物品。详见 `docs/数据字典.md` §3.5。

## 快速开始

```bash
# 进入某个 app 运行
cd apps/storage_assistant
flutter pub get
flutter test                     # 模型层 41 项
flutter build apk --debug
adb install -r build/app/outputs/flutter-apk/app-debug.apk

# 或用 melos 统一批处理（非硬依赖，装不上就手动各目录 flutter pub get）
dart pub global activate melos
melos bootstrap
```

> **国内网络**：设置 Flutter 镜像环境变量（`FLUTTER_STORAGE_BASE_URL`/`PUB_HOSTED_URL` 指向 `*.flutter-io.cn`）。
> **git 代理**：本机 git 走代理 `127.0.0.1:57890`，`push/fetch` 会 TLS 失败，绕过用
> `git -c http.proxy= -c https.proxy= push origin main`。

## 加一个新业务 app（如养花 app）

1. `git mv` 复制一个现有 app 目录（或 `flutter create apps/plant_app` 平台目录），改 `applicationId`
   （如 `com.example.plant_assistant`）。
2. `apps/plant_app/pubspec.yaml` 依赖 `storage_core`（`path: ../../shared/storage_core`）+ 需要的 `packages/*`。
3. app 入口 `AppDataManager(activeDomains: {PresetDomains.plant})` 限定本 app 可见模块。
4. UI 只渲染该模块相关页面。
5. 与收纳 app **并存安装、共享同一份库、按域逻辑隔离**。

## 主要功能

- **NFC 容器识别**：贴标签建/取容器；容器可加位置 + 附图 + 锁定类型/业务模块
- **物品管理**：名称/类别/业务模块/失效日期/附图/备注；跨容器移动；履历（item_events）
- **容器双层锁定**：`categoryId`（细粒度类别）+ `domain`（粗粒度业务模块），清空容器自动解锁
- **搜索**：按名称/类别/容器全局检索，结果带"容器名 · 位置"
- **媒体**：拍照/选图/视频（API33+ 走系统 PhotoPicker，绕开华为 documentsui）

## 文档

| 文档 | 说明 |
|---|---|
| `docs/数据字典.md` | v2 schema 6 表 + 枚举/常量 + 状态机 + 迁移自愈 + 版本历史 |
| `docs/系统设计文档.md` / `docs/项目架构说明书.md` | 架构与设计 |
| `docs/需求规格说明书.md` | 功能需求 |
| `docs/开发日志-*.md` | 各次变更踩坑记录 |
| `docs/交接文档-YYYY-MM-DD.md` | 会话交接（最新为 2026-12-25） |
| `架构说明书.md` | 精简架构速览 |

## 技术栈

Flutter 3.x / Dart 3、Material 3、sqflite（本地 SQLite）、nfc_manager、image_picker、
video_player、permission_handler、uuid、intl。构建需完整 JDK 21（含 jlink）、Android SDK 36。

---

**Storage Assistant** — 让收纳与养护管理更智能。🚀
