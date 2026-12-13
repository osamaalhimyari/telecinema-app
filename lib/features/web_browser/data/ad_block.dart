import 'package:flutter/services.dart' show rootBundle;

/// The in-app browser's ad list: `assets/adblock/hosts.txt`, one host per
/// line (`#` comments). A host also covers its subdomains: `doubleclick.net`
/// blocks `ad.doubleclick.net`. The server holds the same list and drops the
/// requests; here it hides ad links from the links list and stops the page
/// from being sent to an ad site.
class AdBlock {
  AdBlock._();

  static Set<String>? _hosts;
  static Future<void>? _loading;

  /// Reads the list once. Safe to call again.
  static Future<void> load() => _loading ??= _read();

  static Future<void> _read() async {
    try {
      _hosts = parse(await rootBundle.loadString('assets/adblock/hosts.txt'));
    } catch (_) {
      _hosts = <String>{};
    }
  }

  /// The hosts in a list file.
  static Set<String> parse(String text) {
    final hosts = <String>{};
    for (final line in text.split('\n')) {
      final h = line.split('#').first.trim().toLowerCase();
      if (h.contains('.')) hosts.add(h);
    }
    return hosts;
  }

  /// True when [host] or one of its parent domains is in [list] (the bundled
  /// list when omitted).
  static bool isAdHost(String host, [Set<String>? list]) {
    list ??= _hosts;
    if (list == null || list.isEmpty) return false;
    final labels = host.toLowerCase().split('.').where((l) => l.isNotEmpty).toList();
    // Whole host first, then each parent: a.b.example.com → b.example.com → example.com.
    for (var i = 0; i < labels.length - 1; i++) {
      if (list.contains(labels.sublist(i).join('.'))) return true;
    }
    return false;
  }

  /// True when [url] points at a listed host.
  static bool isAdUrl(String url) {
    final host = Uri.tryParse(url)?.host ?? '';
    return host.isNotEmpty && isAdHost(host);
  }
}
