import 'dart:convert';

import '/features/event_theme/event_effects.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '/core/config/app_config.dart';
import '/core/config/endpoints.dart';
import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/injections/injection.dart';
import '/logic/storage/key_value_storage.dart';
import '/routes/routes_names.dart';
import '../../data/ad_block.dart';

/// A site the user starred in the in-app browser.
class _SavedSite {
  const _SavedSite(this.title, this.url);
  final String title;
  final String url;

  Map<String, String> toJson() => {'title': title, 'url': url};
}

/// One link found on the page by the links list.
class _PageLink {
  const _PageLink(this.url, this.text, this.holder, this.kind);
  final String url;
  final String text;

  /// The element holding the link, e.g. `div.servers › li.item`.
  final String holder;

  /// a | iframe | video | data (a `data-*` / onclick address on any element).
  final String kind;
}

/// Collects every link of the page, its same-origin frames included (through
/// the proxy all frames are same-origin): anchors, frames, video sources and
/// addresses hidden in `data-*` / onclick attributes (player "server" buttons).
/// Returns JSON: `[{u, t, w, k}]`.
const _collectLinksJs = r'''
(function () {
  var out = [], seen = {};
  var URLISH = /^(https?:)?\/\/|^\//i;
  function name(el) {
    var s = el.tagName.toLowerCase();
    if (el.id) return s + '#' + el.id;
    var c = (typeof el.className === 'string' ? el.className : '').trim().split(/\s+/)[0];
    return c ? s + '.' + c : s;
  }
  function holder(el) {
    var parts = [], p = el.parentElement;
    while (p && p.tagName !== 'BODY' && parts.length < 3) {
      if (p.id || (typeof p.className === 'string' && p.className.trim()) ||
          /^(NAV|HEADER|FOOTER|ASIDE|MAIN|SECTION|ARTICLE|FORM|UL|OL|TABLE)$/.test(p.tagName)) {
        parts.unshift(name(p));
      }
      p = p.parentElement;
    }
    parts.push(name(el));
    return parts.join(' \u203a ');
  }
  function text(el) {
    var t = (el.innerText || el.textContent || '').replace(/\s+/g, ' ').trim();
    if (!t) { var img = el.querySelector && el.querySelector('img[alt]'); if (img) t = img.alt; }
    if (!t) t = el.getAttribute('title') || el.getAttribute('aria-label') || el.getAttribute('alt') || '';
    return t.slice(0, 120);
  }
  function add(doc, raw, el, kind) {
    if (!raw) return;
    raw = String(raw).trim();
    if (!raw || /^(javascript:|mailto:|tel:|data:|blob:|about:|#)/i.test(raw)) return;
    var u;
    try { u = new URL(raw, doc.baseURI).href; } catch (e) { return; }
    if (seen[u]) return;
    seen[u] = 1;
    out.push({u: u, t: text(el), w: holder(el), k: kind});
  }
  function scan(doc) {
    var els = doc.querySelectorAll('a[href],iframe[src],frame[src],video[src],video source[src],audio[src],[data-url],[data-href],[data-link],[data-src],[data-embed],[data-video],[data-server],[onclick]');
    for (var i = 0; i < els.length; i++) {
      var el = els[i], tag = el.tagName;
      if (tag === 'A') add(doc, el.getAttribute('href'), el, 'a');
      else if (tag === 'IFRAME' || tag === 'FRAME') add(doc, el.src, el, 'iframe');
      else if (tag === 'VIDEO' || tag === 'AUDIO') add(doc, el.src, el, 'video');
      else if (tag === 'SOURCE') add(doc, el.src, el.parentElement, 'video');
      for (var j = 0; j < el.attributes.length; j++) {
        var at = el.attributes[j];
        if (at.name.indexOf('data-') === 0 && URLISH.test(at.value)) add(doc, at.value, el, 'data');
        if (at.name === 'onclick') {
          var m = at.value.match(/https?:\/\/[^'"\s)]+/);
          if (m) add(doc, m[0], el, 'data');
        }
      }
    }
    var frames = doc.querySelectorAll('iframe,frame');
    for (var f = 0; f < frames.length; f++) {
      try { if (frames[f].contentDocument) scan(frames[f].contentDocument); } catch (e) {}
    }
  }
  scan(document);
  return JSON.stringify(out);
})()
''';

