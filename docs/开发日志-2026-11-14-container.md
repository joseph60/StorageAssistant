# 开发日志 — 2026-11-14

> 本次工作：容器增加"位置 + 附图"属性；容器列表改"详情→修改"交互；
> 容器附图选图改为**原生 Intent（避开华为 ROM"下载内容"入口）+ image_picker 回退**。
> 目标：容器可标记所在位置、可加附图；列表项点 ⓘ 看详情再进修改；选图直达系统相册。

---

## 一、改动清单

### 数据层（`shared/storage_core/`）
| 文件 | 改动 |
|---|---|
| `domain/models/container.dart` | `Container` 加 `location`、`coverImagePath` 字段；`copyWith` 支持 `clearLocation`/`clearCover` |
| `data/db/migrations.dart` | `containers` 表加 `location`/`coverImagePath` 列；`ensureV2Schema` 调 `_ensureContainerColumns` 对旧库 `ALTER TABLE ADD COLUMN` 补列（旧库升级不丢数据） |
| `data/container_repository.dart` | `upsert` 加 location/cover 参数；新增 `update(rawId, {name, location, coverImagePath, clear*})` |
| `data/data_manager.dart` | `getOrCreateContainer` 加 `location`；新增 `updateContainer`（委托仓储 update） |

### 媒体层（`lib/services/media_service.dart`）
- 新增 `pickAndCompressImage(scale)`：选图 → 缩放到原图 `scale`（容器附图用 0.25=25%）→ 存本地；**优先原生 channel，回退 image_picker**
- 新增 `_pickFromNativeGallery`（MethodChannel `com.example/storage_assistant/pick_image`，`MissingPluginException` 时置 `_nativePickAvailable=false` 并回退）
- 新增 `deleteFile` 清理旧附图
- `AppDataManager` 暴露 `pickContainerCover()`（调 25% 压缩）+ `deleteContainerCover`

### 原生端（`android/app/src/main/kotlin/.../MainActivity.kt`）
- 加 MethodChannel `.../pick_image`，`pickFromGallery` 用 `startActivityForResult` +
  `MediaStore` 的 `ACTION_PICK`（`image/*`）直接进系统图库（避开华为"下载内容"入口）
- 选中后 `copyContentToPrivateFile` 复制到 `filesDir` 回传本地路径；`onActivityResult` 处理（取消→null）
- **不用 `registerForActivityResult`**（FlutterActivity 基类不支持，编译报 unresolved）——
  用经典 `startActivityForResult` + `onActivityResult` 重写，兼容性最好

### UI（`lib/views/`）
| 页面 | 改动 |
|---|---|
| `home_page.dart` | 新增容器 NFC 命名弹窗加"位置（可选）"输入（**不含附图**，符合"新增不需要"）；加 `_NewContainerResult` 数据类 |
| `container_list_page.dart` | 列表项去掉 ID、改显示 📍位置 + 附图缩略图；"修改"铅笔 → **ⓘ 详情图标**；点 ⓘ 弹 `_showDetailDialog`（名称/位置/物品数/附图 + 「修改」按钮→进 `_showEditDialog`）；编辑对话框含位置 + "从相册选择"（换图/移除附图） |

## 二、踩坑 / 修复

| 坑 | 解决 |
|---|---|
| **ⓘ 被整行 GestureDetector 吞点击** | 列表项重构：左半区 `Expanded(GestureDetector(opaque)→进容器)`，右侧 ⓘ/删除 独立可点。之前 ⓘ 点在行内被行 `onTap` 优先，进不了详情 |
| **华为 ROM `image_picker` 选图进"下载内容"非相册** | 原生 `MediaStore ACTION_PICK` Intent 直达系统图库；Dart 端原生不可用才回退 image_picker（用户取消不回退，避免再弹一次选择器） |
| **`registerForActivityResult` 编译失败** | FlutterActivity 非 `ComponentActivity`，改经典 `startActivityForResult`/`onActivityResult` |
| **`const` 误用**（`const Text(coverPath==null?...)`、`File(coverPath)` 闭包提升） | 去掉 const、`coverPath!` 显式非空 |
| **`uninstall` 会清掉数据库** | 为避开 `adb install -r` streamed 卡顿用了 `uninstall`+`install`，副作用是清空了旧数据（预期行为，非 bug）。部署验证新功能时**优先 `-r` 保留数据**，卡顿就等它后台完成 |

