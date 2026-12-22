import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '/core/device/device_approval.dart';
import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/core/network/api_client.dart';
import '/injections/injection.dart';

/// Wraps the whole app (via `MaterialApp.builder`). While the server says this
/// device is waiting for approval or blocked (Admin → Devices on the site), it
/// covers the app with a screen that shows the device's code. Otherwise it is
/// a transparent pass-through.
class DeviceGate extends StatelessWidget {
  const DeviceGate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<DeviceGateInfo?>(
      valueListenable: DeviceApproval.gate,
      builder: (context, info, _) {
        if (info == null) return child;
        // Keep `child` mounted underneath so theme/locale stay alive.
        return Stack(
          children: [
            child,
            Positioned.fill(child: _DeviceGateOverlay(info: info)),
          ],
        );
      },
    );
  }
}

class _DeviceGateOverlay extends StatefulWidget {
  const _DeviceGateOverlay({required this.info});

  final DeviceGateInfo info;

  @override
  State<_DeviceGateOverlay> createState() => _DeviceGateOverlayState();
}

class _DeviceGateOverlayState extends State<_DeviceGateOverlay> {
  Timer? _timer;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    // Lets the device in by itself soon after the admin approves it.
    _timer = Timer.periodic(const Duration(minutes: 2), (_) => _check());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// Asks the server for this device's state now.
  Future<void> _check() async {
    if (_checking) return;
    setState(() => _checking = true);
    try {
      final res = await sl<ApiClient>().get('/device');
      final data = res.data;
      if (data is Map) {
        final state = data['state']?.toString();
        if (state == 'pending' || state == 'blocked') {
          DeviceApproval.report('device_$state', data['code']);
        } else {
          // Approved, allowed by default, or the check was switched off.
          DeviceApproval.clear();
        }
      }
    } catch (_) {
      // Offline or the server is down: stay on this screen.
    }
    if (mounted) setState(() => _checking = false);
  }

  @override
  Widget build(BuildContext context) {
    final info = widget.info;
    final code = info.code;
    return Material(
      color: context.colors.surface,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    info.blocked ? Icons.block_rounded : Icons.hourglass_top_rounded,
                    size: 64,
                    color: info.blocked ? context.colors.error : context.colors.primary,
                  ),
                  const SizedBox(height: 20),
                  Text(
                    context.tr(info.blocked ? TranslationKeys.deviceBlockedTitle : TranslationKeys.devicePendingTitle),
                    style: context.text.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    context.tr(info.blocked ? TranslationKeys.deviceBlockedBody : TranslationKeys.devicePendingBody),
                    style: context.text.bodyMedium?.copyWith(color: context.colors.onSurfaceVariant),
                    textAlign: TextAlign.center,
                  ),
                  if (code != null && code.length == 6) ...[
                    const SizedBox(height: 20),
                    Text(context.tr(TranslationKeys.deviceCode), style: context.text.bodySmall),
                    const SizedBox(height: 4),
                    // Codes read left to right in Arabic too.
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: SelectableText(
                        '${code.substring(0, 3)}-${code.substring(3)}',
                        style: context.text.headlineMedium?.copyWith(letterSpacing: 2),
                      ),
                    ),
                  ],
                  const SizedBox(height: 28),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _checking ? null : _check,
                      icon: const Icon(Icons.refresh_rounded),
                      label: Text(context.tr(TranslationKeys.deviceCheckAgain)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
