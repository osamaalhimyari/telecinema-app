// The Groups tab: Downloads is an app-bar icon (not a ⋮ entry) and the public
// groups are listed in a section under the user's own groups.

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:watch_aprty_app/core/errors/exceptions.dart';
import 'package:watch_aprty_app/core/localization/app_localizations.dart';
import 'package:watch_aprty_app/features/app_update/presentation/bloc/app_update_cubit.dart';
import 'package:watch_aprty_app/features/app_update/presentation/bloc/app_update_state.dart';
import 'package:watch_aprty_app/features/cache/data/cache_manager.dart';
import 'package:watch_aprty_app/features/cache/domain/entities/cached_video.dart';
import 'package:watch_aprty_app/features/groups/data/datasources/groups_remote_datasource.dart';
import 'package:watch_aprty_app/features/groups/domain/entities/group.dart';
import 'package:watch_aprty_app/features/groups/presentation/bloc/groups_cubit.dart';
import 'package:watch_aprty_app/features/groups/presentation/bloc/public_groups_cubit.dart';
import 'package:watch_aprty_app/features/groups/presentation/pages/groups_page.dart';
import 'package:watch_aprty_app/features/operations/presentation/bloc/operations_cubit.dart';
import 'package:watch_aprty_app/features/operations/presentation/bloc/operations_state.dart';
import 'package:watch_aprty_app/features/releases/presentation/bloc/releases_cubit.dart';
import 'package:watch_aprty_app/injections/injection.dart';
import 'package:watch_aprty_app/routes/routes_names.dart';

/// The server's groups, in memory.
class FakeGroups implements GroupsRemoteDataSource {
  List<Group> mine = [];
  List<Group> public = [];
  bool publicFails = false;
  int publicLoads = 0;

  @override
  Future<List<Group>> list() async => mine;

  @override
  Future<List<Group>> listPublic() async {
    publicLoads++;
    if (publicFails) throw const ServerException('error_unknown');
    return public;
  }

