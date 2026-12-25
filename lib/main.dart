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
  String _selectedModel = 'gemini-3.5-flash-lite';

  Future<void> _save() async {
    final key = _controller.text.trim();
    if (key.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('gemini_api_key', key);
    await prefs.setString('gemini_model', _selectedModel);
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
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      _modelPill('gemini-3.5-flash-lite', 'Fastest'),
                      const SizedBox(width: 8),
                      _modelPill('gemini-3.8-flash', 'Smart'),
                    ],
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

  Widget _modelPill(String modelId, String label) {
    final active = _selectedModel == modelId;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _selectedModel = modelId),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active
                ? const Color(0xFF64DFDF).withValues(alpha: 0.2)
                : Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: active ? const Color(0xFF64DFDF) : Colors.white.withValues(alpha: 0.1),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: active ? const Color(0xFF80FFDB) : Colors.white70,
            ),
          ),
        ),
      ),
    );
  }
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
  final List<Map<String, String>> _costChat = [];

  // Educational Note State
  Map<String, dynamic> _eduRoot = {
    'id': 'root',
    'name': 'Home',
    'type': 'folder',
    'children': <dynamic>[],
  };
  List<Map<String, dynamic>> _eduPath = [];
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
    final rawEdu = prefs.getString('local_edu_v1');
    if (!mounted) return;
    setState(() {
      if (rawCost != null) {
        _costNotes = Map<String, dynamic>.from(jsonDecode(rawCost) as Map);
      }
      if (rawEdu != null) {
        _eduRoot = Map<String, dynamic>.from(jsonDecode(rawEdu) as Map);
        _eduPath = [_eduRoot];
      }
    });
  }

  Future<void> _saveCostData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('local_notes_v1', jsonEncode(_costNotes));
  }

  Future<void> _saveEduData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('local_edu_v1', jsonEncode(_eduRoot));
  }

  Map<String, dynamic> _getDayData(String key) {
    final existing = _costNotes[key];
    if (existing is Map) {
      final m = Map<String, dynamic>.from(existing);
      return {
        'routines': (m['routines'] as List? ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList(),
        'expenses': (m['expenses'] as List? ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList(),
      };
    }
    return {'routines': <Map<String, dynamic>>[], 'expenses': <Map<String, dynamic>>[]};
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

  // ==================== MANUAL COST ADD / EDIT ====================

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
              _dialogInput(catCtrl, 'Category (e.g. নাস্তা)'),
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
    final list = data[type] as List<Map<String, dynamic>>;
    final item = list[index];

    final catCtrl = TextEditingController(text: '${item['category'] ?? ''}');
    final titleCtrl = TextEditingController(text: '${type == 'expenses' ? item['item'] : item['text']}');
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

  Future<void> _deleteCostItem(String type, int index) async {
    final key = _dateKey(_selectedDate);
    final data = _getDayData(key);
    (data[type] as List).removeAt(index);
    _costNotes[key] = data;
    await _saveCostData();
    setState(() {});
  }

  // ==================== EDUCATIONAL NOTE ACTIONS ====================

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
                  'children': <dynamic>[],
                });
              } else {
                children.add({
                  'id': '${DateTime.now().millisecondsSinceEpoch}',
                  'name': name,
                  'type': 'note',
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
    final item = items[idx] as Map;
    final ctrl = TextEditingController(text: '${item['text'] ?? ''}');
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF141B2D),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        content: _dialogInput(ctrl, 'Edit Note'),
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
        onCostUpdated: (String targetDate, Map<String, dynamic> updatedDay) async {
          _costNotes[targetDate] = updatedDay;
          await _saveCostData();
          final parsed = DateTime.tryParse(targetDate);
          if (mounted) {
            setState(() {
              if (parsed != null) _selectedDate = parsed;
            });
          }
        },
        onEduUpdated: (List<String> targetPathNames, List<String> newItems) async {
          // Navigate or create folders/note along targetPathNames
          Map<String, dynamic> cursor = _eduRoot;
          List<Map<String, dynamic>> newPath = [_eduRoot];

          for (int i = 0; i < targetPathNames.length; i++) {
            final segName = targetPathNames[i].trim();
            if (segName.isEmpty || segName.toLowerCase() == 'home') continue;
            final isLast = (i == targetPathNames.length - 1);

            if (cursor['type'] == 'folder') {
              final children = cursor['children'] as List;
              Map<String, dynamic>? found;
              for (final c in children) {
                if ((c['name'] as String).toLowerCase() == segName.toLowerCase()) {
                  found = Map<String, dynamic>.from(c as Map);
                  // Keep reference to actual object in tree
                  final idx = children.indexOf(c);
                  children[idx] = found;
                  break;
                }
              }
              if (found == null) {
                found = isLast
                    ? {
                        'id': '${DateTime.now().millisecondsSinceEpoch}_$i',
                        'name': segName,
                        'type': 'note',
                        'items': <dynamic>[],
                      }
                    : {
                        'id': '${DateTime.now().millisecondsSinceEpoch}_$i',
                        'name': segName,
                        'type': 'folder',
                        'children': <dynamic>[],
                      };
                children.add(found);
              }
              cursor = found;
              newPath.add(cursor);
            }
          }

          if (cursor['type'] == 'folder') {
            // If path ended at a folder, add/create a 'Quick Notes' note inside
            final children = cursor['children'] as List;
            Map<String, dynamic>? quickNote;
            for (final c in children) {
              if (c['type'] == 'note') {
                quickNote = c as Map<String, dynamic>;
                break;
              }
            }
            if (quickNote == null) {
              quickNote = {
                'id': '${DateTime.now().millisecondsSinceEpoch}',
                'name': 'Notes',
                'type': 'note',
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
          if (mounted) {
            setState(() => _eduPath = newPath);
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
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0xFF64DFDF).withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        category,
        style: TextStyle(
          fontSize: 10.5,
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
                  // Top Mode Switcher: Cost Note | Educational Note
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

              // Bottom Floating Mic Button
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

  // ==================== COST VIEW ====================

  Widget _buildCostView() {
    final key = _dateKey(_selectedDate);
    final dayData = _getDayData(key);
    final routines = dayData['routines'] as List<Map<String, dynamic>>;
    final expenses = dayData['expenses'] as List<Map<String, dynamic>>;

    num totalExpense = 0;
    for (final e in expenses) {
      totalExpense += (e['amount'] is num) ? e['amount'] : num.tryParse('${e['amount']}') ?? 0;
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
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                      borderRadius: 20,
                      child: Row(
                        children: [
                          const Icon(Icons.calendar_month_rounded,
                              size: 18, color: Color(0xFF64DFDF)),
                          const SizedBox(width: 8),
                          Text(key,
                              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GlassCard(
                    padding: EdgeInsets.zero,
                    borderRadius: 20,
                    child: IconButton(
                      icon: const Icon(Icons.add, size: 20),
                      onPressed: _manualAddCost,
                    ),
                  ),
                ],
              ),
              if (totalExpense > 0)
                GlassCard(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  borderRadius: 20,
                  child: Text(
                    '৳ $totalExpense',
                    style: const TextStyle(
                      color: Color(0xFF80FFDB),
                      fontWeight: FontWeight.bold,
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
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
                  children: [
                    ...routines.asMap().entries.map((entry) {
                      final i = entry.key;
                      final item = entry.value;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: GlassCard(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          child: Row(
                            children: [
                              Text('${item['time'] ?? ''}',
                                  style: const TextStyle(fontSize: 11.5, color: Color(0xFF64DFDF))),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _buildCategoryBadge(item['category']?.toString()),
                                    Text('${item['text'] ?? ''}',
                                        style: const TextStyle(fontSize: 14.5)),
                                  ],
                                ),
                              ),
                              IconButton(
                                icon: Icon(Icons.edit_outlined,
                                    size: 17, color: Colors.white.withValues(alpha: 0.5)),
                                onPressed: () => _editCostItem('routines', i),
                              ),
                              IconButton(
                                icon: Icon(Icons.close,
                                    size: 17, color: Colors.white.withValues(alpha: 0.4)),
                                onPressed: () => _deleteCostItem('routines', i),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                    ...expenses.asMap().entries.map((entry) {
                      final i = entry.key;
                      final item = entry.value;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: GlassCard(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          child: Row(
                            children: [
                              Text('${item['time'] ?? ''}',
                                  style: TextStyle(
                                      fontSize: 11.5, color: Colors.white.withValues(alpha: 0.5))),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _buildCategoryBadge(item['category']?.toString()),
                                    Text('${item['item'] ?? ''}',
                                        style: const TextStyle(fontSize: 14.5)),
                                  ],
                                ),
                              ),
                              Text('৳${item['amount'] ?? 0}',
                                  style: const TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF80FFDB))),
                              IconButton(
                                icon: Icon(Icons.edit_outlined,
                                    size: 17, color: Colors.white.withValues(alpha: 0.5)),
                                onPressed: () => _editCostItem('expenses', i),
                              ),
                              IconButton(
                                icon: Icon(Icons.close,
                                    size: 17, color: Colors.white.withValues(alpha: 0.4)),
                                onPressed: () => _deleteCostItem('expenses', i),
                              ),
                            ],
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

  // ==================== EDUCATIONAL VIEW ====================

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
                const SizedBox(width: 6),
                _chipBtn('+ Note', () => _createEduNode('note')),
              ] else ...[
                _chipBtn('+ Text', _addEduText),
                const SizedBox(width: 6),
                _chipBtn('+ Image', _pickEduImage),
              ],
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
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        borderRadius: 14,
        child: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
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
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
      itemCount: children.length,
      itemBuilder: (_, idx) {
        final node = Map<String, dynamic>.from(children[idx] as Map);
        children[idx] = node;
        final isFolder = node['type'] == 'folder';
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: GestureDetector(
            onTap: () => setState(() => _eduPath.add(node)),
            child: GlassCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Icon(
                    isFolder ? Icons.folder_rounded : Icons.description_rounded,
                    color: isFolder ? const Color(0xFF64DFDF) : const Color(0xFF80FFDB),
                    size: 22,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text('${node['name']}', style: const TextStyle(fontSize: 15)),
                  ),
                  IconButton(
                    icon: Icon(Icons.close, size: 17, color: Colors.white.withValues(alpha: 0.35)),
                    onPressed: () async {
                      children.removeAt(idx);
                      await _saveEduData();
                      setState(() {});
                    },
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
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
      itemCount: items.length,
      itemBuilder: (_, idx) {
        final item = items[idx] as Map;
        final imgPath = item['imagePath'] as String?;
        final txt = '${item['text'] ?? ''}';
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: GlassCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(txt, style: const TextStyle(fontSize: 14.5)),
                    ),
                    if (txt.isNotEmpty)
                      IconButton(
                        icon: Icon(Icons.edit_outlined,
                            size: 17, color: Colors.white.withValues(alpha: 0.5)),
                        onPressed: () => _editEduItem(idx),
                      ),
                    IconButton(
                      icon: Icon(Icons.close,
                          size: 17, color: Colors.white.withValues(alpha: 0.35)),
                      onPressed: () async {
                        items.removeAt(idx);
                        await _saveEduData();
                        setState(() {});
                      },
                    ),
                  ],
                ),
                if (imgPath != null && File(imgPath).existsSync()) ...[
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.file(
                      File(imgPath),
                      width: double.infinity,
                      height: 180,
                      fit: BoxFit.cover,
                    ),
                  ),
                ],
              ],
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
  final Future<void> Function(String targetDate, Map<String, dynamic> updatedDay) onCostUpdated;
  final Future<void> Function(List<String> targetPathNames, List<String> newItems) onEduUpdated;

  const _AIChatSheet({
    required this.apiKey,
    required this.isEduMode,
    required this.messages,
    required this.selectedDateKey,
    required this.costNotes,
    required this.eduRoot,
    required this.eduPath,
    required this.onCostUpdated,
    required this.onEduUpdated,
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
            .map((c) => _sanitizeEduForPrompt(Map<String, dynamic>.from(c as Map)))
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
      widget.messages.add({'role': 'user', 'text': textInput ?? '🎙️ Voice Message'});
      _isProcessing = true;
    });
    _scrollToBottom();

    try {
      final prefs = await SharedPreferences.getInstance();
      final model = prefs.getString('gemini_model') ?? 'gemini-3.5-flash-lite';
      final now = DateTime.now();

      String prompt;
      if (!widget.isEduMode) {
        prompt = '''
You are an ultra-fast, minimal AI assistant for daily expenses and routines.
Current real date-time: ${now.toIso8601String()}
Selected date: ${widget.selectedDateKey}
All saved cost/routine data: ${jsonEncode(widget.costNotes)}

Rules:
1. If user wants to ADD/EDIT expenses or routines:
   - Summarize long stories into 2-4 words with a short 1-2 word "category".
   - Resolve relative dates ("গতকাল", "yesterday") to YYYY-MM-DD, else "${widget.selectedDateKey}".
   - Set "mode": "add" (or "edit" if modifying existing items on target_date, returning full updated lists).
   - Provide a short confirmation in "reply" (in user's language, e.g., "✅ আজকের সকালের নাস্তায় ৫০ টাকা অ্যাড করা হয়েছে।").
2. If user ASKS A QUESTION (e.g., total expense on a date, highest spending category in a range, summary):
   - Calculate accurately from the saved data above.
   - Set "mode": "answer" and put the clear, concise answer in "reply".

Respond ONLY with JSON:
{
  "mode": "add" | "edit" | "answer",
  "target_date": "YYYY-MM-DD",
  "reply": "...",
  "routines": [{"time": "HH:MM AM/PM", "category": "...", "text": "..."}],
  "expenses": [{"time": "HH:MM AM/PM", "category": "...", "item": "...", "amount": 0}]
}
''';
      } else {
        final currentPathNames = widget.eduPath.map((e) => e['name']).join(' > ');
        final cleanTree = _sanitizeEduForPrompt(widget.eduRoot);
        prompt = '''
You are an ultra-fast, minimal AI study assistant managing nested folders and educational notes.
Currently opened path: $currentPathNames
Full educational notes tree: ${jsonEncode(cleanTree)}

Rules:
1. If user wants to ADD notes/learnings:
   - Summarize concisely into clean bullet points ("new_items": ["..."]).
   - Determine "target_path": list of folder/note names from root (excluding "Home"), e.g. ["Flutter", "Riverpod"]. If user didn't specify a folder, use the currently opened path (excluding "Home").
   - Set "mode": "add_edu" and a short confirmation in "reply" (in user's language).
2. If user asks to SUMMARIZE or asks a question about learned notes in a folder/note:
   - Set "mode": "answer" and put a clear, structured summary in "reply".

Respond ONLY with JSON:
{
  "mode": "add_edu" | "answer",
  "target_path": ["FolderName", "NoteName"],
  "new_items": ["..."],
  "reply": "..."
}
''';
      }

      final parts = <Map<String, dynamic>>[{'text': prompt}];
      if (textInput != null) parts.add({'text': 'User: $textInput'});
      if (audioBase64 != null) {
        parts.add({'inlineData': {'mimeType': 'audio/mp4', 'data': audioBase64}});
      }

      final thinkingLevel = model == 'gemini-3.5-flash-lite' ? 'minimal' : 'low';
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
          .timeout(const Duration(seconds: 20));

      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        final rawText = decoded['candidates'][0]['content']['parts'][0]['text'] as String;
        final clean = rawText.replaceAll('```json', '').replaceAll('```', '').trim();
        final ai = jsonDecode(clean) as Map<String, dynamic>;

        final mode = '${ai['mode'] ?? 'answer'}';
        final reply = '${ai['reply'] ?? 'Done.'}';

        if (!widget.isEduMode && (mode == 'add' || mode == 'edit')) {
          final targetDate = '${ai['target_date'] ?? widget.selectedDateKey}';
          final existing = widget.costNotes[targetDate] as Map?;
          final dayData = existing != null
              ? {
                  'routines': (existing['routines'] as List? ?? [])
                      .map((e) => Map<String, dynamic>.from(e as Map))
                      .toList(),
                  'expenses': (existing['expenses'] as List? ?? [])
                      .map((e) => Map<String, dynamic>.from(e as Map))
                      .toList(),
                }
              : {'routines': <Map<String, dynamic>>[], 'expenses': <Map<String, dynamic>>[]};

          final newRoutines = (ai['routines'] as List? ?? [])
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
          final newExpenses = (ai['expenses'] as List? ?? [])
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();

          if (mode == 'edit') {
            dayData['routines'] = newRoutines;
            dayData['expenses'] = newExpenses;
          } else {
            (dayData['routines'] as List).addAll(newRoutines);
            (dayData['expenses'] as List).addAll(newExpenses);
          }
          await widget.onCostUpdated(targetDate, dayData);
        } else if (widget.isEduMode && mode == 'add_edu') {
          final targetPath = (ai['target_path'] as List? ?? []).map((e) => '$e').toList();
          final newItems = (ai['new_items'] as List? ?? []).map((e) => '$e').toList();
          await widget.onEduUpdated(targetPath, newItems);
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
            .add({'role': 'ai', 'text': 'Timed out. Check internet.'}));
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
          height: MediaQuery.of(context).size.height * 0.56,
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    widget.isEduMode ? 'Study AI Assistant' : 'Cost AI Assistant',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF80FFDB),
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
                          maxWidth: MediaQuery.of(context).size.width * 0.78,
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
