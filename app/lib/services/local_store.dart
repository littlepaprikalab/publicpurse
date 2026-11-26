import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// The smallest storage surface the app needs, so tests can use memory.
abstract class KeyValue {
  String? getString(String key);
  Future<void> setString(String key, String value);
  Future<void> remove(String key);
  Iterable<String> get keys;
}

class MemoryKeyValue implements KeyValue {
  MemoryKeyValue([Map<String, String>? initial]) : data = {...?initial};
  final Map<String, String> data;
  @override
  String? getString(String key) => data[key];
  @override
  Future<void> setString(String key, String value) async => data[key] = value;
  @override
  Future<void> remove(String key) async => data.remove(key);
  @override
  Iterable<String> get keys => data.keys;
}

class PrefsKeyValue implements KeyValue {
  PrefsKeyValue(this._p);
  final SharedPreferences _p;

  static Future<KeyValue> open() async {
    try {
      return PrefsKeyValue(await SharedPreferences.getInstance());
    } catch (_) {
      // Storage unavailable (private browsing, a broken platform channel):
      // run with memory so the app still works, just without remembering.
      return MemoryKeyValue();
    }
  }

  @override
  String? getString(String key) {
    try {
      return _p.getString(key);
    } catch (_) {
      return null; // a value of the wrong type: treat as missing
    }
  }

  @override
  Future<void> setString(String key, String value) async {
    try {
      await _p.setString(key, value);
    } catch (_) {
      // Out of space or unavailable: the in-memory state still holds it.
    }
  }

  @override
  Future<void> remove(String key) async {
    try {
      await _p.remove(key);
    } catch (_) {}
  }

  @override
  Iterable<String> get keys => _p.getKeys();
}

/// Profile, skin, saved notices, checklists, ask history, briefs, ledger and
/// snapshot memory. Keys stay in secure storage (SettingsStore), never here.
///
/// Self-healing: every read is defensive. A value that fails to decode is
/// removed and its default returned, so one bad write can't wedge the app.
class LocalStore {
  LocalStore(this.kv);
  final KeyValue kv;

  static const kProfile = 'profile';
  static const kSkin = 'skin';
  static const kData = 'data_source';
  static const kSaved = 'saved';
  static const kLedger = 'ledger';
  static const kSpent = 'spent_usd';
  static const kSeen = 'seen_snapshot';
  static const kAlerts = 'alerts';
  static const kOpenDays = 'open_days';
  static const kBudget = 'budget_usd';
  static const checklistPrefix = 'checklist:';
  static const askPrefix = 'ask:';
  static const briefPrefix = 'brief:';

  /// Reads JSON at [key]; on any problem, removes it and returns [fallback].
  T read<T>(String key, T Function(Object? json) decode, T fallback) {
    final raw = kv.getString(key);
    if (raw == null || raw.isEmpty) return fallback;
    try {
      return decode(jsonDecode(raw));
    } catch (_) {
      kv.remove(key);
      return fallback;
    }
  }

  Future<void> write(String key, Object? json) => kv.setString(key, jsonEncode(json));
  Future<void> remove(String key) => kv.remove(key);

  String? readString(String key) => kv.getString(key);
  Future<void> writeString(String key, String value) => kv.setString(key, value);

  Iterable<String> keysWithPrefix(String prefix) => kv.keys.where((k) => k.startsWith(prefix)).toList();
}

Map<String, dynamic> asMap(Object? j) => j is Map ? Map<String, dynamic>.from(j) : throw const FormatException('not a map');
List<dynamic> asList(Object? j) => j is List ? j : throw const FormatException('not a list');
