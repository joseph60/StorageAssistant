import 'dart:io';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:intl/intl.dart';
import '../data/app_data_manager.dart';
import 'package:storage_core/storage_core.dart' hide Container;
import 'package:storage_core/storage_core.dart' as domain;
import 'package:storage_core/storage_core.dart' show PresetDomains;
import 'package:storage_daily/storage_daily.dart';
import 'package:plant_care/plant_care.dart';
import '../config/app_modules.dart';
import '../services/media_service.dart';
import 'item_history_page.dart';

enum ItemInfoMode { add, view, edit, remove }

class ItemInfoPage extends StatefulWidget {
  final Map<String, dynamic>? itemData;
  final ItemInfoMode initialMode;
  final String tagId;
  final String tagName;
  final String? categoryId; // 新增：所属类别
  final String? domain; // 新增：业务模块
  const ItemInfoPage({
    super.key,
    this.itemData,
    required this.initialMode,
    required this.tagId,
    required this.tagName,
    this.categoryId,
    this.domain,
  });
  @override
  State<ItemInfoPage> createState() => _ItemInfoPageState();
}

class _ItemInfoPageState extends State<ItemInfoPage> {
  late ItemInfoMode _mode;
  final AppDataManager _dataManager = AppDataManager();
  final MediaService _mediaService = MediaService();
  late TextEditingController _nameController;
  late TextEditingController _remarkController;
  ValueNotifier<String?> status = ValueNotifier(null);
  bool _isOperating = false;
  String? _imagePath;
  String? _videoPath;
  DateTime? _expireDate; // 失效日期（可为空）

  // 物品类别
  List<domain.Category> _categories = [];
  String? _categoryId; // 当前选中的类别 id，未选 = 杂物
  // 容器锁定的类型（null = 未锁定，可存任意类型）
  String? _lockedCategoryId;

  // 业务模块（domain）：物品自身所属 + 容器锁定的模块
  String? _itemDomain; // 当前物品的 domain（新增/编辑时可选，查看/取出只读）
  String? _lockedDomain; // 容器锁定的 domain（null = 未锁定）

  // 新增：物品列表和当前索引
  List<Map<String, dynamic>> _items = [];
  int _currentIndex = 0;

  // 当前展示的物品数据（滑动后会更新，用于编辑/删除操作）
  Map<String, dynamic>? _currentItemData;

  // 新增：滑动动画相关
  double _slideOffset = 0.0;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    _nameController =
        TextEditingController(text: widget.itemData?['itemName'] ?? '');
    _remarkController =
        TextEditingController(text: widget.itemData?['remark'] ?? '');
    _imagePath = widget.itemData?['imagePath'];
    _videoPath = widget.itemData?['videoPath'];
    final rawExpire = widget.itemData?['expireDate'];
    _expireDate = rawExpire == null ? null : DateTime.parse(rawExpire as String);
    _currentItemData = widget.itemData;

    // 初始化类别：优先取当前物品已存的类别（编辑/查看），否则用传入的，
    // 都没有则加载后默认"杂物"
    _categoryId =
        (widget.itemData?['categoryId'] as String?) ?? widget.categoryId;

    // 初始化业务模块（domain）：优先当前物品，否则传入的；
    // 新增模式下若都没有，默认取当前构建启用的第一个模块（AppModules.defaultDomain）
    _itemDomain = (widget.itemData?['domain'] as String?) ??
        widget.domain ??
        (_mode == ItemInfoMode.add ? AppModules.defaultDomain : null);

    // 加载类别列表（供下拉选择）
    _loadCategories();

    // 加载容器锁定类型（决定下拉可选范围 + 新增时强制选中）
    _loadLockedCategory();

    // 加载容器锁定的业务模块（决定可选模块范围）
    _loadLockedDomain();

