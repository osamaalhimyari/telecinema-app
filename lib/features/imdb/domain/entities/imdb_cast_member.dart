import 'package:equatable/equatable.dart';

/// One actor credited on a title.
class ImdbCastMember extends Equatable {
  const ImdbCastMember({required this.id, required this.name, this.photo, this.character});

  /// IMDb name id (`nm…`).
  final String id;
  final String name;

  /// Head-shot url, already resized for an avatar, or null.
  final String? photo;

  /// The role played on this title, or null when IMDb lists none.
  final String? character;

  @override
  List<Object?> get props => [id, name, photo, character];
}
