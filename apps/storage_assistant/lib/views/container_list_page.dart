import 'dart:io';
import 'package:flutter/material.dart';
import '../data/app_data_manager.dart';
import 'package:storage_core/storage_core.dart' as domain;
import 'package:storage_core/storage_core.dart' show PresetDomains;
import 'home_page.dart';

class ContainerListPage extends StatefulWidget {
  const ContainerListPage({super.key});

  @override
  State<ContainerListPage> createState() => _ContainerListPageState();
}

class _ContainerListPageState extends State<ContainerListPage> {
  final AppDataManager _dm = AppDataManager();
  List<domain.Container> _containers = [];
  bool _isLoading = true;
  int? _selectedIndex;
  Map<String, String> _categoryNames = {}; // id → 名称（用于显示锁定类型）

  @override
  void initState() {
    super.initState();
    _loadContainers();
  }

  Future<void> _loadContainers() async {
    setState(() => _isLoading = true);
    _containers = await _dm.getAllContainers();
    // 拉类别名映射（详情显示"类型：X"用）
    final cats = await _dm.categoryRepository.getAll();
    _categoryNames = {for (final c in cats) c.id: c.name};
    setState(() => _isLoading = false);
  }

  /// 锁定类型显示名；null（未锁定）→"未锁定（可存任意类型）"。
  String _categoryDisplayName(String? categoryId) {
    if (categoryId == null) return '未锁定（可存任意类型）';
    return _categoryNames[categoryId] ?? categoryId;
  }

