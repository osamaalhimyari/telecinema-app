import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/routes/routes_names.dart';
import '../../data/release_alert.dart';
import '../bloc/releases_cubit.dart';
import '../bloc/releases_state_x.dart';

/// The bell: new episodes / movie releases of my groups' favorites (last 30
/// days). Tap opens the title; the bell on each row turns that title's
/// alerts off or on.
class ReleasesPage extends StatefulWidget {
  const ReleasesPage({super.key});

  @override
  State<ReleasesPage> createState() => _ReleasesPageState();
}

class _ReleasesPageState extends State<ReleasesPage> {
  @override
  void initState() {
    super.initState();
    final cubit = context.read<ReleasesCubit>();
    cubit.markSeen();
    cubit.load();
  }

  Future<void> _toggle(BuildContext context, ReleaseAlert a, bool muted) async {
    final ok = await context.read<ReleasesCubit>().setMuted(a.mediaId, !muted);
    if (!context.mounted) return;
    context.showSnack(
      context.tr(!ok ? TranslationKeys.errorUnknown : (muted ? TranslationKeys.releasesOn : TranslationKeys.releasesOff)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.tr(TranslationKeys.releasesTitle))),
      body: BlocBuilder<ReleasesCubit, ReleasesState>(
        builder: (context, state) {
          if (state.alerts.isEmpty) {
            if (state.loading) return const Center(child: CircularProgressIndicator());
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  context.tr(TranslationKeys.releasesEmpty),
                  textAlign: TextAlign.center,
                  style: context.text.bodyMedium?.copyWith(color: context.colors.onSurfaceVariant),
                ),
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: context.read<ReleasesCubit>().load,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: state.alerts.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, i) {
                final a = state.alerts[i];
                final muted = state.isMuted(a.mediaId);
                return ListTile(
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: 72,
                      height: 44,
                      child: a.image == null
                          ? ColoredBox(color: context.colors.surfaceContainerHighest)
                          : CachedNetworkImage(
                              imageUrl: a.image!,
                              fit: BoxFit.cover,
                              errorWidget: (_, _, _) => ColoredBox(color: context.colors.surfaceContainerHighest),
                            ),
                    ),
                  ),
                  title: Text(a.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(
                    [a.alertLine(context), if (a.releasedAt != null) _date(a.releasedAt!)].join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: IconButton(
                    tooltip: context.tr(muted ? TranslationKeys.releasesTurnOn : TranslationKeys.releasesTurnOff),
                    icon: Icon(muted ? Icons.notifications_off_outlined : Icons.notifications_active_outlined),
                    onPressed: () => _toggle(context, a, muted),
                  ),
                  onTap: () => context.pushNamed(
                    RoutesNames.browseDetail,
                    pathParameters: {'type': a.mediaType, 'id': a.mediaId},
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }

  static String _date(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}
