import 'package:uuid/uuid.dart';
import '../../domain/models/category.dart';
import '../../services/database_service.dart';

/// 类别仓储：管理类别 + 动作配置。
class CategoryRepository {
  final DatabaseService _db;
  final Uuid _uuid = const Uuid();
  CategoryRepository(this._db);

  Future<List<Category>> getAll() => _db.getAllCategories();

  Future<Category?> getById(String id) => _db.getCategoryById(id);

  /// 新建自定义类别（isBuiltin=false）
  Future<Category> create(String name, {bool hasActions = false}) async {
    final now = DateTime.now();
    final cat = Category(
      id: _uuid.v4(),
      name: name,
      isBuiltin: false,
      hasActions: hasActions,
      createdAt: now,
    );
    await _db.insertCategory(cat);
    return cat;
  }

  /// 重命名类别（内置类别也允许改名）
  Future<void> rename(String id, String newName) async {
    final cat = await _db.getCategoryById(id);
    if (cat != null) {
      await _db.updateCategory(cat.copyWith(name: newName));
    }
  }

  /// 删除自定义类别（内置类别不可删）
  Future<void> delete(String id) async {
    final cat = await _db.getCategoryById(id);
    if (cat != null && !cat.isBuiltin) {
      // 先把该类别下物品的 categoryId 置空
      final db = _db;
      final items = await db.getItemsByCategory(id);
      for (final item in items) {
        await db.updateItem(item.copyWith(clearCategoryId: true));
      }
      await _db.deleteCategory(id);
    }
  }

  /// 给类别添加一个动作
  Future<Action> addAction(String categoryId, Action action) async {
    final newAction = action.copyWith(id: _uuid.v4(), categoryId: categoryId);
    await _db.insertCategoryAction(newAction);
    return newAction;
  }

  /// 删除类别的某个动作
  Future<void> removeAction(String actionId) => _db.deleteCategoryAction(actionId);

  // 需要扩展 Action.copyWith
  // 见 Action 类定义
}

// 扩展 Action 的 copyWith
extension ActionExt on Action {
  Action copyWith({
    String? id,
    String? categoryId,
    String? name,
    int? reminderIntervalDays,
    List<ParamField>? params,
    int? sortOrder,
  }) {
    return Action(
      id: id ?? this.id,
      categoryId: categoryId ?? this.categoryId,
      name: name ?? this.name,
      reminderIntervalDays: reminderIntervalDays ?? this.reminderIntervalDays,
      params: params ?? this.params,
      sortOrder: sortOrder ?? this.sortOrder,
    );
  }
}

// 扩展 Category 的 copyWith
extension CategoryExt on Category {
  Category copyWith({
    String? id,
    String? name,
    bool? isBuiltin,
    bool? hasActions,
    List<Action>? actions,
  }) {
    return Category(
      id: id ?? this.id,
      name: name ?? this.name,
      isBuiltin: isBuiltin ?? this.isBuiltin,
      hasActions: hasActions ?? this.hasActions,
      actions: actions ?? this.actions,
      createdAt: this.createdAt,
    );
  }
}