  @override
  Future<Group> joinPublic(int id) async {
    final g = public.firstWhere((g) => g.id == id);
    final joined = Group(id: g.id, name: g.name, role: GroupRole.member, isPublic: true, memberCount: g.memberCount + 1);
    public = [for (final g in public) g.id == id ? joined : g];
    mine = [...mine, joined];
    return joined;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeCache implements CacheManager {
  @override
  List<CachedVideo> list() => [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// The other app-bar buttons only read their cubit's state.
class FakeUpdate extends Cubit<AppUpdateState> implements AppUpdateCubit {
  FakeUpdate() : super(const AppUpdateState());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeOperations extends Cubit<OperationsState> implements OperationsCubit {
  FakeOperations() : super(const OperationsState());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeReleases extends Cubit<ReleasesState> implements ReleasesCubit {
  FakeReleases() : super(const ReleasesState());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _family = Group(id: 1, name: 'Family', role: GroupRole.owner, memberCount: 3);
const _cinema = Group(id: 7, name: 'Cinema club', role: GroupRole.member, isPublic: true, isMember: false, memberCount: 12);
const _anime = Group(id: 8, name: 'Anime nights', role: GroupRole.member, isPublic: true, memberCount: 5);

void main() {
  late FakeGroups remote;
  late GroupsCubit groups;

  setUp(() {
    remote = FakeGroups();
    groups = GroupsCubit(remote);
    sl.registerSingleton<CacheManager>(FakeCache());
    sl.registerFactory<PublicGroupsCubit>(() => PublicGroupsCubit(groups));
  });

  tearDown(() async {
    await sl.reset();
    await groups.close();
  });

  Future<void> pump(WidgetTester tester, {Locale locale = const Locale('en')}) async {
    await groups.load();
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const GroupsPage()),
        GoRoute(
          name: RoutesNames.group,
          path: '/groups/:id',
          builder: (_, state) => Scaffold(appBar: AppBar(), body: Text('GROUP ${state.pathParameters['id']}')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<GroupsCubit>.value(value: groups),
          BlocProvider<AppUpdateCubit>(create: (_) => FakeUpdate()),
          BlocProvider<OperationsCubit>(create: (_) => FakeOperations()),
          BlocProvider<ReleasesCubit>(create: (_) => FakeReleases()),
        ],
        child: MaterialApp.router(
          // Moby's face animates without end; still, so pumpAndSettle can finish.
          builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!),
          locale: locale,
          supportedLocales: const [Locale('en'), Locale('ar')],
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Downloads is an app-bar icon and no longer in the menu', (tester) async {
    remote.mine = [_family];
    await pump(tester);

    expect(
      find.descendant(of: find.byType(AppBar), matching: find.widgetWithIcon(IconButton, Icons.download_rounded)),
      findsOneWidget,
    );
    expect(find.byTooltip('Downloads'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.more_vert_rounded));
    await tester.pumpAndSettle();
    final labels = [
      for (final e in find.descendant(of: find.byWidgetPredicate((w) => w is PopupMenuItem), matching: find.byType(Text)).evaluate())
        (e.widget as Text).data,
    ];
    // Everything else stays as it was; "Public groups" moved into the page.
    expect(labels, ['Live TV', 'Join a group', 'Settings']);
    // Moby is the app-wide floating button (MobyEverywhere), not part of
    // this page and not a menu entry.
    expect(find.byTooltip('Ask Moby'), findsNothing);
  });

  testWidgets('public groups are listed under my groups', (tester) async {
    remote.mine = [_family];
    remote.public = [_cinema, _anime];
    await pump(tester);

    expect(find.text('Public groups'), findsOneWidget);
    final mine = tester.getTopLeft(find.text('Family')).dy;
    final title = tester.getTopLeft(find.text('Public groups')).dy;
    final first = tester.getTopLeft(find.text('Cinema club')).dy;
    expect(mine, lessThan(title));
    expect(title, lessThan(first));
    // Not a member: Join. Already a member: Open.
    expect(find.widgetWithText(FilledButton, 'Join'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Open'), findsOneWidget);
  });

  testWidgets('no section when there is no public group, or its list fails', (tester) async {
    remote.mine = [_family];
    remote.publicFails = true;
    await pump(tester);
    expect(find.text('Family'), findsOneWidget);
    expect(find.text('Public groups'), findsNothing);
  });

  testWidgets('a user with no group still sees the public ones', (tester) async {
    remote.public = [_cinema];
    await pump(tester);
    expect(find.text('Cinema club'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Join'), findsOneWidget);
  });

  testWidgets('joining a public group from the tab opens it and lists it as mine', (tester) async {
    remote.mine = [_family];
    remote.public = [_cinema];
    await pump(tester);

    await tester.tap(find.widgetWithText(FilledButton, 'Join'));
    await tester.pumpAndSettle();
    expect(find.text('GROUP 7'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    // Once under my groups, once in the section, now with "Open".
    expect(find.text('Cinema club'), findsNWidgets(2));
    expect(find.widgetWithText(FilledButton, 'Join'), findsNothing);
    expect(find.widgetWithText(OutlinedButton, 'Open'), findsOneWidget);
  });

  testWidgets('reloading my groups reloads the public list', (tester) async {
    remote.mine = [_family];
    await pump(tester);
    expect(find.text('Public groups'), findsNothing);
    final before = remote.publicLoads;

    remote.public = [_cinema];
    await groups.load();
    await tester.pumpAndSettle();
    expect(remote.publicLoads, before + 1);
    expect(find.text('Cinema club'), findsOneWidget);
  });

  testWidgets('Arabic: the section and the icon are translated', (tester) async {
    remote.mine = [_family];
    remote.public = [_cinema];
    await pump(tester, locale: const Locale('ar'));
    expect(find.text('المجموعات العامة'), findsOneWidget);
    expect(find.byTooltip('التنزيلات'), findsOneWidget);
  });
}
