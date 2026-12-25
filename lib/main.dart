import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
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
    setState(() {
      _apiKey = prefs.getString('gemini_api_key');
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_apiKey == null || _apiKey!.trim().isEmpty) {
      return ApiKeyScreen(onSaved: _loadKey);
    }
    return HomeScreen(apiKey: _apiKey!, onKeyReset: _loadKey);
  }
}

// ==================== API KEY SETUP SCREEN ====================

class ApiKeyScreen extends StatefulWidget {
  final VoidCallback onSaved;
  const ApiKeyScreen({super.key, required this.onSaved});

  @override
  State<ApiKeyScreen> createState() => _ApiKeyScreenState();
}

class _ApiKeyScreenState extends State<ApiKeyScreen> {
  final _controller = TextEditingController();
  String _selectedModel = 'gemini-3.8-flash';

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
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: _selectedModel,
                    dropdownColor: const Color(0xFF141B2D),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: Colors.white.withValues(alpha: 0.06),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'gemini-3.8-flash', child: Text('gemini-3.8-flash')),
                      DropdownMenuItem(value: 'gemini-4-hydrogen', child: Text('gemini-4-hydrogen')),
                      DropdownMenuItem(value: 'gemini-3.5-flash', child: Text('gemini-3.5-flash')),
                    ],
                    onChanged: (v) => setState(() => _selectedModel = v ?? 'gemini-3.8-flash'),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      onPressed: _save,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF64DFDF).withValues(alpha: 0.85),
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

// ==================== MAIN HOME SCREEN ====================

class HomeScreen extends StatefulWidget {
  final String apiKey;
  final VoidCallback onKeyReset;
  const HomeScreen({super.key, required this.apiKey, required this.onKeyReset});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _recorder = AudioRecorder();
  final _textController = TextEditingController();

  DateTime _selectedDate = DateTime.now();
  Map<String, dynamic> _allNotes = {};
  bool _isRecording = false;
  bool _isProcessing = false;
  bool _showTextInput = false;

  @override
  void initState() {
    super.initState();
    _loadNotes();
  }

