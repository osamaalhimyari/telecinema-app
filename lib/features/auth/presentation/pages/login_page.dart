import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/logic/auth/auth_cubit.dart';
import '/logic/auth/auth_state.dart';
import '/logic/localization/locale_cubit.dart';

/// First screen for a signed-out user: one "Continue with Google" button.
/// The router leaves this page by itself once [AuthCubit] is signed in.
class LoginPage extends StatelessWidget {
  const LoginPage({super.key});

  @override
  Widget build(BuildContext context) {
    final supported = context.read<AuthCubit>().isGoogleSupported;
    return Scaffold(
      appBar: AppBar(
        actions: [
          TextButton.icon(
            onPressed: () => context.read<LocaleCubit>().toggle(),
            icon: const Icon(Icons.translate_rounded, size: 18),
            label: Text(context.read<LocaleCubit>().isRtl ? 'English' : 'العربية'),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: Image.asset('assets/telecinema_icon.png', width: 88, height: 88),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    context.tr(TranslationKeys.appName),
                    style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    context.tr(TranslationKeys.signInSubtitle),
                    textAlign: TextAlign.center,
                    style: context.text.bodyMedium?.copyWith(
                      color: context.colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 32),
                  if (supported)
                    const _GoogleButton()
                  else
                    _Notice(text: context.tr(TranslationKeys.googleNotSupported)),
                  const _Error(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GoogleButton extends StatelessWidget {
  const _GoogleButton();

  @override
  Widget build(BuildContext context) {
    final busy = context.select<AuthCubit, bool>((c) => c.state.busy);
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: FilledButton.icon(
        onPressed: busy ? null : () => context.read<AuthCubit>().signInWithGoogle(),
        icon: busy
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.account_circle_outlined),
        label: Text(context.tr(TranslationKeys.continueWithGoogle)),
      ),
    );
  }
}

class _Error extends StatelessWidget {
  const _Error();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AuthCubit, AuthState>(
      buildWhen: (a, b) => a.errorKey != b.errorKey,
      builder: (context, state) {
        final key = state.errorKey;
        if (key == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Text(
            context.tr(key),
            textAlign: TextAlign.center,
            style: context.text.bodyMedium?.copyWith(color: context.colors.error),
          ),
        );
      },
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded, color: context.colors.primary),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: context.text.bodyMedium)),
        ],
      ),
    );
  }
}
