import 'package:flutter/material.dart';
import '../data/app_data_manager.dart';
import 'package:storage_core/storage_core.dart';
import 'package:storage_core/storage_core.dart' as domain;
import 'item_info_page.dart';

/// 全局搜索页：按名称 / 类别 / 容器 查询物品。
class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final AppDataManager _dm = AppDataManager();
  final TextEditingController _keywordCtrl = TextEditingController();
  String? _selectedCategoryId;
  Category? _selectedCategory;
  List<Item> _results = [];
  Map<String, domain.Container> _containerMap = {}; // rawId → 容器（显示名称/位置）
  bool _isLoading = false;
  bool _hasSearched = false;

  @override
  void initState() {
    super.initState();
    _loadCategories();
  }

  Future<void> _loadCategories() async {
    final cats = await _dm.categoryRepository.getAll();
    setState(() {
      _allCategories = cats;
    });
  }

  List<Category> _allCategories = [];

  Future<void> _doSearch() async {
    final keyword = _keywordCtrl.text.trim();
    setState(() {
      _isLoading = true;
      _hasSearched = true;
    });

    _results = await _dm.searchItems(
      nameLike: keyword.isNotEmpty ? keyword : null,
      categoryId: _selectedCategoryId,
    );

    // 拉容器映射（rawId → 容器），用于结果列表显示"容器名称 + 位置"
    final containers = await _dm.getAllContainers();
    final containerMap = {
      for (final c in containers) c.rawId: c,
    };

    if (mounted) {
      setState(() {
        _containerMap = containerMap;
        _isLoading = false;
      });
    }
  }

  void _onItemTap(Item item) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ItemInfoPage(
          itemData: item.toMap(),
          initialMode: ItemInfoMode.view,
          tagId: item.containerId,
          tagName: '',
          categoryId: item.categoryId,
          domain: item.domain,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _keywordCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('搜索物品'),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Column(
          children: [
            // 搜索框
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _keywordCtrl,
                      decoration: InputDecoration(
                        hintText: '搜索物品名称…',
                        prefixIcon: const Icon(Icons.search),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      onSubmitted: (_) => _doSearch(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    icon: const Icon(Icons.search),
                    onPressed: _doSearch,
                  ),
                ],
              ),
            ),
            // 类别筛选
            if (_allCategories.isNotEmpty) ...[
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    _buildCategoryChip(null, '全部'),
                    ..._allCategories.map((c) =>
                        _buildCategoryChip(c.id, c.name)),
                  ],
                ),
              ),
            ],
            const Divider(),
            // 结果区
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : !_hasSearched
                      ? Center(
                          child: Text(
                            _results.isEmpty && !_hasSearched
                                ? '输入关键词或选择类别后搜索'
                                : '',
                            style: TextStyle(color: Colors.grey.shade500),
                          ),
                        )
                      : _results.isEmpty
                          ? Center(
                              child: Text(
                                '未找到相关物品',
                                style: TextStyle(color: Colors.grey.shade500),
                              ),
                            )
                          : ListView.builder(
                              itemCount: _results.length,
                              itemBuilder: (context, index) {
                                final item = _results[index];
                                return ListTile(
                                  leading: Icon(
                                    item.categoryId != null
                                        ? Icons.category
                                        : Icons.inventory_2,
                                    color: Colors.blue,
                                  ),
                                  title: Text(item.name),
                                  subtitle: _buildContainerSubtitle(item),
                                  trailing: item.imagePath != null || item.videoPath != null
                                      ? Icon(
                                          item.videoPath != null
                                              ? Icons.videocam
                                              : Icons.image,
                                          color: item.videoPath != null
                                              ? Colors.orange
                                              : Colors.green,
                                          size: 16,
                                        )
                                      : null,
                                  onTap: () => _onItemTap(item),
                                );
                              },
                            ),
            ),
          ],
        ),
      ),
    );
  }

  /// 结果项副标题：显示所在容器名称 + 位置（容器查不到时退化为 rawId 截断）。
  Widget _buildContainerSubtitle(Item item) {
    final container = _containerMap[item.containerId];
    if (container == null) {
      final short = item.containerId.length > 12
          ? '${item.containerId.substring(0, 12)}…'
          : item.containerId;
      return Text('容器：$short');
    }
    final loc = (container.location ?? '').trim();
    final text = loc.isNotEmpty ? '${container.name} · $loc' : container.name;
    return Text(text,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12));
  }

  Widget _buildCategoryChip(String? id, String label) {
    final selected = id == _selectedCategoryId;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) {
          setState(() {
            _selectedCategoryId = id;
            _selectedCategory = id == null
                ? null
                : _allCategories
                    .firstWhere((c) => c.id == id, orElse: () => _selectedCategory!);
          });
          _doSearch();
        },
      ),
    );
  }
}
