import 'dart:async';

import 'package:http/http.dart' as http;

import '/core/errors/exceptions.dart';
import '../domain/entities/topcinema_candidate.dart';
import '../domain/entities/topcinema_series.dart';
import 'topcinema_match.dart';

/// ISOLATED on-device topcinema scraper — the DISCOVERY half of the feature.
///
/// Walks the site exactly as a browser would to find seasons, episodes and
/// movie pages. Runs in the app (like the Cinemeta datasource) rather than on
/// the backend. The server does the same search (`resources/sources/topcinema`);
/// which one goes first is a Settings choice, the other is its backup — see
/// [TopcinemaRemoteDataSource].
///
/// It deliberately stops at the *page url*. Turning that page into a playable
/// MP4 is the server's job (`/api/topcinema/resolve`), because the file host
/// binds the CDN link it hands out to the IP that asked for it — a link
/// resolved here would only ever download on this phone, and it is the server
/// that has to fetch the file for a `download` room. So: the phone finds the
/// page, the server resolves it.
///
/// Mirrors are not compiled in; the caller passes the one the viewer picked
/// from the server's admin-managed list.
///
/// Throws [ServerException] with a stable key (`topcinema_not_found` /
/// `topcinema_unavailable`) so the UI can translate it.
///
/// A search by name that is not sure which title is meant (the same name with
/// another year, or only titles that share its words) throws
/// [TopcinemaChoiceNeeded] with the candidates, best first, instead of taking
/// the first hit — see [rankTopcinemaPages] for the rule.
class TopcinemaScraper {
  TopcinemaScraper([http.Client? client]) : _client = client ?? http.Client();

  final http.Client _client;

  static const _ua =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36';
  static const _timeout = Duration(seconds: 25);

  /// `href="…"` links to any topcinema mirror, matched by the brand host pattern
  /// (`<sub>.topcinema.fan` / `topcinemaa.com`, whatever the rotating `webN`
  /// subdomain currently is) rather than a fixed host list. The host rotates
  /// periodically (web4 → web5 → …) and a request to a stale mirror just
  /// 30x-redirects to the live one — so matching by brand keeps link extraction
  /// working across a rotation without a code change. Captures links whichever
  /// mirror served the page.
  ///
  /// Links on the domain of the page itself count too, so a mirror the admin
  /// adds on a brand new domain works without an app update.
  static final RegExp _linkRe = RegExp(r'href="(https://([^/"]+)/[^"]+)"');
  static final RegExp _brandHost = RegExp(r'(?:^|\.)topcine+ma+\.[a-z]{2,10}$', caseSensitive: false);

  /// As many as a browser follows: an old address takes 13 hops to the live one.
  static const _maxRedirects = 20;

  /// Base domains the site's pages were really served from. The site redirects
  /// by the visitor's country (`web6.topcinema.fan` inside Saudi Arabia,
  /// `topcineema.com` outside it), so the links on a page may be on another
  /// domain than the mirror that was asked for.
  final _servedFrom = <String>{};

  /// `example.com` for `web6.example.com` (the last two labels).
  static String _baseDomain(String host) {
    final parts = host.toLowerCase().split('.');
    return parts.length <= 2 ? parts.join('.') : parts.sublist(parts.length - 2).join('.');
  }

  static const _ordinals = topcinemaOrdinals;

  // ---- public API --------------------------------------------------------

  /// Opens a series by editable [name] (its url slug) on the mirror the viewer
  /// picked. Looks at the canonical season-one page, the base series page and
  /// the site's search, and opens the one title that is certainly meant
  /// ([year], when known, tells two shows with one name apart). Returns the
  /// seasons list + that page's episodes.
  ///
  /// Not sure which show → throws [TopcinemaChoiceNeeded]; open the picked one
  /// with [seasonPage] (`candidate.url`).
  ///
  /// The search is pinned to [host] with no failover to other mirrors: they
  /// carry overlapping but not identical catalogues, so a miss here is a real
  /// miss rather than a reason to quietly search a different one.
  Future<TopcinemaSeries> seriesByName(String name, {required String host, String? year}) async {
    final slug = _slugify(name);
    // The search always runs: only it shows whether another show has the name.
    final searchP = _search(host, slug);

    final pages = <({String raw, String dec})>[];
    TopcinemaSeries? guessed;
    for (final url in [
      '$host/series/${Uri.encodeComponent('مسلسل-$slug-الموسم-الاول-مترجم')}/',
      '$host/series/${Uri.encodeComponent('مسلسل-$slug-مترجم')}/',
    ]) {
      final html = await _get(url);
      if (html == null || !_looksLikeSeries(url, html, slug)) continue;
      guessed = _tryParseSeries(url, html);
      if (guessed != null) {
        pages.add((raw: url, dec: Uri.decodeFull(url)));
        break;
      }
    }
    final searched = await searchP;
    pages.addAll(searched.links);

    final ranked = rankTopcinemaPages(pages, series: true, want: slug, year: year);
    if (ranked.list.isEmpty) throw searched.error ?? const ServerException('topcinema_not_found');
    final certain = ranked.certain;
    if (certain == null) {
      throw TopcinemaChoiceNeeded([
        for (final g in ranked.list)
          TopcinemaCandidate(title: g.title, url: topcinemaSeriesUrls(g, host).first, isSeries: true),
      ]);
    }
    if (guessed != null && certain.slug == slug) return guessed;
    for (final url in topcinemaSeriesUrls(certain, host)) {
      final html = await _get(url);
      final parsed = html == null ? null : _tryParseSeries(url, html);
      if (parsed != null) return parsed;
    }
    throw const ServerException('topcinema_not_found');
  }

