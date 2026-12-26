import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart';

typedef JsonMap = Map<String, dynamic>;
typedef StrMap = Map<String, String>;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const VoiceNotesApp());
}

Future<StrMap> _testApiConnection(String provider, String rawKey) async {
  final key = rawKey.trim();
  if (key.isEmpty) return {'ok': '0', 'msg': 'API key is empty.'};
  try {
    if (provider == 'gemini') {
      final res = await http
          .get(
            Uri.parse('https://generativelanguage.googleapis.com/v1beta/models'),
            headers: {'x-goog-api-key': key},
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        final list = (decoded['models'] as List? ?? [])
            .map((m) => '${(m as Map)['name'] ?? ''}'.replaceFirst('models/', ''))
            .toList();
        const preferred = [
          'gemini-helium',
          'gemini-4-hydrogen',
        ];
        final found = preferred.where((p) => list.contains(p)).toList();
        final summary = found.isNotEmpty
            ? 'Ready: ${found.join(', ')}'
            : 'Key Valid (${list.length} models)';
        return {'ok': '1', 'msg': summary};
      }
      return {'ok': '0', 'msg': 'Error ${res.statusCode}: ${_extractErrStatic(res.body)}'};
    } else if (provider == 'openai') {
      final res = await http
          .get(
            Uri.parse('https://api.openai.com/v1/models'),
            headers: {'Authorization': 'Bearer $key'},
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        return {'ok': '1', 'msg': 'OpenAI Key Valid!'};
      }
      return {'ok': '0', 'msg': 'Error ${res.statusCode}: ${_extractErrStatic(res.body)}'};
    } else {
      return {'ok': '1', 'msg': 'Key saved. Send a message to verify Claude.'};
    }
  } catch (e) {
    return {'ok': '0', 'msg': 'Network error: $e'};
  }
}

