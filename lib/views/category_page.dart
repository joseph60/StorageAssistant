import 'package:flutter/material.dart';
import '../data/app_data_manager.dart';
import 'package:storage_core/storage_core.dart' as domain;

/// 类别管理页：查看所有类别（内置 + 自定义），增删改类别和动作。
class CategoryPage extends StatefulWidget {
  const CategoryPage({super.key});

  @override
  State<CategoryPage> createState() => _CategoryPageState();
}

class _CategoryPageState extends State<CategoryPage> {
  final AppDataManager _dm = AppDataManager();
  List<domain.Category> _categories = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _isLoading = true);
    _categories = await _dm.categoryRepository.getAll();
    setState(() => _isLoading = false);
  }

  Future<void> _showAddCategoryDialog() async {
    final nameCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('新建类别'),
        content: TextField(
          controller: nameCtrl,
          autofocus: true,
          decoration:
              const InputDecoration(labelText: '类别名称', hintText: '如：多肉、文玩'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消')),
          ElevatedButton(
              onPressed: () =>
                  Navigator.pop(context, nameCtrl.text.trim().isNotEmpty),
              child: const Text('创建')),
        ],
      ),
    );
    if (confirmed == true) {
      await _dm.categoryRepository.create(nameCtrl.text.trim());
      _load();
    }
  }

  Future<void> _showRenameDialog(domain.Category cat) async {
    final nameCtrl = TextEditingController(text: cat.name);
    final newName = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('重命名类别'),
        content: TextField(
            controller: nameCtrl,
            autofocus: true,
            decoration: const InputDecoration(labelText: '名称')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消')),
          TextButton(
              onPressed: () =>
                  Navigator.pop(context, nameCtrl.text.trim()),
              child: const Text('确定')),
        ],
      ),
    );
    if (newName != null && newName.isNotEmpty && newName != cat.name) {
      await _dm.categoryRepository.rename(cat.id, newName);
      _load();
    }
  }

  Future<void> _showDeleteConfirm(domain.Category cat) async {
    if (cat.isBuiltin) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('内置类别不可删除')));
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除类别'),
        content: Text('删除后，该类别下的物品将变为"未分类"。确定删除「${cat.name}」？'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              style:
                  TextButton.styleFrom(foregroundColor: Colors.red),
              child: const Text('删除')),
        ],
      ),
    );
    if (confirmed == true) {
      await _dm.categoryRepository.delete(cat.id);
      _load();
    }
  }

  Future<void> _showAddActionDialog(domain.Category cat) async {
    if (!cat.hasActions) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('该类别未启用维护动作')));
      return;
    }
    final actionCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('为「${cat.name}」添加动作'),
        content: TextField(
          controller: actionCtrl,
          autofocus: true,
          decoration:
              const InputDecoration(labelText: '动作名称', hintText: '如：浇水、换盆'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消')),
          ElevatedButton(
              onPressed: () =>
                  Navigator.pop(context, actionCtrl.text.trim().isNotEmpty),
              child: const Text('添加')),
        ],
      ),
    );
    if (confirmed == true) {
      await _dm.categoryRepository.addAction(
        cat.id,
        domain.Action(
          id: '',
          categoryId: cat.id,
          name: actionCtrl.text.trim(),
          reminderIntervalDays: 7,
          params: [],
          sortOrder: cat.actions.length,
        ),
      );
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('类别管理'),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.add),
            onPressed: _showAddCategoryDialog,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _categories.isEmpty
              ? Center(
                  child: Text(
                    '暂无类别，点击右上角 + 创建',
                    style: TextStyle(color: Colors.grey.shade500),
                  ),
                )
              : ListView.builder(
                  itemCount: _categories.length,
                  itemBuilder: (context, index) {
                    final cat = _categories[index];
                    return Card(
                      margin: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 4),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  cat.isBuiltin
                                      ? Icons.lock
                                      : Icons.edit,
                                  size: 14,
                                  color: Colors.grey.shade500,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  cat.name,
                                  style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold),
                                ),
                                if (cat.isBuiltin)
                                  Padding(
                                    padding: const EdgeInsets.only(left: 6),
                                    child: Text(
                                      '内置',
                                      style: TextStyle(
                                          fontSize: 11,
                                          color: Colors.grey.shade500),
                                    ),
                                  ),
                                const Spacer(),
                                IconButton(
                                  icon: const Icon(Icons.edit, size: 18),
                                  color: Colors.blue,
                                  onPressed: () => _showRenameDialog(cat),
                                ),
                                if (!cat.isBuiltin)
                                  IconButton(
                                    icon: const Icon(Icons.delete, size: 18),
                                    color: Colors.red,
                                    onPressed: () => _showDeleteConfirm(cat),
                                  ),
                                if (cat.hasActions)
                                  IconButton(
                                    icon: const Icon(Icons.add, size: 18),
                                    color: Colors.orange,
                                    onPressed: () => _showAddActionDialog(cat),
                                  ),
                              ],
                            ),
                            if (cat.actions.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 6,
                                children: cat.actions
                                    .map((a) => Chip(
                                          label: Text(
                                            a.name,
                                            style:
                                                const TextStyle(fontSize: 12),
                                          ),
                                          visualDensity:
                                              VisualDensity.adaptivePlatformDensity,
                                          side: BorderSide(
                                              color: Colors.orange.withAlpha(100)),
                                          backgroundColor:
                                              Colors.orange.shade50,
                                        ))
                                    .toList(),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}
