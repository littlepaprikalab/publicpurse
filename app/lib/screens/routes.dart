import '../models/notice.dart';
import '../models/profile.dart';
import '../state/app_scope.dart';
import '../state/app_state.dart';
import '../theme/skin.dart';
import '../ui.dart';
import '../widgets/shell.dart';
import '../widgets/skin_widgets.dart';
import 'browse_all_screen.dart';
import 'category_screen.dart';
import 'explore_screen.dart';
import 'notice_screen.dart';
import 'saved_screen.dart';
import 'settings_screen.dart';
import 'setup_screen.dart';
import 'where_screen.dart';

// ---------------------------------------------------------------- navigation helpers

Route<void> page(Widget w) => MaterialPageRoute<void>(builder: (_) => w);

void openCategory(BuildContext context, String name, {CategoryView view = CategoryView.best}) =>
    Navigator.of(context).push(page(CategoryScreen(category: name, initial: view)));

void openBrowseAll(BuildContext context) => Navigator.of(context).push(page(const BrowseAllScreen()));

/// The whole list, scrolling (rows are built as they scroll in, so thousands are fine).
void openNoticeList(
  BuildContext context,
  String title,
  List<Notice> notices, {
  String? note,
  String? kicker,
  Profile? profile,
  Widget Function(Notice n)? trailing,
}) {
  // A note about the screen you're leaving (e.g. "counts only") would otherwise follow you.
  ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
  Navigator.of(context).push(page(NoticeListScreen(title: title, notices: notices, note: note, kicker: kicker, profile: profile, trailing: trailing)));
}

/// Notices open full-screen, above the tab bar.
void openNotice(BuildContext context, Notice n) => showNotice(context, n);

Widget categoryFor(String name) => CategoryScreen(category: name);

/// Shows Set up the first time, then the app.
class RootGate extends StatelessWidget {
  const RootGate({super.key, this.link = const DebugLink()});
  final DebugLink link;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    if (!state.profile.setupDone || link.screen == 'setup') {
      return SetupScreen(onDone: () {});
    }
    return AppShell(
      initialTab: link.tab,
      initialPush: link.pushes,
      roots: {
        AppTab.explore: (_) => const ExploreScreen(),
        AppTab.where: (_) => const WhereScreen(),
        AppTab.saved: (_) => const SavedScreen(),
        AppTab.settings: (_) => const SettingsScreen(),
      },
    );
  }
}

// ---------------------------------------------------------------- debug links

/// Opens a screen straight from the web address, for screenshots and demos:
/// `?skin=fun&screen=category&cat=Custodial&view=near&data=demo`.
/// A link run never writes to the device (memory storage only).
class DebugLink {
  const DebugLink({this.params = const {}});

  factory DebugLink.fromUri(Uri u) {
    final q = u.queryParameters;
    return q.containsKey('screen') || q.containsKey('skin') ? DebugLink(params: q) : const DebugLink();
  }

  final Map<String, String> params;

  bool get isLink => params.isNotEmpty;
  String get screen => params['screen'] ?? '';

  AppTab get tab => switch (screen) {
        'where' => AppTab.where,
        'saved' => AppTab.saved,
        'settings' => AppTab.settings,
        _ => AppTab.explore,
      };

  void applyTo(AppState s) {
    if (!isLink) return;
    if (params['skin'] == 'fun') s.skin = Skin.fun;
    if (params['skin'] == 'pro') s.skin = Skin.pro;
    if (params['data'] == 'demo') s.source = DataSource.demo;
    if (params['data'] == 'live') s.source = DataSource.live;
    if (screen != 'setup') s.profile = s.profile.copyWith(setupDone: true);
  }

  void applyAfterLoad(AppState s) {
    if (!isLink) return;
    final save = params['save'];
    if (save != null) {
      for (final id in save.split(',')) {
        final n = s.byId(id);
        if (n != null && !s.isSaved(id)) s.toggleSave(n);
      }
    }
  }

  List<Route<void>> Function()? get pushes {
    if (!isLink) return null;
    return () {
      final cat = params['cat'] ?? 'Custodial';
      final view = CategoryView.values.where((v) => v.name == params['view']).firstOrNull ?? CategoryView.best;
      return switch (screen) {
        'browse' => [page(const BrowseAllScreen())],
        'category' => [page(CategoryScreen(category: cat, initial: view))],
        'search' => [page(_LinkedSearch(query: params['q'] ?? 'cleaning'))],
        'notice' || 'brief' || 'ask' || 'askofficer' => [
            MaterialPageRoute<void>(settings: const RouteSettings(name: 'root'), builder: (_) => _LinkedNotice(id: params['id'] ?? 'demo-01', then: screen)),
          ],
        _ => <Route<void>>[],
      };
    };
  }
}

/// Waits for data, then runs the search.
class _LinkedSearch extends StatelessWidget {
  const _LinkedSearch({required this.query});
  final String query;

  @override
  Widget build(BuildContext context) =>
      AppScope.of(context).loading ? const Scaffold(body: Skeleton()) : SearchResultsScreen(query: query);
}

/// Waits for data, then shows the notice (and its brief or Ask sheet).
class _LinkedNotice extends StatelessWidget {
  const _LinkedNotice({required this.id, required this.then});
  final String id;
  final String then;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final n = s.byId(id) ?? (s.notices.isNotEmpty ? s.notices.first : null);
    if (s.loading || n == null) return const Scaffold(body: Skeleton());
    return NoticeScreen(notice: n, openBrief: then == 'brief', openAsk: then == 'ask' || then == 'askofficer' ? then : '');
  }
}
