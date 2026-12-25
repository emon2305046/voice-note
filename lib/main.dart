import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const VoiceNotesApp());
}

class VoiceNotesApp extends StatelessWidget {
  const VoiceNotesApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF090D16),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF64DFDF),
          secondary: Color(0xFF80FFDB),
        ),
      ),
      home: const RootScreen(),
    );
  }
}

class RootScreen extends StatefulWidget {
  const RootScreen({super.key});

  @override
  State<RootScreen> createState() => _RootScreenState();
}

class _RootScreenState extends State<RootScreen> {
  String? _apiKey;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadKey();
  }

  Future<void> _loadKey() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _apiKey = prefs.getString('gemini_api_key');
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: GlassBackground(child: SizedBox.shrink()));
    }
    if (_apiKey == null || _apiKey!.trim().isEmpty) {
      return ApiKeyScreen(onSaved: _loadKey);
    }
    return HomeScreen(apiKey: _apiKey!);
  }
}

// ==================== FIRST-RUN API KEY SCREEN ====================

class ApiKeyScreen extends StatefulWidget {
  final VoidCallback onSaved;
  const ApiKeyScreen({super.key, required this.onSaved});

  @override
  State<ApiKeyScreen> createState() => _ApiKeyScreenState();
}

class _ApiKeyScreenState extends State<ApiKeyScreen> {
  final _controller = TextEditingController();

  Future<void> _save() async {
    final key = _controller.text.trim();
    if (key.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('gemini_api_key', key);
    widget.onSaved();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: GlassBackground(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: GlassCard(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.key_rounded, size: 40, color: Color(0xFF64DFDF)),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _controller,
                    obscureText: true,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      hintText: 'Gemini API Key',
                      hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.4)),
                      filled: true,
                      fillColor: Colors.white.withValues(alpha: 0.06),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      onPressed: _save,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF64DFDF).withValues(alpha: 0.9),
                        foregroundColor: Colors.black,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      child: const Text('Save', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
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

// ==================== DEEP JSON HELPERS ====================

dynamic _deepMutable(dynamic data) {
  if (data is Map) {
    return data.map((k, v) => MapEntry('$k', _deepMutable(v)));
  } else if (data is List) {
    return data.map((e) => _deepMutable(e)).toList();
  }
  return data;
}

// ==================== MAIN HOME SCREEN ====================

class HomeScreen extends StatefulWidget {
  final String apiKey;
  const HomeScreen({super.key, required this.apiKey});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _mode = 0; // 0 = Cost Note, 1 = Educational Note

  // Cost Note State
  DateTime _selectedDate = DateTime.now();
  Map<String, dynamic> _costNotes = {};
  List<Map<String, dynamic>> _costTrash = [];
  final List<Map<String, String>> _costChat = [];

  // Educational Note State
  Map<String, dynamic> _eduRoot = {
    'id': 'root',
    'name': 'Home',
    'type': 'folder',
    'pinned': false,
    'children': <dynamic>[],
  };
  List<Map<String, dynamic>> _eduPath = [];
  List<Map<String, dynamic>> _eduTrash = [];
  final List<Map<String, String>> _eduChat = [];

  @override
  void initState() {
    super.initState();
    _eduPath = [_eduRoot];
    _loadAllLocalData();
  }

  String _dateKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _loadAllLocalData() async {
    final prefs = await SharedPreferences.getInstance();
    final rawCost = prefs.getString('local_notes_v1');
    final rawCostTrash = prefs.getString('cost_trash_v1');
    final rawEdu = prefs.getString('local_edu_v1');
    final rawEduTrash = prefs.getString('edu_trash_v1');

    if (!mounted) return;
    setState(() {
      if (rawCost != null) {
        _costNotes = _deepMutable(jsonDecode(rawCost)) as Map<String, dynamic>;
      }
      if (rawCostTrash != null) {
        _costTrash = (_deepMutable(jsonDecode(rawCostTrash)) as List)
            .cast<Map<String, dynamic>>();
      }
      if (rawEdu != null) {
        _eduRoot = _deepMutable(jsonDecode(rawEdu)) as Map<String, dynamic>;
        _eduPath = [_eduRoot];
      }
      if (rawEduTrash != null) {
        _eduTrash = (_deepMutable(jsonDecode(rawEduTrash)) as List)
            .cast<Map<String, dynamic>>();
      }
    });
  }

  Future<void> _saveCostData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('local_notes_v1', jsonEncode(_costNotes));
    await prefs.setString('cost_trash_v1', jsonEncode(_costTrash));
  }

  Future<void> _saveEduData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('local_edu_v1', jsonEncode(_eduRoot));
    await prefs.setString('edu_trash_v1', jsonEncode(_eduTrash));
  }

  Map<String, dynamic> _getDayData(String key) {
    final existing = _costNotes[key];
    if (existing is Map<String, dynamic>) {
      existing['routines'] ??= <dynamic>[];
      existing['expenses'] ??= <dynamic>[];
      return existing;
    }
    return {'routines': <dynamic>[], 'expenses': <dynamic>[]};
  }

