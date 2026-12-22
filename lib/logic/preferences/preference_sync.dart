import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '/core/network/api_client.dart';
import '/logic/auth/auth_cubit.dart';
import '/logic/auth/auth_state.dart';
import '/logic/localization/locale_cubit.dart';
import '/logic/theme/theme_cubit.dart';

/// Keeps the language and theme on the account (`PATCH /api/auth/preferences`)
/// so they follow the user to every device and notifications arrive in the
/// user's language.
///
/// - On sign-in: the account's saved choice is applied; if it has none yet,
///   this device's choice is saved.
/// - Every change made in the app is saved while signed in.
class PreferenceSync {
  PreferenceSync(this._client, this._auth, this._locale, this._theme);

  final ApiClient _client;
  final AuthCubit _auth;
  final LocaleCubit _locale;
  final ThemeCubit _theme;

  final _subs = <StreamSubscription<dynamic>>[];
  int? _adoptedFor;
  String? _savedLang;
  String? _savedTheme;

  void start() {
    _subs
      ..add(_auth.stream.listen(_onAuth))
      ..add(_locale.stream.listen((s) => _save(lang: s.locale.languageCode)))
      ..add(_theme.stream.listen((s) => _save(theme: _themeName(s.mode))));
    _onAuth(_auth.state);
  }

  static String? _themeName(ThemeMode mode) => switch (mode) {
    ThemeMode.dark => 'dark',
    ThemeMode.light => 'light',
    ThemeMode.system => null,
  };

  void _onAuth(AuthState s) {
    final user = s.user;
    if (!s.isSignedIn || user == null) {
      _adoptedFor = null;
      return;
    }
    if (_adoptedFor == user.id) return;
    _adoptedFor = user.id;

    _savedLang = user.lang;
    _savedTheme = user.theme;
    if (user.lang == 'en' || user.lang == 'ar') {
      _locale.setLocale(Locale(user.lang!));
    } else {
      _save(lang: _locale.state.locale.languageCode);
    }
    if (user.theme == 'dark' || user.theme == 'light') {
      _theme.setMode(user.theme == 'light' ? ThemeMode.light : ThemeMode.dark);
    } else {
      _save(theme: _themeName(_theme.state.mode));
    }
  }

  Future<void> _save({String? lang, String? theme}) async {
    if (!_auth.state.isSignedIn) return;
    final data = <String, dynamic>{};
    if (lang != null && lang != _savedLang) data['lang'] = lang;
    if (theme != null && theme != _savedTheme) data['theme'] = theme;
    if (data.isEmpty) return;
    if (data.containsKey('lang')) _savedLang = lang;
    if (data.containsKey('theme')) _savedTheme = theme;
    try {
      await _client.patch('/auth/preferences', data: data);
    } catch (_) {
      // Saved again on the next change; never blocks the UI.
    }
  }

  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
  }
}
