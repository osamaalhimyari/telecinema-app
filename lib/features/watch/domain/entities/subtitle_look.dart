import 'package:equatable/equatable.dart';
import 'package:flutter/painting.dart';

/// The background behind the subtitle text.
enum SubtitleBackground {
  /// No box: the text keeps a dark outline so it stays readable.
  none,

  /// See-through black (the default).
  dim,

  /// Solid black.
  solid,
}

/// How subtitles look **on this device only** (never shared with the room):
/// hidden or shown, and the background behind the text. The room's shared
/// timing / weight / size stay in [SubtitleSettings].
class SubtitleLook extends Equatable {
  const SubtitleLook({this.hidden = false, this.background = SubtitleBackground.dim});

  final bool hidden;
  final SubtitleBackground background;

  /// The box colour behind the text, or null for none.
  Color? get backgroundColor => switch (background) {
    SubtitleBackground.none => null,
    SubtitleBackground.dim => const Color(0xB8000000),
    SubtitleBackground.solid => const Color(0xFF000000),
  };

  /// A dark outline for text with no box behind it.
  List<Shadow>? get textShadows => background == SubtitleBackground.none
      ? const [
          Shadow(color: Color(0xFF000000), blurRadius: 3),
          Shadow(color: Color(0xF2000000), offset: Offset(0, 2), blurRadius: 6),
        ]
      : null;

  SubtitleLook copyWith({bool? hidden, SubtitleBackground? background}) =>
      SubtitleLook(hidden: hidden ?? this.hidden, background: background ?? this.background);

  @override
  List<Object?> get props => [hidden, background];
}
