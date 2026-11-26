import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;

import '../models/ask.dart';
import '../models/brief.dart';
import '../models/memory.dart';
import '../models/notice.dart';
import '../models/profile.dart';
import '../services/alerts.dart';
import '../services/attachments.dart';
import '../services/ask_service.dart' show reverifyTurn;
import '../services/brief_service.dart' show reverifyBrief;
import '../services/ember_client.dart';
import '../services/insights.dart' as ins;
import '../services/local_store.dart';
import '../services/places.dart';
import '../services/sam_client.dart';
import '../services/settings_store.dart';
import '../theme/skin.dart';

/// Where the notices come from.
enum DataSource { live, demo, url }

extension DataSourceLabel on DataSource {
  String get label => switch (this) {
        DataSource.live => 'Real snapshot',
        DataSource.demo => 'Made-up demo',
        DataSource.url => 'Your link',
      };
}

/// Everything the screens share. Screens read it through `AppScope.of(context)`.
class AppState extends ChangeNotifier {
  AppState({
    required this.store,
    SettingsStore? keys,
    DateTime Function()? clock,
    this.persist = true,
    http.Client? httpClient,
  })  : _keysStore = keys ?? SettingsStore(),
        _clock = clock ?? DateTime.now,
        _http = httpClient;

  final LocalStore store;
  final SettingsStore _keysStore;
  final DateTime Function() _clock;
  final http.Client? _http;

  /// False for screenshot links: nothing is written to the device.
  final bool persist;

  Keys keys = const Keys();
  Profile profile = Profile.example;
  Skin skin = Skin.pro;
  DataSource source = DataSource.demo;
  String dataUrl = '';
  double budgetUsd = 10;

  Snapshot snapshot = const Snapshot(notices: []);
  Places places = Places.empty;
  bool loading = true;
  String? loadError;

  final Map<String, SavedItem> saved = {};
  final List<LedgerEntry> ledger = [];
  List<AlertItem> alerts = [];
  List<DateTime> openedDays = [];

  /// The day the app counts from. The made-up demo is a story frozen on its
  /// data date, so its days left, its text and its saved answers always agree.
  /// Real data counts from the real day (and warns when the data is old).
  DateTime get today => usingDemo && snapshot.dataDate != null ? snapshot.dataDate! : dayOf(_clock());

  /// The real calendar day, for things like the opening streak.
  DateTime get realToday => dayOf(_clock());
  List<Notice> get notices => snapshot.notices;
  bool get hasEmberKey => keys.ember.isNotEmpty;
  bool get hasSamKey => keys.sam.isNotEmpty;
  bool get usingDemo => snapshot.demo || source == DataSource.demo;
  /// The running total (persisted separately; the itemized ledger is capped).
  double spentUsd = 0;
  int get unreadAlerts => alerts.where((a) => !a.read && byId(a.id) != null).length;

  /// Days between the data date and today; the masthead warns past 2.
  int get dataAgeDays => snapshot.dataDate == null || usingDemo ? 0 : daysBetween(snapshot.dataDate!, realToday);

  Map<String, Notice> _index = {};
  Notice? byId(String id) => _index[id];

  // Insights are recomputed only when the data, the profile or the day changes,
  // not on every save, tick or spend update.
  final Map<String, Object> _memo = {};
  T _m<T extends Object>(String key, T Function() compute) =>
      _memo.putIfAbsent('$key|${identityHashCode(snapshot)}|${identityHashCode(profile)}|$today', compute) as T;

  List<Notice> get fits => _m('fits', () => ins.goodFits(notices, profile, today));
  ins.Shelves get shelves => _m('shelves', () => ins.shelves(notices, profile, today));

  // ---------------------------------------------------------------- start up

  /// Reads profile, skin and the rest from the device. Synchronous, so the
  /// first frame already has the right skin.
  void loadMemoryNow() => _loadMemory();

  /// Keys, the city table and the data. Call after [loadMemoryNow].
  Future<void> init() async {
    try {
      // A debug link (persist == false) runs without keys: screenshots never spend.
      keys = persist ? await _keysStore.load() : const Keys();
    } catch (_) {
      keys = const Keys();
    }
    _recordOpen();
    await Future.wait([loadData(), _loadSavedAnswers(), _loadPlaces()]);
  }

  /// Every U.S. place (~1 MB), parsed off the UI thread on phones, alongside the data.
  Future<void> _loadPlaces() => _placesLoading ??= () async {
        try {
          places = await compute(Places.parse, await rootBundle.loadString('assets/places.json'));
        } catch (_) {
          places = Places.empty;
        }
        // A city saved with its state but no map position (the table hadn't loaded, or
        // failed, when it was set up): place it now.
        final p = profile;
        if (!p.hasPlace && p.city.isNotEmpty && p.state.isNotEmpty) {
          final hit = places.lookup(p.city, p.state);
          if (hit != null) {
            await setProfile(p.copyWith(lat: hit.$2, lon: hit.$3));
            return;
          }
        }
        notifyListeners(); // screens that suggest or place cities can now
      }();
  Future<void>? _placesLoading;

