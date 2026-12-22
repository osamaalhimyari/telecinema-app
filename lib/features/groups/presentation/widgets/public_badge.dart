import 'package:material_ui/material_ui.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';

/// Small "Public" chip shown beside the name of a public group.
class PublicBadge extends StatelessWidget {
  const PublicBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: context.colors.secondaryContainer,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.public_rounded, size: 12, color: context.colors.onSecondaryContainer),
          const SizedBox(width: 3),
          Text(
            context.tr(TranslationKeys.publicBadge),
            style: context.text.labelSmall?.copyWith(color: context.colors.onSecondaryContainer),
          ),
        ],
      ),
    );
  }
}