String _extractErrStatic(String body) {
  try {
    final m = jsonDecode(body);
    if (m is Map && m['error'] is Map && m['error']['message'] != null) {
      return '${m['error']['message']}';
    }
  } catch (_) {}
  return body.length > 110 ? body.substring(0, 110) : body;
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
  String _provider = 'gemini';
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
      _apiKey = (prefs.getString('active_api_key') ?? prefs.getString('gemini_api_key'))?.trim();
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
  bool _testing = false;
  String? _testMsg;
  bool _testOk = false;

  @override
  void initState() {
    super.initState();
    _selectedProvider = widget.initialProvider;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _runTest() async {
    setState(() {
      _testing = true;
      _testMsg = null;
    });
    final res = await _testApiConnection(_selectedProvider, _controller.text);
    if (!mounted) return;
    setState(() {
      _testing = false;
      _testOk = res['ok'] == '1';
      _testMsg = res['msg'];
    });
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
                if (_testMsg != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: _testOk ? const Color(0xFFA8F0C6) : const Color(0xFFFF9F9F),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.black, width: 1.5),
                    ),
                    child: Text(
                      _testMsg!,
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w700, color: Colors.black),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: GestureDetector(
                        onTap: _testing ? null : _runTest,
                        child: NeoBox(
                          color: const Color(0xFF64DFDF),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          child: Center(
                            child: Text(
                              _testing ? '...' : 'Test Key',
                              style: const TextStyle(
                                  color: Colors.black, fontWeight: FontWeight.w900, fontSize: 14),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 3,
                      child: GestureDetector(
                        onTap: _save,
                        child: const NeoBox(
                          color: Color(0xFFFFE66D),
                          padding: EdgeInsets.symmetric(vertical: 14),
                          child: Center(
                            child: Text(
                              'Save & Start',
                              style: TextStyle(
                                  color: Colors.black, fontWeight: FontWeight.w900, fontSize: 15),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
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
        onTap: () => setState(() {
          _selectedProvider = id;
          _testMsg = null;
        }),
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
    return data.map<String, dynamic>((k, v) => MapEntry('$k', _deepMutable(v)));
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
  JsonMap _costNotes = {};
  List<JsonMap> _costTrash = [];
  final List<StrMap> _costChat = [];

  // Educational Note State
  JsonMap _eduRoot = {
    'id': 'root',
    'name': 'Home',
    'type': 'folder',
    'pinned': false,
    'children': <dynamic>[],
  };
  List<JsonMap> _eduPath = [];
  List<JsonMap> _eduTrash = [];
  final List<StrMap> _eduChat = [];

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
        _costNotes = _deepMutable(jsonDecode(rawCost)) as JsonMap;
      }
      if (rawCostTrash != null) {
        _costTrash = (_deepMutable(jsonDecode(rawCostTrash)) as List).cast<JsonMap>();
      }
      if (rawEdu != null) {
        _eduRoot = _deepMutable(jsonDecode(rawEdu)) as JsonMap;
        _eduPath = [_eduRoot];
      }
      if (rawEduTrash != null) {
        _eduTrash = (_deepMutable(jsonDecode(rawEduTrash)) as List).cast<JsonMap>();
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

  JsonMap _getDayData(String key) {
    final existing = _costNotes[key];
    if (existing is JsonMap) {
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
    bool testing = false;
    String? testMsg;
    bool testOk = false;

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
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    _dialogProvChip('gemini', 'Gemini', selectedProv, (v) {
                      setDState(() {
                        selectedProv = v;
                        keyCtrl.text = prefs.getString('key_$v') ?? '';
                        testMsg = null;
                      });
                    }),
                    const SizedBox(width: 6),
                    _dialogProvChip('openai', 'ChatGPT', selectedProv, (v) {
                      setDState(() {
                        selectedProv = v;
                        keyCtrl.text = prefs.getString('key_$v') ?? '';
                        testMsg = null;
                      });
                    }),
                    const SizedBox(width: 6),
                    _dialogProvChip('claude', 'Claude', selectedProv, (v) {
                      setDState(() {
                        selectedProv = v;
                        keyCtrl.text = prefs.getString('key_$v') ?? '';
                        testMsg = null;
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
                if (testMsg != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: testOk ? const Color(0xFFA8F0C6) : const Color(0xFFFF9F9F),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.black, width: 1.5),
                    ),
                    child: Text(
                      testMsg!,
                      style: const TextStyle(
                          fontSize: 11.5, fontWeight: FontWeight.w700, color: Colors.black),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: testing
                  ? null
                  : () async {
                      setDState(() {
                        testing = true;
                        testMsg = null;
                      });
                      final r = await _testApiConnection(selectedProv, keyCtrl.text);
                      if (!ctx.mounted) return;
                      setDState(() {
                        testing = false;
                        testOk = r['ok'] == '1';
                        testMsg = r['msg'];
                      });
                    },
              child: Text(testing ? 'Testing...' : 'Test',
                  style: const TextStyle(color: Color(0xFF0D9488), fontWeight: FontWeight.w800)),
            ),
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
                SelectableText(
                  title,
                  style: TextStyle(
                    fontSize: 16.5,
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
    final item = list[index] as JsonMap;

    final catCtrl = TextEditingController(text: '${item['category'] ?? ''}');
    final titleCtrl = TextEditingController(
        text: '${type == 'expenses' ? (item['item'] ?? '') : (item['text'] ?? '')}');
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
    final removed = (data[type] as List).removeAt(index) as JsonMap;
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
                          final item = t['item'] as JsonMap;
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

  // ==================== EDUCATIONAL NOTE ACTIONS & TRASH ====================

  JsonMap get _currentEduNode => _eduPath.last;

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

  Future<void> _togglePinEduNode(JsonMap node) async {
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

  Future<void> _moveEduNodeToTrash(JsonMap node) async {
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
    final removed = items.removeAt(idx) as JsonMap;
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
    final data = entry['data'] as JsonMap;

    JsonMap cursor = _eduRoot;
    for (int i = 1; i < pathNames.length; i++) {
      final targetName = pathNames[i];
      if (cursor['type'] == 'folder') {
        final children = cursor['children'] as List;
        JsonMap? match;
        for (final c in children) {
          final m = c as JsonMap;
          if (m['name'] == targetName) {
            match = m;
            break;
          }
        }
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
                          final data = t['data'] as JsonMap;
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
    final item = items[idx] as JsonMap;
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

  Future<void> _quickSaveToCurrentEdu(String text) async {
    final clean = text.trim();
    if (clean.isEmpty) return;

    JsonMap target = _currentEduNode;
    if (target['type'] == 'folder') {
      final children = target['children'] as List;
      JsonMap? aiNote;
      for (final c in children) {
        final m = c as JsonMap;
        if (m['type'] == 'note' && '${m['name']}'.toLowerCase() == 'ai notes') {
          aiNote = m;
          break;
        }
      }
      if (aiNote == null) {
        aiNote = {
          'id': '${DateTime.now().millisecondsSinceEpoch}',
          'name': 'AI Notes',
          'type': 'note',
          'pinned': false,
          'items': <dynamic>[],
        };
        children.add(aiNote);
      }
      target = aiNote;
    }

    (target['items'] as List).add({'text': clean, 'imagePath': null});
    await _saveEduData();
    if (mounted) setState(() {});
    _showToast('Saved to ${target['name']}');
  }

  // ==================== TREE HELPERS FOR MOVE / COPY / ADD ====================

  JsonMap? _findNodeByNameRecursive(
      JsonMap current, String name, List<JsonMap> outParent) {
    if (current['type'] != 'folder') return null;
    final children = current['children'] as List;
    for (final c in children) {
      final child = c as JsonMap;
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

  List<JsonMap> _navigateOrCreateFolderPath(List<String> folderNames) {
    JsonMap cursor = _eduRoot;
    final List<JsonMap> path = [_eduRoot];

    for (final seg in folderNames) {
      final name = seg.trim();
      if (name.isEmpty || name.toLowerCase() == 'home') continue;
      if (cursor['type'] != 'folder') break;
      final children = cursor['children'] as List;
      JsonMap? found;
      for (final c in children) {
        final m = c as JsonMap;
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
        onQuickSaveEdu: _quickSaveToCurrentEdu,
        onCostOperations: (List<JsonMap> ops) async {
          DateTime? lastDate;
          for (final op in ops) {
            final targetDate = '${op['date'] ?? _dateKey(_selectedDate)}';
            final action = '${op['action'] ?? 'add'}';
            final dayData = _getDayData(targetDate);

            final newRoutines = (op['routines'] as List? ?? [])
                .map((e) => _deepMutable(e) as JsonMap)
                .toList();
            final newExpenses = (op['expenses'] as List? ?? [])
                .map((e) => _deepMutable(e) as JsonMap)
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
        onEduAction: (JsonMap ai) async {
          final mode = '${ai['mode'] ?? 'answer'}';
          if (mode == 'add_edu') {
            final targetPath = (ai['target_path'] as List? ?? []).map((e) => '$e').toList();
            final newItems = (ai['new_items'] as List? ?? []).map((e) => '$e').toList();
            if (newItems.isEmpty) return;

            final cleanSegs = targetPath
                .where((s) => s.trim().isNotEmpty && s.trim().toLowerCase() != 'home')
                .toList();

            JsonMap cursor;
            List<JsonMap> newPath;

            if (cleanSegs.isEmpty) {
              newPath = List<JsonMap>.from(_eduPath);
              cursor = newPath.last;
            } else {
              cursor = _eduRoot;
              newPath = [_eduRoot];

              for (int i = 0; i < cleanSegs.length; i++) {
                final segName = cleanSegs[i].trim();
                final isLast = (i == cleanSegs.length - 1);
                if (cursor['type'] == 'folder') {
                  final children = cursor['children'] as List;
                  JsonMap? found;
                  for (final c in children) {
                    final m = c as JsonMap;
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
            }

            if (cursor['type'] == 'folder') {
              final children = cursor['children'] as List;
              JsonMap? quickNote;
              for (final c in children) {
                final m = c as JsonMap;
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
              final List<JsonMap> parentRef = [];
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
                        _deepMutable(jsonDecode(jsonEncode(targetNode))) as JsonMap;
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

            // Bottom-Right Floating Mic Button
            Positioned(
              bottom: 16,
              right: 20,
              child: GestureDetector(
                onTap: _openChatSheet,
                child: isCost
                    ? const NeoBox(
                        color: Color(0xFF64DFDF),
                        borderRadius: 34,
                        padding: EdgeInsets.all(16),
                        child: Icon(Icons.mic_rounded, color: Colors.black, size: 30),
                      )
                    : const NeuBox(
                        borderRadius: 34,
                        padding: EdgeInsets.all(16),
                        child: Icon(Icons.mic_rounded, color: Color(0xFF0D9488), size: 30),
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
              fontWeight: FontWeight.w700,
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
                    child: const NeoBox(
                      color: Colors.white,
                      padding: EdgeInsets.all(8),
                      child: Icon(Icons.add, size: 18, color: Colors.black),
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
                      final item = entry.value as JsonMap;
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
                      final item = entry.value as JsonMap;
                      final detail = '${item['item'] ?? ''}';
                      final cat = '${item['category'] ?? 'Expense'}';
                      final time = '${item['time'] ?? 'Not Mentioned'}';
                      final amt = item['amount'] ?? 0;
                      final amtNum = amt is num ? amt : (num.tryParse('$amt') ?? 0);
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
                                if (amtNum > 0)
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
        final node = sorted[idx] as JsonMap;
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
        final item = items[idx] as JsonMap;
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

// ==================== ULTRA-FAST MULTI-PROVIDER AI CHAT SHEET ====================

class _AIChatSheet extends StatefulWidget {
  final String apiKey;
  final String provider;
  final bool isEduMode;
  final List<StrMap> messages;
  final String selectedDateKey;
  final JsonMap costNotes;
  final JsonMap eduRoot;
  final List<JsonMap> eduPath;
  final Future<void> Function(String text) onQuickSaveEdu;
  final Future<void> Function(List<JsonMap> ops) onCostOperations;
  final Future<void> Function(JsonMap ai) onEduAction;

  const _AIChatSheet({
    required this.apiKey,
    required this.provider,
    required this.isEduMode,
    required this.messages,
    required this.selectedDateKey,
    required this.costNotes,
    required this.eduRoot,
    required this.eduPath,
    required this.onQuickSaveEdu,
    required this.onCostOperations,
    required this.onEduAction,
  });

  @override
  State<_AIChatSheet> createState() => _AIChatSheetState();
}

class _AIChatSheetState extends State<_AIChatSheet> {
  static const List<String> _geminiModels = [
    'gemini-helium',
    'gemini-4-hydrogen',
  ];
  static const Duration _geminiRequestTimeout = Duration(seconds: 5);

  final _httpClient = http.Client();
  final _recorder = AudioRecorder();
  final _stt = SpeechToText();
  final _inputCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();

  bool _isRecording = false;
  bool _isTranscribing = false;
  bool _isProcessing = false;
  bool _usingSttFallback = false;
  bool _hasCloudStt = true;
  int _recordSeconds = 0;
  double _ampLevel = 0.0;
  Timer? _recordTimer;
  Timer? _ampTimer;

  WebSocket? _ws;
  StreamSubscription? _wsSub;
  StreamSubscription<Uint8List>? _pcmSub;
  final List<Uint8List> _pendingPcm = [];
  final BytesBuilder _pcmBackupBuffer = BytesBuilder(copy: false);
  bool _wsSetupDone = false;
  bool _liveHadTranscript = false;
  bool _liveTranscriptFinished = false;
  String _liveBaseText = '';
  String _liveTranscript = '';
  Completer<void>? _finalizeCompleter;

  String _eduAiMode = 'bot';
  String _sttLocale = 'bn_BD';
  String _sttBaseText = '';
  DateTime _lastScrollTime = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _checkVoiceMode();
  }

  Future<void> _checkVoiceMode() async {
    final resolved = await _resolveTranscriptionProvider();
    if (!mounted) return;
    setState(() {
      _hasCloudStt = resolved['provider'] != 'stt';
    });
  }

  @override
  void dispose() {
    _recordTimer?.cancel();
    _ampTimer?.cancel();
    _pcmSub?.cancel();
    _wsSub?.cancel();
    _ws?.close();
    _recorder.dispose();
    _stt.stop();
    _httpClient.close();
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<StrMap> _resolveTranscriptionProvider() async {
    if (widget.provider == 'gemini' || widget.provider == 'openai') {
      return {'provider': widget.provider, 'key': widget.apiKey.trim()};
    }
    final prefs = await SharedPreferences.getInstance();
    final geminiKey = (prefs.getString('key_gemini') ?? '').trim();
    if (geminiKey.isNotEmpty) {
      return {'provider': 'gemini', 'key': geminiKey};
    }
    final openaiKey = (prefs.getString('key_openai') ?? '').trim();
    if (openaiKey.isNotEmpty) {
      return {'provider': 'openai', 'key': openaiKey};
    }
    return {'provider': 'stt', 'key': ''};
  }

  String _formatDuration(int totalSeconds) {
    final m = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final s = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Duration _remainingUntil(DateTime deadline) {
    final remaining = deadline.difference(DateTime.now());
    if (remaining.isNegative || remaining == Duration.zero) {
      throw TimeoutException('Gemini request exceeded its 5-second deadline.');
    }
    return remaining;
  }

  double _computePcmAmplitude(Uint8List bytes) {
    if (bytes.length < 2) return 0.1;
    int maxAbs = 0;
    for (int i = 0; i + 1 < bytes.length; i += 4) {
      int sample = bytes[i] | (bytes[i + 1] << 8);
      if (sample >= 32768) sample -= 65536;
      final absVal = sample < 0 ? -sample : sample;
      if (absVal > maxAbs) maxAbs = absVal;
    }
    return (maxAbs / 12000.0).clamp(0.08, 1.0);
  }

  Uint8List _wrapPcmWithWavHeader(Uint8List pcmBytes) {
    final dataSize = pcmBytes.length;
    final header = ByteData(44);
    header.setUint8(0, 0x52);
    header.setUint8(1, 0x49);
    header.setUint8(2, 0x46);
    header.setUint8(3, 0x46);
    header.setUint32(4, 36 + dataSize, Endian.little);
    header.setUint8(8, 0x57);
    header.setUint8(9, 0x41);
    header.setUint8(10, 0x56);
    header.setUint8(11, 0x45);
    header.setUint8(12, 0x66);
    header.setUint8(13, 0x6D);
    header.setUint8(14, 0x74);
    header.setUint8(15, 0x20);
    header.setUint32(16, 16, Endian.little);
    header.setUint16(20, 1, Endian.little);
    header.setUint16(22, 1, Endian.little);
    header.setUint32(24, 16000, Endian.little);
    header.setUint32(28, 32000, Endian.little);
    header.setUint16(32, 2, Endian.little);
    header.setUint16(34, 16, Endian.little);
    header.setUint8(36, 0x64);
    header.setUint8(37, 0x61);
    header.setUint8(38, 0x74);
    header.setUint8(39, 0x61);
    header.setUint32(40, dataSize, Endian.little);

    final out = Uint8List(44 + dataSize);
    out.setRange(0, 44, header.buffer.asUint8List());
    out.setRange(44, 44 + dataSize, pcmBytes);
    return out;
  }

  void _updateInputWithLiveText() {
    final clean = _liveTranscript.trim();
    if (clean.isEmpty) return;
    final combined = _liveBaseText.isEmpty ? clean : '$_liveBaseText $clean';
    if (!mounted) return;
    setState(() {
      _inputCtrl.text = combined;
      _inputCtrl.selection = TextSelection.collapsed(offset: combined.length);
    });
  }

  void _appendTranscribedText(String text) {
    final clean = text.trim();
    if (clean.isEmpty) return;
    final existing = _inputCtrl.text.trim();
    final combined = existing.isEmpty ? clean : '$existing $clean';
    setState(() {
      _inputCtrl.text = combined;
      _inputCtrl.selection = TextSelection.collapsed(offset: combined.length);
    });
  }

  Future<void> _toggleMic() async {
    if (_isProcessing || _isTranscribing) return;
    if (_isRecording) {
      await _stopAndConvertVoice();
    } else {
      await _startContinuousVoice();
    }
  }

  Future<void> _startContinuousVoice() async {
    final resolved = await _resolveTranscriptionProvider();
    final transProv = resolved['provider'] ?? 'stt';
    final transKey = resolved['key'] ?? '';

    if (transProv == 'stt') {
      await _startContinuousSttFallback();
      return;
    }

    final hasPerm = await _recorder.hasPermission();
    if (!hasPerm) {
      if (mounted) {
        setState(() => widget.messages
            .add({'role': 'ai', 'text': 'Microphone permission denied. Please allow mic access.'}));
      }
      return;
    }

    if (transProv == 'gemini') {
      await _startGeminiLiveVoice(transKey);
    } else {
      await _startFileVoiceRecording();
    }
  }

  Future<void> _startGeminiLiveVoice(String geminiKey) async {
    _liveBaseText = _inputCtrl.text.trim();
    _liveTranscript = '';
    _liveHadTranscript = false;
    _liveTranscriptFinished = false;
    _wsSetupDone = false;
    _pendingPcm.clear();
    _pcmBackupBuffer.clear();
    _finalizeCompleter = null;

    final pcmStream = await _recorder.startStream(
      RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: 16000,
        numChannels: 1,
        autoGain: true,
        echoCancel: true,
        noiseSuppress: true,
      ),
    );

    if (!mounted) return;
    setState(() {
      _isRecording = true;
      _usingSttFallback = false;
      _recordSeconds = 0;
      _ampLevel = 0.1;
    });

    _recordTimer?.cancel();
    _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _isRecording) {
        setState(() => _recordSeconds++);
      }
    });

    _pcmSub?.cancel();
    _pcmSub = pcmStream.listen((chunk) {
      if (!_isRecording || chunk.isEmpty) return;
      _pcmBackupBuffer.add(chunk);
      final amp = _computePcmAmplitude(chunk);
      if (mounted) setState(() => _ampLevel = amp);

      if (_ws != null && _wsSetupDone) {
        _sendPcmChunkToWs(chunk);
      } else {
        if (_pendingPcm.length < 150) {
          _pendingPcm.add(chunk);
        }
      }
    });

    try {
      final wsUrl =
          'wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent?key=$geminiKey';
      final ws = await WebSocket.connect(wsUrl).timeout(const Duration(seconds: 4));
      if (!_isRecording) {
        await ws.close();
        return;
      }
      _ws = ws;

      _wsSub = ws.listen(
        (event) {
          try {
            final rawStr = event is String ? event : utf8.decode(event as List<int>);
            final msg = jsonDecode(rawStr) as JsonMap;

            if (msg.containsKey('setupComplete')) {
              _wsSetupDone = true;
              ws.add(jsonEncode({
                'realtimeInput': {'activityStart': <String, dynamic>{}},
              }));
              for (final buffered in _pendingPcm) {
                _sendPcmChunkToWs(buffered);
              }
              _pendingPcm.clear();
            }

            final sc = msg['serverContent'];
            if (sc is Map) {
              final it = sc['inputTranscription'];
              if (it is Map) {
                final t = '${it['text'] ?? ''}'.trim();
                if (t.isNotEmpty) {
                  _liveHadTranscript = true;
                  if (_liveTranscript.isEmpty || t.startsWith(_liveTranscript)) {
                    _liveTranscript = t;
                  } else if (!_liveTranscript.startsWith(t)) {
                    final previousWords = _liveTranscript.split(RegExp(r'\s+'));
                    final nextWords = t.split(RegExp(r'\s+'));
                    var overlap = 0;
                    final maxOverlap = previousWords.length < nextWords.length
                        ? previousWords.length
                        : nextWords.length;
                    for (var size = maxOverlap; size > 0; size--) {
                      final matches = List.generate(
                        size,
                        (index) => previousWords[previousWords.length - size + index] ==
                            nextWords[index],
                      ).every((match) => match);
                      if (matches) {
                        overlap = size;
                        break;
                      }
                    }
                    _liveTranscript = [
                      ...previousWords,
                      ...nextWords.skip(overlap),
                    ].join(' ');
                  }
                  _updateInputWithLiveText();
                }
                if (it['finished'] == true) {
                  _liveTranscriptFinished = true;
                  if (_finalizeCompleter != null && !_finalizeCompleter!.isCompleted) {
                    _finalizeCompleter!.complete();
                  }
                }
              }
              if (sc['turnComplete'] == true) {
                _liveTranscriptFinished = true;
                if (_finalizeCompleter != null && !_finalizeCompleter!.isCompleted) {
                  _finalizeCompleter!.complete();
                }
              }
            }
          } catch (_) {}
        },
        onError: (_) {
          _wsSetupDone = false;
          _ws = null;
        },
        onDone: () {
          if (!_wsSetupDone) {
            _ws = null;
          }
          if (_finalizeCompleter != null && !_finalizeCompleter!.isCompleted) {
            _finalizeCompleter!.complete();
          }
        },
      );

      ws.add(jsonEncode({
        'setup': {
          'model': 'models/gemini-transcribe-live-1',
          'generationConfig': {
            'responseModalities': ['TEXT'],
          },
          'realtimeInputConfig': {
            'automaticActivityDetection': {'disabled': true},
          },
          'inputAudioTranscription': {
            'mode': 'SMART',
          },
        },
      }));
    } catch (_) {
      _ws = null;
      _wsSetupDone = false;
    }
  }

  void _sendPcmChunkToWs(Uint8List chunk) {
    final ws = _ws;
    if (ws == null) return;
    try {
      ws.add(jsonEncode({
        'realtimeInput': {
          'audio': {
            'data': base64Encode(chunk),
            'mimeType': 'audio/pcm;rate=16000',
          },
        },
      }));
    } catch (_) {}
  }

  Future<void> _startFileVoiceRecording() async {
    final tmpDir = await getTemporaryDirectory();
    final filePath = '${tmpDir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';

    await _recorder.start(
      RecordConfig(
        encoder: AudioEncoder.aacLc,
        bitRate: 64000,
        sampleRate: 16000,
        numChannels: 1,
        autoGain: true,
        echoCancel: true,
        noiseSuppress: true,
      ),
      path: filePath,
    );

    if (!mounted) return;
    setState(() {
      _isRecording = true;
      _usingSttFallback = false;
      _recordSeconds = 0;
      _ampLevel = 0.0;
    });

    _recordTimer?.cancel();
    _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _isRecording) {
        setState(() => _recordSeconds++);
      }
    });

    _ampTimer?.cancel();
    _ampTimer = Timer.periodic(const Duration(milliseconds: 140), (_) async {
      if (!mounted || !_isRecording) return;
      try {
        final amp = await _recorder.getAmplitude();
        final norm = ((amp.current + 45.0) / 45.0).clamp(0.08, 1.0);
        if (mounted && _isRecording) {
          setState(() => _ampLevel = norm);
        }
      } catch (_) {}
    });
  }

  Future<void> _stopAndConvertVoice() async {
    final transcriptionDeadline = DateTime.now().add(_geminiRequestTimeout);
    _recordTimer?.cancel();
    _ampTimer?.cancel();

    if (_usingSttFallback) {
      await _stt.stop();
      if (mounted) {
        setState(() {
          _isRecording = false;
          _usingSttFallback = false;
        });
      }
      return;
    }

    await _pcmSub?.cancel();
    _pcmSub = null;
    final path = await _recorder.stop();

    if (!mounted) return;
    setState(() {
      _isRecording = false;
      _isTranscribing = true;
      _ampLevel = 0.0;
    });

    try {
      if (_ws != null && _wsSetupDone) {
        _finalizeCompleter = Completer<void>();
        try {
          _ws!.add(jsonEncode({
            'realtimeInput': {'activityEnd': <String, dynamic>{}},
          }));
          final remaining = _remainingUntil(transcriptionDeadline);
          final finalizeWait = remaining < const Duration(milliseconds: 1500)
              ? remaining
              : const Duration(milliseconds: 1500);
          await _finalizeCompleter!.future.timeout(finalizeWait);
        } catch (_) {}
      }
      await _closeLiveWs();

      if (_liveTranscriptFinished && _liveTranscript.isNotEmpty) {
        _updateInputWithLiveText();
        _pcmBackupBuffer.clear();
        return;
      }

      final pcmBytes = _pcmBackupBuffer.takeBytes();
      if (pcmBytes.length > 1600) {
        final wavBytes = _wrapPcmWithWavHeader(pcmBytes);
        final text = await _transcribeAudioBytes(
          wavBytes,
          'audio/wav',
          'voice.wav',
          deadline: transcriptionDeadline,
        );
        if (mounted && text.isNotEmpty) {
          if (_liveBaseText.isEmpty) {
            _appendTranscribedText(text);
          } else {
            setState(() {
              final combined = '$_liveBaseText $text';
              _inputCtrl.text = combined;
              _inputCtrl.selection = TextSelection.collapsed(offset: combined.length);
            });
          }
        }
      } else if (path != null) {
        final file = File(path);
        if (await file.exists()) {
          final bytes = await file.readAsBytes();
          if (bytes.length >= 400) {
            final text = await _transcribeAudioBytes(
              bytes,
              'audio/mp4',
              'voice.m4a',
              deadline: transcriptionDeadline,
            );
            if (mounted && text.isNotEmpty) {
              _appendTranscribedText(text);
            }
          }
        }
      }
    } on TimeoutException {
      if (mounted) {
        setState(() => widget.messages
            .add({'role': 'ai', 'text': 'Voice transcription timed out. Please try again.'}));
      }
    } catch (e) {
      if (mounted) {
        setState(() => widget.messages.add({'role': 'ai', 'text': 'Voice error: $e'}));
      }
    } finally {
      _pcmBackupBuffer.clear();
      if (path != null) {
        try {
          final f = File(path);
          if (await f.exists()) await f.delete();
        } catch (_) {}
      }
      if (mounted) {
        setState(() => _isTranscribing = false);
      }
    }
  }

  Future<void> _closeLiveWs() async {
    await _wsSub?.cancel();
    _wsSub = null;
    final ws = _ws;
    _ws = null;
    _wsSetupDone = false;
    _pendingPcm.clear();
    if (ws != null) {
      try {
        await ws.close();
      } catch (_) {}
    }
  }

  Future<void> _cancelRecording() async {
    _recordTimer?.cancel();
    _ampTimer?.cancel();
    await _pcmSub?.cancel();
    _pcmSub = null;
    _pcmBackupBuffer.clear();
    await _closeLiveWs();

    if (_usingSttFallback) {
      await _stt.stop();
    } else {
      await _recorder.cancel();
    }
    if (mounted) {
      setState(() {
        if (_liveBaseText.isNotEmpty && _liveHadTranscript) {
          _inputCtrl.text = _liveBaseText;
          _inputCtrl.selection = TextSelection.collapsed(offset: _liveBaseText.length);
        }
        _isRecording = false;
        _usingSttFallback = false;
        _recordSeconds = 0;
        _ampLevel = 0.0;
      });
    }
  }

  Future<void> _startContinuousSttFallback() async {
    _sttBaseText = _inputCtrl.text.trim();
    final ok = await _stt.initialize(
      onStatus: (s) {
        if ((s == 'done' || s == 'notListening') && mounted && _isRecording && _usingSttFallback) {
          _sttBaseText = _inputCtrl.text.trim();
          Future.delayed(const Duration(milliseconds: 220), () {
            if (mounted && _isRecording && _usingSttFallback) {
              _listenSttChunk();
            }
          });
        }
      },
      onError: (_) {
        if (mounted && _isRecording && _usingSttFallback) {
          _sttBaseText = _inputCtrl.text.trim();
          Future.delayed(const Duration(milliseconds: 350), () {
            if (mounted && _isRecording && _usingSttFallback) {
              _listenSttChunk();
            }
          });
        }
      },
    );

    if (!ok) {
      if (mounted) {
        setState(() => widget.messages
            .add({'role': 'ai', 'text': 'Speech recognition unavailable. Please type.'}));
      }
      return;
    }

    if (!mounted) return;
    setState(() {
      _isRecording = true;
      _usingSttFallback = true;
      _recordSeconds = 0;
    });

    _recordTimer?.cancel();
    _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _isRecording) {
        setState(() => _recordSeconds++);
      }
    });

    await _listenSttChunk();
  }

  Future<void> _listenSttChunk() async {
    await _stt.listen(
      localeId: _sttLocale,
      listenFor: const Duration(minutes: 5),
      pauseFor: const Duration(seconds: 10),
      listenOptions: SpeechListenOptions(
        listenMode: ListenMode.dictation,
        partialResults: true,
        cancelOnError: false,
      ),
      onResult: (res) {
        if (!mounted || !_isRecording) return;
        final chunk = res.recognizedWords.trim();
        final combined = _sttBaseText.isEmpty ? chunk : '$_sttBaseText $chunk'.trim();
        setState(() {
          _inputCtrl.text = combined;
          _inputCtrl.selection = TextSelection.collapsed(offset: combined.length);
        });
      },
    );
  }

  String? _geminiThinkingLevelFor(String model, bool isIntelligent) {
    if (_geminiModels.contains(model)) {
      return isIntelligent ? 'low' : 'minimal';
    }
    return isIntelligent ? 'low' : null;
  }

  Future<String> _transcribeAudioBytes(
    Uint8List bytes,
    String mimeType,
    String fileName, {
    DateTime? deadline,
  }) async {
    final resolved = await _resolveTranscriptionProvider();
    final prov = resolved['provider'] ?? '';
    final key = (resolved['key'] ?? '').trim();
    if (key.isEmpty) return '';

    if (prov == 'gemini') {
      deadline ??= DateTime.now().add(_geminiRequestTimeout);
      final b64 = base64Encode(bytes);
      final candidates = [
        'gemini-transcribe-1',
        'gemini-helium',
        'gemini-4-hydrogen',
      ];

      String lastErr = '';
      for (final model in candidates) {
        final isAsr = model == 'gemini-transcribe-1';
        final JsonMap body = {
          'contents': [
            {
              'parts': isAsr
                  ? [
                      {
                        'inlineData': {'mimeType': mimeType, 'data': b64},
                      }
                    ]
                  : [
                      {
                        'text':
                            'Transcribe the audio verbatim. Speaker may mix Bengali (বাংলা) and English. Write Bengali in বাংলা script and English words/numbers in English. Output ONLY the plain text.'
                      },
                      {
                        'inlineData': {'mimeType': mimeType, 'data': b64},
                      }
                    ],
            }
          ],
        };
        if (!isAsr) {
          final lvl = _geminiThinkingLevelFor(model, false);
          if (lvl != null) {
            body['generationConfig'] = {
              'thinkingConfig': {'thinkingLevel': lvl},
            };
          }
        }

        final res = await _httpClient
            .post(
              Uri.parse(
                'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent',
              ),
              headers: {
                'Content-Type': 'application/json',
                'x-goog-api-key': key,
              },
              body: jsonEncode(body),
            )
            .timeout(_remainingUntil(deadline));

        if (res.statusCode == 200) {
          final decoded = jsonDecode(res.body);
          final parts = decoded['candidates'][0]['content']['parts'] as List;
          final textPart = parts.firstWhere(
            (p) => p is Map && p['thought'] != true && p['text'] != null,
            orElse: () => parts.last,
          );
          return '${textPart['text'] ?? ''}'.trim();
        }
        lastErr = 'Gemini $model (${res.statusCode}): ${_extractErrMsg(res.body)}';
        if (res.statusCode != 400 && res.statusCode != 404) {
          break;
        }
      }
      throw Exception(lastErr);
    } else if (prov == 'openai') {
      const timeout = Duration(seconds: 25);
      Future<http.Response> sendWhisper(String modelName) async {
        final req = http.MultipartRequest(
          'POST',
          Uri.parse('https://api.openai.com/v1/audio/transcriptions'),
        );
        req.headers['Authorization'] = 'Bearer $key';
        req.fields['model'] = modelName;
        req.fields['prompt'] =
            'The audio contains Bengali (বাংলা), English, or mixed Bengali-English speech. Transcribe Bengali words in বাংলা script and English words in English.';
        req.files.add(
          http.MultipartFile.fromBytes('file', bytes, filename: fileName),
        );
        final streamed = await _httpClient.send(req).timeout(timeout);
        return http.Response.fromStream(streamed);
      }

      var res = await sendWhisper('gpt-4o-mini-transcribe');
      if (res.statusCode == 400 || res.statusCode == 404) {
        res = await sendWhisper('whisper-1');
      }
      if (res.statusCode != 200) {
        throw Exception('OpenAI (${res.statusCode}): ${_extractErrMsg(res.body)}');
      }
      final decoded = jsonDecode(res.body);
      return '${decoded['text'] ?? ''}'.trim();
    }
    return '';
  }

  Future<void> _sendText() async {
    final txt = _inputCtrl.text.trim();
    if (txt.isEmpty || _isProcessing || _isRecording || _isTranscribing) return;
    _inputCtrl.clear();
    await _callAI(txt);
  }

  JsonMap _sanitizeEduForPrompt(JsonMap node) {
    if (node['type'] == 'folder') {
      return {
        'name': node['name'],
        'type': 'folder',
        'children': (node['children'] as List? ?? [])
            .map((c) => _sanitizeEduForPrompt(c as JsonMap))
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

  List<StrMap> _buildHistoryTurns(List<StrMap> prevMessages, int maxTurns) {
    final List<StrMap> history = [];
    for (final m in prevMessages) {
      final role = m['role'] ?? '';
      final text = (m['text'] ?? '').trim();
      if (text.isEmpty || (role != 'user' && role != 'ai')) continue;
      if (history.isEmpty && role != 'user') continue;
      if (history.isNotEmpty && history.last['role'] == role) {
        history.last['text'] = '${history.last['text']}\n$text';
      } else {
        history.add({'role': role, 'text': text});
      }
    }
    if (history.isNotEmpty && history.last['role'] == 'user') {
      history.removeLast();
    }
    if (history.length > maxTurns) {
      return history.sublist(history.length - maxTurns);
    }
    return history;
  }

  String _extractPartialReply(String raw) {
    final match = RegExp(r'"reply"\s*:\s*"').firstMatch(raw);
    if (match == null) return '';
    final buf = StringBuffer();
    int i = match.end;
    while (i < raw.length) {
      final ch = raw[i];
      if (ch == '"') break;
      if (ch == r'\') {
        if (i + 1 >= raw.length) break;
        final next = raw[i + 1];
        if (next == 'n') {
          buf.write('\n');
          i += 2;
        } else if (next == 'r') {
          i += 2;
        } else if (next == 't') {
          buf.write('\t');
          i += 2;
        } else if (next == '"' || next == r'\' || next == '/') {
          buf.write(next);
          i += 2;
        } else if (next == 'u' && i + 5 < raw.length) {
          final hex = raw.substring(i + 2, i + 6);
          final code = int.tryParse(hex, radix: 16);
          if (code != null) {
            buf.writeCharCode(code);
          }
          i += 6;
        } else {
          break;
        }
      } else {
        buf.write(ch);
        i++;
      }
    }
    return buf.toString();
  }

  Future<String> _callGeminiFast(
    String systemPrompt,
    String userText,
    List<StrMap> historyTurns,
    bool isIntelligent, {
    void Function(String partialReply)? onStreamReply,
  }) async {
    final deadline = DateTime.now().add(_geminiRequestTimeout);
    final key = widget.apiKey.trim();

    final List<JsonMap> contents = [];
    for (final h in historyTurns) {
      contents.add({
        'role': h['role'] == 'user' ? 'user' : 'model',
        'parts': [
          {'text': h['text']}
        ],
      });
    }
    contents.add({
      'role': 'user',
      'parts': [
        {'text': userText}
      ],
    });

    Future<String> runRequest(
      String modelName,
      bool includeThinking,
      bool useStream,
    ) async {
      final JsonMap genConfig = {
        'responseMimeType': 'application/json',
        'maxOutputTokens': isIntelligent ? 2048 : 512,
      };
      if (includeThinking) {
        final lvl = _geminiThinkingLevelFor(modelName, isIntelligent);
        if (lvl != null) {
          genConfig['thinkingConfig'] = {'thinkingLevel': lvl};
        }
      }

      final payload = jsonEncode({
        'systemInstruction': {
          'parts': [
            {'text': systemPrompt}
          ],
        },
        'contents': contents,
        'generationConfig': genConfig,
      });

      if (useStream && onStreamReply != null) {
        final req = http.Request(
          'POST',
          Uri.parse(
            'https://generativelanguage.googleapis.com/v1beta/models/$modelName:streamGenerateContent?alt=sse',
          ),
        );
        req.headers['Content-Type'] = 'application/json';
        req.headers['x-goog-api-key'] = key;
        req.body = payload;

        final streamed =
            await _httpClient.send(req).timeout(_remainingUntil(deadline));
        if (streamed.statusCode != 200) {
          final errBody =
              await streamed.stream.bytesToString().timeout(_remainingUntil(deadline));
          throw _ApiHttpException(streamed.statusCode, _extractErrMsg(errBody));
        }

        final rawBuf = StringBuffer();
        final lines = StreamIterator(
          streamed.stream.transform(utf8.decoder).transform(const LineSplitter()),
        );
        try {
          while (await lines.moveNext().timeout(_remainingUntil(deadline))) {
            final trimmed = lines.current.trim();
            if (!trimmed.startsWith('data:')) continue;
            final dataStr = trimmed.substring(5).trim();
            if (dataStr.isEmpty || dataStr == '[DONE]') continue;
            try {
              final chunk = jsonDecode(dataStr);
              final candidates = chunk['candidates'] as List?;
              if (candidates != null && candidates.isNotEmpty) {
                final parts = candidates[0]['content']?['parts'] as List?;
                if (parts != null) {
                  for (final p in parts) {
                    if (p is Map && p['thought'] != true && p['text'] != null) {
                      rawBuf.write('${p['text']}');
                    }
                  }
                  final partial = _extractPartialReply(rawBuf.toString());
                  if (partial.isNotEmpty) {
                    onStreamReply?.call(partial);
                  }
                }
              }
            } catch (_) {}
          }
        } finally {
          await lines.cancel();
        }
        return rawBuf.toString();
      } else {
        final res = await _httpClient
            .post(
              Uri.parse(
                'https://generativelanguage.googleapis.com/v1beta/models/$modelName:generateContent',
              ),
              headers: {
                'Content-Type': 'application/json',
                'x-goog-api-key': key,
              },
              body: payload,
            )
            .timeout(_remainingUntil(deadline));

        if (res.statusCode != 200) {
          throw _ApiHttpException(res.statusCode, _extractErrMsg(res.body));
        }
        final decoded = jsonDecode(res.body);
        final parts = decoded['candidates'][0]['content']['parts'] as List;
        final textPart = parts.firstWhere(
          (p) => p is Map && p['thought'] != true && p['text'] != null,
          orElse: () => parts.last,
        );
        return '${textPart['text'] ?? ''}';
      }
    }

    final preferredModels = isIntelligent
        ? ['gemini-4-hydrogen', 'gemini-helium']
        : ['gemini-helium', 'gemini-4-hydrogen'];
    final List<String> tryOrder = [...preferredModels];
    for (final model in _geminiModels) {
      if (!tryOrder.contains(model)) {
        tryOrder.add(model);
      }
    }

    _ApiHttpException? lastErr;
    for (final model in tryOrder) {
      try {
        final result = await runRequest(model, true, onStreamReply != null);
        return result;
      } on _ApiHttpException catch (e) {
        lastErr = e;
        if (e.statusCode == 400) {
          try {
            final retryNoThink = await runRequest(model, false, onStreamReply != null);
            return retryNoThink;
          } on _ApiHttpException catch (e2) {
            lastErr = e2;
          }
        }
        if (e.statusCode == 401) {
          throw Exception('Invalid API Key (${e.statusCode}): ${e.message}');
        }
        if (e.statusCode != 400 && e.statusCode != 404) {
          throw Exception('Gemini (${e.statusCode}): ${e.message}');
        }
      }
    }

    if (lastErr != null) {
      throw Exception('Gemini (${lastErr.statusCode}): ${lastErr.message}');
    }
    throw Exception('Gemini request failed.');
  }

  Future<String> _callProviderAPI(
    String systemPrompt,
    String userText,
    List<StrMap> historyTurns,
    bool isIntelligent, {
    void Function(String partialReply)? onStreamReply,
  }) async {
    if (widget.provider == 'gemini') {
      return _callGeminiFast(
        systemPrompt,
        userText,
        historyTurns,
        isIntelligent,
        onStreamReply: onStreamReply,
      );
    }

    final timeout = isIntelligent ? const Duration(seconds: 30) : const Duration(seconds: 12);
    final key = widget.apiKey.trim();

    if (widget.provider == 'openai') {
      final List<JsonMap> msgs = [
        {'role': 'system', 'content': systemPrompt},
      ];
      for (final h in historyTurns) {
        msgs.add({
          'role': h['role'] == 'user' ? 'user' : 'assistant',
          'content': h['text'],
        });
      }
      msgs.add({'role': 'user', 'content': userText});

      Future<http.Response> sendOpenAI(String modelName, bool useReasoning) {
        final JsonMap body = {
          'model': modelName,
          'response_format': {'type': 'json_object'},
          'messages': msgs,
        };
        if (useReasoning) {
          body['reasoning_effort'] = isIntelligent ? 'low' : 'none';
        }
        return _httpClient
            .post(
              Uri.parse('https://api.openai.com/v1/chat/completions'),
              headers: {
                'Authorization': 'Bearer $key',
                'Content-Type': 'application/json',
              },
              body: jsonEncode(body),
            )
            .timeout(timeout);
      }

      var res = await sendOpenAI('gpt-6-luna', true);
      if (res.statusCode == 404 || res.statusCode == 400 || res.statusCode == 429) {
        res = await sendOpenAI('gpt-4.1-mini', false);
      }
      if (res.statusCode != 200) {
        final err = _extractErrMsg(res.body);
        throw Exception('ChatGPT (${res.statusCode}): $err');
      }
      final decoded = jsonDecode(res.body);
      return '${decoded['choices'][0]['message']['content'] ?? ''}';
    } else {
      final List<JsonMap> msgs = [];
      for (final h in historyTurns) {
        msgs.add({
          'role': h['role'] == 'user' ? 'user' : 'assistant',
          'content': h['text'],
        });
      }
      msgs.add({'role': 'user', 'content': userText});

      final res = await _httpClient
          .post(
            Uri.parse('https://api.anthropic.com/v1/messages'),
            headers: {
              'x-api-key': key,
              'anthropic-version': '2023-06-01',
              'content-type': 'application/json',
            },
            body: jsonEncode({
              'model': 'claude-haiku-5-5',
              'max_tokens': isIntelligent ? 4096 : 1024,
              'system': systemPrompt,
              'messages': msgs,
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

  String _extractErrMsg(String body) => _extractErrStatic(body);

  JsonMap _parseJsonSafely(String raw) {
    final cleaned = raw.replaceAll('```json', '').replaceAll('```', '').trim();
    try {
      return jsonDecode(cleaned) as JsonMap;
    } catch (_) {
      final match = RegExp(r'\{[\s\S]*\}').firstMatch(cleaned);
      if (match != null) {
        return jsonDecode(match.group(0)!) as JsonMap;
      }
      return {'mode': 'answer', 'reply': cleaned, 'operations': <dynamic>[]};
    }
  }

  Future<void> _callAI(String userText) async {
    final prevMessages = List<StrMap>.from(widget.messages);
    final isIntelligent = widget.isEduMode && _eduAiMode == 'intelligent';
    final canStream = widget.provider == 'gemini';

    int? streamBubbleIdx;
    var partialStreamReply = '';
    setState(() {
      widget.messages.add({'role': 'user', 'text': userText});
      if (canStream) {
        widget.messages.add({'role': 'ai', 'text': '...'});
        streamBubbleIdx = widget.messages.length - 1;
      }
      _isProcessing = true;
    });
    _scrollToBottom();

    try {
      final now = DateTime.now();
      final historyTurns = _buildHistoryTurns(prevMessages, isIntelligent ? 8 : 4);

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

Respond ONLY with valid JSON ("reply" MUST be the FIRST key):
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
INTELLIGENT TUTOR MODE (FAST, ACCURATE & STRUCTURED):
- You are an elite, deeply knowledgeable academic tutor and study strategist.
- ZERO filler/fluff (never start with "Sure!", "Great question!", or "Here is..."). Start directly with the answer.
- Deliver crisp, accurate, structured explanations in "reply" using short headings, bullet points (•), formulas/code, key distinctions, and brief examples where helpful.
- Match the user's language naturally: if asked in Bengali or Banglish, explain clearly in natural Bengali with English technical terms (e.g., "অসমোসিস (Osmosis)"); if asked in English, answer in clear academic English.
- Cross-reference "Notes tree" whenever relevant—summarize, connect concepts, or generate quiz questions from stored notes.
- If user asks to explain AND save (including follow-ups like "save this to Physics"), put clean study bullets in "new_items", set "mode": "add_edu" with "target_path", AND put the full helpful response in "reply".
'''
            : '''
BOT MODE (FAST ACTION):
- Keep answers very short and focused on note management (adding, moving, copying, or brief summarizing of existing notes).
''';

        prompt = '''
You are a smart AI study assistant managing nested folders and notes.
Current opened path: $currentPathNames
Notes tree: ${jsonEncode(cleanTree)}
$modeGuidance
Modes:
1. "add_edu": Summarize/organize into clean bullet points in "new_items": ["..."]. Set "target_path": ["Folder", "Note"] (excluding "Home"; leave [] to save directly in the currently opened path).
2. "move_edu" or "copy_edu": Set "source_name": "exact name of file/folder" and "destination_path": ["TargetFolder"].
3. "answer": Answer questions, explain concepts, quiz the user, or summarize notes in "reply".

Respond ONLY with valid JSON ("reply" MUST be the FIRST key so it streams immediately; escape newlines inside "reply" as \\n):
{
  "reply": "...",
  "mode": "add_edu" | "move_edu" | "copy_edu" | "answer",
  "target_path": [],
  "new_items": [],
  "source_name": "",
  "destination_path": []
}
''';
      }

      final rawReply = await _callProviderAPI(
        prompt,
        userText,
        historyTurns,
        isIntelligent,
        onStreamReply: (partial) {
          partialStreamReply = partial;
          if (mounted && streamBubbleIdx != null) {
            setState(() {
              widget.messages[streamBubbleIdx!]['text'] = partial;
            });
            _scrollToBottom(throttled: true);
          }
        },
      );

      final ai = _parseJsonSafely(rawReply);
      final reply = '${ai['reply'] ?? 'Done.'}';

      if (!widget.isEduMode) {
        final ops = (ai['operations'] as List? ?? [])
            .map((e) => _deepMutable(e) as JsonMap)
            .toList();
        if (ops.isNotEmpty) {
          await widget.onCostOperations(ops);
        }
      } else {
        await widget.onEduAction(ai);
      }

      if (mounted) {
        setState(() {
          if (streamBubbleIdx != null) {
            widget.messages[streamBubbleIdx!]['text'] = reply;
          } else {
            widget.messages.add({'role': 'ai', 'text': reply});
          }
        });
      }
    } on TimeoutException {
      if (mounted) {
        setState(() {
          final msg = partialStreamReply.isEmpty
              ? 'Timed out. Check internet or API key.'
              : '$partialStreamReply\n\n(Response timed out; no changes were saved.)';
          if (streamBubbleIdx != null) {
            widget.messages[streamBubbleIdx!]['text'] = msg;
          } else {
            widget.messages.add({'role': 'ai', 'text': msg});
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          if (streamBubbleIdx != null) {
            widget.messages[streamBubbleIdx!]['text'] = '$e';
          } else {
            widget.messages.add({'role': 'ai', 'text': '$e'});
          }
        });
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
      _scrollToBottom();
    }
  }

  void _scrollToBottom({bool throttled = false}) {
    if (throttled) {
      final now = DateTime.now();
      if (now.difference(_lastScrollTime).inMilliseconds < 180) return;
      _lastScrollTime = now;
    }
    Future.delayed(const Duration(milliseconds: 60), () {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 160),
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
        height: MediaQuery.of(context).size.height * 0.68,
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
                      onTap: _hasCloudStt
                          ? null
                          : () => setState(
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
                          _hasCloudStt
                              ? 'LIVE BN/EN'
                              : (_sttLocale == 'bn_BD' ? 'BN' : 'EN'),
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
                  final txt = m['text'] ?? '';
                  return Align(
                    alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      constraints: BoxConstraints(
                        maxWidth: MediaQuery.of(context).size.width * 0.84,
                      ),
                      decoration: BoxDecoration(
                        color: isNeo
                            ? (isUser ? const Color(0xFFFFE66D) : Colors.white)
                            : (isUser ? const Color(0xFF0D9488) : const Color(0xFFE4E9F2)),
                        borderRadius: BorderRadius.circular(isNeo ? 10 : 16),
                        border: isNeo ? Border.all(color: Colors.black, width: 2) : null,
                        boxShadow: isNeo
                            ? const [BoxShadow(color: Colors.black, offset: Offset(2, 2))]
                            : const [
                                BoxShadow(
                                    color: Colors.white,
                                    offset: Offset(-3, -3),
                                    blurRadius: 6),
                                BoxShadow(
                                    color: Color(0xFFB8C4D4),
                                    offset: Offset(3, 3),
                                    blurRadius: 6),
                              ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SelectableText(
                            txt,
                            style: TextStyle(
                              fontSize: 13.5,
                              height: 1.4,
                              fontWeight: isNeo ? FontWeight.w600 : FontWeight.w500,
                              color: isNeo
                                  ? Colors.black
                                  : (isUser ? Colors.white : const Color(0xFF1E293B)),
                            ),
                          ),
                          if (widget.isEduMode && !isUser && txt.isNotEmpty && txt != '...')
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: GestureDetector(
                                onTap: () => widget.onQuickSaveEdu(txt),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.bookmark_add_outlined,
                                        size: 14, color: Color(0xFF0D9488)),
                                    SizedBox(width: 3),
                                    Text(
                                      'Save',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF0D9488),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            if (_isProcessing || _isTranscribing)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: [
                    LinearProgressIndicator(
                      minHeight: 3,
                      color: isNeo ? Colors.black : const Color(0xFF0D9488),
                      backgroundColor: Colors.transparent,
                    ),
                    if (_isTranscribing)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          'Finalizing voice text...',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: isNeo ? Colors.black54 : const Color(0xFF0D9488),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 6),
            if (_isRecording) ...[
              if (_inputCtrl.text.trim().isNotEmpty)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: isNeo ? Colors.white : Colors.white.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(isNeo ? 10 : 14),
                    border: isNeo ? Border.all(color: Colors.black, width: 1.5) : null,
                  ),
                  child: Text(
                    _inputCtrl.text,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: isNeo ? Colors.black : const Color(0xFF1E293B),
                    ),
                  ),
                ),
              _buildRecordingBar(isNeo),
            ] else
              _buildInputBar(isNeo),
          ],
        ),
      ),
    );
  }

  Widget _buildRecordingBar(bool isNeo) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: isNeo ? const Color(0xFFFFE66D) : Colors.white.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(isNeo ? 12 : 22),
        border: isNeo ? Border.all(color: Colors.black, width: 2) : null,
      ),
      child: Row(
        children: [
          GestureDetector(
            onTap: _cancelRecording,
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isNeo ? Colors.white : const Color(0xFFE4E9F2),
                border: isNeo ? Border.all(color: Colors.black, width: 1.5) : null,
              ),
              child: const Icon(Icons.close_rounded, size: 18, color: Colors.black87),
            ),
          ),
          const SizedBox(width: 10),
          Container(
            width: 9,
            height: 9,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Color(0xFFE11D48),
            ),
          ),
          const SizedBox(width: 7),
          Text(
            _formatDuration(_recordSeconds),
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w900,
              color: Colors.black,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(12, (i) {
                final factor = ((i % 4) + 1) / 4.0;
                final barH = 6.0 + (_ampLevel * 18.0 * factor);
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 90),
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  width: 3,
                  height: barH,
                  decoration: BoxDecoration(
                    color: isNeo ? Colors.black : const Color(0xFF0D9488),
                    borderRadius: BorderRadius.circular(2),
                  ),
                );
              }),
            ),
          ),
          const SizedBox(width: 10),
          GestureDetector(
            onTap: _toggleMic,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFFF5E7E),
                borderRadius: BorderRadius.circular(isNeo ? 10 : 18),
                border: isNeo ? Border.all(color: Colors.black, width: 2) : null,
              ),
              child: const Row(
                children: [
                  Icon(Icons.stop_rounded, color: Colors.white, size: 18),
                  SizedBox(width: 4),
                  Text(
                    'Done',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInputBar(bool isNeo) {
    return Row(
      children: [
        GestureDetector(
          onTap: _toggleMic,
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _isTranscribing
                  ? Colors.grey.shade400
                  : (isNeo ? const Color(0xFF64DFDF) : const Color(0xFF0D9488)),
              border: isNeo ? Border.all(color: Colors.black, width: 2) : null,
            ),
            child: Icon(
              Icons.mic_rounded,
              color: isNeo ? Colors.black : Colors.white,
              size: 22,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: TextField(
            controller: _inputCtrl,
            minLines: 1,
            maxLines: 4,
            style: TextStyle(
                color: isNeo ? Colors.black : const Color(0xFF1E293B), fontSize: 14),
            decoration: InputDecoration(
              hintText: _isTranscribing ? 'Transcribing...' : 'Type or tap mic...',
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

class _ApiHttpException implements Exception {
  final int statusCode;
  final String message;
  const _ApiHttpException(this.statusCode, this.message);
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