  /// Done when the city table is loaded (at once if it was never asked for).
  /// Set up and the where picker wait on it, so a real city typed right after launch isn't refused.
  Future<void> get placesReady => _placesLoading ?? Future<void>.value();

  void _loadMemory() {
    profile = store.read(LocalStore.kProfile, (j) => Profile.fromJson(asMap(j)), Profile.example);
    skin = store.read(LocalStore.kSkin, (j) => Skin.values.byName('$j'), Skin.pro);
    // The made-up demo by default: the whole story, every saved answer. One tap switches to real data.
    source = store.read(LocalStore.kData, (j) => DataSource.values.byName('${asMap(j)['source']}'), DataSource.demo);
    dataUrl = store.read(LocalStore.kData, (j) => '${asMap(j)['url'] ?? ''}', '');
    if (source == DataSource.url && dataUrl.isEmpty) source = DataSource.live;
    budgetUsd = store.read(LocalStore.kBudget, (j) => (j as num).toDouble().clamp(1, 1000), 10.0);
    saved
      ..clear()
      ..addEntries(store
          .read(LocalStore.kSaved, (j) => asList(j).map(SavedItem.fromJson).whereType<SavedItem>().toList(), <SavedItem>[])
          .map((s) => MapEntry(s.id, s)));
    ledger
      ..clear()
      ..addAll(store.read(LocalStore.kLedger, (j) => asList(j).map(LedgerEntry.fromJson).whereType<LedgerEntry>().toList(),
          <LedgerEntry>[]));
    final itemized = ledger.fold(0.0, (a, e) => a + e.usd);
    // Older installs had only the ledger; never let the total be less than what's itemized.
    spentUsd = store.read(LocalStore.kSpent, (j) => (j as num).toDouble(), itemized);
    if (spentUsd < itemized) spentUsd = itemized;
    alerts = store.read(LocalStore.kAlerts, (j) => asList(j).map(AlertItem.fromJson).whereType<AlertItem>().toList(), <AlertItem>[]);
    openedDays = store.read(LocalStore.kOpenDays,
        (j) => asList(j).map((e) => DateTime.tryParse('$e')).whereType<DateTime>().toList(), <DateTime>[]);
  }

  void _recordOpen() {
    final d = realToday;
    if (!openedDays.contains(d)) {
      openedDays = [...openedDays.where((x) => daysBetween(x, d) < 60), d];
      _write(LocalStore.kOpenDays, [for (final x in openedDays) x.toIso8601String().substring(0, 10)]);
    }
  }

  int get streak => ins.streak(openedDays, realToday);

  /// Loads the chosen data. If it fails, falls back to the bundled snapshot,
  /// then to the made-up demo, so the app always has something to show.
  int _loadSeq = 0;

  Future<void> loadData() async {
    final seq = ++_loadSeq;
    loading = true;
    loadError = null;
    notifyListeners();
    final tries = <DataSource>[source, if (source != DataSource.live) DataSource.live, if (source != DataSource.demo) DataSource.demo];
    for (final s in tries) {
      try {
        final snap = await _fetch(s);
        if (seq != _loadSeq) return; // a newer load (another source) started; drop this one
        if (snap.notices.isEmpty) throw const FormatException('the file has no notices');
        snapshot = snap;
        snapshot = snap.recountAsOf(today); // `today` depends on the snapshot (the demo is frozen on its date)
        _index = {for (final n in snap.notices) n.id: n};
        if (s != source) loadError = 'Couldn\'t load ${source.label.toLowerCase()}, so this is the ${s.label.toLowerCase()}.';
        _updateAlerts(s);
        break;
      } catch (e) {
        if (seq != _loadSeq) return;
        loadError = 'Couldn\'t load ${s.label.toLowerCase()}: $e';
      }
    }
    if (seq != _loadSeq) return;
    loading = false;
    _memo.clear();
    notifyListeners();
  }

  Future<Snapshot> _fetch(DataSource s) async {
    final String raw;
    switch (s) {
      case DataSource.live:
        raw = await rootBundle.loadString('assets/notices.json');
      case DataSource.demo:
        raw = await rootBundle.loadString('assets/sample_notices.json');
      case DataSource.url:
        final client = _http ?? http.Client();
        try {
          final r = await client.get(Uri.parse(dataUrl)).timeout(const Duration(seconds: 60));
          if (r.statusCode != 200) throw Exception('the link returned ${r.statusCode}');
          raw = utf8.decode(r.bodyBytes, allowMalformed: true);
        } finally {
          if (_http == null) client.close();
        }
    }
    return compute(parseSnapshot, raw);
  }