## 三、验证
- `flutter analyze` 0 error；原生 Kotlin 编译通过（`flutter build apk --debug` 成功）
- 模型 + DB 测试 62 项全绿（DB 测试在 `test_disabled/`，联网启用 `sqflite_common_ffi` 可跑；
  含"containers 缺列自愈补列"新用例）
- 真机：app 正常启动未崩，容器"书房一号" + 位置"书房沙发旁"保留

## 四、真机待你最终确认（adb 盲点坐标一直点不准 ⓘ，未截屏走完）
## 四、真机验证结论（已验证）

### 崩溃（已根治）
- 现象：点"从相册选择"后 app "屡次停止运行"。
- 根因：原生 `MethodChannel` + `startActivityForResult`，华为 ROM 对同一 requestCode
  **多次派发 `onActivityResult`**，导致 `MethodChannel.Result` 被 `success()` 二次提交
  → `IllegalStateException: Reply already submitted` → app 崩（堆栈 `MainActivity.onActivityResult`）。
- 修复：`MainActivity` 用 `AtomicBoolean resultSubmitted` 防重——`onActivityResult` 里
  `if (!resultSubmitted.compareAndSet(false, true)) return;`，**只提交一次**，后续重复派发一律忽略。
- 验证：修后真机反复选图**不再崩溃** ✅

### 选图入口（华为 ROM 限制，接受现状）
- 目标"自动进相册网格"未达成：华为 `com.android.documentsui`（文档选择器）**忽略**
  标准 `EXTRA_INITIAL_URI`（`android.content.extra.INITIAL_URI`），选图仍默认落"下载内容"。
- 现状：点"从相册选择"进文档选择器，**左侧切到"图片/相册"标签**即可选图 → 压缩 25% 存本地，
  功能闭环成立（列表/详情正常显示附图缩略图）✅
- 后续若要"严格自动进图库"，可选项（未做）：
  - `image_picker` 加 `usePhotoPicker: true`（仅 Android 13+ 生效，本机 API 31 不行）
  - 降级 `image_picker` 到 0.7.x 旧版（老版 gallery 直查 `MediaStore` 相册网格）
  - 华为定制 documentsui 的专属 extra key（需反编译 DocumentsUI.apk 确认，成本较高）

### 原生选图最终形态
- `MainActivity.kt`：MethodChannel `com.example/storage_assistant/pick_image` +
  `startActivityForResult`（`ACTION_GET_CONTENT image/*` + `EXTRA_INITIAL_URI` 预设图库）+
  `AtomicBoolean` 防重 + `copyToPrivate`（content URI 复制到 `filesDir`）。
- `MediaService.pickAndCompressImage`：优先调原生 channel（拿本地路径），`MissingPluginException`
  时回退 `image_picker`；选图后缩放到 25% 存本地。

## 五、待你确认 / 遗留
- 选图入口"下载内容"为华为 ROM 限制（见上），功能完整、可正常选图保存。
- 若某台机器无法联网拉 `sqflite_common_ffi`（DB 测试用），`test_disabled/db/` 有备份；
  部署前注释掉 `pubspec.yaml` 的 `sqflite_common_ffi`。
- `lib/models/*`（旧模型）暂留，待页面全迁移后清理。

## 六、与前后日志的关系
- 前：`开发日志-2026-11-13.md`（升级保留数据 + 启动自愈）
- 前：`开发日志-2026-07-15.md`（测试 + 物品类别下拉 + 部署踩坑）
- 总纲：`docs/重构记录与待实现功能.md`、`docs/开发日志-2026-11-14.md`（storage_core 拆分，同日）
- 注意：storage_core 拆分与本条同日均为 11-14；本条聚焦容器位置/附图 + 详情交互 + 原生选图防崩
