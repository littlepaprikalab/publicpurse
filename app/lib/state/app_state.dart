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

  /// The file as loaded. [snapshot] is it as of [today]: notices that have closed
  /// since its data date are taken out of the counts, once a day, so counts and
  /// lists agree even when the app stays open past midnight.
  Snapshot _loaded = const Snapshot(notices: []);
  Snapshot? _counted;
  DateTime? _countedFor;
  Snapshot get snapshot {
    final day = today;
    if (_counted == null || _countedFor != day) {
      _counted = _loaded.recountAsOf(day);
      _countedFor = day;
    }
    return _counted!;
  }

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
  DateTime get today => usingDemo && _loaded.dataDate != null ? _loaded.dataDate! : dayOf(_clock());

  /// The real calendar day, for things like the opening streak.
  DateTime get realToday => dayOf(_clock());
  List<Notice> get notices => snapshot.notices;
  bool get hasEmberKey => keys.ember.isNotEmpty;
  bool get hasSamKey => keys.sam.isNotEmpty;
  bool get usingDemo => _loaded.demo || source == DataSource.demo;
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

  /// Explore's one change that would help most (a scan of every notice: once per data, profile and day).
  (String, int)? get bestChange => _m('best', () => [
        ?ins.bestChange(notices, profile, today, groupOf: {for (final c in snapshot.categories) c.name: c.group}),
      ]).firstOrNull;

  /// Open notices due in the next 7 days, by line of work (Browse all's rows).
  Map<String, int> get closingThisWeek => _m('closing', () {
        final out = <String, int>{};
        for (final n in notices) {
          final d = n.daysLeft(today);
          if (d != null && d >= 0 && d <= 6) out[n.category] = (out[n.category] ?? 0) + 1;
        }
        return out;
      });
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
          places = await compute(Places.parse, await rootBundle.loadString('assets/places.json', cache: false));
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
  DataSource? _loadedFrom;

  /// Pull to refresh. A link is fetched again; the bundled files can't have changed, so
  /// they're only recounted for today, not read and parsed again (37 MB for the national file).
  Future<void> refresh() async {
    if (source != DataSource.url && _loadedFrom == source && loadError == null && _loaded.notices.isNotEmpty) {
      _counted = null;
      _memo.clear();
      notifyListeners();
      return;
    }
    return loadData();
  }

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
        _loaded = snap;
        _counted = null;
        _loadedFrom = s;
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

  /// Bytes, decoded and parsed off the UI thread. Not `loadString`: the asset bundle
  /// keeps every string it decodes, which for the national file is 37 MB held for good.
  Future<Snapshot> _fetch(DataSource s) async {
    final Uint8List bytes;
    switch (s) {
      case DataSource.live:
        bytes = await _asset('assets/notices.json');
      case DataSource.demo:
        bytes = await _asset('assets/sample_notices.json');
      case DataSource.url:
        final client = _http ?? http.Client();
        try {
          final r = await client.get(Uri.parse(dataUrl)).timeout(const Duration(seconds: 60));
          if (r.statusCode != 200) throw Exception('the link returned ${r.statusCode}');
          bytes = r.bodyBytes;
        } finally {
          if (_http == null) client.close();
        }
    }
    return compute(parseSnapshotBytes, bytes);
  }

  static Future<Uint8List> _asset(String key) async {
    final d = await rootBundle.load(key);
    return d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes);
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
    // Every notice's dates (~400 KB for the national file): written only when they changed,
    // not on every start.
    final next = remember(snapshot, today, s.name);
    if (seen == null || seen.source != next.source || seen.dataDate != next.dataDate || !mapEquals(seen.posted, next.posted)) {
      _write(LocalStore.kSeen, next.toJson());
    }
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
    _fetchedAt.clear();
    notifyListeners();
    return persist ? _keysStore.save(keys) : true;
  }

  // ---------------------------------------------------------------- Ember and spend

  /// An Ember client whose every billed reply lands in the ledger under [what].
  EmberClient? ember(String what) => hasEmberKey
      ? EmberClient(apiKey: keys.ember, client: _http, onUsage: (u) => addSpend(what, u.usd))
      : null;

  /// One HTTP client for SAM.gov, made on first use. The getters below run in
  /// builds, so they must not make a client (and its sockets) each time.
  late final http.Client _samHttp = _http ?? http.Client();

  SamClient? get sam => hasSamKey && !kIsWeb ? SamClient(keys.sam, client: _samHttp) : null;

  /// SAM.gov's public attachment listing: no key. Browsers block it (no CORS), so not on web.
  late final SamPublic? _samPublic = kIsWeb ? null : SamPublic(client: _samHttp);
  SamPublic? get samPublic => _samPublic;

  /// Whether this build can fetch attachments at all, by either route (not in a browser).
  bool get canFetchFiles => !kIsWeb;

  /// How long a notice's listing and downloaded files are trusted. Phones keep
  /// the app alive for days, and an amendment can add files.
  static const kFilesFresh = Duration(minutes: 30);

  // A notice's attachments, downloaded once and shared by Brief and Ask: the
  // last 3 notices, and older ones are let go while the files kept pass
  // [kFilesKeptBytes] (one notice can bring 60 MB). Letting a notice go stops
  // its download if it's still running, and stale files are let go on the next
  // fetch (phones keep the app alive for days). A fetch that couldn't reach
  // SAM.gov isn't kept, so the next try goes again.
  static const kFilesKeptBytes = SamPublic.kMaxTotal;
  final Map<String, Future<AttachmentBundle>> _fetching = {};
  final Map<String, AttachmentBundle> _bundles = {};
  final Map<String, DateTime> _fetchedAt = {};
  final Map<String, EmberCancel> _stops = {};

  /// Lets a notice's downloaded files go, stopping a download still running.
  void _dropFiles(String id) {
    _stops.remove(id)?.cancel();
    _fetching.remove(id);
    _bundles.remove(id);
    _fetchedAt.remove(id);
  }

  Future<AttachmentBundle> attachmentsFor(Notice n, {void Function(String)? progress}) {
    for (final id in [..._bundles.keys]) {
      if (!_stale(_fetchedAt[id])) continue;
      // This notice's listing goes too, so the list and the brief agree on the files.
      id == n.id ? _forgetFiles(id) : _dropFiles(id);
    }
    final pending = _fetching[n.id];
    if (pending != null) return pending;
    final stop = EmberCancel();
    // The Notice screen's listing, even while it's still loading: one request, not two.
    final f = fetchAttachments(n, pub: samPublic, sam: sam, listing: listFiles(n), progress: progress, stopped: () => stop.isCanceled);
    _fetching[n.id] = f;
    _fetchedAt[n.id] = _clock();
    _stops[n.id] = stop;
    while (_fetching.length > 3) {
      _dropFiles(_fetching.keys.first);
    }
    f.then((b) {
      if (!identical(_fetching[n.id], f)) return; // forgotten or replaced meanwhile
      _stops.remove(n.id);
      if (!b.reached) {
        _fetching.remove(n.id);
        return;
      }
      _bundles[n.id] = b;
      // Oldest first; the one just fetched is always kept.
      for (final id in [..._bundles.keys]) {
        if (_bundles.values.fold<int>(0, (a, x) => a + x.bytes) <= kFilesKeptBytes) break;
        if (id != n.id) _dropFiles(id);
      }
      notifyListeners();
    });
    return f;
  }

  /// Bytes of downloaded files held for all notices.
  @visibleForTesting
  int get keptFileBytes => _bundles.values.fold(0, (a, b) => a + b.bytes);

  /// What's been fetched for a notice, if anything (and still fresh).
  AttachmentBundle? attachmentsKnown(String id) => _stale(_fetchedAt[id]) ? null : _bundles[id];

  // SAM.gov's list of a notice's files (names and sizes; nothing downloaded),
  // fetched when the Notice screen opens. No key, no Ember. Brief and Ask reuse
  // it. Kept for [kFilesFresh], for the last [kListingsKept] notices.
  static const kListingsKept = 40;

  /// Ticks when a notice's listing arrives. Listen to this, not to the app state.
  final ValueNotifier<int> fileListings = ValueNotifier(0);
  final Map<String, Future<List<PublicAttachment>>> _listing = {};
  final Map<String, List<PublicAttachment>> _listed = {};
  final Map<String, DateTime> _listedAt = {};

  bool _stale(DateTime? at) => at != null && _clock().difference(at) > kFilesFresh;

  /// Drops a notice's listing and downloads, so the next look asks SAM.gov again.
  void _forgetFiles(String id) {
    _listing.remove(id);
    _listed.remove(id);
    _listedAt.remove(id);
    _dropFiles(id);
  }

  /// Null where there's nothing to ask: the web build (no CORS) and made-up demo notices.
  /// A failed listing isn't kept, so the next call asks again.
  Future<List<PublicAttachment>>? listFiles(Notice n) {
    if (n.demo) return null;
    final pub = samPublic;
    if (pub == null) return null;
    // Stale: drop the downloads too, so the list and the brief agree on the files.
    if (_stale(_listedAt[n.id])) _forgetFiles(n.id);
    final known = _listing[n.id];
    if (known != null) return known;
    final f = pub.list(n.samId);
    _listing[n.id] = f;
    _listedAt[n.id] = _clock();
    while (_listing.length > kListingsKept) {
      final old = _listing.keys.first;
      _listing.remove(old);
      _listed.remove(old);
      _listedAt.remove(old);
    }
    f.then((l) {
      if (!identical(_listing[n.id], f)) return;
      _listed[n.id] = l;
      // Only the price label needs to know; notifyListeners would rebuild every
      // screen in the stack (some filter all 10,000 notices) on each notice opened.
      fileListings.value++;
    }, onError: (Object _) {
      if (identical(_listing[n.id], f)) _listing.remove(n.id);
    });
    return f;
  }

  /// The notice's files as listed, if known (and still fresh).
  List<PublicAttachment>? filesListed(String id) => _stale(_listedAt[id]) ? null : _listed[id];

  /// The PDF tokens a brief would send, once the files are downloaded or listed.
  int? attachmentTokens(String id) {
    final known = attachmentsKnown(id);
    if (known != null) return known.pdfTokens;
    final listed = filesListed(id);
    if (listed == null) return null;
    // A file with no type may well be a PDF: count it, so the price errs high.
    final bytes = SamPublic.plan(listed).where((f) => f.read && (f.file.kind == 'PDF' || f.file.kind == 'File')).fold<int>(0, (a, f) => a + f.file.size);
    return AttachmentBundle.tokensFor(bytes);
  }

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