  void _updateAlerts(DataSource s) {
    final seen = store.read(LocalStore.kSeen, SeenSnapshot.fromJson, null);
    final fresh = diffSnapshots(
      now: snapshot,
      seen: seen,
      profile: profile,
      savedIds: saved.keys.toSet(),
      today: today,
      source: s.name,
    );
    if (fresh.isNotEmpty) {
      alerts = mergeAlerts(alerts, fresh);
      _write(LocalStore.kAlerts, [for (final a in alerts) a.toJson()]);
    }
    _write(LocalStore.kSeen, remember(snapshot, today, s.name).toJson());
  }

  // ---------------------------------------------------------------- settings

  Future<void> setSkin(Skin s) async {
    if (s == skin) return;
    skin = s;
    notifyListeners();
    _write(LocalStore.kSkin, s.name);
  }

  Future<void> setProfile(Profile p) async {
    profile = p;
    _memo.clear();
    notifyListeners();
    _write(LocalStore.kProfile, p.toJson());
  }

  Future<void> setSource(DataSource s, {String url = ''}) async {
    source = s;
    dataUrl = url.trim();
    _write(LocalStore.kData, {'source': s.name, 'url': dataUrl});
    await loadData();
  }

  Future<void> setBudget(double usd) async {
    budgetUsd = usd;
    notifyListeners();
    _write(LocalStore.kBudget, usd);
  }

  Future<bool> saveKeys(Keys k) async {
    keys = Keys(ember: k.ember.trim(), sam: k.sam.trim());
    _fetching.clear(); // a new SAM.gov key may reach what the last try couldn't
    _bundles.clear();
    notifyListeners();
    return persist ? _keysStore.save(keys) : true;
  }

  // ---------------------------------------------------------------- Ember and spend

  /// An Ember client whose every billed reply lands in the ledger under [what].
  EmberClient? ember(String what) => hasEmberKey
      ? EmberClient(apiKey: keys.ember, client: _http, onUsage: (u) => addSpend(what, u.usd))
      : null;

  SamClient? get sam => hasSamKey && !kIsWeb ? SamClient(keys.sam, client: _http) : null;

  /// SAM.gov's public attachment listing: no key. Browsers block it (no CORS), so not on web.
  SamPublic? get samPublic => kIsWeb ? null : SamPublic(client: _http);

  // A notice's attachments, downloaded once per session and shared by Brief and
  // Ask (the last 3 notices; PDFs can be up to 20 MB). A fetch that couldn't
  // reach SAM.gov isn't kept, so the next try goes again.
  final Map<String, Future<AttachmentBundle>> _fetching = {};
  final Map<String, AttachmentBundle> _bundles = {};

  Future<AttachmentBundle> attachmentsFor(Notice n, {void Function(String)? progress}) {
    final pending = _fetching[n.id];
    if (pending != null) return pending;
    final f = fetchAttachments(n, pub: samPublic, sam: sam, progress: progress);
    _fetching[n.id] = f;
    while (_fetching.length > 3) {
      final old = _fetching.keys.first;
      _fetching.remove(old);
      _bundles.remove(old);
    }
    f.then((b) {
      if (!b.reached) {
        _fetching.remove(n.id);
        return;
      }
      if (_fetching.containsKey(n.id)) {
        _bundles[n.id] = b;
        notifyListeners();
      }
    });
    return f;
  }

  /// What's been fetched for a notice this session, if anything.
  AttachmentBundle? attachmentsKnown(String id) => _bundles[id];

  void addSpend(String what, double usd) {
    if (usd <= 0) return;
    ledger.add(LedgerEntry(_clock(), what, usd));
    if (ledger.length > 500) ledger.removeRange(0, ledger.length - 500);
    spentUsd += usd;
    notifyListeners();
    _write(LocalStore.kLedger, [for (final e in ledger) e.toJson()]);
    _write(LocalStore.kSpent, spentUsd);
  }

  Future<void> resetSpend() async {
    ledger.clear();
    spentUsd = 0;
    notifyListeners();
    _write(LocalStore.kLedger, const []);
    _write(LocalStore.kSpent, 0);
  }

  // ---------------------------------------------------------------- briefs and answers

  Map<String, Object?> _savedBriefs = {};
  Map<String, List<Object?>> _savedAnswers = {};

