import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/logic/storage/key_value_storage.dart';
import '/routes/routes_names.dart';
import 'moby_face.dart';
import 'moby_helper.dart';

/// Route name given to the fullscreen video page, where Moby stays out.
const mobyFullscreenRoute = 'fullscreen-video';

/// Watches the app's main navigator, so the floating Moby button knows which
/// page is on top (a named route, a page opened without one, or a sheet).
class MobyRouteWatch extends NavigatorObserver {
  final _routes = <Route<dynamic>>[];

  /// Changes whenever the top of the navigator changes.
  final top = ValueNotifier<Route<dynamic>?>(null);

  void _changed() {
    final now = _routes.isEmpty ? null : _routes.last;
    // Navigator callbacks run while widgets build: tell listeners after.
    scheduleMicrotask(() => top.value = now);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.add(route);
    _changed();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.remove(route);
    _changed();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.remove(route);
    _changed();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final at = oldRoute == null ? -1 : _routes.indexOf(oldRoute);
    if (at >= 0 && newRoute != null) {
      _routes[at] = newRoute;
    } else {
      if (oldRoute != null) _routes.remove(oldRoute);
      if (newRoute != null) _routes.add(newRoute);
    }
    _changed();
  }
}

/// Where Moby's floating button is and whether it shows, from what is on top
/// of the navigator. Null: no button (sign-in, a room, the fullscreen video,
/// or a sheet or dialog is open).
({String route, Map<String, String> params})? mobyPageOf({
  required Route<dynamic>? top,
  required String? routeName,
  required Map<String, String> params,
}) {
  if (top is PopupRoute) return null;
  // A page opened without a named route (Live TV, the fullscreen video).
  if (top != null && top.settings is! Page) {
    final name = top.settings.name;
    if (name == null || name == mobyFullscreenRoute) return null;
    return (route: name, params: const {});
  }
  const hidden = {RoutesNames.splash, RoutesNames.login, RoutesNames.room};
  if (routeName == null || hidden.contains(routeName)) return null;
  return (route: routeName, params: params);
}

/// Puts Moby's small button over every page of the app. It can be dragged
/// anywhere and stays where it was left. Inside a room Moby is in the chat
/// and in the room's menu instead, so nothing covers the video.
class MobyEverywhere extends StatefulWidget {
  const MobyEverywhere({
    super.key,
    required this.router,
    required this.watch,
    required this.navigatorKey,
    required this.storage,
    required this.signedIn,
    required this.child,
    this.onAsk,
  });

  final GoRouter router;
  final MobyRouteWatch watch;
  final GlobalKey<NavigatorState> navigatorKey;

  /// Keeps where the button was left.
  final KeyValueStorage storage;

  /// No button before sign-in.
  final bool signedIn;
  final Widget child;

  /// For tests; opens the helper otherwise.
  final Future<void> Function(BuildContext context, String route, Map<String, String> params)? onAsk;

  static const storageKey = 'moby_button_at';
  static const size = 60.0;
  /// The height of the app's bottom bar (a Material 3 NavigationBar).
  static const bottomBarHeight = 80.0;

  @override
  State<MobyEverywhere> createState() => _MobyEverywhereState();
}

class _MobyEverywhereState extends State<MobyEverywhere> {
  /// The button's place as a share of the free width and height (0–1), or
  /// null for the default corner.
  Offset? _at;

  /// True while the helper is open (one at a time).
  bool _open = false;

  @override
  void initState() {
    super.initState();
    widget.router.routerDelegate.addListener(_changed);
    widget.watch.top.addListener(_changed);
    final saved = (widget.storage.getString(MobyEverywhere.storageKey) ?? '').split(',');
    if (saved.length == 2) {
      final x = double.tryParse(saved[0]), y = double.tryParse(saved[1]);
      if (x != null && y != null) _at = Offset(x.clamp(0, 1).toDouble(), y.clamp(0, 1).toDouble());
    }
  }

  @override
  void dispose() {
    widget.router.routerDelegate.removeListener(_changed);
    widget.watch.top.removeListener(_changed);
    super.dispose();
  }

  /// The router tells its listeners while widgets are building, so the
  /// rebuild waits for the end of that frame.
  bool _queued = false;

  void _changed() {
    if (_queued) return;
    _queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _queued = false;
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  ({String route, Map<String, String> params})? _page() {
    String? name;
    var params = const <String, String>{};
    try {
      final state = widget.router.state;
      name = state.name ?? state.topRoute?.name;
      params = state.pathParameters;
    } catch (_) {
      // The router has no page yet.
    }
    return mobyPageOf(top: widget.watch.top.value, routeName: name, params: params);
  }

  Future<void> _ask(({String route, Map<String, String> params}) page) async {
    final context = widget.navigatorKey.currentContext;
    if (context == null || _open) return;
    _open = true;
    try {
      final ask = widget.onAsk;
      if (ask != null) {
        await ask(context, page.route, page.params);
      } else {
        await askMoby(context, route: page.route, params: page.params);
      }
    } finally {
      _open = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Builder(
      builder: (context) {
        final page = widget.signedIn ? _page() : null;
        final media = MediaQuery.of(context);
        // Hidden while typing, so it never sits on a text box.
        final show = page != null && media.viewInsets.bottom == 0;
        return Stack(
          children: [
            widget.child,
            if (show)
              Positioned.fill(
                child: LayoutBuilder(
                  builder: (context, box) {
                    const size = MobyEverywhere.size;
                    final pad = media.padding;
                    final freeW = (box.maxWidth - size - pad.horizontal - 16).clamp(0.0, double.infinity);
                    final freeH = (box.maxHeight - size - pad.vertical - 16).clamp(0.0, double.infinity);
                    final rtl = Directionality.of(context) == TextDirection.rtl;
                    // Default: the start side, sitting right above the bottom
                    // bar (the bar's height, less the 8 px edge gap already
                    // kept, plus a 4 px gap).
                    const aboveBar = MobyEverywhere.bottomBarHeight - 8 + 4;
                    final at = _at ?? Offset(rtl ? 1 : 0, freeH == 0 ? 1 : ((freeH - aboveBar) / freeH).clamp(0.0, 1.0));
                    // Its own stack: only the button takes touches, the page
                    // under the rest of it stays usable.
                    return Stack(
                      children: [
                        Positioned(
                          left: pad.left + 8 + at.dx * freeW,
                          top: pad.top + 8 + at.dy * freeH,
                          child: GestureDetector(
                            onPanUpdate: (d) {
                              if (freeW == 0 || freeH == 0) return;
                              setState(() {
                                _at = Offset(
                                  (at.dx + d.delta.dx / freeW).clamp(0.0, 1.0),
                                  (at.dy + d.delta.dy / freeH).clamp(0.0, 1.0),
                                );
                              });
                            },
                            onPanEnd: (_) {
                              final p = _at;
                              if (p != null) {
                                widget.storage.setString(
                                  MobyEverywhere.storageKey,
                                  '${p.dx.toStringAsFixed(3)},${p.dy.toStringAsFixed(3)}',
                                );
                              }
                            },
                            // Not MobyButton: its tooltip needs the navigator's
                            // overlay, and this button sits above the navigator.
                            child: Semantics(
                              button: true,
                              label: context.tr(TranslationKeys.mobyHelper),
                              child: Material(
                                color: context.colors.surfaceContainerHigh,
                                shape: CircleBorder(side: BorderSide(color: context.colors.outlineVariant)),
                                elevation: 4,
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: () => _ask(page),
                                  child: const Padding(padding: EdgeInsets.all(8), child: MobyFace(size: 44)),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
          ],
        );
      },
    );
  }
}
