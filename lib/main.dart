import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart';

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
      theme: ThemeData(
        useMaterial3: true,
        fontFamily: 'Roboto',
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
  String _provider = 'gemini'; // 'gemini', 'openai', 'claude'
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
      _provider = prefs.getString('ai_provider') ?? 'gemini';
      _apiKey = prefs.getString('active_api_key') ?? prefs.getString('gemini_api_key');
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(backgroundColor: Color(0xFFFFFDF5), body: SizedBox.shrink());
    }
    if (_apiKey == null || _apiKey!.trim().isEmpty) {
      return ApiSetupScreen(
        initialProvider: _provider,
        onSaved: _loadKey,
      );
    }
    return HomeScreen(
      apiKey: _apiKey!,
      provider: _provider,
      onApiChanged: _loadKey,
    );
  }
}

// ==================== FIRST-RUN API SETUP SCREEN ====================

class ApiSetupScreen extends StatefulWidget {
  final String initialProvider;
  final VoidCallback onSaved;
  const ApiSetupScreen({super.key, required this.initialProvider, required this.onSaved});

  @override
  State<ApiSetupScreen> createState() => _ApiSetupScreenState();
}

class _ApiSetupScreenState extends State<ApiSetupScreen> {
  final _controller = TextEditingController();
  late String _selectedProvider;

  @override
  void initState() {
    super.initState();
    _selectedProvider = widget.initialProvider;
  }

  Future<void> _save() async {
    final key = _controller.text.trim();
    if (key.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('ai_provider', _selectedProvider);
    await prefs.setString('active_api_key', key);
    await prefs.setString('key_$_selectedProvider', key);
    widget.onSaved();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFFFDF5),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: NeoBox(
            color: Colors.white,
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.vpn_key_rounded, size: 38, color: Colors.black),
                const SizedBox(height: 16),
                Row(
                  children: [
                    _providerChip('gemini', 'Gemini'),
                    const SizedBox(width: 8),
                    _providerChip('openai', 'ChatGPT'),
                    const SizedBox(width: 8),
                    _providerChip('claude', 'Claude'),
                  ],
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _controller,
                  obscureText: true,
                  style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w600),
                  decoration: InputDecoration(
                    hintText: '${_selectedProvider.toUpperCase()} API Key',
                    hintStyle: const TextStyle(color: Colors.black38),
                    filled: true,
                    fillColor: const Color(0xFFF3F0E6),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Colors.black, width: 2),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Colors.black, width: 2.5),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                GestureDetector(
                  onTap: _save,
                  child: NeoBox(
                    color: const Color(0xFFFFE66D),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: const Center(
                      child: Text('Save & Start',
                          style: TextStyle(
                              color: Colors.black, fontWeight: FontWeight.w900, fontSize: 15)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _providerChip(String id, String label) {
    final active = _selectedProvider == id;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _selectedProvider = id),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? const Color(0xFFA8F0C6) : const Color(0xFFF3F0E6),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.black, width: active ? 2.5 : 1.5),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: active ? FontWeight.w900 : FontWeight.w600,
              color: Colors.black,
            ),
          ),
        ),
      ),
    );
  }
}

