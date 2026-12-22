import '/features/browse/domain/entities/catalog_item.dart';

import 'moby.dart';

/// The catalogue entry for a title Moby named: same name and year, else the
/// same name, else the first result. Null when the search found nothing.
CatalogItem? pickCatalogMatch(List<CatalogItem> results, AiTitle title) {
  if (results.isEmpty) return null;
  String fold(String s) => s.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ').trim();
  final name = fold(title.name);
  final sameName = results.where((r) => fold(r.name) == name).toList();
  if (title.year != null) {
    for (final r in sameName) {
      if ((r.releaseInfo ?? '').startsWith('${title.year}')) return r;
    }
  }
  return sameName.isNotEmpty ? sameName.first : results.first;
}
