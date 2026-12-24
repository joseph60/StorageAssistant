/// storage_core 公共 API。
///
/// app 侧（收纳 / 养护）统一通过 `package:storage_core/storage_core.dart` 引用，
/// 不直接 import 包内各子文件，便于将来包结构调整时只改 barrel。
library storage_core;

// 领域模型
export 'domain/models/container.dart';
export 'domain/models/item.dart';
export 'domain/models/category.dart';
export 'domain/models/item_event.dart';
export 'domain/models/domain.dart';

// 数据层（仓储 + 迁移 + 门面）
export 'data/container_repository.dart';
export 'data/item_repository.dart';
export 'data/category_repository.dart';
export 'data/data_manager.dart';
export 'data/db/migrations.dart';

// 设备识别
export 'platform/device_reader.dart';
export 'platform/nfc_device_reader.dart';

// 服务（数据库 / NFC）
export 'services/database_service.dart';
export 'services/nfc_service.dart';