// ==================== DEEP JSON HELPER ====================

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
  final String provider;
  final VoidCallback onApiChanged;

  const HomeScreen({
    super.key,
    required this.apiKey,
    required this.provider,
    required this.onApiChanged,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _mode = 0; // 0 = Cost Note (Neo-Brutalism), 1 = Educational Note (Neumorphism)

  // Cost Note State
  DateTime _selectedDate = DateTime.now();
  Map<String, dynamic> _costNotes = {};
  List> _costTrash = [];
  final List> _costChat = [];

  // Educational Note State
  Map<String, dynamic> _eduRoot = {
    'id': 'root',
    'name': 'Home',
    'type': 'folder',
    'pinned': false,
    'children': <dynamic>[],
  };
  List> _eduPath = [];
  List> _eduTrash = [];
  final List> _eduChat = [];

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
        _costTrash =
            (_deepMutable(jsonDecode(rawCostTrash)) as List).cast>();
      }
      if (rawEdu != null) {
        _eduRoot = _deepMutable(jsonDecode(rawEdu)) as Map<String, dynamic>;
        _eduPath = [_eduRoot];
      }
      if (rawEduTrash != null) {
        _eduTrash =
            (_deepMutable(jsonDecode(rawEduTrash)) as List).cast>();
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

  // ==================== CHANGE API DIALOG (BOTTOM-LEFT) ====================

  Future<void> _openChangeApiDialog() async {
    final prefs = await SharedPreferences.getInstance();
    String selectedProv = prefs.getString('ai_provider') ?? widget.provider;
    final keyCtrl = TextEditingController(
      text: prefs.getString('key_$selectedProv') ?? widget.apiKey,
    );

    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDState) => AlertDialog(
          backgroundColor: const Color(0xFFFFFDF5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Colors.black, width: 2.5),
          ),
          title: const Text('Change API',
              style: TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 17)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  _dialogProvChip('gemini', 'Gemini', selectedProv, (v) {
                    setDState(() {
                      selectedProv = v;
                      keyCtrl.text = prefs.getString('key_$v') ?? '';
                    });
                  }),
                  const SizedBox(width: 6),
                  _dialogProvChip('openai', 'ChatGPT', selectedProv, (v) {
                    setDState(() {
                      selectedProv = v;
                      keyCtrl.text = prefs.getString('key_$v') ?? '';
                    });
                  }),
                  const SizedBox(width: 6),
                  _dialogProvChip('claude', 'Claude', selectedProv, (v) {
                    setDState(() {
                      selectedProv = v;
                      keyCtrl.text = prefs.getString('key_$v') ?? '';
                    });
                  }),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: keyCtrl,
                obscureText: true,
                style: const TextStyle(color: Colors.black, fontSize: 14),
                decoration: InputDecoration(
                  hintText: '${selectedProv.toUpperCase()} API Key',
                  hintStyle: const TextStyle(color: Colors.black38),
                  filled: true,
                  fillColor: Colors.white,
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: Colors.black, width: 2),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: Colors.black, width: 2.5),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel', style: TextStyle(color: Colors.black54)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFFFE66D),
                foregroundColor: Colors.black,
                side: const BorderSide(color: Colors.black, width: 2),
                elevation: 0,
              ),
              onPressed: () async {
                final k = keyCtrl.text.trim();
                if (k.isEmpty) return;
                await prefs.setString('ai_provider', selectedProv);
                await prefs.setString('active_api_key', k);
                await prefs.setString('key_$selectedProv', k);
                widget.onApiChanged();
                if (ctx.mounted) Navigator.pop(ctx);
                _showToast('Switched to ${selectedProv.toUpperCase()}');
              },
              child: const Text('Save', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dialogProvChip(
      String id, String label, String current, ValueChanged<String> onPick) {
    final active = id == current;
    return Expanded(
      child: GestureDetector(
        onTap: () => onPick(id),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? const Color(0xFFA8F0C6) : Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.black, width: active ? 2 : 1.2),
          ),
          child: Text(label,
              style: TextStyle(
                  fontSize: 11.5,
                  color: Colors.black,
                  fontWeight: active ? FontWeight.w900 : FontWeight.w600)),
        ),
      ),
    );
  }

  // ==================== FULL DETAIL DIALOG ====================

  void _showFullDetailDialog({
    required String title,
    String? badge,
    String? subInfo,
    String? imagePath,
    VoidCallback? onEdit,
    VoidCallback? onDelete,
  }) {
    final isNeo = _mode == 0;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isNeo ? const Color(0xFFFFFDF5) : const Color(0xFFE4E9F2),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(isNeo ? 14 : 22),
          side: isNeo ? const BorderSide(color: Colors.black, width: 2.5) : BorderSide.none,
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (badge != null && badge.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: isNeo ? const Color(0xFFFFE66D) : const Color(0xFF0D9488),
                    borderRadius: BorderRadius.circular(8),
                    border: isNeo ? Border.all(color: Colors.black, width: 1.5) : null,
                  ),
                  child: Text(
                    badge,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: isNeo ? Colors.black : Colors.white,
                    ),
                  ),
                ),
              if (subInfo != null && subInfo.isNotEmpty) ...[
                Text(
                  subInfo,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: isNeo ? Colors.black87 : const Color(0xFF0F766E),
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
              ],
              if (title.isNotEmpty)
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 17,
                    height: 1.45,
                    fontWeight: FontWeight.w600,
                    color: isNeo ? Colors.black : const Color(0xFF1E293B),
                  ),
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
              child: const Text('Delete',
                  style: TextStyle(color: Color(0xFFE11D48), fontWeight: FontWeight.w700)),
            ),
          if (onEdit != null)
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                onEdit();
              },
              child: Text('Edit',
                  style: TextStyle(
                      color: isNeo ? Colors.black : const Color(0xFF0D9488),
                      fontWeight: FontWeight.w800)),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Close',
                style: TextStyle(color: isNeo ? Colors.black54 : Colors.blueGrey)),
          ),
        ],
      ),
    );
  }

  // ==================== CALENDAR MODAL (NEO-BRUTALISM) ====================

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

          return Container(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
            decoration: const BoxDecoration(
              color: Color(0xFFFFFDF5),
              borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              border: Border(
                top: BorderSide(color: Colors.black, width: 3),
                left: BorderSide(color: Colors.black, width: 3),
                right: BorderSide(color: Colors.black, width: 3),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.chevron_left, color: Colors.black),
                      onPressed: () => setCalState(() =>
                          viewMonth = DateTime(viewMonth.year, viewMonth.month - 1)),
                    ),
                    Text(
                      '${monthNames[viewMonth.month - 1]} ${viewMonth.year}',
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.w900, color: Colors.black),
                    ),
                    IconButton(
                      icon: const Icon(Icons.chevron_right, color: Colors.black),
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
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w800, color: Colors.black54)))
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
                              ? const Color(0xFFFFE66D)
                              : (hasData ? const Color(0xFFA8F0C6) : Colors.white),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: Colors.black,
                            width: isSelected ? 2.5 : 1.5,
                          ),
                        ),
                        child: Center(
                          child: Text(
                            '$day',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: isSelected ? FontWeight.w900 : FontWeight.w700,
                              color: Colors.black,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // ==================== COST NOTE ACTIONS & TRASH ====================

  Future<void> _manualAddCost() async {
    final catCtrl = TextEditingController();
    final titleCtrl = TextEditingController();
    final amtCtrl = TextEditingController();
    final timeCtrl = TextEditingController(text: 'Not Mentioned');
    bool isExpense = true;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDState) => AlertDialog(
          backgroundColor: const Color(0xFFFFFDF5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Colors.black, width: 2.5),
          ),
          content: SingleChildScrollView(
            child: Column(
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
                            color: isExpense ? const Color(0xFFFFE66D) : Colors.white,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.black, width: 2),
                          ),
                          child: const Text('Expense',
                              style: TextStyle(color: Colors.black, fontWeight: FontWeight.w800)),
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
                            color: !isExpense ? const Color(0xFFA8F0C6) : Colors.white,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.black, width: 2),
                          ),
                          child: const Text('Routine',
                              style: TextStyle(color: Colors.black, fontWeight: FontWeight.w800)),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _neoInput(catCtrl, 'Category (e.g. Grill)'),
                const SizedBox(height: 8),
                _neoInput(titleCtrl, isExpense ? 'Detail (optional)' : 'Routine Note'),
                if (isExpense) ...[
                  const SizedBox(height: 8),
                  _neoInput(amtCtrl, 'Amount', isNumber: true),
                ],
                const SizedBox(height: 8),
                _neoInput(timeCtrl, 'Time (e.g. 12:00 PM / Not Mentioned)'),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel', style: TextStyle(color: Colors.black54)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFA8F0C6),
                foregroundColor: Colors.black,
                side: const BorderSide(color: Colors.black, width: 2),
                elevation: 0,
              ),
              onPressed: () async {
                final cat = catCtrl.text.trim();
                final det = titleCtrl.text.trim();
                if (cat.isEmpty && det.isEmpty) return;
                final key = _dateKey(_selectedDate);
                final data = _getDayData(key);
                final t = timeCtrl.text.trim().isEmpty ? 'Not Mentioned' : timeCtrl.text.trim();
                if (isExpense) {
                  (data['expenses'] as List).add({
                    'time': t,
                    'category': cat.isEmpty ? det : cat,
                    'item': det,
                    'amount': num.tryParse(amtCtrl.text.trim()) ?? 0,
                  });
                } else {
                  (data['routines'] as List).add({
                    'time': t,
                    'category': cat.isEmpty ? 'Routine' : cat,
                    'text': det.isEmpty ? cat : det,
                  });
                }
                _costNotes[key] = data;
                await _saveCostData();
                setState(() {});
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Add', style: TextStyle(fontWeight: FontWeight.w800)),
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
        TextEditingController(text: '${type == 'expenses' ? (item['item'] ?? '') : (item['text'] ?? '')}');
    final amtCtrl = TextEditingController(text: '${item['amount'] ?? 0}');
    final timeCtrl = TextEditingController(text: '${item['time'] ?? 'Not Mentioned'}');

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFFFFDF5),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Colors.black, width: 2.5),
        ),
        title: const Text('Edit Entry',
            style: TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 16)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _neoInput(catCtrl, 'Category'),
              const SizedBox(height: 8),
              _neoInput(titleCtrl, type == 'expenses' ? 'Detail (optional)' : 'Note'),
              if (type == 'expenses') ...[
                const SizedBox(height: 8),
                _neoInput(amtCtrl, 'Amount', isNumber: true),
              ],
              const SizedBox(height: 8),
              _neoInput(timeCtrl, 'Time'),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: GestureDetector(
                  onTap: () => timeCtrl.text = 'Not Mentioned',
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFE66D),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: Colors.black, width: 1.5),
                    ),
                    child: const Text('Set Not Mentioned',
                        style: TextStyle(
                            fontSize: 11, color: Colors.black, fontWeight: FontWeight.w700)),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: Colors.black54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFA8F0C6),
              foregroundColor: Colors.black,
              side: const BorderSide(color: Colors.black, width: 2),
              elevation: 0,
            ),
            onPressed: () async {
              item['category'] = catCtrl.text.trim();
              item['time'] =
                  timeCtrl.text.trim().isEmpty ? 'Not Mentioned' : timeCtrl.text.trim();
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
            child: const Text('Save', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }

  Future<void> _moveCostToTrash(String type, int index) async {
    final key = _dateKey(_selectedDate);
    final data = _getDayData(key);
    final removed = (data[type] as List).removeAt(index) as Map<String, dynamic>;
    _costTrash.insert(0, {'date': key, 'type': type, 'item': removed});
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
        builder: (ctx, setTrashState) => Container(
          height: MediaQuery.of(context).size.height * 0.55,
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
          decoration: const BoxDecoration(
            color: Color(0xFFFFFDF5),
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            border: Border(
              top: BorderSide(color: Colors.black, width: 3),
              left: BorderSide(color: Colors.black, width: 3),
              right: BorderSide(color: Colors.black, width: 3),
            ),
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Cost Recycle Bin',
                      style: TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w900, color: Colors.black)),
                  if (_costTrash.isNotEmpty)
                    TextButton(
                      onPressed: () async {
                        _costTrash.clear();
                        await _saveCostData();
                        setTrashState(() {});
                        setState(() {});
                      },
                      child: const Text('All Clear',
                          style: TextStyle(
                              color: Color(0xFFE11D48), fontWeight: FontWeight.w800)),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Expanded(
                child: _costTrash.isEmpty
                    ? const Center(
                        child: Icon(Icons.delete_outline_rounded, size: 44, color: Colors.black26))
                    : ListView.builder(
                        itemCount: _costTrash.length,
                        itemBuilder: (_, idx) {
                          final t = _costTrash[idx];
                          final type = t['type'] as String;
                          final item = t['item'] as Map<String, dynamic>;
                          final label = type == 'expenses'
                              ? '${item['category']} (৳${item['amount']})'
                              : '${item['category']}: ${item['text']}';
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: NeoBox(
                              color: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text('${t['date']} • ${item['time'] ?? ''}',
                                            style: const TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w700,
                                                color: Colors.black54)),
                                        Text(label,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w700,
                                                color: Colors.black)),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.restore_rounded,
                                        size: 20, color: Color(0xFF059669)),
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
                                        size: 20, color: Color(0xFFE11D48)),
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
    );
  }

  // ==================== EDUCATIONAL NOTE ACTIONS & TRASH (NEUMORPHISM) ====================

  Map<String, dynamic> get _currentEduNode => _eduPath.last;

  Future<void> _createEduNode(String type) async {
    final ctrl = TextEditingController();
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFE4E9F2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        content: _neuInput(ctrl, type == 'folder' ? 'Folder Name' : 'Note Name'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: Colors.blueGrey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0D9488),
              foregroundColor: Colors.white,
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

    Map<String, dynamic> cursor = _eduRoot;
    for (int i = 1; i < pathNames.length; i++) {
      final targetName = pathNames[i];
      if (cursor['type'] == 'folder') {
        final children = cursor['children'] as List;
        final match = children.cast?>().firstWhere(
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
        builder: (ctx, setTrashState) => Container(
          height: MediaQuery.of(context).size.height * 0.55,
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
          decoration: const BoxDecoration(
            color: Color(0xFFE4E9F2),
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Note Recycle Bin',
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF1E293B))),
                  if (_eduTrash.isNotEmpty)
                    TextButton(
                      onPressed: () async {
                        _eduTrash.clear();
                        await _saveEduData();
                        setTrashState(() {});
                        setState(() {});
                      },
                      child: const Text('All Clear',
                          style: TextStyle(
                              color: Color(0xFFE11D48), fontWeight: FontWeight.w700)),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Expanded(
                child: _eduTrash.isEmpty
                    ? const Center(
                        child: Icon(Icons.delete_outline_rounded, size: 44, color: Colors.black26))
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
                            padding: const EdgeInsets.only(bottom: 10),
                            child: NeuBox(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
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
                                                fontSize: 10.5,
                                                color: Color(0xFF0D9488),
                                                fontWeight: FontWeight.w600)),
                                        Text(title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                                fontSize: 13.5, color: Color(0xFF1E293B))),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.restore_rounded,
                                        size: 20, color: Color(0xFF0D9488)),
                                    onPressed: () async {
                                      await _restoreEduTrash(idx);
                                      setTrashState(() {});
                                    },
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.delete_forever_rounded,
                                        size: 20, color: Color(0xFFE11D48)),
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
    );
  }

  Future<void> _addEduText() async {
    final ctrl = TextEditingController();
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFE4E9F2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        content: TextField(
          controller: ctrl,
          maxLines: 4,
          style: const TextStyle(color: Color(0xFF1E293B)),
          decoration: InputDecoration(
            hintText: 'Write note...',
            filled: true,
            fillColor: Colors.white.withValues(alpha: 0.65),
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: Colors.blueGrey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0D9488),
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              if (ctrl.text.trim().isEmpty) return;
              (_currentEduNode['items'] as List)
                  .add({'text': ctrl.text.trim(), 'imagePath': null});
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

    (_currentEduNode['items'] as List).add({'text': '', 'imagePath': savedFile.path});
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
        backgroundColor: const Color(0xFFE4E9F2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        content: TextField(
          controller: ctrl,
          maxLines: 4,
          style: const TextStyle(color: Color(0xFF1E293B)),
          decoration: InputDecoration(
            hintText: 'Edit Note',
            filled: true,
            fillColor: Colors.white.withValues(alpha: 0.65),
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: Colors.blueGrey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0D9488),
              foregroundColor: Colors.white,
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
      Map<String, dynamic> current, String name, List> outParent) {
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

  List> _navigateOrCreateFolderPath(List<String> folderNames) {
    Map<String, dynamic> cursor = _eduRoot;
    List> path = [_eduRoot];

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

  // ==================== AI CHAT SHEET TRIGGER ====================

  void _openChatSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => _AIChatSheet(
        apiKey: widget.apiKey,
        provider: widget.provider,
        isEduMode: _mode == 1,
        messages: _mode == 0 ? _costChat : _eduChat,
        selectedDateKey: _dateKey(_selectedDate),
        costNotes: _costNotes,
        eduRoot: _eduRoot,
        eduPath: _eduPath,
        onCostOperations: (List> ops) async {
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
            List> newPath = [_eduRoot];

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
              final parentRef = >[];
              final targetNode = _findNodeByNameRecursive(_eduRoot, sourceName, parentRef);
              if (targetNode != null && parentRef.isNotEmpty) {
                final destPath = _navigateOrCreateFolderPath(destPathNames);
                final destFolder = destPath.last;
                if (destFolder['type'] == 'folder') {
                  if (mode == 'move_edu') {
                    (parentRef.first['children'] as List).remove(targetNode);
                    (destFolder['children'] as List).add(targetNode);
                  } else {
                    final cloned =
                        _deepMutable(jsonDecode(jsonEncode(targetNode))) as Map<String, dynamic>;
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

  Widget _neoInput(TextEditingController ctrl, String hint, {bool isNumber = false}) {
    return TextField(
      controller: ctrl,
      keyboardType: isNumber ? TextInputType.number : TextInputType.text,
      style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w600, fontSize: 14),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: Colors.black38),
        filled: true,
        fillColor: Colors.white,
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Colors.black, width: 2),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Colors.black, width: 2.5),
        ),
      ),
    );
  }

  Widget _neuInput(TextEditingController ctrl, String hint) {
    return TextField(
      controller: ctrl,
      style: const TextStyle(color: Color(0xFF1E293B), fontSize: 14),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: Colors.blueGrey),
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.7),
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isCost = _mode == 0;
    return Scaffold(
      backgroundColor: isCost ? const Color(0xFFFFFDF5) : const Color(0xFFE4E9F2),
      body: SafeArea(
        child: Stack(
          children: [
            Column(
              children: [
                // Top Switcher
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: isCost
                      ? NeoBox(
                          color: Colors.white,
                          padding: const EdgeInsets.all(4),
                          child: Row(
                            children: [
                              _neoTab(0, 'Cost Note'),
                              _neoTab(1, 'Educational Note'),
                            ],
                          ),
                        )
                      : NeuBox(
                          padding: const EdgeInsets.all(5),
                          borderRadius: 22,
                          child: Row(
                            children: [
                              _neuTab(0, 'Cost Note'),
                              _neuTab(1, 'Educational Note'),
                            ],
                          ),
                        ),
                ),
                Expanded(
                  child: isCost ? _buildCostView() : _buildEduView(),
                ),
              ],
            ),

            // Bottom-Left "Change API" Button
            Positioned(
              bottom: 20,
              left: 16,
              child: GestureDetector(
                onTap: _openChangeApiDialog,
                child: isCost
                    ? NeoBox(
                        color: const Color(0xFFFFE66D),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        child: Row(
                          children: [
                            const Icon(Icons.vpn_key_rounded, size: 16, color: Colors.black),
                            const SizedBox(width: 6),
                            Text(
                              'Change API (${widget.provider.toUpperCase()})',
                              style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.black),
                            ),
                          ],
                        ),
                      )
                    : NeuBox(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        borderRadius: 18,
                        child: Row(
                          children: [
                            const Icon(Icons.vpn_key_rounded,
                                size: 16, color: Color(0xFF0D9488)),
                            const SizedBox(width: 6),
                            Text(
                              'Change API (${widget.provider.toUpperCase()})',
                              style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF1E293B)),
                            ),
                          ],
                        ),
                      ),
              ),
            ),

            // Bottom-Right/Center Floating Mic Button
            Positioned(
              bottom: 16,
              right: 20,
              child: GestureDetector(
                onTap: _openChatSheet,
                child: isCost
                    ? NeoBox(
                        color: const Color(0xFF64DFDF),
                        borderRadius: 34,
                        padding: const EdgeInsets.all(16),
                        child: const Icon(Icons.mic_rounded, color: Colors.black, size: 30),
                      )
                    : NeuBox(
                        borderRadius: 34,
                        padding: const EdgeInsets.all(16),
                        child: const Icon(Icons.mic_rounded,
                            color: Color(0xFF0D9488), size: 30),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _neoTab(int idx, String label) {
    final active = _mode == idx;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _mode = idx),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? const Color(0xFFFFE66D) : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: active ? Border.all(color: Colors.black, width: 2) : null,
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: active ? FontWeight.w900 : FontWeight.w600,
              color: Colors.black,
            ),
          ),
        ),
      ),
    );
  }

  Widget _neuTab(int idx, String label) {
    final active = _mode == idx;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _mode = idx),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? const Color(0xFF0D9488) : Colors.transparent,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: active ? FontWeight.w700 : FontWeight.w700,
              color: active ? Colors.white : const Color(0xFF475569),
            ),
          ),
        ),
      ),
    );
  }

  // ==================== NEO-BRUTALISM COST VIEW ====================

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
                    child: NeoBox(
                      color: const Color(0xFFA8F0C6),
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                      child: Row(
                        children: [
                          const Icon(Icons.calendar_month_rounded, size: 17, color: Colors.black),
                          const SizedBox(width: 6),
                          Text(key,
                              style: const TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.w800, color: Colors.black)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: _manualAddCost,
                    child: NeoBox(
                      color: Colors.white,
                      padding: const EdgeInsets.all(8),
                      child: const Icon(Icons.add, size: 18, color: Colors.black),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: _openCostRecycleBin,
                    child: NeoBox(
                      color: _costTrash.isNotEmpty ? const Color(0xFFFF9F9F) : Colors.white,
                      padding: const EdgeInsets.all(8),
                      child:
                          const Icon(Icons.delete_outline_rounded, size: 18, color: Colors.black),
                    ),
                  ),
                ],
              ),
              if (totalExpense > 0)
                NeoBox(
                  color: const Color(0xFFFFE66D),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Text(
                    '৳ $totalExpense',
                    style: const TextStyle(
                        color: Colors.black, fontWeight: FontWeight.w900, fontSize: 13.5),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: (routines.isEmpty && expenses.isEmpty)
              ? const Center(
                  child: Icon(Icons.receipt_long_rounded, size: 48, color: Colors.black12),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 95),
                  children: [
                    ...routines.asMap().entries.map((entry) {
                      final i = entry.key;
                      final item = entry.value as Map<String, dynamic>;
                      final text = '${item['text'] ?? ''}';
                      final cat = '${item['category'] ?? 'Routine'}';
                      final time = '${item['time'] ?? 'Not Mentioned'}';
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: GestureDetector(
                          onTap: () => _showFullDetailDialog(
                            title: text.isEmpty ? cat : text,
                            badge: cat,
                            subInfo: time,
                            onEdit: () => _editCostItem('routines', i),
                            onDelete: () => _moveCostToTrash('routines', i),
                          ),
                          child: NeoBox(
                            color: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFA8F0C6),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: Colors.black, width: 1.5),
                                  ),
                                  child: Text(cat,
                                      style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          color: Colors.black)),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    text.isNotEmpty ? text : time,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.black),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(time,
                                    style: const TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.black54)),
                                GestureDetector(
                                  onTap: () => _moveCostToTrash('routines', i),
                                  child: const Padding(
                                    padding: EdgeInsets.only(left: 8),
                                    child: Icon(Icons.close, size: 17, color: Colors.black),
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
                      final detail = '${item['item'] ?? ''}';
                      final cat = '${item['category'] ?? 'Expense'}';
                      final time = '${item['time'] ?? 'Not Mentioned'}';
                      final amt = item['amount'] ?? 0;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: GestureDetector(
                          onTap: () => _showFullDetailDialog(
                            title: detail.isEmpty ? cat : detail,
                            badge: cat,
                            subInfo: '$time • ৳$amt',
                            onEdit: () => _editCostItem('expenses', i),
                            onDelete: () => _moveCostToTrash('expenses', i),
                          ),
                          child: NeoBox(
                            color: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFFE66D),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: Colors.black, width: 1.5),
                                  ),
                                  child: Text(cat,
                                      style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w900,
                                          color: Colors.black)),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    detail.isNotEmpty ? '$detail • $time' : time,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.black54),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                if (amt is num ? amt > 0 : (num.tryParse('$amt') ?? 0) > 0)
                                  Container(
                                    padding:
                                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF64DFDF),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: Colors.black, width: 1.5),
                                    ),
                                    child: Text('৳$amt',
                                        style: const TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w900,
                                            color: Colors.black)),
                                  ),
                                GestureDetector(
                                  onTap: () => _moveCostToTrash('expenses', i),
                                  child: const Padding(
                                    padding: EdgeInsets.only(left: 8),
                                    child: Icon(Icons.close, size: 17, color: Colors.black),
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

  // ==================== NEUMORPHISM EDUCATIONAL VIEW ====================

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
                                fontSize: 13.5,
                                color: Color(0xFF0D9488),
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          if (idx < _eduPath.length - 1)
                            const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 4),
                              child: Icon(Icons.chevron_right, size: 16, color: Colors.blueGrey),
                            ),
                        ],
                      );
                    }).toList(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (isFolder) ...[
                _neuChip('+ Folder', () => _createEduNode('folder')),
                const SizedBox(width: 8),
                _neuChip('+ Note', () => _createEduNode('note')),
              ] else ...[
                _neuChip('+ Text', _addEduText),
                const SizedBox(width: 8),
                _neuChip('+ Image', _pickEduImage),
              ],
              const SizedBox(width: 8),
              GestureDetector(
                onTap: _openEduRecycleBin,
                child: NeuBox(
                  padding: const EdgeInsets.all(8),
                  borderRadius: 12,
                  child: Icon(
                    Icons.delete_outline_rounded,
                    size: 17,
                    color: _eduTrash.isNotEmpty
                        ? const Color(0xFFE11D48)
                        : const Color(0xFF475569),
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

  Widget _neuChip(String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: NeuBox(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        borderRadius: 12,
        child: Text(label,
            style: const TextStyle(
                fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF1E293B))),
      ),
    );
  }

  Widget _buildEduFolderList() {
    final children = (_currentEduNode['children'] as List? ?? []);
    if (children.isEmpty) {
      return const Center(
        child: Icon(Icons.folder_open_rounded, size: 48, color: Colors.black12),
      );
    }

    final pinned = children.where((c) => (c as Map)['pinned'] == true).toList();
    final unpinned = children.where((c) => (c as Map)['pinned'] != true).toList();
    final sorted = [...pinned, ...unpinned];

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 95),
      itemCount: sorted.length,
      itemBuilder: (_, idx) {
        final node = sorted[idx] as Map<String, dynamic>;
        final isFolder = node['type'] == 'folder';
        final isPinned = node['pinned'] == true;
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: GestureDetector(
            onTap: () => setState(() => _eduPath.add(node)),
            child: NeuBox(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              borderRadius: 14,
              child: Row(
                children: [
                  Icon(
                    isFolder ? Icons.folder_rounded : Icons.description_rounded,
                    color: isFolder ? const Color(0xFF0D9488) : const Color(0xFF3B82F6),
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${node['name']}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w700, color: Color(0xFF1E293B)),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => _togglePinEduNode(node),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Icon(
                        isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                        size: 17,
                        color: isPinned ? const Color(0xFF0D9488) : Colors.blueGrey,
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => _moveEduNodeToTrash(node),
                    child: const Padding(
                      padding: EdgeInsets.only(left: 4),
                      child: Icon(Icons.close, size: 17, color: Colors.blueGrey),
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
      return const Center(
        child: Icon(Icons.edit_note_rounded, size: 48, color: Colors.black12),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 95),
      itemCount: items.length,
      itemBuilder: (_, idx) {
        final item = items[idx] as Map<String, dynamic>;
        final imgPath = item['imagePath'] as String?;
        final txt = '${item['text'] ?? ''}';
        final hasImg = imgPath != null && File(imgPath).existsSync();
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: GestureDetector(
            onTap: () => _showFullDetailDialog(
              title: txt.isEmpty ? 'Image Note' : txt,
              imagePath: imgPath,
              onEdit: txt.isNotEmpty ? () => _editEduItem(idx) : null,
              onDelete: () => _moveEduItemToTrash(idx),
            ),
            child: NeuBox(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              borderRadius: 14,
              child: Row(
                children: [
                  if (hasImg)
                    const Padding(
                      padding: EdgeInsets.only(right: 8),
                      child: Icon(Icons.image_rounded, size: 18, color: Color(0xFF0D9488)),
                    ),
                  Expanded(
                    child: Text(
                      txt.isNotEmpty ? txt : 'Image Attachment',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF1E293B)),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => _moveEduItemToTrash(idx),
                    child: const Padding(
                      padding: EdgeInsets.only(left: 8),
                      child: Icon(Icons.close, size: 17, color: Colors.blueGrey),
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

// ==================== MULTI-PROVIDER FAST AI CHAT SHEET ====================

class _AIChatSheet extends StatefulWidget {
  final String apiKey;
  final String provider;
  final bool isEduMode;
  final List> messages;
  final String selectedDateKey;
  final Map<String, dynamic> costNotes;
  final Map<String, dynamic> eduRoot;
  final List> eduPath;
  final Future<void> Function(List> ops) onCostOperations;
  final Future<void> Function(Map<String, dynamic> ai) onEduAction;

  const _AIChatSheet({
    required this.apiKey,
    required this.provider,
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
  final _stt = SpeechToText();
  final _inputCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();

  bool _isListening = false;
  bool _isProcessing = false;
  String _eduAiMode = 'bot'; // 'bot' or 'intelligent'
  String _sttLocale = 'bn_BD'; // Toggle between bn_BD and en_US

  @override
  void dispose() {
    _stt.stop();
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _toggleMic() async {
    if (_isProcessing) return;
    if (_isListening) {
      await _stt.stop();
      setState(() => _isListening = false);
      if (_inputCtrl.text.trim().isNotEmpty) {
        await _sendText();
      }
    } else {
      final ok = await _stt.initialize(
        onStatus: (s) {
          if (s == 'done' || s == 'notListening') {
            if (mounted && _isListening) {
              setState(() => _isListening = false);
            }
          }
        },
        onError: (_) {
          if (mounted) setState(() => _isListening = false);
        },
      );
      if (ok) {
        setState(() => _isListening = true);
        await _stt.listen(
          localeId: _sttLocale,
          onResult: (res) {
            if (mounted) {
              setState(() => _inputCtrl.text = res.recognizedWords);
            }
          },
        );
      } else {
        if (mounted) {
          setState(() => widget.messages
              .add({'role': 'ai', 'text': 'Speech recognition unavailable. Please type.'}));
        }
      }
    }
  }

  Future<void> _sendText() async {
    final txt = _inputCtrl.text.trim();
    if (txt.isEmpty || _isProcessing) return;
    _inputCtrl.clear();
    await _callAI(txt);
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

  Future<String> _callProviderAPI(String systemPrompt, String userText, bool isIntelligent) async {
    const timeout = Duration(seconds: 10);

    if (widget.provider == 'gemini') {
      // Gemini 3.5 Flash-Lite: minimal thinking for Bot/Cost (~1-2s), low for Intelligent (~2-4s)
      final thinkingLevel = isIntelligent ? 'low' : 'minimal';
      final url = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent?key=${widget.apiKey}',
      );
      final res = await http
          .post(
            url,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'contents': [
                {
                  'parts': [
                    {'text': '$systemPrompt\n\nUser: $userText'}
                  ]
                }
              ],
              'generationConfig': {
                'responseMimeType': 'application/json',
                'thinkingConfig': {'thinkingLevel': thinkingLevel},
              },
            }),
          )
          .timeout(timeout);

      if (res.statusCode != 200) {
        final err = _extractErrMsg(res.body);
        throw Exception('Gemini (${res.statusCode}): $err');
      }
      final decoded = jsonDecode(res.body);
      final parts = decoded['candidates'][0]['content']['parts'] as List;
      final textPart = parts.firstWhere(
        (p) => p is Map && p['thought'] != true && p['text'] != null,
        orElse: () => parts.last,
      );
      return '${textPart['text'] ?? ''}';
    } else if (widget.provider == 'openai') {
      // ChatGPT (OpenAI): gpt-6-luna with reasoning_effort none/low (fallback gpt-4.1-mini)
      Future<http.Response> sendOpenAI(String modelName, bool useReasoning) {
        final body = <String, dynamic>{
          'model': modelName,
          'response_format': {'type': 'json_object'},
          'messages': [
            {'role': 'system', 'content': systemPrompt},
            {'role': 'user', 'content': userText},
          ],
        };
        if (useReasoning) {
          body['reasoning_effort'] = isIntelligent ? 'low' : 'none';
        }
        return http
            .post(
              Uri.parse('https://api.openai.com/v1/chat/completions'),
              headers: {
                'Authorization': 'Bearer ${widget.apiKey}',
                'Content-Type': 'application/json',
              },
              body: jsonEncode(body),
            )
            .timeout(timeout);
      }

      var res = await sendOpenAI('gpt-6-luna', true);
      if (res.statusCode == 404 || res.statusCode == 400) {
        res = await sendOpenAI('gpt-4.1-mini', false);
      }
      if (res.statusCode != 200) {
        final err = _extractErrMsg(res.body);
        throw Exception('ChatGPT (${res.statusCode}): $err');
      }
      final decoded = jsonDecode(res.body);
      return '${decoded['choices'][0]['message']['content'] ?? ''}';
    } else {
      // Claude (Anthropic): claude-haiku-5-5 (fastest, no temperature param for 2026 API spec)
      final res = await http
          .post(
            Uri.parse('https://api.anthropic.com/v1/messages'),
            headers: {
              'x-api-key': widget.apiKey,
              'anthropic-version': '2023-06-01',
              'content-type': 'application/json',
            },
            body: jsonEncode({
              'model': 'claude-haiku-5-5',
              'max_tokens': 1024,
              'system': systemPrompt,
              'messages': [
                {'role': 'user', 'content': userText},
              ],
            }),
          )
          .timeout(timeout);

      if (res.statusCode != 200) {
        final err = _extractErrMsg(res.body);
        throw Exception('Claude (${res.statusCode}): $err');
      }
      final decoded = jsonDecode(res.body);
      final content = decoded['content'] as List;
      final textBlock = content.firstWhere(
        (b) => b is Map && b['type'] == 'text',
        orElse: () => content.first,
      );
      return '${textBlock['text'] ?? ''}';
    }
  }

  String _extractErrMsg(String body) {
    try {
      final m = jsonDecode(body);
      if (m is Map && m['error'] is Map && m['error']['message'] != null) {
        return '${m['error']['message']}';
      }
    } catch (_) {}
    return body.length > 100 ? body.substring(0, 100) : body;
  }

  Map<String, dynamic> _parseJsonSafely(String raw) {
    final cleaned = raw.replaceAll('```json', '').replaceAll('```', '').trim();
    try {
      return jsonDecode(cleaned) as Map<String, dynamic>;
    } catch (_) {
      final match = RegExp(r'\{[\s\S]*\}').firstMatch(cleaned);
      if (match != null) {
        return jsonDecode(match.group(0)!) as Map<String, dynamic>;
      }
      return {'mode': 'answer', 'reply': cleaned, 'operations': []};
    }
  }

  Future<void> _callAI(String userText) async {
    setState(() {
      widget.messages.add({'role': 'user', 'text': userText});
      _isProcessing = true;
    });
    _scrollToBottom();

    try {
      final now = DateTime.now();
      final isIntelligent = widget.isEduMode && _eduAiMode == 'intelligent';

      String prompt;
      if (!widget.isEduMode) {
        prompt = '''
You are an ultra-fast AI assistant for daily expenses and routines.
Current real date-time: ${now.toIso8601String()}
Selected date: ${widget.selectedDateKey}
Saved data: ${jsonEncode(widget.costNotes)}

STRICT RULES:
1. CATEGORY = SPECIFIC ENGLISH NAME: Whenever user mentions an item/food/expense (even in Bengali, e.g., "গ্রিল", "চা", "পরোটা", "রিক্সা ভাড়া"), convert that specific item name into clean ENGLISH Title Case and put it as "category" (e.g., "Grill", "Tea", "Paratha", "Rickshaw Fare"). Do NOT put generic "Food" when a specific item is named! Put optional short context in "item" (or leave "" if none). If no amount is mentioned, set "amount": 0.
2. TIME RULE: Set "time" based ONLY on what the user says:
   - "সকালে"/morning -> "08:00 AM"
   - "দুপুরে"/noon -> "12:00 PM"
   - "বিকালে"/afternoon -> "04:00 PM"
   - "সন্ধ্যায়"/evening -> "06:30 PM"
   - "রাতে"/night -> "09:00 PM"
   - Specific time (e.g. "৩টায়") -> "03:00 PM"
   - If user does NOT mention time or time-of-day, set "time": "Not Mentioned".
3. MULTI-DATE & UPDATE: Return one object in "operations" per date. To update an existing item on a date, use "action": "replace" and return the complete updated "routines" & "expenses" lists for that date.
4. QUESTIONS: For questions/summaries, set "operations": [] and write a direct, concise answer in "reply".

Respond ONLY with valid JSON:
{
  "reply": "short confirmation or answer",
  "operations": [
    {
      "date": "YYYY-MM-DD",
      "action": "add" | "replace",
      "routines": [{"time": "Not Mentioned", "category": "...", "text": "..."}],
      "expenses": [{"time": "Not Mentioned", "category": "Grill", "item": "", "amount": 0}]
    }
  ]
}
''';
      } else {
        final currentPathNames = widget.eduPath.map((e) => e['name']).join(' > ');
        final cleanTree = _sanitizeEduForPrompt(widget.eduRoot);
        final modeGuidance = isIntelligent
            ? '''
INTELLIGENT MODE:
- For any topic question, provide a DIRECT, SHORT, INFORMATIVE, cleanly structured answer (bullet points) in "reply" with ZERO filler/fluff.
- If user asks to answer/explain AND save to a folder/note, put the concise explanation in "reply" AND set "mode": "add_edu" with "target_path" and "new_items".
'''
            : '';

        prompt = '''
You are a fast AI study assistant managing nested folders and notes.
Current opened path: $currentPathNames
Notes tree: ${jsonEncode(cleanTree)}
$modeGuidance
Modes:
1. "add_edu": Summarize into short bullet points in "new_items": ["..."]. Set "target_path": ["Folder", "Note"] (excluding "Home"; default to current path if unspecified).
2. "move_edu" or "copy_edu": Set "source_name": "exact name of file/folder" and "destination_path": ["TargetFolder"].
3. "answer": Answer questions or summarize notes directly in "reply".

Respond ONLY with valid JSON:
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

      final rawReply = await _callProviderAPI(prompt, userText, isIntelligent);
      final ai = _parseJsonSafely(rawReply);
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
    } on TimeoutException {
      if (mounted) {
        setState(() =>
            widget.messages.add({'role': 'ai', 'text': 'Timed out. Check internet or API key.'}));
      }
    } catch (e) {
      if (mounted) {
        setState(() => widget.messages.add({'role': 'ai', 'text': '$e'}));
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
    final isNeo = !widget.isEduMode;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        height: MediaQuery.of(context).size.height * 0.62,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        decoration: BoxDecoration(
          color: isNeo ? const Color(0xFFFFFDF5) : const Color(0xFFE4E9F2),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: isNeo
              ? const Border(
                  top: BorderSide(color: Colors.black, width: 3),
                  left: BorderSide(color: Colors.black, width: 3),
                  right: BorderSide(color: Colors.black, width: 3),
                )
              : null,
        ),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Text(
                      widget.isEduMode ? 'Study AI' : 'Cost AI',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: isNeo ? Colors.black : const Color(0xFF0D9488),
                      ),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: () => setState(
                          () => _sttLocale = _sttLocale == 'bn_BD' ? 'en_US' : 'bn_BD'),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: isNeo
                              ? const Color(0xFFFFE66D)
                              : Colors.white.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(8),
                          border: isNeo ? Border.all(color: Colors.black, width: 1.5) : null,
                        ),
                        child: Text(
                          _sttLocale == 'bn_BD' ? 'BN' : 'EN',
                          style: const TextStyle(
                              fontSize: 10.5, fontWeight: FontWeight.w800, color: Colors.black),
                        ),
                      ),
                    ),
                  ],
                ),
                if (widget.isEduMode)
                  NeuBox(
                    padding: const EdgeInsets.all(3),
                    borderRadius: 16,
                    child: Row(
                      children: [
                        _aiModeChip('bot', 'Bot'),
                        _aiModeChip('intelligent', 'Intelligent'),
                      ],
                    ),
                  ),
                IconButton(
                  icon: Icon(Icons.close,
                      size: 20, color: isNeo ? Colors.black : const Color(0xFF1E293B)),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 6),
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
                        color: isNeo
                            ? (isUser ? const Color(0xFFFFE66D) : Colors.white)
                            : (isUser ? const Color(0xFF0D9488) : const Color(0xFFE4E9F2)),
                        borderRadius: BorderRadius.circular(isNeo ? 10 : 16),
                        border: isNeo ? Border.all(color: Colors.black, width: 2) : null,
                        boxShadow: isNeo
                            ? const [BoxShadow(color: Colors.black, offset: Offset(2, 2))]
                            : [
                                const BoxShadow(
                                    color: Colors.white,
                                    offset: Offset(-3, -3),
                                    blurRadius: 6),
                                const BoxShadow(
                                    color: Color(0xFFB8C4D4),
                                    offset: Offset(3, 3),
                                    blurRadius: 6),
                              ],
                      ),
                      child: Text(
                        m['text'] ?? '',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: isNeo ? FontWeight.w600 : FontWeight.w500,
                          color: isNeo
                              ? Colors.black
                              : (isUser ? Colors.white : const Color(0xFF1E293B)),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            if (_isProcessing)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: LinearProgressIndicator(
                  minHeight: 3,
                  color: isNeo ? Colors.black : const Color(0xFF0D9488),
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
                      color: _isListening
                          ? const Color(0xFFFF5E7E)
                          : (isNeo ? const Color(0xFF64DFDF) : const Color(0xFF0D9488)),
                      border: isNeo ? Border.all(color: Colors.black, width: 2) : null,
                    ),
                    child: Icon(
                      _isListening ? Icons.stop_rounded : Icons.mic_rounded,
                      color: isNeo ? Colors.black : Colors.white,
                      size: 22,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _inputCtrl,
                    style: TextStyle(
                        color: isNeo ? Colors.black : const Color(0xFF1E293B), fontSize: 14),
                    decoration: InputDecoration(
                      hintText: _isListening ? 'Listening...' : 'Type or speak...',
                      hintStyle:
                          TextStyle(color: isNeo ? Colors.black38 : Colors.blueGrey.shade300),
                      filled: true,
                      fillColor: isNeo ? Colors.white : Colors.white.withValues(alpha: 0.7),
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(isNeo ? 10 : 20),
                        borderSide: isNeo
                            ? const BorderSide(color: Colors.black, width: 2)
                            : BorderSide.none,
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(isNeo ? 10 : 20),
                        borderSide: isNeo
                            ? const BorderSide(color: Colors.black, width: 2.5)
                            : BorderSide.none,
                      ),
                    ),
                    onSubmitted: (_) => _sendText(),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  icon: Icon(Icons.send_rounded,
                      color: isNeo ? Colors.black : const Color(0xFF0D9488)),
                  onPressed: _sendText,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _aiModeChip(String id, String label) {
    final active = _eduAiMode == id;
    return GestureDetector(
      onTap: () => setState(() => _eduAiMode = id),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF0D9488) : Colors.transparent,
          borderRadius: BorderRadius.circular(13),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: active ? Colors.white : const Color(0xFF475569),
          ),
        ),
      ),
    );
  }
}

// ==================== NEO-BRUTALISM & NEUMORPHISM WIDGETS ====================

class NeoBox extends StatelessWidget {
  final Widget child;
  final Color color;
  final EdgeInsetsGeometry padding;
  final double borderRadius;

  const NeoBox({
    super.key,
    required this.child,
    this.color = Colors.white,
    this.padding = const EdgeInsets.all(14),
    this.borderRadius = 10,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: Colors.black, width: 2.5),
        boxShadow: const [
          BoxShadow(
            color: Colors.black,
            offset: Offset(4, 4),
            blurRadius: 0,
          ),
        ],
      ),
      child: child,
    );
  }
}

class NeuBox extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;

  const NeuBox({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.borderRadius = 16,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: const Color(0xFFE4E9F2),
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: const [
          BoxShadow(
            color: Colors.white,
            offset: Offset(-5, -5),
            blurRadius: 10,
          ),
          BoxShadow(
            color: Color(0xFFB8C4D4),
            offset: Offset(5, 5),
            blurRadius: 10,
          ),
        ],
      ),
      child: child,
    );
  }
}
```