  void _onContainerTap(int index, domain.Container container) {
    setState(() {
      _selectedIndex = index;
    });

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => HomePage(containerId: container.rawId),
      ),
    ).then((_) {
      _loadContainers();
    });
  }

  void _showDeleteConfirmDialog(domain.Container container) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除容器'),
        content:
            Text('确定要删除容器「${container.name}」吗？此操作将删除该容器下的所有物品。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              child: const Text('删除')),
        ],
      ),
    );

    if (confirmed == true) {
      await _dm.deleteContainer(container.rawId);
      _loadContainers();
    }
  }

  /// 容器详情画面：展示名称/位置/物品数/附图，含"修改"入口。
  Future<void> _showDetailDialog(domain.Container container) async {
    // 拉取物品数（详情展示用）
    final items = await _dm.getItemsByContainer(container.rawId);
    if (!mounted) return;

    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('容器详情'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 附图
              if (container.coverImagePath != null &&
                  File(container.coverImagePath!).existsSync())
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.file(
                      File(container.coverImagePath!),
                      width: 120,
                      height: 120,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
              // 名称
              Text(container.name,
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              // 位置
              if ((container.location ?? '').isNotEmpty) ...[
                const SizedBox(height: 4),
                Row(
                  children: [
                    const Icon(Icons.place, size: 16, color: Colors.blueGrey),
                    const SizedBox(width: 4),
                    Text(container.location!),
                  ],
                ),
              ],
              // 物品数
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(Icons.inventory_2,
                      size: 16, color: Colors.blueGrey),
                  const SizedBox(width: 4),
                  Text('共 ${items.length} 件物品'),
                ],
              ),
              // 类型（锁定）
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(Icons.category,
                      size: 16, color: Colors.blueGrey),
                  const SizedBox(width: 4),
                  Text(_categoryDisplayName(container.categoryId)),
                ],
              ),
              // 业务模块（锁定）
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(Icons.domain_add,
                      size: 16, color: Colors.blueGrey),
                  const SizedBox(width: 4),
                  Text(
                    container.domain == null
                        ? '未锁定模块（可存任意模块）'
                        : '模块：${PresetDomains.displayName(container.domain)}',
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(context); // 关详情
              _showEditDialog(container); // 进修改
            },
            child: const Text('修改'),
          ),
        ],
      ),
    );
  }

  /// 编辑容器：名称 + 位置 + 附图（仅此处可加/换附图）。
  Future<void> _showEditDialog(domain.Container container) async {
    final nameCtrl = TextEditingController(text: container.name);
    final locationCtrl =
        TextEditingController(text: container.location ?? '');
    String? coverPath = container.coverImagePath;
    bool coverChanged = false;

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setStateLocal) => AlertDialog(
          title: const Text('编辑容器'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: nameCtrl,
                  autofocus: false,
                  decoration: const InputDecoration(labelText: '容器名称'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: locationCtrl,
                  decoration: const InputDecoration(
                      labelText: '位置',
                      hintText: '例如：客厅沙发旁、主卧床头柜'),
                ),
                const SizedBox(height: 12),
                const Text('附图',
                    style: TextStyle(
                        fontSize: 14, fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Row(
                  children: [
                    if (coverPath != null &&
                        File(coverPath!).existsSync())
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: Image.file(
                          File(coverPath!),
                          width: 72,
                          height: 72,
                          fit: BoxFit.cover,
                        ),
                      ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        children: [
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.orange,
                                foregroundColor: Colors.white),
                            icon: const Icon(Icons.image, size: 18),
                            label: Text(coverPath == null
                                ? '从相册选择'
                                : '更换图片'),
                            onPressed: () async {
                              final p = await _dm.pickContainerCover();
                              if (p != null && mounted) {
                                // 换图时删旧图，避免孤儿文件
                                if (coverPath != null &&
                                    coverPath != p) {
                                  await _dm.deleteContainerCover(coverPath);
                                }
                                setStateLocal(() {
                                  coverPath = p;
                                  coverChanged = true;
                                });
                              }
                            },
                          ),
                          if (coverPath != null)
                            TextButton(
                              style: TextButton.styleFrom(
                                  foregroundColor: Colors.red),
                              child: const Text('移除图片'),
                              onPressed: () async {
                                await _dm.deleteContainerCover(coverPath);
                                setStateLocal(() {
                                  coverPath = null;
                                  coverChanged = true;
                                });
                              },
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消')),
            ElevatedButton(
              onPressed: () {
                final newName = nameCtrl.text.trim();
                if (newName.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('容器名称不能为空')));
                  return;
                }
                Navigator.pop(context, true);
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    if (saved != true || !mounted) return;

    final newName = nameCtrl.text.trim();
    final newLoc = locationCtrl.text.trim();
    await _dm.updateContainer(
      container.rawId,
      name: newName,
      location: newLoc.isNotEmpty ? newLoc : null,
      clearLocation: newLoc.isEmpty,
      coverImagePath: coverChanged ? coverPath : null,
      clearCover: coverChanged && coverPath == null,
    );
    _loadContainers();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('容器列表'),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              color: Colors.blue.shade50,
              child: Text(
                _isLoading ? '加载中...' : '共 ${_containers.length} 个容器',
                style: const TextStyle(fontSize: 16),
                textAlign: TextAlign.center,
              ),
            ),
            Expanded(child: _buildContentSection()),
          ],
        ),
      ),
    );
  }

  Widget _buildContentSection() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_containers.isEmpty) {
      return Center(
        child: Text(
          '暂无容器，将 NFC 标签贴近手机即可创建',
          style: TextStyle(color: Colors.grey.shade600),
        ),
      );
    }

    return ListView.builder(
      itemCount: _containers.length,
      itemBuilder: (context, index) {
        final container = _containers[index];
        final isSelected = _selectedIndex == index;

        return Container(
          color: isSelected
              ? Colors.blue.shade100
              : (index % 2 == 0 ? Colors.white : Colors.grey.shade50),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            children: [
              // 左半区可点 → 进容器；右侧 ⓘ/删除 独立可点，不被行吞
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _onContainerTap(index, container),
                  child: Row(
                    children: [
                      // 附图缩略图（有则显示，无则序号）
                      (container.coverImagePath != null &&
                              File(container.coverImagePath!).existsSync())
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: Image.file(
                                File(container.coverImagePath!),
                                width: 44,
                                height: 44,
                                fit: BoxFit.cover,
                              ),
                            )
                          : Container(
                              width: 30,
                              alignment: Alignment.center,
                              child: Text(
                                '${index + 1}',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                  color: isSelected
                                      ? Colors.blue.shade700
                                      : Colors.grey.shade700,
                                ),
                              ),
                            ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              container.name,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w500,
                                color: isSelected
                                    ? Colors.blue.shade700
                                    : Colors.black87,
                              ),
                            ),
                            if ((container.location ?? '').isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  const Icon(Icons.place,
                                      size: 14, color: Colors.blueGrey),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Text(
                                      container.location!,
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: Colors.grey.shade600),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: '详情',
                onPressed: () => _showDetailDialog(container),
                icon: const Icon(Icons.info_outline, color: Colors.blue),
              ),
              IconButton(
                onPressed: () => _showDeleteConfirmDialog(container),
                icon: const Icon(Icons.delete, color: Colors.red),
              ),
            ],
          ),
        );
      },
    );
  }
}