  /// Saved Ember replies bundled for demo mode (assets/demo_answers.json).
  Future<void> _loadSavedAnswers() async {
    try {
      final j = jsonDecode(await rootBundle.loadString('assets/demo_answers.json'));
      if (j is Map) {
        _savedBriefs = Map<String, Object?>.from(j['briefs'] is Map ? j['briefs'] as Map : const {});
        _savedAnswers = {
          for (final e in (j['answers'] is Map ? j['answers'] as Map : const {}).entries)
            if (e.value is List) '${e.key}': e.value as List<Object?>,
        };
      }
    } catch (_) {
      // No saved answers: demo mode still has briefs from the stored fields.
    }
    notifyListeners();
  }

  bool hasSavedBrief(String id) => _savedBriefs.containsKey(id);
  Brief? savedBrief(String id) {
    final b = Brief.fromCache(_savedBriefs[id], saved: true);
    final n = byId(id);
    return b == null || n == null ? b : reverifyBrief(b, n);
  }

  /// Saved answers for a notice, keyed by question (demo mode).
  List<AskTurn> savedAnswers(String id) {
    final n = byId(id);
    return [
      for (final a in _savedAnswers[id] ?? const <Object?>[])
        if (AskTurn.fromJson(a, saved: true) case final t?) n == null ? t : reverifyTurn(t, n),
    ];
  }

  /// A cached brief, only if the notice text and the profile are unchanged.
  Brief? cachedBrief(Notice n) {
    final j = store.read('${LocalStore.briefPrefix}${n.id}', (j) => asMap(j), <String, dynamic>{});
    if (j['hash'] != briefHash(n)) return null;
    return Brief.fromCache(j['brief']);
  }

  void cacheBrief(Notice n, Brief b) => _write('${LocalStore.briefPrefix}${n.id}', {'hash': briefHash(n), 'brief': b.toJson()});

  String briefHash(Notice n) => fnv('${n.posted}|${n.due}|${n.description}|${profile.toPromptText(milesToWork: ins.distanceTo(n, profile))}');

  /// Questions and answers for one notice, oldest first.
  final Map<String, List<AskTurn>> _askCache = {};

  /// Questions and answers for one notice, oldest first. Quotes are checked
  /// again against the notice as it is now (it may have been amended).
  List<AskTurn> askHistory(String id) {
    final turns = _askCache[id] ??= store.read('${LocalStore.askPrefix}$id', (j) => [for (final a in asList(j)) ?AskTurn.fromJson(a)], <AskTurn>[]);
    final n = byId(id);
    return n == null ? turns : [for (final t in turns) reverifyTurn(t, n)];
  }

  void saveAskHistory(String id, List<AskTurn> turns) {
    final kept = turns.length > 40 ? turns.sublist(turns.length - 40) : turns;
    _askCache[id] = kept;
    _write('${LocalStore.askPrefix}$id', [for (final a in kept) a.toJson()]);
    notifyListeners();
  }

  bool hasOfficerDraft(String id) => askHistory(id).any((a) => a.officerDraft.isNotEmpty);

  // ---------------------------------------------------------------- saved, checklists, alerts

  bool isSaved(String id) => saved.containsKey(id);

  void toggleSave(Notice n) {
    if (saved.remove(n.id) == null) saved[n.id] = SavedItem.of(n, _clock());
    notifyListeners();
    _write(LocalStore.kSaved, [for (final s in saved.values) s.toJson()]);
  }

  void unsave(String id) {
    if (saved.remove(id) != null) {
      notifyListeners();
      _write(LocalStore.kSaved, [for (final s in saved.values) s.toJson()]);
    }
  }

  /// Ticked action items for a notice, by item text (survives a rewritten brief).
  Set<String> checklist(String id) =>
      store.read('${LocalStore.checklistPrefix}$id', (j) => asList(j).map((e) => '$e').toSet(), <String>{});

  void setChecked(String id, String item, bool done) {
    final s = checklist(id);
    done ? s.add(item) : s.remove(item);
    _write('${LocalStore.checklistPrefix}$id', s.toList());
    notifyListeners();
  }

  void markAlertsRead() {
    if (unreadAlerts == 0) return;
    alerts = [for (final a in alerts) a.markRead()];
    notifyListeners();
    _write(LocalStore.kAlerts, [for (final a in alerts) a.toJson()]);
  }

  void dismissAlert(AlertItem a) {
    alerts = alerts.where((x) => x.key != a.key).toList();
    notifyListeners();
    _write(LocalStore.kAlerts, [for (final a in alerts) a.toJson()]);
  }

  void _write(String key, Object? json) {
    if (persist) unawaited(store.write(key, json));
  }
}


/// A short, stable hash (FNV-1a) for cache keys.
String fnv(String s) {
  var h = 0x811c9dc5;
  for (final c in s.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h.toRadixString(16);
}