/// In-app browser that loads every site THROUGH the server (`/browse` proxy),
/// so the sites see the server's IP instead of the phone's.
///
/// The first load opens `/browse/start` with [Endpoints.browseKey]; the server
/// turns it into an http-only cookie and redirects to the proxied page. The
/// address bar shows (and accepts) the real site address; words are searched.
class WebBrowserPage extends StatefulWidget {
  const WebBrowserPage({super.key});

  @override
  State<WebBrowserPage> createState() => _WebBrowserPageState();
}

class _WebBrowserPageState extends State<WebBrowserPage> {
  static const _proxyPrefix = '/browse/p/';

  final _address = TextEditingController();
  final _addressFocus = FocusNode();
  WebViewController? _controller;
  int _progress = 0;
  bool _canGoBack = false;
  bool _canGoForward = false;

  /// Real address of the page on screen (not decoded), for the star.
  String _currentUrl = '';

  /// Sites starred by the user, kept on this device.
  static const _savedKey = 'browser_saved_sites';
  List<_SavedSite> _saved = const [];

  bool get _configured => Endpoints.browseKey.isNotEmpty;

  bool get _isSaved => _saved.any((s) => s.url == _currentUrl);

  void _loadSaved() {
    try {
      final raw = sl<KeyValueStorage>().getString(_savedKey);
      final list = raw == null ? const [] : jsonDecode(raw) as List;
      _saved = [
        for (final e in list.whereType<Map>())
          _SavedSite('${e['title'] ?? ''}', '${e['url'] ?? ''}'),
      ].where((s) => s.url.isNotEmpty).toList();
    } catch (_) {
      _saved = [];
    }
  }

  Future<void> _storeSaved() => sl<KeyValueStorage>().setString(
    _savedKey,
    jsonEncode([for (final s in _saved) s.toJson()]),
  );

  /// ★ — save the current page, or remove it when already saved.
  Future<void> _toggleStar() async {
    final url = _currentUrl;
    if (url.isEmpty) return;
    if (_isSaved) {
      setState(() => _saved = _saved.where((s) => s.url != url).toList());
    } else {
      var title = (await _controller?.getTitle())?.trim() ?? '';
      if (title.isEmpty) title = Uri.tryParse(url)?.host ?? url;
      if (!mounted) return;
      setState(() => _saved = [..._saved, _SavedSite(title, url)]);
    }
    await _storeSaved();
  }