  /// The site's search for a name. It never throws: a guess may still find the
  /// title when the search is down ([error] is then what went wrong).
  Future<({List<({String raw, String dec})> links, ServerException? error})> _search(String host, String slug) async {
    try {
      final html = await _get('$host/?s=${Uri.encodeQueryComponent(slug.replaceAll('-', ' '))}');
      return (links: html == null ? const <({String raw, String dec})>[] : _links(html, host), error: null);
    } on ServerException catch (e) {
      return (links: const <({String raw, String dec})>[], error: e);
    }
  }

  /// [_parseSeries], returning null instead of throwing when a page yields
  /// nothing, so a search walk moves on to the next candidate rather than
  /// giving up on the whole lookup.
  TopcinemaSeries? _tryParseSeries(String url, String html) {
    try {
      return _parseSeries(url, html);
    } on ServerException {
      return null;
    }
  }

  /// Parses a specific season page (when the user switches seasons).
  Future<TopcinemaSeries> seasonPage(String url) async {
    final html = await _get(url);
    if (html == null) throw const ServerException('topcinema_not_found');
    return _parseSeries(url, html);
  }

  /// Locates a movie by editable [name] slug on the mirror the viewer picked,
  /// returning the page urls to hand to the server, best first.
  ///
  /// The canonical guesses that exist (`فيلم-<slug>[-<year>]-مترجم[-اون-لاين]`)
  /// and the search hits are ranked together; the pages returned are the one
  /// title that is certainly meant ([year], when known, tells a film from its
  /// remake). A list because the same film can have two page addresses, and
  /// only the server can tell which one resolves; the caller tries them in order.
  ///
  /// Not sure which film → throws [TopcinemaChoiceNeeded]; resolve the picked
  /// `candidate.url` like any page.
  Future<List<String>> moviePages(String name, {required String host, String? year}) async {
    final slug = _slugify(name);
    final y = year != null && RegExp(r'^\d{4}$').hasMatch(year) && !slug.endsWith('-$year') ? year : null;
    final searchP = _search(host, slug);

    final guesses = [
      if (y != null) 'فيلم-$slug-$y-مترجم-اون-لاين',
      'فيلم-$slug-مترجم-اون-لاين',
      if (y != null) 'فيلم-$slug-$y-مترجم',
      'فيلم-$slug-مترجم',
    ].map((g) => '$host/${Uri.encodeComponent(g)}/').toList();
    final exists = await Future.wait(guesses.map((u) async {
      try {
        return await _get(u) != null;
      } on ServerException {
        return false;
      }
    }));

    // A guess that exists is a candidate like any search hit.
    final searched = await searchP;
    final ranked = rankTopcinemaPages(
      [
        for (final (i, u) in guesses.indexed)
          if (exists[i]) (raw: u, dec: Uri.decodeFull(u)),
        ...searched.links,
      ],
      series: false,
      want: slug,
      year: year,
    );
    if (ranked.list.isEmpty) {
      if (searched.error != null) throw searched.error!;
      return [guesses.last];
    }
    final certain = ranked.certain;
    if (certain == null) {
      throw TopcinemaChoiceNeeded([
        for (final g in ranked.list) TopcinemaCandidate(title: g.title, url: g.urls.first, isSeries: false),
      ]);
    }
    // The certain page, then the other pages with exactly this title and no
    // year to tell them apart.
    return [
      ...certain.urls,
      for (final g in ranked.list)
        if (!identical(g, certain) && g.fit == 2) ...g.urls,
    ];
  }

  // ---- parsing -----------------------------------------------------------

  bool _looksLikeSeries(String url, String html, String slug) =>
      _links(html, url).any((l) => _slugOf(l.dec) == slug && l.dec.contains('الحلقة'));

