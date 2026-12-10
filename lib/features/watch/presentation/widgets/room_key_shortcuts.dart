import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../bloc/watch_cubit.dart';

/// Hardware-keyboard shortcuts for a room screen (portrait page and fullscreen
/// player), matching the website:
///  * `1`..`9` send the Nth emoji of the reaction strip (1 = first).
///  * `Enter` calls [onEnter], which opens the chat and focuses its input;
///    `Enter` inside the input then sends (the field's own `onSubmitted`).
///  * `Esc` calls [onEscape] (when given), which closes the chat again — also
///    while its input has focus. It returns whether it handled the key.
///
/// Other keys are ignored while a text field has focus (so digits type normally),
/// while a modifier is held, and when this screen's route is not the top one
/// (a dialog/sheet or the fullscreen page above it).
class RoomKeyShortcuts extends StatefulWidget {
  const RoomKeyShortcuts({
    super.key,
    required this.onEnter,
    this.onEscape,
    required this.child,
  });

  final void Function(BuildContext context) onEnter;
  final bool Function(BuildContext context)? onEscape;
  final Widget child;

  @override
  State<RoomKeyShortcuts> createState() => _RoomKeyShortcutsState();
}

class _RoomKeyShortcutsState extends State<RoomKeyShortcuts> {
  static final _digits = <LogicalKeyboardKey, int>{
    LogicalKeyboardKey.digit1: 1,
    LogicalKeyboardKey.digit2: 2,
    LogicalKeyboardKey.digit3: 3,
    LogicalKeyboardKey.digit4: 4,
    LogicalKeyboardKey.digit5: 5,
    LogicalKeyboardKey.digit6: 6,
    LogicalKeyboardKey.digit7: 7,
    LogicalKeyboardKey.digit8: 8,
    LogicalKeyboardKey.digit9: 9,
    LogicalKeyboardKey.numpad1: 1,
    LogicalKeyboardKey.numpad2: 2,
    LogicalKeyboardKey.numpad3: 3,
    LogicalKeyboardKey.numpad4: 4,
    LogicalKeyboardKey.numpad5: 5,
    LogicalKeyboardKey.numpad6: 6,
    LogicalKeyboardKey.numpad7: 7,
    LogicalKeyboardKey.numpad8: 8,
    LogicalKeyboardKey.numpad9: 9,
  };

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent || !mounted) return false;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    final kb = HardwareKeyboard.instance;
    if (kb.isControlPressed || kb.isAltPressed || kb.isMetaPressed) {
      return false;
    }

    final focus = FocusManager.instance.primaryFocus;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      return widget.onEscape?.call(context) ?? false;
    }
    final focusCtx = focus?.context;
    final typing =
        focusCtx != null &&
        (focusCtx.widget is EditableText ||
            focusCtx.findAncestorWidgetOfExactType<EditableText>() != null);
    if (typing) return false;

    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      // A focused control (e.g. a button) owns Enter; only act when nothing
      // specific has focus.
      if (focus != null && focus is! FocusScopeNode) return false;
      widget.onEnter(context);
      return true;
    }

    final n = _digits[key];
    if (n == null) return false;
    final cubit = context.read<WatchCubit>();
    final palette = reactionPalette(cubit);
    if (n > palette.length) return false;
    cubit.sendReaction(palette[n - 1]);
    return true;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The reaction strip's emoji in display order: the room's palette, then any
/// session-added custom emoji, de-duplicated (same order as `ReactionBar` and
/// `FullscreenReactionBar`).
List<String> reactionPalette(WatchCubit cubit) {
  final state = cubit.state;
  final seen = <String>{};
  return <String>[
    for (final e in state.room?.reactions ?? const <String>[])
      if (e.isNotEmpty && seen.add(e)) e,
    for (final e in state.sessionReactions)
      if (seen.add(e)) e,
  ];
}