  /// The saved-sites list: tap to open, 🗑 to remove.
  void _showSaved() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, setSheet) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheet).height * 0.6,
            ),
            child: _saved.isEmpty
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
                    child: Text(
                      context.tr(TranslationKeys.browserNoSaved),
                      textAlign: TextAlign.center,
                    ),
                  )
                : ListView(
                    shrinkWrap: true,
                    children: [
                      for (final site in _saved)
                        ListTile(
                          leading: const Icon(Icons.star_rounded),
                          title: Text(
                            site.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            Uri.tryParse(site.url)?.host ?? site.url,
                            maxLines: 1,
                          ),
                          onTap: () {
                            Navigator.of(sheet).pop();
                            _open(site.url);
                          },
                          trailing: IconButton(
                            tooltip: context.tr(
                              TranslationKeys.browserRemoveSaved,
                            ),
                            icon: const Icon(Icons.delete_outline_rounded),
                            onPressed: () async {
                              setState(
                                () => _saved = _saved
                                    .where((s) => s.url != site.url)
                                    .toList(),
                              );
                              setSheet(() {});
                              await _storeSaved();
                            },
                          ),
                        ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _loadSaved();
    AdBlock.load();
    if (!_configured) return;
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      // Pages talk back through `WPB` (injected by the server): a tapped video
      // / download link, or a long-pressed link or video.
      ..addJavaScriptChannel('WPB', onMessageReceived: _onPageMessage)
      ..setNavigationDelegate(
        NavigationDelegate(
          // A video download lands on /browse/video (the server stops it from
          // streaming into the page): take its real link instead.
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            if (uri != null && uri.path == '/browse/video') {
              final link = uri.queryParameters['url'] ?? '';
              if (link.isNotEmpty) _useVideo(link, uri.queryParameters['name']);
              return NavigationDecision.prevent;
            }
            // An ad site (a popup, a forced redirect): stay on the page.
            if (AdBlock.isAdUrl(_realAddress(request.url))) {
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onProgress: (p) => mounted ? setState(() => _progress = p) : null,
          onPageStarted: _onUrl,
          onPageFinished: (url) {
            _onUrl(url);
            _refreshNav();
          },
          onUrlChange: (change) => _onUrl(change.url),
        ),
      );
    _open('');
  }

  @override
  void dispose() {
    _address.dispose();
    _addressFocus.dispose();
    super.dispose();
  }

  /// A message from the page script: `{kind: video|link, url, name, title}`.
  void _onPageMessage(JavaScriptMessage message) {
    Map<String, dynamic> data;
    try {
      data = jsonDecode(message.message) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    final url = (data['url'] as String? ?? '').trim();
    if (url.isEmpty) return;
    if (data['kind'] == 'video') {
      _useVideo(url, data['name'] as String?, title: data['title'] as String?);
    } else {
      _linkActions(url, title: data['title'] as String?);
    }
  }

  /// Room name from the file name (`Some.Movie.2024.mp4` → `Some Movie 2024`),
  /// else the page title.
  String _roomName(String? fileName, String? title) {
    var name = (fileName ?? '').replaceAll(RegExp(r'\.[A-Za-z0-9]{2,4}$'), '');
    name = name.replaceAll(RegExp(r'[._]+'), ' ').trim();
    if (name.isEmpty || name.toLowerCase() == 'video') {
      name = (title ?? '').trim();
    }
    return name.length > 80 ? name.substring(0, 80) : name;
  }

  /// A video link: copy it and open Create Room with it filled in.
  Future<void> _useVideo(String url, String? fileName, {String? title}) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    context.showSnack(context.tr(TranslationKeys.browserVideoCopied));
    context.pushNamed(
      RoutesNames.createRoom,
      extra: {'name': _roomName(fileName, title), 'videoUrl': url},
    );
  }

  /// Long-pressed link or video: copy / create a room / open.
  void _linkActions(String url, {String? title}) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(url, maxLines: 3, overflow: TextOverflow.ellipsis),
            ),
            ListTile(
              leading: const Icon(Icons.copy_rounded),
              title: Text(context.tr(TranslationKeys.browserCopyLink)),
              onTap: () async {
                Navigator.of(sheet).pop();
                await Clipboard.setData(ClipboardData(text: url));
                if (mounted) {
                  context.showSnack(context.tr(TranslationKeys.linkCopied));
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.add_to_queue_rounded),
              title: Text(context.tr(TranslationKeys.browserCreateRoom)),
              onTap: () {
                Navigator.of(sheet).pop();
                final file = Uri.tryParse(
                  url,
                )?.pathSegments.where((s) => s.isNotEmpty).lastOrNull;
                _useVideo(url, file, title: title);
              },
            ),
            ListTile(
              leading: const Icon(Icons.open_in_browser_rounded),
              title: Text(context.tr(TranslationKeys.browserOpenLink)),
              onTap: () {
                Navigator.of(sheet).pop();
                _open(url);
              },
            ),
          ],
        ),
      ),
    );
  }

  static final _videoExt = RegExp(
    r'\.(mp4|mkv|webm|m3u8|mov|avi|m4v|ts)(\?|$)',
    caseSensitive: false,
  );

  /// Runs [_collectLinksJs] and returns the links with real addresses.
  Future<List<_PageLink>> _pageLinks() async {
    final c = _controller;
    if (c == null) return const [];
    try {
      Object? result = await c.runJavaScriptReturningResult(_collectLinksJs);
      // Android hands the JSON string back quoted; iOS hands it back raw.
      if (result is String && result.startsWith('"')) {
        result = jsonDecode(result);
      }
      final list = jsonDecode('$result') as List;
      await AdBlock.load();
      return [
        for (final e in list.whereType<Map>())
          _PageLink(
            _realAddress('${e['u'] ?? ''}'),
            '${e['t'] ?? ''}',
            '${e['w'] ?? ''}',
            '${e['k'] ?? 'a'}',
          ),
        // Ad links are left out of the list.
      ].where((l) => !AdBlock.isAdUrl(l.url)).toList();
    } catch (_) {
      return const [];
    }
  }

  /// The links list: every link of the page with the element holding it, so
  /// the user picks the one to open instead of tapping through ads.
  Future<void> _showLinks() async {
    final links = await _pageLinks();
    if (!mounted) return;
    final filter = TextEditingController();
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, setSheet) {
          final q = filter.text.trim().toLowerCase();
          final shown = q.isEmpty
              ? links
              : links
                    .where(
                      (l) => '${l.text} ${l.url} ${l.holder}'
                          .toLowerCase()
                          .contains(q),
                    )
                    .toList();
          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(sheet).bottom,
            ),
            child: SafeArea(
              child: SizedBox(
                height: MediaQuery.sizeOf(sheet).height * 0.75,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: TextField(
                        controller: filter,
                        onChanged: (_) => setSheet(() {}),
                        decoration: InputDecoration(
                          isDense: true,
                          prefixIcon: const Icon(Icons.search_rounded),
                          hintText:
                              '${context.tr(TranslationKeys.browserLinksFilter)}'
                              ' (${links.length})',
                        ),
                      ),
                    ),
                    Expanded(
                      child: shown.isEmpty
                          ? Center(
                              child: Text(
                                context.tr(TranslationKeys.browserLinksEmpty),
                              ),
                            )
                          : ListView.builder(
                              itemCount: shown.length,
                              itemBuilder: (_, i) {
                                final l = shown[i];
                                final video =
                                    l.kind == 'video' ||
                                    _videoExt.hasMatch(l.url);
                                return ListTile(
                                  dense: true,
                                  leading: Icon(
                                    video
                                        ? Icons.movie_outlined
                                        : l.kind == 'iframe'
                                        ? Icons.web_asset_rounded
                                        : l.kind == 'data'
                                        ? Icons.smart_button_outlined
                                        : Icons.link_rounded,
                                    color: video ? Colors.amber : null,
                                  ),
                                  title: Text(
                                    l.text.isEmpty ? l.url : l.text,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    '${l.holder}\n${l.url}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  isThreeLine: true,
                                  onTap: () {
                                    Navigator.of(sheet).pop();
                                    _linkActions(
                                      l.url,
                                      title: l.text.isEmpty ? null : l.text,
                                    );
                                  },
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    filter.dispose();
  }

  /// Opens [input] (an address, or words to search) through the proxy.
  void _open(String input) {
    final uri = Uri.parse('${AppConfig.baseUrl}/browse/start').replace(
      queryParameters: {'key': Endpoints.browseKey, 'url': input.trim()},
    );
    _controller?.loadRequest(uri);
  }

  /// Proxied url → the real site address shown in the bar.
  String _realAddress(String proxied) {
    final uri = Uri.tryParse(proxied);
    if (uri == null || !uri.path.startsWith(_proxyPrefix)) return proxied;
    final rest = proxied.substring(
      proxied.indexOf(_proxyPrefix) + _proxyPrefix.length,
    );
    final slash = rest.indexOf('/');
    if (slash < 0) return proxied;
    return '${rest.substring(0, slash)}://${rest.substring(slash + 1)}';
  }

  void _onUrl(String? url) {
    if (url == null || !mounted || _addressFocus.hasFocus) return;
    final real = _realAddress(url);
    if (real.contains('/browse/start') || real.contains('/browse/video')) {
      return;
    }
    if (real != _currentUrl) setState(() => _currentUrl = real);
    String shown = real;
    try {
      shown = Uri.decodeFull(real);
    } catch (_) {}
    _address.text = shown;
  }

  Future<void> _refreshNav() async {
    final c = _controller;
    if (c == null) return;
    final back = await c.canGoBack();
    final forward = await c.canGoForward();
    if (!mounted) return;
    setState(() {
      _canGoBack = back;
      _canGoForward = forward;
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return PopScope(
      // Android back walks the page history first, then leaves the browser.
      canPop: !_canGoBack,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop && controller != null && await controller.canGoBack()) {
          await controller.goBack();
          _refreshNav();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          title: _configured
              ? Row(
                  children: [
                    IconButton(
                      tooltip: context.tr(TranslationKeys.browserSavedSites),
                      icon: const Icon(Icons.bookmarks_outlined),
                      onPressed: _showSaved,
                    ),
                    Expanded(child: _addressField(context)),
                  ],
                )
              : Text(context.tr(TranslationKeys.browserTitle)),
          actions: [
            if (controller != null)
              IconButton(
                tooltip: context.tr(TranslationKeys.browserLinks),
                icon: const Icon(Icons.format_list_bulleted_rounded),
                onPressed: _currentUrl.isEmpty ? null : _showLinks,
              ),
            if (controller != null)
              IconButton(
                tooltip: context.tr(
                  _isSaved
                      ? TranslationKeys.browserRemoveSaved
                      : TranslationKeys.browserSaveSite,
                ),
                icon: Icon(
                  _isSaved ? Icons.star_rounded : Icons.star_border_rounded,
                ),
                color: _isSaved ? Colors.amber : null,
                onPressed: _currentUrl.isEmpty ? null : _toggleStar,
              ),
          ],
          bottom: _progress > 0 && _progress < 100
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(2),
                  child: LinearProgressIndicator(
                    value: _progress / 100,
                    minHeight: 2,
                  ),
                )
              : null,
        ),
        bottomNavigationBar: controller == null
            ? null
            : SafeArea(
                child: SizedBox(
                  height: 48,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      IconButton(
                        tooltip: context.tr(TranslationKeys.browserBack),
                        icon: const Icon(
                          Icons.arrow_back_ios_new_rounded,
                          size: 20,
                        ),
                        onPressed: _canGoBack
                            ? () async {
                                await controller.goBack();
                                _refreshNav();
                              }
                            : null,
                      ),
                      IconButton(
                        tooltip: context.tr(TranslationKeys.browserForward),
                        icon: const Icon(
                          Icons.arrow_forward_ios_rounded,
                          size: 20,
                        ),
                        onPressed: _canGoForward
                            ? () async {
                                await controller.goForward();
                                _refreshNav();
                              }
                            : null,
                      ),
                      IconButton(
                        tooltip: context.tr(TranslationKeys.browserReload),
                        icon: const Icon(Icons.refresh_rounded),
                        onPressed: controller.reload,
                      ),
                    ],
                  ),
                ),
              ),
        body: controller == null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    context.tr(TranslationKeys.browserNotConfigured),
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            // Sites play their videos here: no event-theme effects over it.
            : NoEffectsZone(child: WebViewWidget(controller: controller)),
      ),
    );
  }

  Widget _addressField(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 4),
      child: TextField(
        controller: _address,
        focusNode: _addressFocus,
        keyboardType: TextInputType.url,
        textInputAction: TextInputAction.go,
        autocorrect: false,
        decoration: InputDecoration(
          isDense: true,
          hintText: context.tr(TranslationKeys.browserHint),
          prefixIcon: const Icon(Icons.public_rounded, size: 20),
        ),
        onTap: () => _address.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _address.text.length,
        ),
        onSubmitted: (value) {
          _addressFocus.unfocus();
          _open(value);
        },
      ),
    );
  }
}