  TopcinemaSeries _parseSeries(String url, String html) {
    final slug = _slugOf(Uri.decodeFull(url));
    if (slug == null) throw const ServerException('topcinema_not_found');

    // Seasons — deduped by ordinal (the page links each season several times).
    final seenSeason = <String>{};
    final seasons = <TopcinemaSeason>[];
    for (final l in _links(html, url)) {
      if (!l.dec.contains('/series/') || !l.dec.contains('الموسم') || l.dec.contains('الحلقة')) {
        continue;
      }
      if (_slugOf(l.dec) != slug) continue;
      final ord = RegExp(r'الموسم-(.+?)-مترجم').firstMatch(l.dec)?.group(1) ?? '';
      if (ord.isEmpty || seenSeason.contains(ord)) continue;
      seenSeason.add(ord);
      seasons.add(TopcinemaSeason(
        number: _ordinals.indexOf(ord) > 0 ? _ordinals.indexOf(ord) : 0,
        title: 'الموسم $ord',
        url: l.raw,
      ));
    }
    seasons.sort((a, b) => a.number.compareTo(b.number));

    // Episodes — deduped, numbers read from the real urls.
    final seenEp = <String>{};
    final episodes = <TopcinemaEpisode>[];
    for (final l in _links(html, url)) {
      if (!l.dec.contains('الحلقة') || !l.dec.contains('مترجمة')) continue;
      if (_slugOf(l.dec) != slug) continue;
      if (seenEp.contains(l.raw)) continue;
      seenEp.add(l.raw);
      final n = int.tryParse(RegExp(r'الحلقة-(\d+)').firstMatch(l.dec)?.group(1) ?? '0') ?? 0;
      episodes.add(TopcinemaEpisode(number: n, title: 'الحلقة $n', url: l.raw));
    }
    episodes.sort((a, b) => a.number.compareTo(b.number));

    if (seasons.isEmpty && episodes.isEmpty) {
      throw const ServerException('topcinema_not_found');
    }
    return TopcinemaSeries(page: url, seasons: seasons, episodes: episodes);
  }

  // ---- helpers -----------------------------------------------------------

  /// Fetches a url with a browser UA. Returns null on a non-200 (callers treat
  /// that as "no page here" and fall through); a network-level failure means the
  /// mirror is unreachable rather than empty, so it surfaces as
  /// `topcinema_unavailable`.
  Future<String?> _get(String url, {String? referer}) async {
    try {
      return await _follow(Uri.parse(url), referer).timeout(_timeout);
    } on TimeoutException {
      throw const ServerException('topcinema_unavailable');
    } catch (_) {
      throw const ServerException('topcinema_unavailable');
    }
  }

  /// GET following redirects by hand: `http` stops at 5 and does not tell which
  /// address finally answered.
  Future<String?> _follow(Uri start, String? referer) async {
    var uri = start;
    for (var hop = 0; hop <= _maxRedirects; hop++) {
      final request = http.Request('GET', uri)
        ..followRedirects = false
        ..headers.addAll({'User-Agent': _ua, 'Referer': ?referer});
      final res = await http.Response.fromStream(await _client.send(request));
      final location = res.headers['location'];
      if (res.statusCode >= 300 && res.statusCode < 400 && location != null) {
        uri = uri.resolve(location);
        continue;
      }
      if (res.statusCode != 200) return null;
      _servedFrom.add(_baseDomain(uri.host));
      return res.body;
    }
    throw const ServerException('topcinema_unavailable');
  }

  /// The site's own links in [html], the page served at [pageUrl].
  List<({String raw, String dec})> _links(String html, String pageUrl) {
    final site = _baseDomain(Uri.tryParse(pageUrl)?.host ?? '');
    final out = <({String raw, String dec})>[];
    for (final m in _linkRe.allMatches(html)) {
      final linkHost = m.group(2)!;
      final base = _baseDomain(linkHost);
      if (!_brandHost.hasMatch(linkHost) && base != site && !_servedFrom.contains(base)) continue;
      final raw = m.group(1)!;
      String dec;
      try {
        dec = Uri.decodeFull(raw);
      } catch (_) {
        dec = raw;
      }
      out.add((raw: raw, dec: dec));
    }
    return out;
  }

  String? _slugOf(String dec) =>
      RegExp(r'مسلسل-(.+?)-(?:الموسم|مترجم)').firstMatch(dec)?.group(1);

  String _slugify(String s) => s
      .trim()
      .toLowerCase()
      .replaceAll(RegExp("['’`]"), '')
      .replaceAll(RegExp(r'\s+'), '-');
}
