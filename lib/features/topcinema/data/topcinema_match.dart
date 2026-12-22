/// "Which title is meant" for a name searched on the topcinema site.
///
/// The site's search lists every title with the words (dune → Dune Part Three
/// 2026, Dune Part Two 2024, Dune 2021), so a page is used without asking only
/// when it is the certain one. Pure functions, no network: the same rules as
/// the server script (`resources/sources/topcinema/index.js`, `rankPages`) —
/// change both together.
library;

/// Arabic season ordinals as they appear in a url (الموسم الاول … العاشر).
const topcinemaOrdinals = [
  '', 'الاول', 'الثاني', 'الثالث', 'الرابع', 'الخامس',
  'السادس', 'السابع', 'الثامن', 'التاسع', 'العاشر',
];

/// How many candidates are tried in turn when the caller cannot show a choice.
const topcinemaBlindTries = 4;
const _maxCandidates = 20;

final _yearTail = RegExp(r'^(.+)-((?:19|20)\d\d)$');
final _latin = RegExp(r'[a-z0-9]');

/// What a page url is: `فيلم-<slug>-مترجم[-اون-لاين]` or
/// `مسلسل-<slug>[-الموسم-<ord>][-الحلقة-<n>]-مترجم`.
typedef TopcinemaPage = ({bool isSeries, String slug, String? ord, bool episode});

/// Reads a decoded page url; null for anything that is not a title page.
TopcinemaPage? parseTopcinemaPage(String dec) {
  final path = dec.split(RegExp(r'[?#]')).first.split('/').where((s) => s.isNotEmpty);
  final seg = path.isEmpty ? '' : path.last;
  final film = RegExp(r'^فيلم-(.+?)-مترجم').firstMatch(seg);
  if (film != null) {
    if (seg.contains('الحلقة')) return null;
    return (isSeries: false, slug: film.group(1)!.toLowerCase(), ord: null, episode: false);
  }
  final show = RegExp(r'^مسلسل-(.+?)-(?:الموسم|الحلقة|مترجم)').firstMatch(seg);
  if (show == null) return null;
  return (
    isSeries: true,
    slug: show.group(1)!.toLowerCase(),
    ord: RegExp(r'-الموسم-(.+?)-(?:الحلقة|مترجم)').firstMatch(seg)?.group(1),
    episode: seg.contains('الحلقة'),
  );
}

/// One title found for the wanted name.
class TopcinemaMatch {
  TopcinemaMatch._(this.slug, this.title, this.year, this.fit, this._order);

  /// The title's part of the url, e.g. `dune-2021`.
  final String slug;

  /// For the user: `Dune (2021)`.
  final String title;
  final String? year;

  /// 3 exact title + same year, 2 exact title (a year unknown), 1 exact title
  /// + another year, 0 only shares the words.
  final int fit;
  final int _order;

  /// The title's own page links, as found.
  final List<String> urls = [];

  /// Season ordinals seen on its episode links (a series search lists episodes).
  final List<String> ords = [];

  /// `https://host` of the first link, to build a page url from.
  String? origin;

  bool get exact => fit > 0;
}

typedef TopcinemaRanking = ({TopcinemaMatch? certain, List<TopcinemaMatch> list});

List<({String title, String? year})> _readings(String slug) {
  final m = _yearTail.firstMatch(slug);
  return [
    (title: slug, year: null),
    if (m != null) (title: m.group(1)!, year: m.group(2)),
  ];
}

/// Same title; an Arabic name in front of it is allowed
/// (`فخ-الفئران-mousetrap` = `mousetrap`).
bool _sameTitle(String have, String want) {
  if (have == want) return true;
  return have.endsWith('-$want') && !_latin.hasMatch(have.substring(0, have.length - want.length - 1));
}

String _titleCase(String slug) => slug
    .split('-')
    .where((w) => w.isNotEmpty)
    .map((w) => w[0].toUpperCase() + w.substring(1))
    .join(' ');

