import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;

import '../models/brief.dart';
import '../models/filters.dart';
import '../models/notice.dart';
import '../services/brief_service.dart';
import '../services/ember_client.dart';
import '../services/query_service.dart';
import '../services/sam_client.dart';
import '../services/settings_store.dart';

/// Everything the screens share. Screens listen with ListenableBuilder.
class AppState extends ChangeNotifier {
  AppState({SettingsStore? store}) : _store = store ?? SettingsStore();

  final SettingsStore _store;

  Settings settings = const Settings();
  List<Notice> notices = [];
  Filters filters = Filters.none;
  SortMode sortMode = SortMode.bestFit;
  bool loading = true;
  bool parsing = false;
  String? error;
  String? lastQuery;
  String? querySource;
  double costUsd = 0;

  bool get hasEmberKey => settings.emberKey.trim().isNotEmpty;
  bool get usingDemoData => settings.dataUrl.trim().isEmpty;

  /// True when the user is browsing (no search, no filters).
  bool get browsing => filters.isEmpty && lastQuery == null;

  // Every reply that reports usage goes to the spend meter, including replies
  // that then fail to parse: those tokens were billed too.
  EmberClient? get _ember => hasEmberKey
      ? EmberClient(apiKey: settings.emberKey.trim(), onUsage: (u) => unawaited(_addCost(u.usd)))
      : null;
  SamClient? get _sam => settings.samKey.trim().isEmpty ? null : SamClient(settings.samKey.trim());

  List<String> get categories {
    final counts = <String, int>{};
    for (final n in notices) {
      counts[n.category] = (counts[n.category] ?? 0) + 1;
    }
    final list = counts.keys.toList()..sort((a, b) => counts[b]!.compareTo(counts[a]!));
    return list;
  }

  List<String> get states {
    final s = notices.map((n) => n.state).where((x) => x.isNotEmpty).toSet().toList()..sort();
    return s;
  }

  List<Notice> get results => sortNotices(notices.where((n) => filters.matches(n)).toList(), filters, sortMode);

  /// Results for an arbitrary filter, sorted best-fit. Used by the shelves.
  List<Notice> shelf(Filters f, {int limit = 10}) =>
      sortNotices(notices.where((n) => f.matches(n)).toList(), f, SortMode.bestFit).take(limit).toList();

  int count(Filters f) => notices.where((n) => f.matches(n)).length;

  Future<void> loadSettings() async {
    settings = await _store.load();
    costUsd = settings.costUsd;
  }

  Future<void> loadNotices() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      final String raw;
      if (usingDemoData) {
        raw = await rootBundle.loadString('assets/sample_notices.json');
      } else {
        final r = await http.get(Uri.parse(settings.dataUrl.trim())).timeout(const Duration(seconds: 60));
        if (r.statusCode != 200) throw Exception('the data link returned ${r.statusCode}');
        raw = utf8.decode(r.bodyBytes, allowMalformed: true);
      }
      var loaded = parseNoticesFile(raw);
      if (usingDemoData) {
        // The demo file is dated around Nov 25, 2026; keep its deadlines ahead of today.
        final now = DateTime.now();
        final shift = DateTime(now.year, now.month, now.day).difference(DateTime(2026, 11, 25));
        if (shift.inDays > 0) loaded = loaded.map((n) => n.shiftedBy(shift)).toList();
      }
      notices = loaded;
    } catch (e) {
      error = 'Could not load notices: $e';
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> ask(String text) async {
    parsing = true;
    error = null;
    notifyListeners();
    final r = await QueryService(ember: _ember).parse(text, categories: categories, states: states);
    filters = r.filters;
    lastQuery = text;
    querySource = r.source;
    parsing = false;
    notifyListeners();
  }

  void setFilters(Filters f, {bool keepQuery = false}) {
    filters = f;
    if (!keepQuery) {
      lastQuery = null;
      querySource = null;
    }
    notifyListeners();
  }

  void clearAll() {
    filters = Filters.none;
    lastQuery = null;
    querySource = null;
    notifyListeners();
  }

  void setSort(SortMode m) {
    sortMode = m;
    notifyListeners();
  }

  Future<Brief> brief(Notice n) async {
    return BriefService(ember: _ember, sam: _sam).run(n, profile: settings.profile);
  }

  Future<void> saveSettings(Settings s) async {
    final dataChanged = s.dataUrl.trim() != settings.dataUrl.trim();
    settings = s.copyWith(costUsd: costUsd);
    await _store.save(settings);
    notifyListeners();
    if (dataChanged) {
      clearAll();
      await loadNotices();
    }
  }

  Future<void> resetCost() async {
    costUsd = 0;
    await _store.saveCost(0);
    notifyListeners();
  }

  Future<void> _addCost(double usd) async {
    if (usd <= 0) return;
    costUsd += usd;
    try {
      await _store.saveCost(costUsd);
    } catch (_) {
      // The running total is a convenience; don't fail the call over it.
    }
    notifyListeners();
  }
}
