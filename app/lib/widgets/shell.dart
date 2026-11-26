import '../state/app_scope.dart';
import '../theme/skin.dart';
import '../ui.dart';
import 'skin_widgets.dart';

enum AppTab { explore, where, saved, settings }

extension AppTabInfo on AppTab {
  String get label => switch (this) {
    AppTab.explore => 'Explore',
    AppTab.where => 'Where',
    AppTab.saved => 'Saved',
    AppTab.settings => 'Settings',
  };

  IconData get icon => switch (this) {
    AppTab.explore => Icons.explore_outlined,
    AppTab.where => Icons.grid_view,
    AppTab.saved => Icons.bookmark_border,
    AppTab.settings => Icons.tune,
  };
}

/// Lets any screen switch tabs (e.g. Where -> Explore's category hub).
class ShellController extends InheritedWidget {
  const ShellController({super.key, required this.goTo, required this.current, required super.child});
  final void Function(AppTab tab, {Route<void>? push}) goTo;
  final AppTab current;

  static ShellController? maybeOf(BuildContext c) => c.dependOnInheritedWidgetOfExactType<ShellController>();

  @override
  bool updateShouldNotify(ShellController old) => old.current != current;
}

/// Four tabs, each with its own navigator, so the tab bar stays on pushed screens.
class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.roots, this.initialTab = AppTab.explore, this.initialPush});

  /// The root screen of each tab.
  final Map<AppTab, WidgetBuilder> roots;
  final AppTab initialTab;

  /// Screens to open on top of the initial tab (debug links for screenshots).
  final List<Route<void>> Function()? initialPush;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  late AppTab _tab = widget.initialTab;
  final _navs = {for (final t in AppTab.values) t: GlobalKey<NavigatorState>()};
  final _built = <AppTab>{};

  @override
  void initState() {
    super.initState();
    final push = widget.initialPush;
    if (push != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final r in push()) {
          // Full-screen pages (Notice, Brief) go above the tab bar, as in the app.
          final root = r.settings.name == 'root';
          (root ? Navigator.of(context, rootNavigator: true) : _navs[_tab]!.currentState)?.push(r);
        }
      });
    }
  }

  void _select(AppTab t, {Route<void>? push}) {
    if (t == _tab && push == null) {
      // Tapping the current tab returns to its first screen.
      _navs[t]!.currentState?.popUntil((r) => r.isFirst);
      return;
    }
    setState(() => _tab = t);
    if (push != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _navs[t]!.currentState?.push(push));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final state = AppScope.of(context);
    _built.add(_tab);
    final mq = MediaQuery.of(context);
    // Fun's floating bar sits over the content; reserve room for it.
    final inset = t.isFun ? mq.padding.bottom + 96 : mq.padding.bottom;

    final stack = IndexedStack(
      index: _tab.index,
      children: [
        for (final tab in AppTab.values)
          // Build a tab's navigator the first time it's shown, then keep it.
          _built.contains(tab)
              ? HeroControllerScope.none(
                  child: Navigator(
                    key: _navs[tab],
                    onGenerateRoute: (s) => MaterialPageRoute(settings: s, builder: widget.roots[tab]!),
                  ),
                )
              : const SizedBox.shrink(),
      ],
    );

    return ShellController(
      goTo: _select,
      current: _tab,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          final nav = _navs[_tab]!.currentState;
          if (nav != null && nav.canPop()) {
            nav.pop();
          } else if (_tab != AppTab.explore) {
            _select(AppTab.explore);
          }
        },
        child: Scaffold(
          backgroundColor: t.bg,
          body: t.isFun
              ? Stack(
                  children: [
                    MediaQuery(
                      data: mq.copyWith(padding: mq.padding.copyWith(bottom: inset)),
                      child: stack,
                    ),
                    Positioned(
                      left: 18,
                      right: 18,
                      bottom: mq.padding.bottom + 20,
                      child: MaxWidth(
                        child: _FunTabBar(current: _tab, onTap: _select, badge: state.unreadAlerts),
                      ),
                    ),
                  ],
                )
              : stack,
          bottomNavigationBar: t.isPro ? _ProTabBar(current: _tab, onTap: _select, badge: state.unreadAlerts) : null,
        ),
      ),
    );
  }
}

class _ProTabBar extends StatelessWidget {
  const _ProTabBar({required this.current, required this.onTap, required this.badge});
  final AppTab current;
  final void Function(AppTab) onTap;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        border: Border(top: BorderSide(color: t.line)),
      ),
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 8),
      child: MaxWidth(
        child: Row(
          children: [
            for (final tab in AppTab.values)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: tab == current,
                  label: tab == AppTab.saved && badge > 0 ? '${tab.label}, $badge new alerts' : tab.label,
                  container: true,
                  onTap: () => onTap(tab),
                  excludeSemantics: true,
                  child: InkWell(
                    onTap: () => onTap(tab),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        if (tab == current)
                          Positioned(
                            top: -1,
                            left: 0,
                            right: 0,
                            child: FractionallySizedBox(
                              widthFactor: 0.4,
                              child: Container(
                                height: 3,
                                decoration: BoxDecoration(
                                  color: t.primary,
                                  borderRadius: const BorderRadius.vertical(bottom: Radius.circular(3)),
                                ),
                              ),
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(0, 10, 0, 4),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Badge(
                                isLabelVisible: tab == AppTab.saved && badge > 0,
                                backgroundColor: t.accent,
                                textColor: t.primary,
                                label: Text('$badge'),
                                child: Icon(tab.icon, size: 24, color: tab == current ? t.primary : t.muted),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                tab.label,
                                style: t.body(
                                  12,
                                  weight: tab == current ? FontWeight.w700 : FontWeight.w500,
                                  color: tab == current ? t.primary : t.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _FunTabBar extends StatelessWidget {
  const _FunTabBar({required this.current, required this.onTap, required this.badge});
  final AppTab current;
  final void Function(AppTab) onTap;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: BoxDecoration(
        color: t.ink,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: t.ink, width: t.borderWidth),
        boxShadow: [BoxShadow(color: t.coral, offset: const Offset(4, 4))],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (final tab in AppTab.values)
            Flexible(
              flex: tab == current ? 3 : 1,
              child: Semantics(
                button: true,
                selected: tab == current,
                label: tab == AppTab.saved && badge > 0 ? '${tab.label}, $badge new alerts' : tab.label,
                container: true,
                onTap: () => onTap(tab),
                excludeSemantics: true,
                child: GestureDetector(
                  onTap: () => onTap(tab),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: AnimatedContainer(
                      duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 180),
                      height: 46,
                      constraints: const BoxConstraints(minWidth: 46),
                      padding: EdgeInsets.symmetric(horizontal: tab == current ? 16 : 0),
                      decoration: BoxDecoration(
                        color: tab == current ? t.lemon : Colors.transparent,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Badge(
                            isLabelVisible: tab == AppTab.saved && badge > 0 && tab != current,
                            backgroundColor: t.coral,
                            textColor: t.ink,
                            label: Text('$badge'),
                            child: Icon(tab.icon, size: 24, color: tab == current ? t.ink : t.surface),
                          ),
                          if (tab == current) ...[
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                tab.label,
                                maxLines: 1,
                                overflow: TextOverflow.fade,
                                softWrap: false,
                                style: t.display(17, weight: FontWeight.w800, color: t.ink),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Bottom padding for scrolling content, above the tab bar.
double listBottom(BuildContext context) => MediaQuery.paddingOf(context).bottom + 28;
