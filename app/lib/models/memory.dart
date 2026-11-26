import 'notice.dart';

/// A saved notice. Keeps a copy of the fields the watchlist shows, so a notice
/// that drops out of a newer snapshot still appears ("no longer listed")
/// instead of vanishing.
class SavedItem {
  const SavedItem({
    required this.id,
    required this.savedAt,
    this.summary = '',
    this.category = '',
    this.place = '',
    this.due,
    this.demo = false,
  });

  final String id;
  final DateTime savedAt;
  final String summary;
  final String category;
  final String place;
  final DateTime? due;
  final bool demo;

  factory SavedItem.of(Notice n, DateTime now) => SavedItem(
        id: n.id,
        savedAt: now,
        summary: n.summary,
        category: n.category,
        place: n.placeShown,
        due: n.due,
        demo: n.demo,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'saved_at': savedAt.toIso8601String(),
        'summary': summary,
        'category': category,
        'place': place,
        'due': due?.toIso8601String(),
        'demo': demo,
      };

  static SavedItem? fromJson(Object? j) {
    if (j is! Map || j['id'] is! String) return null;
    return SavedItem(
      id: j['id'] as String,
      savedAt: DateTime.tryParse('${j['saved_at']}') ?? DateTime(2026),
      summary: '${j['summary'] ?? ''}',
      category: '${j['category'] ?? ''}',
      place: '${j['place'] ?? ''}',
      due: DateTime.tryParse('${j['due'] ?? ''}'),
      demo: j['demo'] == true,
    );
  }
}

/// One Ember action and what it cost, for the spend meter.
class LedgerEntry {
  const LedgerEntry(this.at, this.what, this.usd);
  final DateTime at;
  final String what;
  final double usd;

  Map<String, dynamic> toJson() => {'at': at.toIso8601String(), 'what': what, 'usd': usd};

  static LedgerEntry? fromJson(Object? j) {
    if (j is! Map || j['usd'] is! num) return null;
    final at = DateTime.tryParse('${j['at']}');
    if (at == null) return null;
    return LedgerEntry(at, '${j['what'] ?? 'Ember'}', (j['usd'] as num).toDouble());
  }
}

enum AlertKind { amended, newMatch }

/// Something that changed since the app last looked at the data.
class AlertItem {
  const AlertItem({required this.kind, required this.id, required this.summary, required this.dataDate, this.detail = '', this.read = false});
  final AlertKind kind;
  final String id;
  final String summary;

  /// What changed, computed by comparing snapshots ("Due date moved to Dec 15").
  final String detail;

  /// The snapshot date that raised it.
  final DateTime dataDate;
  final bool read;

  String get key => '${kind.name}:$id:${dataDate.toIso8601String().substring(0, 10)}';

  AlertItem markRead() => AlertItem(kind: kind, id: id, summary: summary, dataDate: dataDate, detail: detail, read: true);

  Map<String, dynamic> toJson() =>
      {'kind': kind.name, 'id': id, 'summary': summary, 'data_date': dataDate.toIso8601String(), 'detail': detail, 'read': read};

  static AlertItem? fromJson(Object? j) {
    if (j is! Map) return null;
    final kind = AlertKind.values.where((k) => k.name == j['kind']).firstOrNull;
    final date = DateTime.tryParse('${j['data_date']}');
    if (kind == null || date == null || j['id'] is! String) return null;
    return AlertItem(
      kind: kind,
      id: j['id'] as String,
      summary: '${j['summary'] ?? ''}',
      dataDate: date,
      detail: '${j['detail'] ?? ''}',
      read: j['read'] == true,
    );
  }
}

/// What the app saw in the last snapshot: id -> "posted|due" (latest version date and deadline).
class SeenSnapshot {
  const SeenSnapshot(this.dataDate, this.posted, this.source);
  final DateTime dataDate;
  final Map<String, String> posted;

  /// Which data source it came from; switching sources isn't "news".
  final String source;

  Map<String, dynamic> toJson() => {'data_date': dataDate.toIso8601String(), 'posted': posted, 'source': source};

  static SeenSnapshot? fromJson(Object? j) {
    if (j is! Map || j['posted'] is! Map) return null;
    final d = DateTime.tryParse('${j['data_date']}');
    if (d == null) return null;
    return SeenSnapshot(d, {for (final e in (j['posted'] as Map).entries) '${e.key}': '${e.value}'}, '${j['source'] ?? ''}');
  }
}
