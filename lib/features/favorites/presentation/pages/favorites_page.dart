import 'package:material_ui/material_ui.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '../widgets/favorites_grid.dart';

/// Favorites tab: saved titles of every group the user belongs to. A title
/// saved in several groups appears once, with its group names under it.
class FavoritesPage extends StatelessWidget {
  const FavoritesPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.tr(TranslationKeys.favoritesTitle))),
      body: const FavoritesGrid(),
    );
  }
}