    // 加载物品列表并设置当前索引
    _loadItemsAndSetIndex();
  }

  Future<void> _loadLockedDomain() async {
    final locked =
        await _dataManager.getContainerLockedDomain(widget.tagId);
    if (!mounted) return;
    setState(() {
      _lockedDomain = locked;
      // 已锁定：新增模式下强制当前物品模块为锁定模块（不能偏离）
      if (_mode == ItemInfoMode.add && locked != null) {
        _itemDomain = locked;
      }
    });
  }

  Future<void> _loadLockedCategory() async {
    final locked =
        await _dataManager.getContainerLockedCategory(widget.tagId);
    if (!mounted) return;
    setState(() {
      _lockedCategoryId = locked;
      // 已锁定：新增模式下强制当前选中为锁定类别（用户不能偏离）
      if (_mode == ItemInfoMode.add && locked != null) {
        _categoryId = locked;
      }
    });
  }

  Future<void> _loadCategories() async {
    final cats = await _dataManager.categoryRepository.getAll();
    if (mounted) {
      setState(() {
        _categories = cats;
        // 若未选类别且列表里有"杂物"，默认选中它
        _categoryId ??= _findMiscCategoryId(cats);
      });
    }
  }

  /// 找"杂物"类别 id（找不到则返回 null，表示真正未分类）
  String? _findMiscCategoryId(List<domain.Category> cats) {
    for (final c in cats) {
      if (c.id == 'preset_misc' || c.name == '杂物') {
        return c.id;
      }
    }
    return null;
  }

  /// 类别 id → 名称（查不到回退 null 显示"杂物"，未找到则显示 id）。
  String _categoryNameById(String? id) {
    if (id == null) return '杂物';
    for (final c in _categories) {
      if (c.id == id) return c.name;
    }
    return id == 'preset_misc' ? '杂物' : id;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _remarkController.dispose();
    super.dispose();
  }

  void _loadItemsAndSetIndex() async {
    if (_mode == ItemInfoMode.view && widget.itemData != null) {
      // 获取当前容器下的所有物品
      final itemRecords =
          await _dataManager.getItemsByContainer(widget.tagId);
      _items = itemRecords
          .map((record) => _dataManager.itemToMap(record))
          .toList();

      // 找到当前物品在列表中的索引
      final currentItemId = widget.itemData!['id'];
      for (int i = 0; i < _items.length; i++) {
        if (_items[i]['id'] == currentItemId) {
          _currentIndex = i;
          break;
        }
      }
    }
  }

  // 带滑动动画的切换到下一个物品
  void _nextItem() {
    if (_currentIndex < _items.length - 1) {
      _slideOffset = 1.0; // 从右侧开始
      setState(() {
        _currentIndex++;
        _updateUIWithItem(_items[_currentIndex]);
      });
      _animateSlide();
    }
  }

  // 带滑动动画的切换到上一个物品
  void _previousItem() {
    if (_currentIndex > 0) {
      _slideOffset = -1.0; // 从左侧开始
      setState(() {
        _currentIndex--;
        _updateUIWithItem(_items[_currentIndex]);
      });
      _animateSlide();
    }
  }

  // 执行滑动动画
  void _animateSlide() {
    const duration = Duration(milliseconds: 300);

    // 创建动画控制器
    final controller = AnimationController(
      duration: duration,
      vsync: Navigator.of(context),
    );

    final animation = CurvedAnimation(
      parent: controller,
      curve: Curves.easeInOut,
    );

    animation.addListener(() {
      setState(() {
        // 从起始位置滑动到中心位置
        _slideOffset = _slideOffset * (1 - animation.value);
      });
    });

    animation.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        setState(() {
          _slideOffset = 0.0;
        });
        controller.dispose();
      }
    });

    controller.forward();
  }

  // 更新UI显示指定物品
  void _updateUIWithItem(Map<String, dynamic> item) {
    _currentItemData = item;
    _nameController.text = item['itemName'] ?? '';
    _remarkController.text = item['remark'] ?? '';
    _imagePath = item['imagePath'];
    _videoPath = item['videoPath'];
    _categoryId = item['categoryId'] as String?;
    _itemDomain = item['domain'] as String?;
    final rawExpire = item['expireDate'];
    _expireDate = rawExpire == null ? null : DateTime.parse(rawExpire as String);
  }

  void _onCancel() => Navigator.pop(context, null);

  /// 移动物品到另一容器：先选目标容器，经 [StorageDailyService.validateMove]
  /// 纯函数校验（目标容器 categoryId + domain 双层锁定），通过才调 core 的
  /// moveItem（记 move 事件 + 改 containerId）。
  Future<void> _showMoveDialog() async {
    final itemId = _currentItemData?['id'] as String?;
    if (itemId == null) return;

    // 目标容器列表（排除当前容器）
    final containers = await _dataManager.getAllContainers();
    final targets =
        containers.where((c) => c.rawId != widget.tagId).toList();
    if (!mounted) return;
    if (targets.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('没有其他可移入的容器，请先创建新容器')),
      );
      return;
    }

    final picked = await showDialog<domain.Container>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('移入哪个容器？'),
        content: ListView(
          shrinkWrap: true,
          children: [
            for (final c in targets)
              ListTile(
                title: Text(c.name),
                subtitle: (c.location ?? '').isNotEmpty
                    ? Text(c.location!)
                    : null,
                onTap: () => Navigator.pop(context, c),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
        ],
      ),
    );
    if (picked == null || !mounted) return;

    // 纯函数校验（domain + categoryId 双层锁定）
    final from = await _dataManager.getContainerByRawId(widget.tagId);
    final item = await _dataManager.getItem(itemId);
    if (from == null || item == null) return;
    final reason = _daily.validateMove(item, from, picked);
    if (reason != null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('无法移动：$reason')),
        );
      }
      return;
    }

    await _dataManager.moveItem(itemId, widget.tagId, picked.rawId);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已移入「${picked.name}」')),
      );
      Navigator.pop(context, true); // 回到容器列表刷新
    }
  }

  void _onDelete() async {
    if (_isOperating) return;
    String? itemId;
    if (_currentItemData != null && _currentItemData!.containsKey('id')) {
      itemId = _currentItemData!['id'];
    }
    if (itemId != null) {
      _isOperating = true;
      status.value = '正在删除...';
      await _dataManager.deleteItem(itemId);
      _isOperating = false;
      if (mounted) Navigator.pop(context, true);
      return;
    }
    _isOperating = false;
    if (mounted) Navigator.pop(context, false);
  }

  void _pickImage() async {
    // 在新增模式下，如果已经有媒体文件，先保存当前数据
    if (_mode == ItemInfoMode.add &&
        (_imagePath != null || _videoPath != null)) {
      await _onSave(fromPickImage: true);
    }

    final result = await _mediaService.pickMedia();
    if (result != null) {
      setState(() {
        _imagePath = result.imagePath;
        _videoPath = result.videoPath;
      });
    }
  }

  void _showImageViewer(String imagePath) {
    showDialog(
      context: context,
      builder: (context) => _FullScreenImagePage(imagePath: imagePath),
    );
  }

  void _openFullScreenVideo(String videoPath) {
    showDialog(
      context: context,
      builder: (context) => _FullScreenVideoPage(videoPath: videoPath),
    );
  }

  /// 类别下拉：
  /// - 容器未锁定（_lockedCategoryId == null）→ 全部类别可选 + "不选（默认杂物）"
  /// - 容器已锁定 → 只显示锁定类别，且不可改（onChanged 拦截 + 提示）
  Widget _buildCategoryDropdown() {
    final sortedCategories = List<domain.Category>.from(_categories)
      ..sort((a, b) {
        if (a.id == 'preset_misc' || a.name == '杂物') return -1;
        if (b.id == 'preset_misc' || b.name == '杂物') return 1;
        return a.name.compareTo(b.name);
      });

    // 已锁定：下拉只显示锁定类别，且禁止更改
    if (_lockedCategoryId != null) {
      final lockedName =
          sortedCategories.firstWhere(
                (c) => c.id == _lockedCategoryId,
                orElse: () => domain.Category(
                      id: _lockedCategoryId!,
                      name: _lockedCategoryId!,
                      isBuiltin: false,
                      hasActions: false,
                      createdAt: DateTime.now(),
                    ),
              ).name;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _lockedCategoryId,
            isExpanded: true,
            decoration: const InputDecoration(border: OutlineInputBorder()),
            items: [
              DropdownMenuItem(
                value: _lockedCategoryId,
                child: Text('已锁定：$lockedName'),
              ),
            ],
            onChanged: null, // 不可更改
          ),
          const SizedBox(height: 4),
          Text(
            '此容器只能存放「$lockedName」物品，取出全部物品后可重新存放其他类型',
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
      );
    }

    // 未锁定：正常下拉
    return DropdownButtonFormField<String>(
      initialValue: _categoryId,
      isExpanded: true,
      decoration: const InputDecoration(border: OutlineInputBorder()),
      hint: const Text('选择类别（可选，默认杂物）'),
      items: [
        const DropdownMenuItem(value: null, child: Text('不选（默认杂物）')),
        ...sortedCategories
            .map((c) => DropdownMenuItem(value: c.id, child: Text(c.name))),
      ],
      onChanged: (v) => setState(() => _categoryId = v),
      dropdownColor: Colors.white,
    );
  }

  /// 容器域锁定不符的提示文案（捕获 ContainerDomainMismatch 时用）。
  String get _domainMismatchText {
    final locked = PresetDomains.displayName(_lockedDomain);
    final requested = PresetDomains.displayName(_itemDomain ?? PresetDomains.storage);
    return '此容器只能存放「$locked」模块物品，不能存入「$requested」';
  }

  /// 业务模块下拉（新增/修改模式）：选物品所属的业务模块。
  /// 容器已锁 domain 时只显示锁定模块（不可改）；未锁定时只列**当前构建启用的模块**
  /// （[AppModules.enabled]，由 `--dart-define=MODULES=...` 决定）+ 未分域兜底。
  Widget _buildDomainDropdown() {
    // 当前构建启用的模块（按固定顺序）+ misc 作为"未分域"兜底
    final domainOptions = [...AppModules.enabled, PresetDomains.misc];

    if (_lockedDomain != null) {
      final lockedName = PresetDomains.displayName(_lockedDomain);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _lockedDomain,
            isExpanded: true,
            decoration: const InputDecoration(border: OutlineInputBorder()),
            items: [
              DropdownMenuItem(value: _lockedDomain, child: Text('已锁定：$lockedName')),
            ],
            onChanged: null,
          ),
          const SizedBox(height: 4),
          Text(
            '此容器属于「$lockedName」模块，取出全部物品后可重新存放其他模块',
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
      );
    }

    return DropdownButtonFormField<String>(
      initialValue: _itemDomain,
      isExpanded: true,
      decoration: const InputDecoration(border: OutlineInputBorder()),
      hint: const Text('选择业务模块'),
      items: domainOptions
          .map((d) => DropdownMenuItem(
                value: d,
                child: Text(PresetDomains.displayName(d)),
              ))
          .toList(),
      onChanged: (v) => setState(() => _itemDomain = v),
      dropdownColor: Colors.white,
    );
  }

  /// 失效日期编辑器（新增/修改模式）：点选日期 + 清除。
  Widget _buildExpireDateEditor() {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () async {
              final now = DateTime.now();
              final picked = await showDatePicker(
                context: context,
                initialDate: _expireDate ?? now,
                firstDate: DateTime(now.year - 5),
                lastDate: DateTime(now.year + 10),
                helpText: '选择失效日期',
                cancelText: '取消',
                confirmText: '确定',
              );
              if (picked != null && mounted) {
                // 归一化到当日 00:00，避免时间部分混入
                setState(() => _expireDate = DateTime(
                    picked.year, picked.month, picked.day));
              }
            },
            icon: const Icon(Icons.calendar_month, size: 18),
            label: Text(_expireDate == null
                ? '选择日期'
                : _formatDate(_expireDate!)),
          ),
        ),
        if (_expireDate != null) ...[
          const SizedBox(width: 8),
          IconButton(
            tooltip: '清除',
            onPressed: () => setState(() => _expireDate = null),
            icon: const Icon(Icons.clear, color: Colors.red, size: 20),
          ),
        ],
      ],
    );
  }

  /// 日期格式化为 yyyy-MM-dd。
  String _formatDate(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

  /// 领域服务（纯逻辑，来自 packages/，可被多 app 复用）。
  static final StorageDailyService _daily = StorageDailyService();
  static final CareService _care = CareService();

  /// 是否已过期（委托 [StorageDailyService.expiryStatus] 判定，忽略时分）。
  bool _isExpired(DateTime d) {
    final probe = Item(
      containerId: widget.tagId,
      name: '',
      expireDate: d,
      createdAt: d,
      updatedAt: d,
    );
    return _daily.expiryStatus(probe) == ExpiryStatus.expired;
  }

  /// 实际保存的类别 id：未选（null）时回退到"杂物"。
  String? get _effectiveCategoryId {
    if (_categoryId != null) return _categoryId;
    return _findMiscCategoryId(_categories);
  }

  /// 当前选中/已有类别的显示名（用于查看/取出画面只读展示）。
  /// 未分类或类别已删除时显示"未分类"。
  String get _categoryDisplayName {
    if (_categoryId == null) return '未分类';
    for (final c in _categories) {
      if (c.id == _categoryId) return c.name;
    }
    return '未分类';
  }

  Future<void> _onSave({bool fromPickImage = false}) async {
    if (_isOperating) return;

    String itemName = _nameController.text.trim();
    bool hasMedia = _imagePath != null || _videoPath != null;

    // 如果物品名称为空且没有媒体文件，弹出警告并中止保存
    if (itemName.isEmpty && !hasMedia) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请填写物品名称或拍摄图片')),
      );
      return;
    }

    _isOperating = true;
    status.value = '正在保存...';

    try {
      print(
          '开始保存物品：itemName=$itemName, tagId=${widget.tagId}, hasMedia=$hasMedia');
      // 如果物品名称为空但有媒体文件，使用当前日期作为名称，格式为yyyyMMddHHmmss
      if (itemName.isEmpty && hasMedia) {
        final now = DateTime.now();
        final formatter = DateFormat('yyyyMMddHHmmss');
        itemName = formatter.format(now);
        print('自动生成名称：$itemName');
      }

      if (_mode == ItemInfoMode.add) {
        print('创建新物品');
        await _dataManager.createItem(
          containerId: widget.tagId,
          itemName: itemName,
          remark: _remarkController.text.trim(),
          imagePath: _imagePath,
          videoPath: _videoPath,
          categoryId: _effectiveCategoryId,
          expireDate: _expireDate,
          domain: _itemDomain,
        );
        print('创建物品成功');
      } else if (_mode == ItemInfoMode.edit) {
        print('编辑物品');
        if (_currentItemData != null && _currentItemData!.containsKey('id')) {
          // 将字符串转换为DateTime
          final createdAt = _currentItemData!['createdAt'] is String
              ? DateTime.parse(_currentItemData!['createdAt'])
              : _currentItemData!['createdAt'];

          final itemRecord = Item(
            id: _currentItemData!['id'],
            containerId: widget.tagId,
            name: itemName,
            remark: _remarkController.text.trim(),
            imagePath: _imagePath,
            videoPath: _videoPath,
            categoryId: _effectiveCategoryId,
            expireDate: _expireDate,
            domain: _itemDomain,
            createdAt: createdAt,
            updatedAt: DateTime.now(),
          );
          await _dataManager.updateItem(itemRecord);
          print('更新物品成功');
        }
      }

      if (mounted) {
        status.value = '保存成功';
        // 如果不是从拍照/选择按钮触发的保存，则跳转回主画面
        if (!fromPickImage) {
          Navigator.pop(context, true);
        } else {
          // 重置表单，准备添加下一个物品
          _nameController.clear();
          _remarkController.clear();
          setState(() {
            _imagePath = null;
            _videoPath = null;
          });
        }
      }
    } on ContainerTypeMismatch catch (e) {
      // 容器类型不符（已锁定且新物品类别不匹配）
      final requested = _effectiveCategoryId;
      final requestedName = _categoryNameById(requested);
      final lockedName = _categoryNameById(_lockedCategoryId);
      if (mounted) {
        status.value = '类型不符';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                '此容器只能存放「$lockedName」物品，不能存入「$requestedName」'),
          ),
        );
      }
    } on ContainerDomainMismatch catch (e) {
      // 容器业务模块不符（已锁定域且新物品 domain 不匹配）
      if (mounted) {
        status.value = '模块不符';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$_domainMismatchText')),
        );
      }
    } catch (e) {
      print('保存失败错误：$e');
      if (mounted) {
        status.value = '保存失败';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('保存失败：${e.toString()}')),
        );
      }
    } finally {
      _isOperating = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    String title;
    switch (_mode) {
      case ItemInfoMode.add:
        title = '新增物品';
        break;
      case ItemInfoMode.view:
        title = '物品详情';
        break;
      case ItemInfoMode.remove:
        title = '取出物品';
        break;
      case ItemInfoMode.edit:
        title = '修改物品';
        break;
    }

    return Scaffold(
      appBar: AppBar(
        title: Column(
          children: [
            Text(title),
            if (_mode == ItemInfoMode.view && _items.isNotEmpty)
              Text('${_currentIndex + 1}/${_items.length}',
                  style: const TextStyle(fontSize: 12)),
          ],
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: GestureDetector(
          onHorizontalDragEnd: (details) {
            // 检测左右划动（primaryVelocity 可能为 null，需兜底；
            // 加速度阈值避免轻触误触发）
            final velocity = details.primaryVelocity ?? 0.0;
            if (velocity < -50) {
              // 左划：切换到下一个物品
              _nextItem();
            } else if (velocity > 50) {
              // 右划：切换到上一个物品
              _previousItem();
            }
          },
          child: Transform.translate(
            offset: Offset(_slideOffset * MediaQuery.of(context).size.width, 0),
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('物品名称',
                              style: TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _nameController,
                            readOnly: _mode == ItemInfoMode.remove ||
                                _mode == ItemInfoMode.view,
                            decoration: InputDecoration(
                              hintText: '请输入物品名称',
                              border: const OutlineInputBorder(),
                              filled: _mode == ItemInfoMode.remove ||
                                  _mode == ItemInfoMode.view,
                              fillColor: _mode == ItemInfoMode.remove ||
                                      _mode == ItemInfoMode.view
                                  ? Colors.grey.shade200
                                  : null,
                            ),
                          ),
                          const SizedBox(height: 16),
                          // 物品类别（仅新增/修改模式）
                          if (_mode == ItemInfoMode.add ||
                              _mode == ItemInfoMode.edit) ...[
                            const Text('物品类别',
                                style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold)),
                            const SizedBox(height: 8),
                            _buildCategoryDropdown(),
                            const SizedBox(height: 16),
                            // 业务模块（仅新增/修改模式）
                            const Text('业务模块',
                                style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold)),
                            const SizedBox(height: 8),
                            _buildDomainDropdown(),
                            const SizedBox(height: 16),
                          ],
                          // 物品类别 + 业务模块（查看/取出模式：只读显示）
                          if (_mode == ItemInfoMode.view ||
                              _mode == ItemInfoMode.remove) ...[
                            Row(
                              children: [
                                const Text('物品类别：',
                                    style: TextStyle(fontSize: 14)),
                                Text(
                                  _categoryDisplayName,
                                  style: const TextStyle(
                                      fontSize: 14,
                                      color: Colors.blueGrey,
                                      fontWeight: FontWeight.w500),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                const Text('业务模块：',
                                    style: TextStyle(fontSize: 14)),
                                Text(
                                  PresetDomains.displayName(_itemDomain),
                                  style: const TextStyle(
                                      fontSize: 14,
                                      color: Colors.blueGrey,
                                      fontWeight: FontWeight.w500),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                          ],
                          // 失效日期（新增/修改：可编辑；查看/取出：只读）
                          const Text('失效日期',
                              style: TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 8),
                          if (_mode == ItemInfoMode.add ||
                              _mode == ItemInfoMode.edit)
                            _buildExpireDateEditor()
                          else
                            Row(
                              children: [
                                const Icon(Icons.event,
                                    size: 16, color: Colors.blueGrey),
                                const SizedBox(width: 4),
                                Text(
                                  _expireDate == null
                                      ? '未设置'
                                      : _formatDate(_expireDate!),
                                  style: const TextStyle(
                                      fontSize: 14,
                                      color: Colors.blueGrey,
                                      fontWeight: FontWeight.w500),
                                ),
                                if (_expireDate != null &&
                                    _isExpired(_expireDate!)) ...[
                                  const SizedBox(width: 8),
                                  const Text('已过期',
                                      style: TextStyle(
                                          fontSize: 14,
                                          color: Colors.red)),
                                ],
                              ],
                            ),
                          const SizedBox(height: 16),
                          const Text('物品图像',
                              style: TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 8),
                          if (_mode == ItemInfoMode.add ||
                              _mode == ItemInfoMode.edit) ...[
                            if (_imagePath != null) ...[
                              Image.file(File(_imagePath!),
                                  height: 150,
                                  width: double.infinity,
                                  fit: BoxFit.cover),
                              const SizedBox(height: 8)
                            ],
                            if (_videoPath != null) ...[
                              Container(
                                height: 150,
                                color: Colors.black,
                                child: const Center(
                                  child: Icon(Icons.videocam,
                                      color: Colors.white, size: 48),
                                ),
                              ),
                              const SizedBox(height: 8)
                            ],
                            Row(
                              children: [
                                ElevatedButton.icon(
                                  onPressed: _pickImage,
                                  style: ElevatedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 16, vertical: 10),
                                    backgroundColor: Colors.orange,
                                    foregroundColor: Colors.white,
                                  ),
                                  icon: const Icon(Icons.add_photo_alternate,
                                      size: 18),
                                  label: const Text('拍照/选择',
                                      style: TextStyle(fontSize: 14)),
                                ),
                                if (_imagePath != null ||
                                    _videoPath != null) ...[
                                  const SizedBox(width: 8),
                                  IconButton(
                                    onPressed: () => setState(() {
                                      _imagePath = null;
                                      _videoPath = null;
                                    }),
                                    icon: const Icon(Icons.delete,
                                        color: Colors.red),
                                  ),
                                ],
                              ],
                            ),
                          ],
                          if (_mode == ItemInfoMode.view ||
                              _mode == ItemInfoMode.remove) ...[
                            if (_imagePath != null || _videoPath != null) ...[
                              Row(
                                children: [
                                  if (_imagePath != null &&
                                      _videoPath != null) ...[
                                    Expanded(
                                      child: GestureDetector(
                                        onTap: () =>
                                            _showImageViewer(_imagePath!),
                                        child: Image.file(File(_imagePath!),
                                            height: 150, fit: BoxFit.cover),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: GestureDetector(
                                        onTap: () =>
                                            _openFullScreenVideo(_videoPath!),
                                        child: Container(
                                          height: 150,
                                          color: Colors.black,
                                          child: const Center(
                                            child: Icon(Icons.play_circle_fill,
                                                color: Colors.white, size: 48),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ] else if (_imagePath != null) ...[
                                    Expanded(
                                      child: GestureDetector(
                                        onTap: () =>
                                            _showImageViewer(_imagePath!),
                                        child: Center(
                                          child: Image.file(File(_imagePath!),
                                              height: 150, fit: BoxFit.cover),
                                        ),
                                      ),
                                    ),
                                  ] else if (_videoPath != null) ...[
                                    Expanded(
                                      child: GestureDetector(
                                        onTap: () =>
                                            _openFullScreenVideo(_videoPath!),
                                        child: Container(
                                          height: 150,
                                          color: Colors.black,
                                          child: const Center(
                                            child: Icon(Icons.play_circle_fill,
                                                color: Colors.white, size: 48),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ],
                          const SizedBox(height: 16),
                          if (_mode == ItemInfoMode.view ||
                              _mode == ItemInfoMode.remove) ...[
                            if (_remarkController.text.isNotEmpty) ...[
                              const Text('备注',
                                  style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold)),
                              const SizedBox(height: 8),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.grey.shade200,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(_remarkController.text),
                              ),
                            ],
                          ] else ...[
                            const Text('备注',
                                style: TextStyle(
                                    fontSize: 16, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _remarkController,
                              readOnly: _mode == ItemInfoMode.remove ||
                                  _mode == ItemInfoMode.view,
                              maxLines: 3,
                              decoration: InputDecoration(
                                hintText: '请输入备注信息',
                                border: const OutlineInputBorder(),
                                filled: _mode == ItemInfoMode.remove ||
                                    _mode == ItemInfoMode.view,
                                fillColor: _mode == ItemInfoMode.remove ||
                                        _mode == ItemInfoMode.view
                                    ? Colors.grey.shade200
                                    : null,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  ValueListenableBuilder<String?>(
                    valueListenable: status,
                    builder: (context, value, child) {
                      if (value != null) {
                        return Container(
                          padding: const EdgeInsets.all(8),
                          margin: const EdgeInsets.only(bottom: 8),
                          decoration: BoxDecoration(
                            color: Colors.blue[50],
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(value,
                              style: const TextStyle(fontSize: 14),
                              textAlign: TextAlign.center),
                        );
                      }
                      return const SizedBox.shrink();
                    },
                  ),
                  Row(
                    children: [
                      if (_mode == ItemInfoMode.add ||
                          _mode == ItemInfoMode.view ||
                          _mode == ItemInfoMode.edit ||
                          _mode == ItemInfoMode.remove) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: _isOperating ? null : _onCancel,
                            style: ElevatedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              foregroundColor: Colors.white,
                              backgroundColor: Colors.grey,
                              disabledBackgroundColor: Colors.grey.shade300,
                              disabledForegroundColor: Colors.grey.shade600,
                            ),
                            icon: const Icon(Icons.cancel, size: 18),
                            label: const Text('取消',
                                style: TextStyle(fontSize: 14)),
                          ),
                        ),
                      ],
                      if (_mode == ItemInfoMode.view) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: _isOperating
                                ? null
                                : () {
                                    // 查看履历
                                    final itemId =
                                        _currentItemData?['id'] as String?;
                                    if (itemId != null) {
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (context) =>
                                              ItemHistoryPage(
                                            itemId: itemId,
                                            itemName:
                                                widget.itemData?['name'] ??
                                                    widget
                                                        .itemData?['itemName'] ??
                                                    '',
                                          ),
                                        ),
                                      );
                                    }
                                  },
                            style: ElevatedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              backgroundColor: Colors.purple,
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(Icons.history, size: 18),
                            label: const Text('履历',
                                style: TextStyle(fontSize: 14)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: () =>
                                setState(() => _mode = ItemInfoMode.edit),
                            style: ElevatedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              backgroundColor: Colors.blue,
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(Icons.edit, size: 18),
                            label: const Text('修改',
                                style: TextStyle(fontSize: 14)),
                          ),
                        ),
                      ],
                      if (_mode == ItemInfoMode.view ||
                          _mode == ItemInfoMode.remove) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: _isOperating ? null : _showMoveDialog,
                            style: ElevatedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              backgroundColor: Colors.orange,
                              foregroundColor: Colors.white,
                              disabledBackgroundColor: Colors.grey.shade300,
                              disabledForegroundColor: Colors.grey.shade600,
                            ),
                            icon: const Icon(Icons.swap_horiz, size: 18),
                            label: const Text('移动',
                                style: TextStyle(fontSize: 14)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: _isOperating ? null : _onDelete,
                            style: ElevatedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              backgroundColor: Colors.red,
                              foregroundColor: Colors.white,
                              disabledBackgroundColor: Colors.grey.shade300,
                              disabledForegroundColor: Colors.grey.shade600,
                            ),
                            icon: Icon(
                              _mode == ItemInfoMode.remove
                                  ? Icons.remove_shopping_cart
                                  : Icons.delete,
                              size: 18,
                            ),
                            label: Text(
                              _mode == ItemInfoMode.remove ? '取出' : '取出',
                              style: const TextStyle(fontSize: 14),
                            ),
                          ),
                        ),
                      ],
                      if (_mode == ItemInfoMode.add ||
                          _mode == ItemInfoMode.edit) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: _isOperating ? null : _onSave,
                            style: ElevatedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              backgroundColor: Colors.green,
                              foregroundColor: Colors.white,
                              disabledBackgroundColor: Colors.grey.shade300,
                              disabledForegroundColor: Colors.grey.shade600,
                            ),
                            icon: const Icon(Icons.save, size: 18),
                            label: const Text('保存',
                                style: TextStyle(fontSize: 14)),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// 其他辅助类保持不变...

class _FullScreenImagePage extends StatelessWidget {
  final String imagePath;
  const _FullScreenImagePage({required this.imagePath});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.black,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      backgroundColor: Colors.black,
      body: Center(
        child: GestureDetector(
          onTap: () => Navigator.pop(context),
          child: Image.file(File(imagePath)),
        ),
      ),
    );
  }
}

class _FullScreenVideoPage extends StatefulWidget {
  final String videoPath;
  const _FullScreenVideoPage({required this.videoPath});

  @override
  State<_FullScreenVideoPage> createState() => _FullScreenVideoPageState();
}

class _FullScreenVideoPageState extends State<_FullScreenVideoPage> {
  late VideoPlayerController _controller;
  bool _showControls = false;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.file(File(widget.videoPath))
      ..initialize().then((_) {
        setState(() {});
        _controller.play();
      });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.black,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      backgroundColor: Colors.black,
      body: GestureDetector(
        onTap: () => setState(() => _showControls = !_showControls),
        child: Center(
          child: _controller.value.isInitialized
              ? AspectRatio(
                  aspectRatio: _controller.value.aspectRatio,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      VideoPlayer(_controller),
                      if (_showControls)
                        Positioned.fill(
                          child: Container(
                            color: Colors.black.withValues(alpha: 0.3),
                            child: Center(
                              child: IconButton(
                                onPressed: () {
                                  if (_controller.value.isPlaying) {
                                    _controller.pause();
                                  } else {
                                    _controller.play();
                                  }
                                  setState(() {});
                                },
                                icon: Icon(
                                  _controller.value.isPlaying
                                      ? Icons.pause
                                      : Icons.play_arrow,
                                  color: Colors.white,
                                  size: 48,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                )
              : const CircularProgressIndicator(),
        ),
      ),
    );
  }
}
