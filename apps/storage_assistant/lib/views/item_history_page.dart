import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../data/app_data_manager.dart';
import 'package:storage_core/storage_core.dart';

/// 物品履历页：显示某物品的完整操作时间线。
class ItemHistoryPage extends StatefulWidget {
  final String itemId;
  final String itemName;
  const ItemHistoryPage({super.key, required this.itemId, required this.itemName});

  @override
  State<ItemHistoryPage> createState() => _ItemHistoryPageState();
}

class _ItemHistoryPageState extends State<ItemHistoryPage> {
  final AppDataManager _dm = AppDataManager();
  List<ItemEvent> _events = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _isLoading = true);
    _events = await _dm.getItemHistory(widget.itemId);
    setState(() => _isLoading = false);
  }

  IconData _iconForType(ItemEventType type) {
    switch (type) {
      case ItemEventType.create:
        return Icons.add_circle;
      case ItemEventType.edit:
        return Icons.edit;
      case ItemEventType.delete:
        return Icons.delete;
      case ItemEventType.rename:
        return Icons.badge;
      case ItemEventType.move:
        return Icons.swap_horiz;
    }
  }

  Color _colorForType(ItemEventType type) {
    switch (type) {
      case ItemEventType.create:
        return Colors.green;
      case ItemEventType.edit:
        return Colors.blue;
      case ItemEventType.delete:
        return Colors.red;
      case ItemEventType.rename:
        return Colors.purple;
      case ItemEventType.move:
        return Colors.orange;
    }
  }

  String _typeLabel(ItemEventType type) {
    switch (type) {
      case ItemEventType.create:
        return '创建';
      case ItemEventType.edit:
        return '编辑';
      case ItemEventType.delete:
        return '删除';
      case ItemEventType.rename:
        return '改名';
      case ItemEventType.move:
        return '移动';
    }
  }

  @override
  Widget build(BuildContext context) {
    final formatter = DateFormat('yyyy-MM-dd HH:mm');
    return Scaffold(
      appBar: AppBar(
        title: Text('「${widget.itemName}」的履历'),
        centerTitle: true,
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _events.isEmpty
              ? Center(
                  child: Text(
                    '暂无操作记录',
                    style: TextStyle(color: Colors.grey.shade500),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: _events.length,
                  itemBuilder: (context, index) {
                    final event = _events[index];
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              radius: 10,
                              backgroundColor:
                                  _colorForType(event.type).withAlpha(50),
                              child: Icon(
                                _iconForType(event.type),
                                color: _colorForType(event.type),
                                size: 12,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _typeLabel(event.type),
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: _colorForType(event.type),
                              ),
                            ),
                            const Spacer(),
                            Text(
                              formatter.format(event.occurredAt),
                              style: TextStyle(
                                  fontSize: 12, color: Colors.grey.shade500),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Padding(
                          padding: const EdgeInsets.only(left: 26),
                          child: Text(
                            event.detail,
                            style: TextStyle(
                                fontSize: 13, color: Colors.grey.shade800),
                          ),
                        ),
                        if (event.containerFrom != null ||
                            event.containerTo != null)
                          Padding(
                            padding: const EdgeInsets.only(left: 26, top: 4),
                            child: Row(
                              children: [
                                Icon(Icons.swap_horiz,
                                    size: 12, color: Colors.orange),
                                const SizedBox(width: 4),
                                Text(
                                  '${event.containerFrom ?? '?'} → ${event.containerTo ?? '?'}',
                                  style: TextStyle(
                                      fontSize: 12, color: Colors.orange),
                                ),
                              ],
                            ),
                          ),
                        const SizedBox(height: 16),
                      ],
                    );
                  },
                ),
    );
  }
}
