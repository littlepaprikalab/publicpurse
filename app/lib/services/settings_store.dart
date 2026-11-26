import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// The two keys. Everything else lives in LocalStore.
class Keys {
  const Keys({this.ember = '', this.sam = ''});

  /// Meta Model API key. Stays on this device; sent only to api.meta.ai.
  final String ember;

  /// Optional SAM.gov public API key, for descriptions and attachments.
  final String sam;
}

/// Keeps the keys in the platform's secure storage (Keychain on iOS,
/// encrypted storage on Android, encrypted local storage on web).
/// Never logs them.
class SettingsStore {
  SettingsStore({FlutterSecureStorage? storage}) : _s = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _s;

  static const _kEmber = 'ember_api_key';
  static const _kSam = 'sam_api_key';

  Future<Keys> load() async {
    try {
      final values = await Future.wait([_s.read(key: _kEmber), _s.read(key: _kSam)]);
      return Keys(ember: (values[0] ?? '').trim(), sam: (values[1] ?? '').trim());
    } catch (_) {
      // Unreadable secure storage (e.g. after a backup restore): start clean
      // rather than crash; the user pastes the key again.
      try {
        await _s.deleteAll();
      } catch (_) {}
      return const Keys();
    }
  }

  Future<bool> save(Keys k) async {
    try {
      await _s.write(key: _kEmber, value: k.ember.trim());
      await _s.write(key: _kSam, value: k.sam.trim());
      return true;
    } catch (_) {
      return false;
    }
  }
}