  void _showToast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(color: Colors.white)),
        backgroundColor: Colors.black87,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  // ==================== FULL DETAIL VIEW DIALOG ====================

  void _showFullDetailDialog({
    required String title,
    String? badge,
    String? subInfo,
    String? imagePath,
    VoidCallback? onEdit,
    VoidCallback? onDelete,
  }) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF141B2D),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (badge != null && badge.isNotEmpty) _buildCategoryBadge(badge),
              if (subInfo != null && subInfo.isNotEmpty) ...[
                Text(
                  subInfo,
                  style: const TextStyle(
                    fontSize: 13,
                    color: Color(0xFF80FFDB),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
              ],
              if (title.isNotEmpty)
                Text(
                  title,
                  style: const TextStyle(fontSize: 17, height: 1.45, color: Colors.white),
                ),
              if (imagePath != null && File(imagePath).existsSync()) ...[
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Image.file(File(imagePath), fit: BoxFit.contain),
                ),
              ],
            ],
          ),
        ),
        actions: [
          if (onDelete != null)
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                onDelete();
              },
              child: const Text('Delete', style: TextStyle(color: Color(0xFFFF5E7E))),
            ),
          if (onEdit != null)
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                onEdit();
              },
              child: const Text('Edit', style: TextStyle(color: Color(0xFF64DFDF))),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close', style: TextStyle(color: Colors.white60)),
          ),
        ],
      ),
    );
  }

  // ==================== CALENDAR MODAL ====================

  void _openCalendarModal() {
    DateTime viewMonth = DateTime(_selectedDate.year, _selectedDate.month);
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setCalState) {
          final daysInMonth = DateUtils.getDaysInMonth(viewMonth.year, viewMonth.month);
          final firstWeekday = DateTime(viewMonth.year, viewMonth.month, 1).weekday % 7;
          const monthNames = [
            'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
            'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
          ];

          return GlassSheet(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.chevron_left),
                      onPressed: () => setCalState(() =>
                          viewMonth = DateTime(viewMonth.year, viewMonth.month - 1)),
                    ),
                    Text(
                      '${monthNames[viewMonth.month - 1]} ${viewMonth.year}',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    IconButton(
                      icon: const Icon(Icons.chevron_right),
                      onPressed: () => setCalState(() =>
                          viewMonth = DateTime(viewMonth.year, viewMonth.month + 1)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: ['S', 'M', 'T', 'W', 'T', 'F', 'S']
                      .map((d) => Text(d,
                          style: TextStyle(fontSize: 12, color: Colors.white.withValues(alpha: 0.5))))
                      .toList(),
                ),
                const SizedBox(height: 8),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 7,
                    mainAxisSpacing: 6,
                    crossAxisSpacing: 6,
                  ),
                  itemCount: firstWeekday + daysInMonth,
                  itemBuilder: (_, idx) {
                    if (idx < firstWeekday) return const SizedBox.shrink();
                    final day = idx - firstWeekday + 1;
                    final d = DateTime(viewMonth.year, viewMonth.month, day);
                    final key = _dateKey(d);
                    final isSelected = key == _dateKey(_selectedDate);
                    final dayData = _getDayData(key);
                    final hasData = (dayData['routines'] as List).isNotEmpty ||
                        (dayData['expenses'] as List).isNotEmpty;

                    return GestureDetector(
                      onTap: () {
                        setState(() => _selectedDate = d);
                        Navigator.pop(ctx);
                      },
                      child: Container(
                        decoration: BoxDecoration(
                          color: isSelected
                              ? const Color(0xFF64DFDF)
                              : Colors.white.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              '$day',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                color: isSelected ? Colors.black : Colors.white,
                              ),
                            ),
                            if (hasData)
                              Container(
                                margin: const EdgeInsets.only(top: 2),
                                width: 5,
                                height: 5,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: isSelected ? Colors.black : const Color(0xFF80FFDB),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 12),
              ],
            ),
          );
        },
      ),
    );
  }

  // ==================== COST NOTE ACTIONS & TRASH ====================

  Future<void> _manualAddCost() async {
    final titleCtrl = TextEditingController();
    final catCtrl = TextEditingController();
    final amtCtrl = TextEditingController();
    bool isExpense = true;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDState) => AlertDialog(
          backgroundColor: const Color(0xFF141B2D),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setDState(() => isExpense = true),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: isExpense
                              ? const Color(0xFF64DFDF).withValues(alpha: 0.2)
                              : Colors.white.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text('Expense', style: TextStyle(fontSize: 13)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setDState(() => isExpense = false),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: !isExpense
                              ? const Color(0xFF64DFDF).withValues(alpha: 0.2)
                              : Colors.white.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text('Routine', style: TextStyle(fontSize: 13)),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _dialogInput(catCtrl, 'Category'),
              const SizedBox(height: 8),
              _dialogInput(titleCtrl, isExpense ? 'Item' : 'Note'),
              if (isExpense) ...[
                const SizedBox(height: 8),
                _dialogInput(amtCtrl, 'Amount', isNumber: true),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel', style: TextStyle(color: Colors.white54)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF64DFDF),
                foregroundColor: Colors.black,
              ),
              onPressed: () async {
                if (titleCtrl.text.trim().isEmpty) return;
                final key = _dateKey(_selectedDate);
                final data = _getDayData(key);
                final nowTime = TimeOfDay.now().format(context);
                if (isExpense) {
                  (data['expenses'] as List).add({
                    'time': nowTime,
                    'category': catCtrl.text.trim().isEmpty ? 'খরচ' : catCtrl.text.trim(),
                    'item': titleCtrl.text.trim(),
                    'amount': num.tryParse(amtCtrl.text.trim()) ?? 0,
                  });
                } else {
                  (data['routines'] as List).add({
                    'time': nowTime,
                    'category': catCtrl.text.trim().isEmpty ? 'রুটিন' : catCtrl.text.trim(),
                    'text': titleCtrl.text.trim(),
                  });
                }
                _costNotes[key] = data;
                await _saveCostData();
                setState(() {});
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editCostItem(String type, int index) async {
    final key = _dateKey(_selectedDate);
    final data = _getDayData(key);
    final list = data[type] as List;
    final item = list[index] as Map<String, dynamic>;

    final catCtrl = TextEditingController(text: '${item['category'] ?? ''}');
    final titleCtrl =
        TextEditingController(text: '${type == 'expenses' ? item['item'] : item['text']}');
    final amtCtrl = TextEditingController(text: '${item['amount'] ?? ''}');

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF141B2D),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _dialogInput(catCtrl, 'Category'),
            const SizedBox(height: 8),
            _dialogInput(titleCtrl, type == 'expenses' ? 'Item' : 'Note'),
            if (type == 'expenses') ...[
              const SizedBox(height: 8),
              _dialogInput(amtCtrl, 'Amount', isNumber: true),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF64DFDF),
              foregroundColor: Colors.black,
            ),
            onPressed: () async {
              item['category'] = catCtrl.text.trim();
              if (type == 'expenses') {
                item['item'] = titleCtrl.text.trim();
                item['amount'] = num.tryParse(amtCtrl.text.trim()) ?? 0;
              } else {
                item['text'] = titleCtrl.text.trim();
              }
              _costNotes[key] = data;
              await _saveCostData();
              setState(() {});
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> _moveCostToTrash(String type, int index) async {
    final key = _dateKey(_selectedDate);
    final data = _getDayData(key);
    final removed = (data[type] as List).removeAt(index) as Map<String, dynamic>;
    _costTrash.insert(0, {
      'date': key,
      'type': type,
      'item': removed,
    });
    _costNotes[key] = data;
    await _saveCostData();
    setState(() {});
  }

  void _openCostRecycleBin() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setTrashState) => GlassSheet(
          child: SizedBox(
            height: MediaQuery.of(context).size.height * 0.55,
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Recycle Bin',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF80FFDB),
                      ),
                    ),
                    if (_costTrash.isNotEmpty)
                      TextButton(
                        onPressed: () async {
                          _costTrash.clear();
                          await _saveCostData();
                          setTrashState(() {});
                          setState(() {});
                        },
                        child: const Text('All Clear',
                            style: TextStyle(color: Color(0xFFFF5E7E), fontSize: 13)),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: _costTrash.isEmpty
                      ? Center(
                          child: Icon(Icons.delete_outline_rounded,
                              size: 44, color: Colors.white.withValues(alpha: 0.15)),
                        )
                      : ListView.builder(
                          itemCount: _costTrash.length,
                          itemBuilder: (_, idx) {
                            final t = _costTrash[idx];
                            final type = t['type'] as String;
                            final item = t['item'] as Map<String, dynamic>;
                            final title = type == 'expenses'
                                ? '${item['item']} (৳${item['amount']})'
                                : '${item['text']}';
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: GlassCard(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text('${t['date']} • ${item['category'] ?? ''}',
                                              style: const TextStyle(
                                                  fontSize: 10.5, color: Color(0xFF64DFDF))),
                                          Text(title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(fontSize: 13.5)),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.restore_rounded,
                                          size: 20, color: Color(0xFF80FFDB)),
                                      onPressed: () async {
                                        final dateKey = t['date'] as String;
                                        final d = _getDayData(dateKey);
                                        (d[type] as List).add(item);
                                        _costNotes[dateKey] = d;
                                        _costTrash.removeAt(idx);
                                        await _saveCostData();
                                        setTrashState(() {});
                                        setState(() {});
                                      },
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.delete_forever_rounded,
                                          size: 20, color: Color(0xFFFF5E7E)),
                                      onPressed: () async {
                                        _costTrash.removeAt(idx);
                                        await _saveCostData();
                                        setTrashState(() {});
                                        setState(() {});
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ==================== EDUCATIONAL NOTE ACTIONS & TRASH ====================

  Map<String, dynamic> get _currentEduNode => _eduPath.last;

  Future<void> _createEduNode(String type) async {
    final ctrl = TextEditingController();
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF141B2D),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        content: _dialogInput(ctrl, type == 'folder' ? 'Folder Name' : 'Note Name'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF64DFDF),
              foregroundColor: Colors.black,
            ),
            onPressed: () async {
              final name = ctrl.text.trim();
              if (name.isEmpty) return;
              final children = _currentEduNode['children'] as List;
              if (type == 'folder') {
                children.add({
                  'id': '${DateTime.now().millisecondsSinceEpoch}',
                  'name': name,
                  'type': 'folder',
                  'pinned': false,
                  'children': <dynamic>[],
                });
              } else {
                children.add({
                  'id': '${DateTime.now().millisecondsSinceEpoch}',
                  'name': name,
                  'type': 'note',
                  'pinned': false,
                  'items': <dynamic>[],
                });
              }
              await _saveEduData();
              setState(() {});
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
  }

  Future<void> _togglePinEduNode(Map<String, dynamic> node) async {
    final currentlyPinned = node['pinned'] == true;
    if (currentlyPinned) {
      node['pinned'] = false;
    } else {
      final children = _currentEduNode['children'] as List;
      final pinCount = children.where((c) => (c as Map)['pinned'] == true).length;
      if (pinCount >= 3) {
        _showToast('Max 3 pins per folder');
        return;
      }
      node['pinned'] = true;
    }
    await _saveEduData();
    setState(() {});
  }

  Future<void> _moveEduNodeToTrash(Map<String, dynamic> node) async {
    final children = _currentEduNode['children'] as List;
    children.remove(node);
    _eduTrash.insert(0, {
      'kind': 'node',
      'parentPathNames': _eduPath.map((e) => '${e['name']}').toList(),
      'data': node,
    });
    await _saveEduData();
    setState(() {});
  }

  Future<void> _moveEduItemToTrash(int idx) async {
    final items = _currentEduNode['items'] as List;
    final removed = items.removeAt(idx) as Map<String, dynamic>;
    _eduTrash.insert(0, {
      'kind': 'item',
      'parentPathNames': _eduPath.map((e) => '${e['name']}').toList(),
      'data': removed,
    });
    await _saveEduData();
    setState(() {});
  }

  Future<void> _restoreEduTrash(int idx) async {
    final entry = _eduTrash.removeAt(idx);
    final pathNames = (entry['parentPathNames'] as List).map((e) => '$e').toList();
    final data = entry['data'] as Map<String, dynamic>;

    // Walk from _eduRoot along pathNames
    Map<String, dynamic> cursor = _eduRoot;
    for (int i = 1; i < pathNames.length; i++) {
      final targetName = pathNames[i];
      if (cursor['type'] == 'folder') {
        final children = cursor['children'] as List;
        final match = children.cast<Map<String, dynamic>?>().firstWhere(
              (c) => c?['name'] == targetName,
              orElse: () => null,
            );
        if (match != null) {
          cursor = match;
        } else {
          break;
        }
      }
    }

    if (entry['kind'] == 'item' && cursor['type'] == 'note') {
      (cursor['items'] as List).add(data);
    } else if (entry['kind'] == 'node' && cursor['type'] == 'folder') {
      (cursor['children'] as List).add(data);
    } else {
      // Fallback to Home
      if (entry['kind'] == 'node') {
        (_eduRoot['children'] as List).add(data);
      } else {
        (_eduRoot['children'] as List).add({
          'id': '${DateTime.now().millisecondsSinceEpoch}',
          'name': 'Restored',
          'type': 'note',
          'pinned': false,
          'items': [data],
        });
      }
    }

    await _saveEduData();
    setState(() {});
  }

  void _openEduRecycleBin() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setTrashState) => GlassSheet(
          child: SizedBox(
            height: MediaQuery.of(context).size.height * 0.55,
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Recycle Bin',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF80FFDB),
                      ),
                    ),
                    if (_eduTrash.isNotEmpty)
                      TextButton(
                        onPressed: () async {
                          _eduTrash.clear();
                          await _saveEduData();
                          setTrashState(() {});
                          setState(() {});
                        },
                        child: const Text('All Clear',
                            style: TextStyle(color: Color(0xFFFF5E7E), fontSize: 13)),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: _eduTrash.isEmpty
                      ? Center(
                          child: Icon(Icons.delete_outline_rounded,
                              size: 44, color: Colors.white.withValues(alpha: 0.15)),
                        )
                      : ListView.builder(
                          itemCount: _eduTrash.length,
                          itemBuilder: (_, idx) {
                            final t = _eduTrash[idx];
                            final kind = t['kind'] as String;
                            final data = t['data'] as Map<String, dynamic>;
                            final pathStr = (t['parentPathNames'] as List).join(' › ');
                            final title = kind == 'node'
                                ? '${data['name']}'
                                : '${(data['text'] ?? '').toString().isNotEmpty ? data['text'] : 'Image'}';

                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: GlassCard(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(pathStr,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                  fontSize: 10.5, color: Color(0xFF64DFDF))),
                                          Text(title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(fontSize: 13.5)),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.restore_rounded,
                                          size: 20, color: Color(0xFF80FFDB)),
                                      onPressed: () async {
                                        await _restoreEduTrash(idx);
                                        setTrashState(() {});
                                      },
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.delete_forever_rounded,
                                          size: 20, color: Color(0xFFFF5E7E)),
                                      onPressed: () async {
                                        _eduTrash.removeAt(idx);
                                        await _saveEduData();
                                        setTrashState(() {});
                                        setState(() {});
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _addEduText() async {
    final ctrl = TextEditingController();
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF141B2D),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        content: TextField(
          controller: ctrl,
          maxLines: 4,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            hintText: 'Write note...',
            filled: true,
            fillColor: Colors.white.withValues(alpha: 0.06),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF64DFDF),
              foregroundColor: Colors.black,
            ),
            onPressed: () async {
              if (ctrl.text.trim().isEmpty) return;
              (_currentEduNode['items'] as List).add({
                'text': ctrl.text.trim(),
                'imagePath': null,
              });
              await _saveEduData();
              setState(() {});
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> _pickEduImage() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: ImageSource.gallery, imageQuality: 80);
    if (picked == null) return;

    final appDir = await getApplicationDocumentsDirectory();
    final fileName = 'edu_${DateTime.now().millisecondsSinceEpoch}.jpg';
    final savedFile = await File(picked.path).copy('${appDir.path}/$fileName');

    (_currentEduNode['items'] as List).add({
      'text': '',
      'imagePath': savedFile.path,
    });
    await _saveEduData();
    setState(() {});
  }

  Future<void> _editEduItem(int idx) async {
    final items = _currentEduNode['items'] as List;
    final item = items[idx] as Map<String, dynamic>;
    final ctrl = TextEditingController(text: '${item['text'] ?? ''}');
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF141B2D),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        content: TextField(
          controller: ctrl,
          maxLines: 4,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            hintText: 'Edit Note',
            filled: true,
            fillColor: Colors.white.withValues(alpha: 0.06),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF64DFDF),
              foregroundColor: Colors.black,
            ),
            onPressed: () async {
              item['text'] = ctrl.text.trim();
              await _saveEduData();
              setState(() {});
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  // ==================== TREE HELPERS FOR MOVE / COPY / ADD ====================

  Map<String, dynamic>? _findNodeByNameRecursive(
      Map<String, dynamic> current, String name, List<Map<String, dynamic>> outParent) {
    if (current['type'] != 'folder') return null;
    final children = current['children'] as List;
    for (final c in children) {
      final child = c as Map<String, dynamic>;
      if ('${child['name']}'.toLowerCase() == name.toLowerCase()) {
        outParent.add(current);
        return child;
      }
      if (child['type'] == 'folder') {
        final found = _findNodeByNameRecursive(child, name, outParent);
        if (found != null) return found;
      }
    }
    return null;
  }

  List<Map<String, dynamic>> _navigateOrCreateFolderPath(List<String> folderNames) {
    Map<String, dynamic> cursor = _eduRoot;
    List<Map<String, dynamic>> path = [_eduRoot];

    for (final seg in folderNames) {
      final name = seg.trim();
      if (name.isEmpty || name.toLowerCase() == 'home') continue;
      if (cursor['type'] != 'folder') break;
      final children = cursor['children'] as List;
      Map<String, dynamic>? found;
      for (final c in children) {
        final m = c as Map<String, dynamic>;
        if ('${m['name']}'.toLowerCase() == name.toLowerCase() && m['type'] == 'folder') {
          found = m;
          break;
        }
      }
      if (found == null) {
        found = {
          'id': '${DateTime.now().millisecondsSinceEpoch}_$name',
          'name': name,
          'type': 'folder',
          'pinned': false,
          'children': <dynamic>[],
        };
        children.add(found);
      }
      cursor = found;
      path.add(cursor);
    }
    return path;
  }

  // ==================== AI VOICE CHAT SHEET ====================

  void _openChatSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => _AIChatSheet(
        apiKey: widget.apiKey,
        isEduMode: _mode == 1,
        messages: _mode == 0 ? _costChat : _eduChat,
        selectedDateKey: _dateKey(_selectedDate),
        costNotes: _costNotes,
        eduRoot: _eduRoot,
        eduPath: _eduPath,
        onCostOperations: (List<Map<String, dynamic>> ops) async {
          DateTime? lastDate;
          for (final op in ops) {
            final targetDate = '${op['date'] ?? _dateKey(_selectedDate)}';
            final action = '${op['action'] ?? 'add'}';
            final dayData = _getDayData(targetDate);

            final newRoutines = (op['routines'] as List? ?? [])
                .map((e) => _deepMutable(e) as Map<String, dynamic>)
                .toList();
            final newExpenses = (op['expenses'] as List? ?? [])
                .map((e) => _deepMutable(e) as Map<String, dynamic>)
                .toList();

            if (action == 'replace') {
              dayData['routines'] = newRoutines;
              dayData['expenses'] = newExpenses;
            } else {
              (dayData['routines'] as List).addAll(newRoutines);
              (dayData['expenses'] as List).addAll(newExpenses);
            }
            _costNotes[targetDate] = dayData;
            final p = DateTime.tryParse(targetDate);
            if (p != null) lastDate = p;
          }
          await _saveCostData();
          if (mounted && lastDate != null) {
            setState(() => _selectedDate = lastDate!);
          } else if (mounted) {
            setState(() {});
          }
        },
        onEduAction: (Map<String, dynamic> ai) async {
          final mode = '${ai['mode'] ?? 'answer'}';
          if (mode == 'add_edu') {
            final targetPath = (ai['target_path'] as List? ?? []).map((e) => '$e').toList();
            final newItems = (ai['new_items'] as List? ?? []).map((e) => '$e').toList();

            Map<String, dynamic> cursor = _eduRoot;
            List<Map<String, dynamic>> newPath = [_eduRoot];

            final cleanSegs = targetPath
                .where((s) => s.trim().isNotEmpty && s.trim().toLowerCase() != 'home')
                .toList();

            for (int i = 0; i < cleanSegs.length; i++) {
              final segName = cleanSegs[i].trim();
              final isLast = (i == cleanSegs.length - 1);
              if (cursor['type'] == 'folder') {
                final children = cursor['children'] as List;
                Map<String, dynamic>? found;
                for (final c in children) {
                  final m = c as Map<String, dynamic>;
                  if ('${m['name']}'.toLowerCase() == segName.toLowerCase()) {
                    found = m;
                    break;
                  }
                }
                if (found == null) {
                  found = isLast
                      ? {
                          'id': '${DateTime.now().millisecondsSinceEpoch}_$i',
                          'name': segName,
                          'type': 'note',
                          'pinned': false,
                          'items': <dynamic>[],
                        }
                      : {
                          'id': '${DateTime.now().millisecondsSinceEpoch}_$i',
                          'name': segName,
                          'type': 'folder',
                          'pinned': false,
                          'children': <dynamic>[],
                        };
                  children.add(found);
                }
                cursor = found;
                newPath.add(cursor);
              }
            }

            if (cursor['type'] == 'folder') {
              final children = cursor['children'] as List;
              Map<String, dynamic>? quickNote;
              for (final c in children) {
                final m = c as Map<String, dynamic>;
                if (m['type'] == 'note') {
                  quickNote = m;
                  break;
                }
              }
              if (quickNote == null) {
                quickNote = {
                  'id': '${DateTime.now().millisecondsSinceEpoch}',
                  'name': 'Notes',
                  'type': 'note',
                  'pinned': false,
                  'items': <dynamic>[],
                };
                children.add(quickNote);
              }
              cursor = quickNote;
              newPath.add(cursor);
            }

            final items = cursor['items'] as List;
            for (final txt in newItems) {
              items.add({'text': txt, 'imagePath': null});
            }
            await _saveEduData();
            if (mounted) setState(() => _eduPath = newPath);
          } else if (mode == 'move_edu' || mode == 'copy_edu') {
            final sourceName = '${ai['source_name'] ?? ''}'.trim();
            final destPathNames =
                (ai['destination_path'] as List? ?? []).map((e) => '$e').toList();

            if (sourceName.isNotEmpty) {
              final parentRef = <Map<String, dynamic>>[];
              final targetNode = _findNodeByNameRecursive(_eduRoot, sourceName, parentRef);
              if (targetNode != null && parentRef.isNotEmpty) {
                final destPath = _navigateOrCreateFolderPath(destPathNames);
                final destFolder = destPath.last;
                if (destFolder['type'] == 'folder') {
                  if (mode == 'move_edu') {
                    (parentRef.first['children'] as List).remove(targetNode);
                    (destFolder['children'] as List).add(targetNode);
                  } else {
                    final cloned = _deepMutable(jsonDecode(jsonEncode(targetNode)))
                        as Map<String, dynamic>;
                    cloned['id'] = '${DateTime.now().millisecondsSinceEpoch}_copy';
                    (destFolder['children'] as List).add(cloned);
                  }
                  await _saveEduData();
                  if (mounted) setState(() => _eduPath = destPath);
                }
              }
            }
          }
        },
      ),
    );
  }

  Widget _dialogInput(TextEditingController ctrl, String hint, {bool isNumber = false}) {
    return TextField(
      controller: ctrl,
      keyboardType: isNumber ? TextInputType.number : TextInputType.text,
      style: const TextStyle(color: Colors.white),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.4)),
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.06),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }

  Widget _buildCategoryBadge(String? category) {
    if (category == null || category.trim().isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(right: 8),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0xFF64DFDF).withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        category,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w500,
          color: const Color(0xFF64DFDF).withValues(alpha: 0.95),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: GlassBackground(
        child: SafeArea(
          child: Stack(
            children: [
              Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: GlassCard(
                      padding: const EdgeInsets.all(4),
                      borderRadius: 24,
                      child: Row(
                        children: [
                          _modeTab(0, 'Cost Note'),
                          _modeTab(1, 'Educational Note'),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: _mode == 0 ? _buildCostView() : _buildEduView(),
                  ),
                ],
              ),
              Positioned(
                bottom: 18,
                left: 0,
                right: 0,
                child: Center(
                  child: GestureDetector(
                    onTap: _openChatSheet,
                    child: Container(
                      width: 68,
                      height: 68,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const LinearGradient(
                          colors: [Color(0xFF64DFDF), Color(0xFF80FFDB)],
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF64DFDF).withValues(alpha: 0.45),
                            blurRadius: 24,
                            spreadRadius: 2,
                          ),
                        ],
                      ),
                      child: const Icon(Icons.mic_rounded, color: Colors.black, size: 32),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _modeTab(int idx, String label) {
    final active = _mode == idx;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _mode = idx),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? const Color(0xFF64DFDF).withValues(alpha: 0.2) : Colors.transparent,
            borderRadius: BorderRadius.circular(20),
            border: active
                ? Border.all(color: const Color(0xFF64DFDF).withValues(alpha: 0.35))
                : null,
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: active ? const Color(0xFF80FFDB) : Colors.white60,
            ),
          ),
        ),
      ),
    );
  }

  // ==================== COMPACT COST VIEW ====================

  Widget _buildCostView() {
    final key = _dateKey(_selectedDate);
    final dayData = _getDayData(key);
    final routines = dayData['routines'] as List;
    final expenses = dayData['expenses'] as List;

    num totalExpense = 0;
    for (final e in expenses) {
      final m = e as Map;
      totalExpense += (m['amount'] is num) ? m['amount'] : num.tryParse('${m['amount']}') ?? 0;
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  GestureDetector(
                    onTap: _openCalendarModal,
                    child: GlassCard(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      borderRadius: 20,
                      child: Row(
                        children: [
                          const Icon(Icons.calendar_month_rounded,
                              size: 17, color: Color(0xFF64DFDF)),
                          const SizedBox(width: 6),
                          Text(key,
                              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  GlassCard(
                    padding: EdgeInsets.zero,
                    borderRadius: 20,
                    child: IconButton(
                      constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                      icon: const Icon(Icons.add, size: 19),
                      onPressed: _manualAddCost,
                    ),
                  ),
                  const SizedBox(width: 6),
                  GlassCard(
                    padding: EdgeInsets.zero,
                    borderRadius: 20,
                    child: IconButton(
                      constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                      icon: Icon(
                        Icons.delete_outline_rounded,
                        size: 19,
                        color: _costTrash.isNotEmpty ? const Color(0xFFFF8FA3) : Colors.white60,
                      ),
                      onPressed: _openCostRecycleBin,
                    ),
                  ),
                ],
              ),
              if (totalExpense > 0)
                GlassCard(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  borderRadius: 20,
                  child: Text(
                    '৳ $totalExpense',
                    style: const TextStyle(
                      color: Color(0xFF80FFDB),
                      fontWeight: FontWeight.bold,
                      fontSize: 13.5,
                    ),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: (routines.isEmpty && expenses.isEmpty)
              ? Center(
                  child: Icon(
                    Icons.graphic_eq_rounded,
                    size: 48,
                    color: Colors.white.withValues(alpha: 0.14),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 100),
                  children: [
                    ...routines.asMap().entries.map((entry) {
                      final i = entry.key;
                      final item = entry.value as Map<String, dynamic>;
                      final text = '${item['text'] ?? ''}';
                      final cat = item['category']?.toString();
                      final time = '${item['time'] ?? ''}';
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 7),
                        child: GestureDetector(
                          onTap: () => _showFullDetailDialog(
                            title: text,
                            badge: cat,
                            subInfo: time,
                            onEdit: () => _editCostItem('routines', i),
                            onDelete: () => _moveCostToTrash('routines', i),
                          ),
                          child: GlassCard(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                            borderRadius: 14,
                            child: Row(
                              children: [
                                Text(time,
                                    style:
                                        const TextStyle(fontSize: 11, color: Color(0xFF64DFDF))),
                                const SizedBox(width: 8),
                                _buildCategoryBadge(cat),
                                Expanded(
                                  child: Text(
                                    text,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 13.5),
                                  ),
                                ),
                                GestureDetector(
                                  onTap: () => _moveCostToTrash('routines', i),
                                  child: Padding(
                                    padding: const EdgeInsets.only(left: 8),
                                    child: Icon(Icons.close,
                                        size: 16, color: Colors.white.withValues(alpha: 0.35)),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),
                    ...expenses.asMap().entries.map((entry) {
                      final i = entry.key;
                      final item = entry.value as Map<String, dynamic>;
                      final title = '${item['item'] ?? ''}';
                      final cat = item['category']?.toString();
                      final time = '${item['time'] ?? ''}';
                      final amt = '${item['amount'] ?? 0}';
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 7),
                        child: GestureDetector(
                          onTap: () => _showFullDetailDialog(
                            title: title,
                            badge: cat,
                            subInfo: '$time • ৳$amt',
                            onEdit: () => _editCostItem('expenses', i),
                            onDelete: () => _moveCostToTrash('expenses', i),
                          ),
                          child: GlassCard(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                            borderRadius: 14,
                            child: Row(
                              children: [
                                Text(time,
                                    style: TextStyle(
                                        fontSize: 11, color: Colors.white.withValues(alpha: 0.5))),
                                const SizedBox(width: 8),
                                _buildCategoryBadge(cat),
                                Expanded(
                                  child: Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 13.5),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text('৳$amt',
                                    style: const TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF80FFDB))),
                                GestureDetector(
                                  onTap: () => _moveCostToTrash('expenses', i),
                                  child: Padding(
                                    padding: const EdgeInsets.only(left: 8),
                                    child: Icon(Icons.close,
                                        size: 16, color: Colors.white.withValues(alpha: 0.35)),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),
                  ],
                ),
        ),
      ],
    );
  }

  // ==================== COMPACT EDUCATIONAL VIEW ====================

  Widget _buildEduView() {
    final current = _currentEduNode;
    final isFolder = current['type'] == 'folder';

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: _eduPath.asMap().entries.map((e) {
                      final idx = e.key;
                      final node = e.value;
                      return Row(
                        children: [
                          GestureDetector(
                            onTap: () =>
                                setState(() => _eduPath = _eduPath.sublist(0, idx + 1)),
                            child: Text(
                              '${node['name']}',
                              style: const TextStyle(
                                fontSize: 13,
                                color: Color(0xFF64DFDF),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (idx < _eduPath.length - 1)
                            const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 4),
                              child: Icon(Icons.chevron_right, size: 16, color: Colors.white54),
                            ),
                        ],
                      );
                    }).toList(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (isFolder) ...[
                _chipBtn('+ Folder', () => _createEduNode('folder')),
                const SizedBox(width: 5),
                _chipBtn('+ Note', () => _createEduNode('note')),
              ] else ...[
                _chipBtn('+ Text', _addEduText),
                const SizedBox(width: 5),
                _chipBtn('+ Image', _pickEduImage),
              ],
              const SizedBox(width: 5),
              GestureDetector(
                onTap: _openEduRecycleBin,
                child: GlassCard(
                  padding: const EdgeInsets.all(7),
                  borderRadius: 14,
                  child: Icon(
                    Icons.delete_outline_rounded,
                    size: 16,
                    color: _eduTrash.isNotEmpty ? const Color(0xFFFF8FA3) : Colors.white70,
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: isFolder ? _buildEduFolderList() : _buildEduNoteItems(),
        ),
      ],
    );
  }

  Widget _chipBtn(String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: GlassCard(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        borderRadius: 14,
        child: Text(label, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500)),
      ),
    );
  }

  Widget _buildEduFolderList() {
    final children = (_currentEduNode['children'] as List? ?? []);
    if (children.isEmpty) {
      return Center(
        child: Icon(Icons.folder_open_rounded,
            size: 48, color: Colors.white.withValues(alpha: 0.14)),
      );
    }

    // Sort pinned items to the top
    final pinned = children.where((c) => (c as Map)['pinned'] == true).toList();
    final unpinned = children.where((c) => (c as Map)['pinned'] != true).toList();
    final sorted = [...pinned, ...unpinned];

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 100),
      itemCount: sorted.length,
      itemBuilder: (_, idx) {
        final node = sorted[idx] as Map<String, dynamic>;
        final isFolder = node['type'] == 'folder';
        final isPinned = node['pinned'] == true;
        return Padding(
          padding: const EdgeInsets.only(bottom: 7),
          child: GestureDetector(
            onTap: () => setState(() => _eduPath.add(node)),
            child: GlassCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              borderRadius: 14,
              child: Row(
                children: [
                  Icon(
                    isFolder ? Icons.folder_rounded : Icons.description_rounded,
                    color: isFolder ? const Color(0xFF64DFDF) : const Color(0xFF80FFDB),
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${node['name']}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => _togglePinEduNode(node),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Icon(
                        isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                        size: 17,
                        color: isPinned
                            ? const Color(0xFF80FFDB)
                            : Colors.white.withValues(alpha: 0.35),
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => _moveEduNodeToTrash(node),
                    child: Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: Icon(Icons.close,
                          size: 16, color: Colors.white.withValues(alpha: 0.35)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildEduNoteItems() {
    final items = (_currentEduNode['items'] as List? ?? []);
    if (items.isEmpty) {
      return Center(
        child: Icon(Icons.edit_note_rounded,
            size: 48, color: Colors.white.withValues(alpha: 0.14)),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 100),
      itemCount: items.length,
      itemBuilder: (_, idx) {
        final item = items[idx] as Map<String, dynamic>;
        final imgPath = item['imagePath'] as String?;
        final txt = '${item['text'] ?? ''}';
        final hasImg = imgPath != null && File(imgPath).existsSync();
        return Padding(
          padding: const EdgeInsets.only(bottom: 7),
          child: GestureDetector(
            onTap: () => _showFullDetailDialog(
              title: txt.isEmpty ? 'Image Note' : txt,
              imagePath: imgPath,
              onEdit: txt.isNotEmpty ? () => _editEduItem(idx) : null,
              onDelete: () => _moveEduItemToTrash(idx),
            ),
            child: GlassCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              borderRadius: 14,
              child: Row(
                children: [
                  if (hasImg)
                    const Padding(
                      padding: EdgeInsets.only(right: 8),
                      child: Icon(Icons.image_rounded, size: 18, color: Color(0xFF64DFDF)),
                    ),
                  Expanded(
                    child: Text(
                      txt.isNotEmpty ? txt : 'Image Attachment',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13.5),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => _moveEduItemToTrash(idx),
                    child: Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Icon(Icons.close,
                          size: 16, color: Colors.white.withValues(alpha: 0.35)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

// ==================== AI CHAT BOTTOM SHEET ====================

class _AIChatSheet extends StatefulWidget {
  final String apiKey;
  final bool isEduMode;
  final List<Map<String, String>> messages;
  final String selectedDateKey;
  final Map<String, dynamic> costNotes;
  final Map<String, dynamic> eduRoot;
  final List<Map<String, dynamic>> eduPath;
  final Future<void> Function(List<Map<String, dynamic>> ops) onCostOperations;
  final Future<void> Function(Map<String, dynamic> ai) onEduAction;

  const _AIChatSheet({
    required this.apiKey,
    required this.isEduMode,
    required this.messages,
    required this.selectedDateKey,
    required this.costNotes,
    required this.eduRoot,
    required this.eduPath,
    required this.onCostOperations,
    required this.onEduAction,
  });

  @override
  State<_AIChatSheet> createState() => _AIChatSheetState();
}

class _AIChatSheetState extends State<_AIChatSheet> {
  final _recorder = AudioRecorder();
  final _inputCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  bool _isRecording = false;
  bool _isProcessing = false;
  String _eduAiMode = 'bot'; // 'bot' or 'intelligent'

  @override
  void dispose() {
    _recorder.dispose();
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _toggleMic() async {
    if (_isProcessing) return;
    if (_isRecording) {
      final path = await _recorder.stop();
      setState(() => _isRecording = false);
      if (path != null) {
        final file = File(path);
        if (await file.exists()) {
          final bytes = await file.readAsBytes();
          if (bytes.isNotEmpty) {
            await _callAI(audioBase64: base64Encode(bytes));
          }
        }
      }
    } else {
      if (await _recorder.hasPermission()) {
        final dir = await getTemporaryDirectory();
        final path = '${dir.path}/chat_${DateTime.now().millisecondsSinceEpoch}.m4a';
        await _recorder.start(const RecordConfig(encoder: AudioEncoder.aacLc), path: path);
        setState(() => _isRecording = true);
      }
    }
  }

  Future<void> _sendText() async {
    final txt = _inputCtrl.text.trim();
    if (txt.isEmpty || _isProcessing) return;
    _inputCtrl.clear();
    await _callAI(textInput: txt);
  }

  Map<String, dynamic> _sanitizeEduForPrompt(Map<String, dynamic> node) {
    if (node['type'] == 'folder') {
      return {
        'name': node['name'],
        'type': 'folder',
        'children': (node['children'] as List? ?? [])
            .map((c) => _sanitizeEduForPrompt(c as Map<String, dynamic>))
            .toList(),
      };
    } else {
      return {
        'name': node['name'],
        'type': 'note',
        'items': (node['items'] as List? ?? [])
            .map((i) => (i as Map)['text'] ?? '')
            .where((t) => '$t'.isNotEmpty)
            .toList(),
      };
    }
  }

  Future<void> _callAI({String? audioBase64, String? textInput}) async {
    setState(() {
      widget.messages.add({'role': 'user', 'text': textInput ?? '🎙️ Voice'});
      _isProcessing = true;
    });
    _scrollToBottom();

    try {
      final now = DateTime.now();
      final isIntelligent = widget.isEduMode && _eduAiMode == 'intelligent';
      final model = isIntelligent ? 'gemini-3.8-flash' : 'gemini-3.5-flash-lite';
      final thinkingLevel = isIntelligent ? 'low' : 'minimal';

      String prompt;
      if (!widget.isEduMode) {
        prompt = '''
You are an ultra-fast, minimal AI assistant for daily expenses and routines.
Current real date-time: ${now.toIso8601String()}
Currently selected date: ${widget.selectedDateKey}
All saved cost/routine data: ${jsonEncode(widget.costNotes)}

Rules:
1. MULTI-DATE SUPPORT: A single voice/text input may mention items for MULTIPLE different dates (e.g., "yesterday 30 taka tea and today 50 taka rickshaw"). Return one object in "operations" per date!
2. ADDING: Summarize long stories into 2-4 words with a short 1-2 word "category". Use "action": "add".
3. UPDATING/EDITING EXISTING DATA: If user asks to update/change an existing item on a date (e.g., "change 20 taka lunch to 50 taka and update category"), use "action": "replace" for that date, and return the COMPLETE updated "routines" and "expenses" lists for that date with the requested change applied!
4. QUESTIONS/SUMMARIES: If user asks a question (total expense, highest category in range, summary), leave "operations": [] and put the clear, concise answer in "reply".

Respond ONLY with JSON:
{
  "reply": "Short helpful reply in user's language",
  "operations": [
    {
      "date": "YYYY-MM-DD",
      "action": "add" | "replace",
      "routines": [{"time": "HH:MM AM/PM", "category": "...", "text": "..."}],
      "expenses": [{"time": "HH:MM AM/PM", "category": "...", "item": "...", "amount": 0}]
    }
  ]
}
''';
      } else {
        final currentPathNames = widget.eduPath.map((e) => e['name']).join(' > ');
        final cleanTree = _sanitizeEduForPrompt(widget.eduRoot);
        final extraIntelligentRule = isIntelligent
            ? '''
INTELLIGENT MODE ACTIVE:
- You also act as an expert tutor. If the user asks a question about ANY study topic, give a DIRECT, SHORT, INFORMATIVE, cleanly structured (bullet points) answer in "reply" with ZERO fluff or extra filler explanation.
- If the user asks to explain/answer a topic AND save/add it to a specific folder/note, put the concise explanation in "reply" AND set "mode": "add_edu" with "target_path" and "new_items" containing the cleanly summarized points!
'''
            : '';

        prompt = '''
You are an AI study assistant managing nested folders and educational notes.
Currently opened path: $currentPathNames
Full educational notes tree: ${jsonEncode(cleanTree)}
$extraIntelligentRule
Actions ("mode"):
1. "add_edu": Summarize learnings into concise bullet points in "new_items": ["..."]. Set "target_path": ["FolderName", "NoteName"] (excluding "Home"; if unspecified, use current opened path excluding "Home").
2. "move_edu" or "copy_edu": Move or copy a file/folder. Set "source_name": "exact name of file/folder", and "destination_path": ["TargetFolder", ...].
3. "answer": Summarize notes or answer questions directly in "reply".

Respond ONLY with JSON:
{
  "mode": "add_edu" | "move_edu" | "copy_edu" | "answer",
  "target_path": [],
  "new_items": [],
  "source_name": "",
  "destination_path": [],
  "reply": "..."
}
''';
      }

      final parts = <Map<String, dynamic>>[{'text': prompt}];
      if (textInput != null) parts.add({'text': 'User: $textInput'});
      if (audioBase64 != null) {
        parts.add({'inlineData': {'mimeType': 'audio/mp4', 'data': audioBase64}});
      }

      final url = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=${widget.apiKey}',
      );

      final res = await http
          .post(
            url,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'contents': [
                {'parts': parts}
              ],
              'generationConfig': {
                'responseMimeType': 'application/json',
                'temperature': 0.2,
                'thinkingConfig': {'thinkingLevel': thinkingLevel},
              },
            }),
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        final rawText = decoded['candidates'][0]['content']['parts'][0]['text'] as String;
        final clean = rawText.replaceAll('```json', '').replaceAll('```', '').trim();
        final ai = jsonDecode(clean) as Map<String, dynamic>;
        final reply = '${ai['reply'] ?? 'Done.'}';

        if (!widget.isEduMode) {
          final ops = (ai['operations'] as List? ?? [])
              .map((e) => _deepMutable(e) as Map<String, dynamic>)
              .toList();
          if (ops.isNotEmpty) {
            await widget.onCostOperations(ops);
          }
        } else {
          await widget.onEduAction(ai);
        }

        if (mounted) {
          setState(() => widget.messages.add({'role': 'ai', 'text': reply}));
        }
      } else {
        if (mounted) {
          setState(() => widget.messages
              .add({'role': 'ai', 'text': 'API Error (${res.statusCode})'}));
        }
      }
    } on TimeoutException {
      if (mounted) {
        setState(() => widget.messages
            .add({'role': 'ai', 'text': 'Timed out (15s). Check internet.'}));
      }
    } catch (e) {
      if (mounted) {
        setState(() => widget.messages.add({'role': 'ai', 'text': 'Error: $e'}));
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
      _scrollToBottom();
    }
  }

  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 100), () {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: GlassSheet(
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.58,
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    widget.isEduMode ? 'Study AI' : 'Cost AI',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF80FFDB),
                    ),
                  ),
                  if (widget.isEduMode)
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        children: [
                          _aiModeChip('bot', 'Bot'),
                          _aiModeChip('intelligent', 'Intelligent'),
                        ],
                      ),
                    ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              Expanded(
                child: ListView.builder(
                  controller: _scrollCtrl,
                  itemCount: widget.messages.length,
                  itemBuilder: (_, idx) {
                    final m = widget.messages[idx];
                    final isUser = m['role'] == 'user';
                    return Align(
                      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        constraints: BoxConstraints(
                          maxWidth: MediaQuery.of(context).size.width * 0.8,
                        ),
                        decoration: BoxDecoration(
                          color: isUser
                              ? const Color(0xFF64DFDF).withValues(alpha: 0.2)
                              : Colors.white.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: isUser
                                ? const Color(0xFF64DFDF).withValues(alpha: 0.3)
                                : Colors.white.withValues(alpha: 0.12),
                          ),
                        ),
                        child: Text(m['text'] ?? '', style: const TextStyle(fontSize: 13.5)),
                      ),
                    );
                  },
                ),
              ),
              if (_isProcessing)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 6),
                  child: LinearProgressIndicator(
                    minHeight: 2,
                    color: Color(0xFF64DFDF),
                    backgroundColor: Colors.transparent,
                  ),
                ),
              const SizedBox(height: 6),
              Row(
                children: [
                  GestureDetector(
                    onTap: _toggleMic,
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _isRecording
                            ? const Color(0xFFFF5E7E)
                            : const Color(0xFF64DFDF).withValues(alpha: 0.2),
                        border: Border.all(
                          color: _isRecording
                              ? const Color(0xFFFF5E7E)
                              : const Color(0xFF64DFDF),
                        ),
                      ),
                      child: Icon(
                        _isRecording ? Icons.stop_rounded : Icons.mic_rounded,
                        color: _isRecording ? Colors.black : const Color(0xFF64DFDF),
                        size: 22,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _inputCtrl,
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                      decoration: InputDecoration(
                        hintText: '...',
                        filled: true,
                        fillColor: Colors.white.withValues(alpha: 0.06),
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(20),
                          borderSide: BorderSide.none,
                        ),
                      ),
                      onSubmitted: (_) => _sendText(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.send_rounded, color: Color(0xFF64DFDF)),
                    onPressed: _sendText,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _aiModeChip(String id, String label) {
    final active = _eduAiMode == id;
    return GestureDetector(
      onTap: () => setState(() => _eduAiMode = id),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF64DFDF).withValues(alpha: 0.25) : Colors.transparent,
          borderRadius: BorderRadius.circular(13),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: active ? const Color(0xFF80FFDB) : Colors.white60,
          ),
        ),
      ),
    );
  }
}

// ==================== GLASSMORPHISM WIDGETS ====================

class GlassBackground extends StatelessWidget {
  final Widget child;
  const GlassBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF090D16), Color(0xFF111827), Color(0xFF0B111E)],
            ),
          ),
        ),
        Positioned(
          top: -80,
          left: -60,
          child: Container(
            width: 260,
            height: 260,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFF64DFDF).withValues(alpha: 0.14),
            ),
          ),
        ),
        Positioned(
          bottom: -100,
          right: -60,
          child: Container(
            width: 280,
            height: 280,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFF7400B8).withValues(alpha: 0.18),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;

  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.borderRadius = 18,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(borderRadius),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.12),
              width: 1,
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

class GlassSheet extends StatelessWidget {
  final Widget child;
  const GlassSheet({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          decoration: BoxDecoration(
            color: const Color(0xFF12192A).withValues(alpha: 0.9),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
            border: Border(
              top: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}
