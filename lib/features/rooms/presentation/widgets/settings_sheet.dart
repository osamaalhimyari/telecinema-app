import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/app_info.dart';
import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/features/ai/domain/on_device_ai.dart';
import '/features/emojis/domain/services/reaction_haptics.dart';
import '/features/memes/presentation/pages/meme_library_page.dart';
import '/features/push/data/push_service.dart';
import '/features/quick_messages/presentation/quick_messages_ui.dart';
import '/features/groups/presentation/widgets/group_dialogs.dart';
import '/features/groups/presentation/widgets/person_avatar.dart';
import '/injections/injection.dart';
import '/logic/auth/auth_cubit.dart';
import '/logic/auth/auth_state.dart';
import '/logic/identity/identity_cubit.dart';
import '/logic/localization/locale_cubit.dart';
import '/logic/storage/key_value_storage.dart';
import '/logic/storage/shared_prefs_storage.dart';
import '/logic/theme/theme_cubit.dart';
import '/logic/theme/theme_state.dart';
import '../bloc/settings_sheet/settings_sheet_cubit.dart';
import '../bloc/settings_sheet/settings_sheet_state.dart';

/// Bottom sheet for settings: the signed-in Google account (sign out), the
/// display name, theme and language.
class SettingsSheet extends StatelessWidget {
  const SettingsSheet({super.key});

  static Future<void> show(BuildContext context) => showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (_) => const SettingsSheet(),
  );

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => SettingsSheetCubit(
        sl<KeyValueStorage>(),
        context.read<IdentityCubit>(),
      ),
      child: const _SettingsSheetView(),
    );
  }
}

class _SettingsSheetView extends StatelessWidget {
  const _SettingsSheetView();

  Future<void> _save(BuildContext context) async {
    final cubit = context.read<SettingsSheetCubit>();
    final messenger = ScaffoldMessenger.of(context);
    final restartMsg = context.tr(TranslationKeys.serverChangedRestart);
    final invalidMsg = context.tr(TranslationKeys.serverInvalid);

    final result = await cubit.save();
    if (!context.mounted) return;

    if (result == SettingsSaveResult.invalid) {
      cubit.setServerError(invalidMsg);
      return;
    }

    Navigator.of(context).pop();
    if (result == SettingsSaveResult.savedChanged) {
      messenger.showSnackBar(SnackBar(content: Text(restartMsg)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<SettingsSheetCubit>();
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 8,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      // Scrolls when the rows do not fit the screen (small phones, keyboard open).
      child: SingleChildScrollView(
        child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.tr(TranslationKeys.settings),
            style: context.text.titleLarge,
          ),
          const SizedBox(height: 12),
          const _AccountRow(),
          const Divider(height: 24),

          Text(
            context.tr(TranslationKeys.yourName),
            style: context.text.titleSmall,
          ),
          const SizedBox(height: 8),
          TextField(
            controller: cubit.name,
            maxLength: 30,
            textInputAction: TextInputAction.done,
            onChanged: (value) {
              if (value.isNotEmpty) {
                context.read<IdentityCubit>().setName(value);
              }
            },
            decoration: InputDecoration(
              hintText: context.tr(TranslationKeys.enterName),
              prefixIcon: const Icon(Icons.person_outline_rounded),
            ),
            onSubmitted: (v) => context.read<IdentityCubit>().setName(v),
          ),
          const SizedBox(height: 8),

          _RowTile(
            icon: Icons.dark_mode_outlined,
            label: context.tr(TranslationKeys.theme),
            trailing: BlocBuilder<ThemeCubit, ThemeState>(
              builder: (context, state) => Switch(
                value: state.mode != ThemeMode.light,
                onChanged: (_) => context.read<ThemeCubit>().toggle(),
              ),
            ),
          ),
          _RowTile(
            icon: Icons.translate_rounded,
            label: context.tr(TranslationKeys.language),
            trailing: TextButton(
              onPressed: () => context.read<LocaleCubit>().toggle(),
              child: Text(
                context.read<LocaleCubit>().isRtl ? 'العربية' : 'English',
              ),
            ),
          ),
          if (sl<PushService>().supported)
            _RowTile(
              icon: Icons.notifications_none_rounded,
              label: context.tr(TranslationKeys.notifications),
              trailing: ListenableBuilder(
                listenable: sl<PushService>(),
                builder: (context, _) => Switch(
                  value: sl<PushService>().enabled,
                  onChanged: (value) async {
                    final ok = await sl<PushService>().setEnabled(value);
                    if (!ok && context.mounted) {
                      context.showSnack(
                        context.tr(TranslationKeys.notificationsUnavailable),
                      );
                    }
                  },
                ),
              ),
            ),
          _RowTile(
            icon: Icons.vibration_rounded,
            label: context.tr(TranslationKeys.emojiVibration),
            trailing: ValueListenableBuilder<bool>(
              valueListenable: sl<ReactionHaptics>().enabled,
              builder: (context, on, _) => Switch(value: on, onChanged: sl<ReactionHaptics>().setEnabled),
            ),
          ),
          _RowTile(
            icon: Icons.bolt_rounded,
            label: context.tr(TranslationKeys.quickMessages),
            trailing: IconButton(
              tooltip: context.tr(TranslationKeys.quickMessages),
              onPressed: () => showQuickMessagesEditor(context),
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          ),
          _RowTile(
            icon: Icons.graphic_eq_rounded,
            label: context.tr(TranslationKeys.soundboard),
            trailing: IconButton(
              tooltip: context.tr(TranslationKeys.soundboard),
              onPressed: () => MemeLibraryPage.open(context),
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          ),
          const _DirectSearchRow(),
          // Whether Moby answers with this phone's own AI model (the phone
          // says so itself; the admin switches the feature on or off).
          _RowTile(
            icon: Icons.memory_rounded,
            label: context.tr(TranslationKeys.onDeviceAi),
            trailing: FutureBuilder<OnDeviceAiStatus>(
              future: sl<OnDeviceAi>().status(),
              builder: (context, snap) => Text(
                context.tr(switch (snap.data) {
                  OnDeviceAiStatus.ready => TranslationKeys.onDeviceAiReady,
                  OnDeviceAiStatus.preparing => TranslationKeys.onDeviceAiPreparing,
                  OnDeviceAiStatus.unsupported => TranslationKeys.onDeviceAiUnsupported,
                  OnDeviceAiStatus.off => TranslationKeys.onDeviceAiOff,
                  null => TranslationKeys.onDeviceAiOff,
                }),
                style: context.text.bodyMedium,
              ),
            ),
          ),
          _RowTile(
            icon: Icons.info_outline_rounded,
            label: context.tr(TranslationKeys.appVersion),
            trailing: Text(
              'v${AppInfo.version} (${AppInfo.buildNumber})',
              style: context.text.bodyMedium,
            ),
          ),
          const SizedBox(height: 20),

          Text(
            context.tr(TranslationKeys.server),
            style: context.text.titleSmall,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: cubit.server,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  textInputAction: TextInputAction.done,
                  onChanged: (_) => cubit.onServerChanged(),
                  decoration: InputDecoration(
                    hintText: context.tr(TranslationKeys.serverHint),
                    prefixIcon: const Icon(Icons.dns_outlined),
                  ),
                  onSubmitted: (_) => _save(context),
                ),
              ),
              const SizedBox(width: 8),
              BlocSelector<SettingsSheetCubit, SettingsSheetState, bool>(
                selector: (state) => state.isServerDefault,
                builder: (context, isServerDefault) => IconButton.filledTonal(
                  tooltip: context.tr(TranslationKeys.resetToDefault),
                  onPressed: isServerDefault ? null : cubit.resetServer,
                  icon: const Icon(Icons.restart_alt_rounded),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          BlocSelector<SettingsSheetCubit, SettingsSheetState, String?>(
            selector: (state) => state.serverError,
            builder: (context, serverError) => Text(
              serverError ??
                  '${context.tr(TranslationKeys.serverDefaultLabel)}: ${cubit.officialServer}',
              style: context.text.bodySmall?.copyWith(
                color: serverError != null
                    ? context.colors.error
                    : context.colors.outline,
              ),
            ),
          ),

          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () => _save(context),
              child: Text(context.tr(TranslationKeys.save)),
            ),
          ),
          const SizedBox(height: 32),
        ],
        ),
      ),
    );
  }
}

