import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform, ValueNotifier;
import 'package:flutter/services.dart' show HapticFeedback, MethodChannel;

import '../entities/emoji_catalog.dart';

/// Plays the vibration an emoji is assigned to, for both sent and received
/// reactions — so a laugh feels playful and a heart "beats".
///
/// Replaces the three patterns `watch_cubit.dart` used to hard-code: the
/// timings and the emoji→pattern mapping now come from the admin panel, pushed
/// in by [EmojiCatalogCubit] whenever the catalogue loads or changes.
///
/// On Android each pulse runs the vibration motor itself (a real buzz on every
/// phone, needs the VIBRATE permission). Elsewhere, or if that call fails, it
/// falls back to the view's haptic feedback, a harmless no-op on web/desktop.
class ReactionHaptics {
  /// [enabled] is the user's choice from Settings ("Vibrate on emojis");
  /// [onEnabledChanged] saves it.
  ReactionHaptics({bool enabled = true, this.onEnabledChanged}) : enabled = ValueNotifier(enabled);

  /// Off: no emoji vibrates, sent or received. Settings listens to it.
  final ValueNotifier<bool> enabled;
  final void Function(bool enabled)? onEnabledChanged;

  void setEnabled(bool value) {
    if (enabled.value == value) return;
    enabled.value = value;
    if (!value) {
      for (final t in _pending) {
        t.cancel();
      }
      _pending.clear();
    }
    onEnabledChanged?.call(value);
  }

  EmojiCatalog? _catalog;

  /// Patterns currently mid-playback. Reactions overlap by design (a room full
  /// of people tapping at once), but a burst shouldn't be able to queue an
  /// unbounded pile of timers.
  final Set<Timer> _pending = {};

  /// Above this many overlapping patterns, new ones are dropped rather than
  /// stacked — past a handful the buzzes are indistinguishable anyway.
  static const _maxConcurrent = 24;

  /// Swaps in a newly loaded catalogue. Safe to call at any time; in-flight
  /// patterns finish on the timings they started with.
  void updateCatalog(EmojiCatalog catalog) => _catalog = catalog;

  /// Fires [emoji]'s vibration, if it has one. Silent for an unknown emoji, one
  /// with no pattern assigned, or one whose pattern is currently muted.
  void play(String emoji) {
    if (!enabled.value) return;
    final pattern = _catalog?.patternFor(emoji);
    if (pattern == null) return;
    if (_pending.length >= _maxConcurrent) return;

    for (final pulse in pattern.pulses) {
      if (pulse.at <= 0) {
        _fire(pulse.strength);
        continue;
      }
      late final Timer timer;
      timer = Timer(Duration(milliseconds: pulse.at), () {
        _pending.remove(timer);
        _fire(pulse.strength);
      });
      _pending.add(timer);
    }
  }

  static const _vibrator = MethodChannel('telecinema/vibrator');

  /// Android has a working vibration motor channel until a call fails.
  bool _motor = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Length (ms) and strength (1-255, -1 = the phone's default) of one buzz.
  /// Short enough that the closest bundled pulses (60 ms apart) stay apart
  /// or blend into one shiver.
  static const _buzz = {
    HapticStrength.selection: (30, 70),
    HapticStrength.light: (45, 120),
    HapticStrength.medium: (60, 180),
    HapticStrength.heavy: (80, 255),
    HapticStrength.vibrate: (80, -1),
  };

  void _fire(HapticStrength strength) {
    if (_motor) {
      final (ms, amplitude) = _buzz[strength]!;
      _vibrator
          .invokeMethod<bool>('vibrate', {'ms': ms, 'amplitude': amplitude})
          .catchError((Object _) {
            _motor = false;
            _haptic(strength);
            return false;
          });
      return;
    }
    _haptic(strength);
  }

  void _haptic(HapticStrength strength) {
    switch (strength) {
      case HapticStrength.light:
        HapticFeedback.lightImpact();
      case HapticStrength.medium:
        HapticFeedback.mediumImpact();
      case HapticStrength.heavy:
        HapticFeedback.heavyImpact();
      case HapticStrength.selection:
        HapticFeedback.selectionClick();
      case HapticStrength.vibrate:
        HapticFeedback.vibrate();
    }
  }

  /// Cancels anything still scheduled — called when a room closes so a pattern
  /// cannot keep buzzing after the user has left.
  void cancelPending() {
    for (final timer in _pending) {
      timer.cancel();
    }
    _pending.clear();
  }
}
