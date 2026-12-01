import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '/core/config/app_config.dart';
import '/core/config/endpoints.dart';
import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';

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

  bool get _configured => Endpoints.browseKey.isNotEmpty;

  @override
  void initState() {
    super.initState();
    if (!_configured) return;
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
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
    if (real.contains('/browse/start')) return;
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
              ? _addressField(context)
              : Text(context.tr(TranslationKeys.browserTitle)),
          actions: [
            if (controller != null) ...[
              IconButton(
                tooltip: context.tr(TranslationKeys.browserBack),
                icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
                onPressed: _canGoBack
                    ? () async {
                        await controller.goBack();
                        _refreshNav();
                      }
                    : null,
              ),
              IconButton(
                tooltip: context.tr(TranslationKeys.browserForward),
                icon: const Icon(Icons.arrow_forward_ios_rounded, size: 20),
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
            : WebViewWidget(controller: controller),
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
