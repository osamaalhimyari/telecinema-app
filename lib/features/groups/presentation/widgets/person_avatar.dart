import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '/core/shared/user_avatar.dart';

/// A member's Google photo, falling back to the colored initial avatar used in
/// chat when there is no photo (or it fails to load).
class PersonAvatar extends StatelessWidget {
  const PersonAvatar({super.key, required this.name, this.url, this.size = 32});

  final String name;
  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final fallback = UserAvatar(name: name, size: size);
    final u = url;
    if (u == null || u.isEmpty) return fallback;
    return ClipOval(
      child: CachedNetworkImage(
        imageUrl: u,
        width: size,
        height: size,
        fit: BoxFit.cover,
        placeholder: (_, _) => fallback,
        errorWidget: (_, _, _) => fallback,
      ),
    );
  }
}

/// Overlapping row of up to [max] member avatars.
class AvatarStack extends StatelessWidget {
  const AvatarStack({
    super.key,
    required this.people,
    this.size = 28,
    this.max = 5,
  });

  /// (name, avatarUrl) pairs.
  final List<({String name, String? url})> people;
  final double size;
  final int max;

  @override
  Widget build(BuildContext context) {
    final shown = people.take(max).toList();
    if (shown.isEmpty) return const SizedBox.shrink();
    final step = size * 0.7;
    return SizedBox(
      height: size + 4,
      width: step * (shown.length - 1) + size + 4,
      child: Stack(
        children: [
          for (var i = 0; i < shown.length; i++)
            PositionedDirectional(
              start: step * i,
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  shape: BoxShape.circle,
                ),
                child: PersonAvatar(name: shown[i].name, url: shown[i].url, size: size),
              ),
            ),
        ],
      ),
    );
  }
}