  String _dateKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _loadNotes() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('local_notes_v1');
    if (raw != null) {
      setState(() => _allNotes = jsonDecode(raw));
    }
  }

  Future<void> _saveNotes() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('local_notes_v1', jsonEncode(_allNotes));
  }

  Map<String, dynamic> _getDayData(String key) {
    final existing = _allNotes[key];
    if (existing is Map<String, dynamic>) {
      return {
        'routines': List<Map<String, dynamic>>.from(existing['routines'] ?? []),
        'expenses': List<Map<String, dynamic>>.from(existing['expenses'] ?? []),
      };
    }
    return {'routines': <Map<String, dynamic>>[], 'expenses': <Map<String, dynamic>>[]};
  }

  Future<void> _toggleRecording() async {
    if (_isProcessing) return;

    if (_isRecording) {
      final path = await _recorder.stop();
      setState(() => _isRecording = false);
      if (path != null) {
        final bytes = await File(path).readAsBytes();
        await _processWithAI(audioBase64: base64Encode(bytes));
      }
    } else {
      if (await _recorder.hasPermission()) {
        final dir = await getTemporaryDirectory();
        final path = '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
        await _recorder.start(const RecordConfig(encoder: AudioEncoder.aacLc), path: path);
        setState(() => _isRecording = true);
      }
    }
  }

  Future<void> _sendText() async {
    final txt = _textController.text.trim();
    if (txt.isEmpty || _isProcessing) return;
    _textController.clear();
    setState(() => _showTextInput = false);
    await _processWithAI(textInput: txt);
  }

  Future<void> _processWithAI({String? audioBase64, String? textInput}) async {
    setState(() => _isProcessing = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final model = prefs.getString('gemini_model') ?? 'gemini-3.8-flash';
      final now = DateTime.now();
      final currentViewKey = _dateKey(_selectedDate);
      final currentData = _getDayData(currentViewKey);

      final systemPrompt = '''
You are a smart, ultra-minimal personal AI voice assistant for daily routines, notes, and expense tracking.
Current real date-time: ${now.toIso8601String()}
Currently opened note date: $currentViewKey
Existing entries on currently opened date: ${jsonEncode(currentData)}

Core Summarization & Categorization Rules:
1. NEVER transcribe or copy long stories verbatim. Extract ONLY the core essence and write ultra-minimal, crisp notes (2-5 words max per entry).
2. Smart Grouping for Stories: If the user describes multiple small items from a single event/story (e.g., "সকালে নাস্তা করতে গিয়ে ১০ টাকার চা, ৩০ টাকার পরোটা, ২০ টাকার ডিম খেলাম"), do NOT write a long story. Summarize it cleanly as a single or minimal grouped entry under an appropriate category (e.g., category: "সকালের নাস্তা", item: "চা, পরোটা ও ডিম", amount: 60).
3. Always assign a short 1-2 word "category" (in the user's language, e.g., Bengali) for every routine and expense (e.g., "সকালের নাস্তা", "দুপুরের খাবার", "যাতায়াত", "কাজ", "কেনাকাটা", "স্বাস্থ্য", "ব্যক্তিগত").
4. Date Resolution: Determine "target_date" ("YYYY-MM-DD"). If the user mentions a relative or specific date ("গতকাল", "yesterday", "২৮ তারিখ"), resolve it relative to ${now.toIso8601String()}. Otherwise use "$currentViewKey".
5. Action:
   - Use "append" to add new summarized entries serially.
   - Use "replace" ONLY if the user explicitly asks to edit, correct, or delete an existing entry on the opened date (return the complete updated lists).
6. Format:
   - "routines": [{"time": "HH:MM AM/PM", "category": "...", "text": "ultra-short summary"}]
   - "expenses": [{"time": "HH:MM AM/PM", "category": "...", "item": "ultra-short summary", "amount": number}]

Respond ONLY with valid JSON (no markdown, no explanation):
{
  "target_date": "YYYY-MM-DD",
  "action": "append",
  "routines": [],
  "expenses": []
}
''';

      final parts = <Map<String, dynamic>>[
        {'text': systemPrompt},
      ];
      if (textInput != null) {
        parts.add({'text': 'User input: $textInput'});
      }
      if (audioBase64 != null) {
        parts.add({
          'inlineData': {'mimeType': 'audio/mp4', 'data': audioBase64}
        });
      }

      final url = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=${widget.apiKey}',
      );

      final response = await http.post(
        url,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'contents': [
            {'parts': parts}
          ],
          'generationConfig': {
            'responseMimeType': 'application/json',
            'temperature': 0.2,
          },
        }),
      );

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        final rawText = decoded['candidates'][0]['content']['parts'][0]['text'] as String;
        final cleanJson = rawText.replaceAll('```json', '').replaceAll('```', '').trim();
        final aiResult = jsonDecode(cleanJson) as Map<String, dynamic>;

        final targetKey = (aiResult['target_date'] as String?) ?? currentViewKey;
        final action = (aiResult['action'] as String?) ?? 'append';
        final newRoutines = List<Map<String, dynamic>>.from(aiResult['routines'] ?? []);
        final newExpenses = List<Map<String, dynamic>>.from(aiResult['expenses'] ?? []);

        final targetData = _getDayData(targetKey);
        if (action == 'replace') {
          targetData['routines'] = newRoutines;
          targetData['expenses'] = newExpenses;
        } else {
          (targetData['routines'] as List).addAll(newRoutines);
          (targetData['expenses'] as List).addAll(newExpenses);
        }

        _allNotes[targetKey] = targetData;
        await _saveNotes();

        final parsedTarget = DateTime.tryParse(targetKey);
        setState(() {
          if (parsedTarget != null) _selectedDate = parsedTarget;
        });
      } else {
        _showToast('API Error: ${response.statusCode}');
      }
    } catch (e) {
      _showToast('Error: $e');
    } finally {
      setState(() => _isProcessing = false);
    }
  }

  void _showToast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(color: Colors.white)),
        backgroundColor: Colors.black87,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked != null) setState(() => _selectedDate = picked);
  }

  Future<void> _deleteItem(String type, int index) async {
    final key = _dateKey(_selectedDate);
    final data = _getDayData(key);
    (data[type] as List).removeAt(index);
    _allNotes[key] = data;
    await _saveNotes();
    setState(() {});
  }

  Future<void> _openSettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('gemini_api_key');
    widget.onKeyReset();
  }

  Widget _buildCategoryBadge(String? category) {
    if (category == null || category.trim().isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0xFF64DFDF).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        category,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w500,
          color: const Color(0xFF64DFDF).withValues(alpha: 0.9),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final key = _dateKey(_selectedDate);
    final dayData = _getDayData(key);
    final routines = dayData['routines'] as List<Map<String, dynamic>>;
    final expenses = dayData['expenses'] as List<Map<String, dynamic>>;

    num totalExpense = 0;
    for (final e in expenses) {
      totalExpense += (e['amount'] is num) ? e['amount'] : num.tryParse('${e['amount']}') ?? 0;
    }

    return Scaffold(
      body: GlassBackground(
        child: SafeArea(
          child: Column(
            children: [
              // Top Bar
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    GlassCard(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      borderRadius: 20,
                      child: Row(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.chevron_left, size: 20),
                            onPressed: () => setState(() =>
                                _selectedDate = _selectedDate.subtract(const Duration(days: 1))),
                          ),
                          GestureDetector(
                            onTap: _pickDate,
                            child: Text(
                              key,
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.chevron_right, size: 20),
                            onPressed: () => setState(
                                () => _selectedDate = _selectedDate.add(const Duration(days: 1))),
                          ),
                        ],
                      ),
                    ),
                    Row(
                      children: [
                        if (totalExpense > 0)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: GlassCard(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              borderRadius: 20,
                              child: Text(
                                '৳ $totalExpense',
                                style: const TextStyle(
                                  color: Color(0xFF80FFDB),
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        GlassCard(
                          padding: EdgeInsets.zero,
                          borderRadius: 20,
                          child: IconButton(
                            icon: const Icon(Icons.key_outlined, size: 20),
                            onPressed: _openSettings,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // Main List
              Expanded(
                child: (routines.isEmpty && expenses.isEmpty)
                    ? Center(
                        child: Icon(
                          Icons.graphic_eq_rounded,
                          size: 48,
                          color: Colors.white.withValues(alpha: 0.15),
                        ),
                      )
                    : ListView(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        children: [
                          if (routines.isNotEmpty) ...[
                            ...routines.asMap().entries.map((entry) {
                              final i = entry.key;
                              final item = entry.value;
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: GlassCard(
                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.center,
                                    children: [
                                      Text(
                                        '${item['time'] ?? ''}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: const Color(0xFF64DFDF).withValues(alpha: 0.9),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            _buildCategoryBadge(item['category']?.toString()),
                                            Text(
                                              '${item['text'] ?? ''}',
                                              style: const TextStyle(fontSize: 15),
                                            ),
                                          ],
                                        ),
                                      ),
                                      GestureDetector(
                                        onTap: () => _deleteItem('routines', i),
                                        child: Icon(Icons.close,
                                            size: 16, color: Colors.white.withValues(alpha: 0.35)),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }),
                          ],
                          if (expenses.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            ...expenses.asMap().entries.map((entry) {
                              final i = entry.key;
                              final item = entry.value;
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: GlassCard(
                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.center,
                                    children: [
                                      Text(
                                        '${item['time'] ?? ''}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: Colors.white.withValues(alpha: 0.5),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            _buildCategoryBadge(item['category']?.toString()),
                                            Text(
                                              '${item['item'] ?? ''}',
                                              style: const TextStyle(fontSize: 15),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Text(
                                        '৳${item['amount'] ?? 0}',
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFF80FFDB),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      GestureDetector(
                                        onTap: () => _deleteItem('expenses', i),
                                        child: Icon(Icons.close,
                                            size: 16, color: Colors.white.withValues(alpha: 0.35)),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }),
                          ],
                        ],
                      ),
              ),

              // Bottom Voice / Text Control
              if (_showTextInput)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: GlassCard(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    borderRadius: 24,
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _textController,
                            autofocus: true,
                            decoration: const InputDecoration(
                              border: InputBorder.none,
                              hintText: '...',
                            ),
                            onSubmitted: (_) => _sendText(),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.send_rounded, color: Color(0xFF64DFDF)),
                          onPressed: _sendText,
                        ),
                      ],
                    ),
                  ),
                ),

              Padding(
                padding: const EdgeInsets.only(bottom: 20, top: 8, left: 24, right: 24),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    GlassCard(
                      padding: EdgeInsets.zero,
                      borderRadius: 30,
                      child: IconButton(
                        icon: Icon(
                          _showTextInput ? Icons.keyboard_hide_rounded : Icons.keyboard_rounded,
                          color: Colors.white.withValues(alpha: 0.7),
                        ),
                        onPressed: () => setState(() => _showTextInput = !_showTextInput),
                      ),
                    ),
                    const SizedBox(width: 20),
                    GestureDetector(
                      onTap: _toggleRecording,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            colors: _isRecording
                                ? [const Color(0xFFFF5E7E), const Color(0xFFFF8FA3)]
                                : [const Color(0xFF64DFDF), const Color(0xFF80FFDB)],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: (_isRecording
                                      ? const Color(0xFFFF5E7E)
                                      : const Color(0xFF64DFDF))
                                  .withValues(alpha: 0.45),
                              blurRadius: 24,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                        child: _isProcessing
                            ? const Padding(
                                padding: EdgeInsets.all(22),
                                child: CircularProgressIndicator(
                                  color: Colors.black,
                                  strokeWidth: 2.5,
                                ),
                              )
                            : Icon(
                                _isRecording ? Icons.stop_rounded : Icons.mic_rounded,
                                color: Colors.black,
                                size: 32,
                              ),
                      ),
                    ),
                    const SizedBox(width: 68),
                  ],
                ),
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
