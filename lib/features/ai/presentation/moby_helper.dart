import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '/core/errors/exceptions.dart';
import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/features/discover/presentation/bloc/browse_search_request.dart';
import '/features/groups/presentation/bloc/groups_cubit.dart';
import '/features/groups/presentation/widgets/group_dialogs.dart';
import '/features/rooms/presentation/widgets/settings_sheet.dart';
import '/features/tv/presentation/pages/tv_groups_page.dart';
import '/injections/injection.dart';
import '/routes/routes_names.dart';
import '../domain/moby.dart';
import '../domain/moby_actions.dart';
import 'moby_context.dart';
import 'moby_helper_sheet.dart';
import 'moby_screen.dart';

/// Opens the Moby helper and, when the user taps the action it offers, runs
/// that action here on this phone. An action that creates or starts
/// something asks first ([_confirm]). [route] is the page it was opened on
/// (its route name): Moby is told what is on that page and what the user may
/// do there, and [params] are that route's path parameters. [moby] and
/// [perform] are for tests.
Future<void> askMoby(
  BuildContext context, {
  String? route,
  Map<String, String> params = const {},
  Moby? moby,
  Future<void> Function(MobyAction action)? perform,
}) async {
  final action = await MobyHelperSheet.show(
    context,
    moby: moby,
    pageContext: route == null ? null : () => mobyContextFor(route, params: params),
  );
  if (action == null || !context.mounted) return;
  await MobyActionRunner(
    confirm: (a) => _confirm(context, a),
    perform: perform ?? (a) => _perform(context, a, route),
  ).run(action);
}

Future<bool> _confirm(BuildContext context, MobyAction action) {
  if (!context.mounted) return Future.value(false);
  final messageKey = switch (action.id) {
    MobyActionId.createGroup => TranslationKeys.mobyConfirmCreateGroup,
    _ => TranslationKeys.mobyConfirmDownload,
  };
  return confirmDialog(
    context,
    title: mobyActionLabel(context, action),
    message: context.tr(messageKey).replaceAll('{value}', action.value ?? ''),
    confirmLabel: context.tr(TranslationKeys.ok),
  );
}

Future<void> _perform(BuildContext context, MobyAction action, String? route) async {
  if (!context.mounted) return;
  final value = action.value ?? '';
  switch (action.id) {
    case MobyActionId.openDownloads:
      context.pushNamed(RoutesNames.downloads);
    case MobyActionId.openSettings:
      SettingsSheet.show(context);
    case MobyActionId.openPublicGroups:
      context.pushNamed(RoutesNames.publicGroups);
    case MobyActionId.openFavorites:
      context.goNamed(RoutesNames.favorites);
    case MobyActionId.openBrowse:
      context.goNamed(RoutesNames.browse);
    case MobyActionId.openLiveTv:
      Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute(
          settings: const RouteSettings(name: mobyLiveTvRoute),
          builder: (_) => const TvGroupsPage(),
        ),
      );
    case MobyActionId.openJoinGroup:
      final code = await showJoinGroupDialog(context);
      if (code == null || !context.mounted) return;
      await _openGroup(context, () => context.read<GroupsCubit>().join(code));
    case MobyActionId.searchBrowse:
      sl<BrowseSearchRequest>().value = value;
      context.goNamed(RoutesNames.browse);
    case MobyActionId.createGroup:
      await _openGroup(context, () async => (await context.read<GroupsCubit>().create(value)).id);
    case MobyActionId.downloadLink:
      context.pushNamed(RoutesNames.downloads, queryParameters: {'url': value});
    case MobyActionId.takeEveryone:
      // The room page runs it (its own room list and confirmation).
      if (route != null) await sl<MobyScreen>().run(route, action.id, context);
  }
}

/// Opens the group [request] returns the id of, or says why it failed.
Future<void> _openGroup(BuildContext context, Future<int> Function() request) async {
  try {
    final id = await request();
    if (context.mounted) context.pushNamed(RoutesNames.group, pathParameters: {'id': '$id'});
  } on ServerException catch (e) {
    if (context.mounted) context.showSnack(context.tr(e.message));
  }
}
