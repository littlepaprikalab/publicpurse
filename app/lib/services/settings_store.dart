import 'package:flutter_secure_storage/flutter_secure_storage.dart';

const String kExampleProfile =
    'Example: Maria\'s Clean Co., San Antonio TX. 8 employees, women-owned small business (WOSB). '
    'Industry code 561720 (janitorial). Largest current job about \$300K a year. '
    'Will travel 50 miles. \$1M liability insurance.';

class Settings {
  const Settings({
    this.emberKey = '',
    this.samKey = '',
    this.dataUrl = '',
    this.profile = kExampleProfile,
    this.costUsd = 0,
  });

  /// Meta Model API key. Stays on this device.
  final String emberKey;

  /// Optional SAM.gov public API key, for reading attachments.
  final String samKey;

  /// Optional link to a notices.json made by the pipeline. Empty = demo data.
  final String dataUrl;

  /// A few sentences about the business, used for go/no-go.
  final String profile;

  /// Running total of Ember spend from this app.
  final double costUsd;

  Settings copyWith({String? emberKey, String? samKey, String? dataUrl, String? profile, double? costUsd}) =>
      Settings(
        emberKey: emberKey ?? this.emberKey,
        samKey: samKey ?? this.samKey,
        dataUrl: dataUrl ?? this.dataUrl,
        profile: profile ?? this.profile,
        costUsd: costUsd ?? this.costUsd,
      );
}

/// Keeps settings in the platform's secure storage (Keychain on iOS,
/// encrypted storage on Android).
class SettingsStore {
  SettingsStore({FlutterSecureStorage? storage}) : _s = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _s;

  static const _kEmber = 'ember_api_key';
  static const _kSam = 'sam_api_key';
  static const _kData = 'data_url';
  static const _kProfile = 'profile';
  static const _kCost = 'cost_usd';

  Future<Settings> load() async {
    try {
      final values = await Future.wait([
        _s.read(key: _kEmber),
        _s.read(key: _kSam),
        _s.read(key: _kData),
        _s.read(key: _kProfile),
        _s.read(key: _kCost),
      ]);
      return Settings(
        emberKey: values[0] ?? '',
        samKey: values[1] ?? '',
        dataUrl: values[2] ?? '',
        profile: (values[3] ?? '').isEmpty ? kExampleProfile : values[3]!,
        costUsd: double.tryParse(values[4] ?? '') ?? 0,
      );
    } catch (_) {
      return const Settings();
    }
  }

  Future<void> save(Settings s) async {
    await Future.wait([
      _s.write(key: _kEmber, value: s.emberKey),
      _s.write(key: _kSam, value: s.samKey),
      _s.write(key: _kData, value: s.dataUrl),
      _s.write(key: _kProfile, value: s.profile),
    ]);
  }

  Future<void> saveCost(double usd) => _s.write(key: _kCost, value: usd.toStringAsFixed(6));
}
