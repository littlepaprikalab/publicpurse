import 'dart:ui' show PlatformDispatcher;

import 'screens/routes.dart';
import 'services/local_store.dart';
import 'state/app_scope.dart';
import 'state/app_state.dart';
import 'theme/skin.dart';
import 'ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final link = DebugLink.fromUri(Uri.base);
  final kv = link.isLink ? MemoryKeyValue() : await PrefsKeyValue.open();
  final state = AppState(store: LocalStore(kv), persist: !link.isLink);
  state.loadMemoryNow();
  link.applyTo(state);
  runApp(PublicPurseApp(state: state, link: link));
  await state.init();
  link.applyAfterLoad(state);
}

class PublicPurseApp extends StatelessWidget {
  const PublicPurseApp({super.key, required this.state, this.link = const DebugLink()});
  final AppState state;
  final DebugLink link;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      child: ListenableBuilder(
        listenable: state,
        builder: (context, _) {
          final still = PlatformDispatcher.instance.accessibilityFeatures.disableAnimations;
          return MaterialApp(
            title: 'Public Purse',
            debugShowCheckedModeBanner: false,
            theme: buildTheme(state.skin),
            // Skin switch: a 200 ms crossfade of every color.
            themeAnimationDuration: still ? Duration.zero : const Duration(milliseconds: 200),
            builder: (context, child) {
              // Text can scale up to 130% and must wrap, not clip.
              final mq = MediaQuery.of(context);
              final scale = mq.textScaler.clamp(maxScaleFactor: 1.3);
              return MediaQuery(data: mq.copyWith(textScaler: scale), child: child!);
            },
            home: RootGate(link: link),
          );
        },
      ),
    );
  }
}