/// Where "Direct download" searches first: the server (on, the default) or this
/// phone. The other one is tried when the first finds nothing.
class _DirectSearchRow extends StatefulWidget {
  const _DirectSearchRow();

  @override
  State<_DirectSearchRow> createState() => _DirectSearchRowState();
}

class _DirectSearchRowState extends State<_DirectSearchRow> {
  final _storage = sl<KeyValueStorage>();
  late bool _onServer =
      _storage.getBool(StorageKeys.directSearchOnServer) ?? StorageKeys.directSearchOnServerDefault;

  @override
  Widget build(BuildContext context) {
    return _RowTile(
      icon: Icons.travel_explore_rounded,
      label: context.tr(TranslationKeys.directSearchOnServer),
      trailing: Switch(
        value: _onServer,
        onChanged: (value) {
          setState(() => _onServer = value);
          _storage.setBool(StorageKeys.directSearchOnServer, value);
        },
      ),
    );
  }
}

class _RowTile extends StatelessWidget {
  const _RowTile({
    required this.icon,
    required this.label,
    required this.trailing,
  });
  final IconData icon;
  final String label;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 20, color: context.colors.primary),
          const SizedBox(width: 12),
          Expanded(child: Text(label, style: context.text.bodyLarge)),
          trailing,
        ],
      ),
    );
  }
}

/// The signed-in Google account with a Sign out button (confirmed first).
class _AccountRow extends StatelessWidget {
  const _AccountRow();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AuthCubit, AuthState>(
      builder: (context, state) {
        final user = state.user;
        if (user == null) return const SizedBox.shrink();
        return Row(
          children: [
            PersonAvatar(name: user.name, url: user.avatarUrl, size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(user.name, style: context.text.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text(user.email, style: context.text.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
            TextButton.icon(
              onPressed: () async {
                final ok = await confirmDialog(
                  context,
                  title: context.tr(TranslationKeys.signOut),
                  message: context.tr(TranslationKeys.signOutConfirm),
                  confirmLabel: context.tr(TranslationKeys.signOut),
                  destructive: true,
                );
                if (!ok || !context.mounted) return;
                final auth = context.read<AuthCubit>();
                Navigator.of(context).pop();
                await auth.signOut();
              },
              icon: const Icon(Icons.logout_rounded, size: 18),
              label: Text(context.tr(TranslationKeys.signOut)),
            ),
          ],
        );
      },
    );
  }
}
