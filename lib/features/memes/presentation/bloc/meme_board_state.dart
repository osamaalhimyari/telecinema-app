import 'package:equatable/equatable.dart';

/// Transient "this clip just fired" state, used to pulse the board button.
///
/// [tick] increments on every press — including a re-press of the clip already
/// showing — so the UI can restart its animation on a stutter instead of
/// treating the repeat as "no change".
class MemeBoardState extends Equatable {
  const MemeBoardState({this.lastId, this.lastBy, this.tick = 0});

  /// The clip that fired most recently, or null before anything has.
  final int? lastId;

  /// Who fired it — empty for this device's own press.
  final String? lastBy;

  final int tick;

  MemeBoardState fired(int id, String? by) =>
      MemeBoardState(lastId: id, lastBy: by, tick: tick + 1);

  @override
  List<Object?> get props => [lastId, lastBy, tick];
}