/// Decides which of the [pages] found is the wanted title. [pages] are in the
/// order found (existing guesses first, then the search); [want] is the name's
/// slug, [year] four digits or null.
///
/// `list` is every related title, best first (exact title, then closest year,
/// then the order found). `certain` is the one to use without asking, or null:
///   * the exact title with the wanted year, or
///   * the only page with the exact title, when its year does not differ from
///     the wanted one. Without a wanted year, a page that has a year is taken
///     only when it is the only related title (dune alone → Dune 2021; next to
///     Dune Part Two 2024 → not sure).
/// A related title only shares the words; pages without all the wanted words
/// are dropped (the site answers an unmatched search with its homepage).
TopcinemaRanking rankTopcinemaPages(
  Iterable<({String raw, String dec})> pages, {
  required bool series,
  required String want,
  String? year,
}) {
  final wantYear = year != null && RegExp(r'^(?:19|20)\d\d$').hasMatch(year) ? year : null;
  final wanted = wantYear == null
      ? _readings(want)
      : [
          (title: want, year: wantYear),
          if (want.endsWith('-$wantYear')) (title: want.substring(0, want.length - 5), year: wantYear),
        ];
  final wantWords = wanted.last.title.split('-').where((w) => w.isNotEmpty).toList();

  final groups = <String, TopcinemaMatch>{};
  for (final p in pages) {
    final page = parseTopcinemaPage(p.dec);
    if (page == null || page.isSeries != series) continue;
    var g = groups[page.slug];
    if (g == null) {
      var fit = -1;
      ({String title, String? year})? shown;
      for (final have in _readings(page.slug)) {
        for (final w in wanted) {
          if (!_sameTitle(have.title, w.title)) continue;
          final f = w.year != null && have.year != null ? (w.year == have.year ? 3 : 1) : 2;
          if (f > fit) {
            fit = f;
            shown = have;
          }
        }
      }
      if (fit < 0) {
        final words = page.slug.split('-');
        if (wantWords.isEmpty || !wantWords.every(words.contains)) continue;
        fit = 0;
      }
      shown ??= _readings(page.slug).last;
      final label = _titleCase(shown.title) + (shown.year != null ? ' (${shown.year})' : '');
      g = groups[page.slug] = TopcinemaMatch._(page.slug, label, shown.year, fit, groups.length);
    }
    if (page.episode) {
      final ord = page.ord;
      if (ord != null && !g.ords.contains(ord)) g.ords.add(ord);
    } else if (!g.urls.contains(p.raw)) {
      g.urls.add(p.raw);
    }
    g.origin ??= RegExp(r'^https?://[^/]+').firstMatch(p.raw)?.group(0);
  }

  int far(TopcinemaMatch g) {
    if (wantYear == null) return 0;
    return g.year == null ? 1000 : (int.parse(g.year!) - int.parse(wantYear)).abs();
  }

  final list = groups.values.toList()
    ..sort((a, b) {
      if (a.exact != b.exact) return a.exact ? -1 : 1;
      final d = far(a) - far(b);
      return d != 0 ? d : a._order - b._order;
    });
  final exact = list.where((g) => g.exact).toList();
  final same = exact.where((g) => g.fit == 3).toList();
  TopcinemaMatch? certain;
  if (same.length == 1) {
    certain = same.first;
  } else if (same.isEmpty && exact.length == 1 && exact.first.fit == 2) {
    // No year was asked for and the page has one: nothing confirms it, so it
    // is taken only when no other title shares the words (a sequel, a remake).
    final unconfirmed = wantYear == null && exact.first.year != null && list.length > 1;
    if (!unconfirmed) certain = exact.first;
  }
  return (certain: certain, list: list.take(_maxCandidates).toList());
}

/// The pages to open for a series: its own page links, else built from the
/// seasons of its episodes ([base] when no link gave a host).
List<String> topcinemaSeriesUrls(TopcinemaMatch g, String base) {
  final at = g.origin ?? base;
  String page(String tail) => '$at/series/${Uri.encodeComponent('مسلسل-${g.slug}-$tail')}/';
  final ords = [...g.ords]..sort((a, b) => topcinemaOrdinals.indexOf(a) - topcinemaOrdinals.indexOf(b));
  final built = g.ords.isNotEmpty
      ? [for (final o in ords) page('الموسم-$o-مترجم'), page('الموسم-الاول-مترجم'), page('مترجم')]
      : [page('مترجم'), page('الموسم-الاول-مترجم')];
  return {...g.urls, ...built}.toList();
}
