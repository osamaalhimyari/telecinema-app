import 'package:material_ui/material_ui.dart';

import '../domain/moby_actions.dart';

/// What a page tells Moby about itself, read at the moment the user asks.
class MobyPageInfo {
  const MobyPageInfo({this.lines = const [], this.actions = const {}});

  /// Short facts: what is on the page and what this user may do there.
  final List<String> lines;

  /// The page's own actions this user may use now, and how to run each.
  final Map<MobyActionId, Future<void> Function(BuildContext context)> actions;
}

/// The pages that are open and can describe themselves, by route name. A page
/// registers a reader when it opens and removes it when it closes; nothing is
/// read until the user asks Moby.
class MobyScreen {
  final _pages = <String, MobyPageInfo Function()>{};

  void show(String route, MobyPageInfo Function() read) => _pages[route] = read;

  /// Removes [read] (a newer page under the same name is left alone).
  void hide(String route, MobyPageInfo Function() read) {
    if (identical(_pages[route], read)) _pages.remove(route);
  }

  MobyPageInfo? read(String route) {
    try {
      return _pages[route]?.call();
    } catch (_) {
      return null;
    }
  }

  /// Runs a page action Moby offered; false when that page is gone.
  Future<bool> run(String route, MobyActionId id, BuildContext context) async {
    final action = read(route)?.actions[id];
    if (action == null) return false;
    await action(context);
    return true;
  }
}
