/// What Moby may do for the user. The list is fixed here: the model can only
/// name one of these ids with a value, and [MobyAction.parse] drops anything
/// else. Nothing in this list deletes, leaves, signs out or changes a setting.
/// An action marked [onlyWhereOffered] exists only on the page that offers it
/// to a user who is allowed to do it (see [MobyContext.offered]).
enum MobyActionId {
  openDownloads('open_downloads'),
  openSettings('open_settings'),
  openPublicGroups('open_public_groups'),
  openFavorites('open_favorites'),
  openBrowse('open_browse'),
  openLiveTv('open_live_tv'),
  openJoinGroup('open_join_group'),
  searchBrowse('search_browse', takesValue: true),
  createGroup('create_group', takesValue: true, needsConfirmation: true),
  downloadLink('download_link', takesValue: true, needsConfirmation: true),

  /// Inside a room, for a viewer with the "take everyone" privilege: opens
  /// the room list, which asks before anyone is moved.
  takeEveryone('take_everyone', onlyWhereOffered: true);

  const MobyActionId(
    this.wire, {
    this.takesValue = false,
    this.needsConfirmation = false,
    this.onlyWhereOffered = false,
  });

  /// The id as the model writes it.
  final String wire;

  /// True when the action carries one text value (a title, a name, a link).
  final bool takesValue;

  /// True when the action creates or changes something: the user must agree
  /// first. Decided here, never by what the model answers.
  final bool needsConfirmation;

  /// True when the action is accepted only on a page that offers it.
  final bool onlyWhereOffered;
}

/// One checked action: an id from the fixed list and, when the id takes one,
/// a value that passed that id's checks. Only [parse] makes one from a model
/// answer.
class MobyAction {
  const MobyAction._(this.id, [this.value]);

  final MobyActionId id;
  final String? value;

  bool get needsConfirmation => id.needsConfirmation;

  /// Longest title searched for (longer texts are requests, not titles).
  static const maxTitleChars = 60;

  /// Longest group name (the same limit as the New group dialog).
  static const maxGroupNameChars = 60;

  /// Longest link accepted.
  static const maxLinkChars = 300;

  /// Sites the Downloads page is opened for; a subdomain (www., m., vm.) is
  /// accepted too.
  static const downloadHosts = {
    'youtube.com',
    'youtu.be',
    'instagram.com',
    'tiktok.com',
    'facebook.com',
    'fb.watch',
    'x.com',
    'twitter.com',
  };

  /// The lines of the model's instructions that list the actions.
  static const promptList =
      'open_downloads (opens Downloads), open_settings (opens Settings), open_public_groups (opens Public groups), '
      'open_favorites (opens the Favorites tab), open_browse (opens the Browse tab), open_live_tv (opens Live TV), '
      'open_join_group (opens the Join a group box), '
      'search_browse (value: a movie or series title to search in Browse), '
      'create_group (value: the group name the user gave), '
      'download_link (value: the link the user wrote, copied exactly), '
      'take_everyone (opens the list of rooms to take everyone in this room to another room; only inside a room, '
      'and only when the screen lines say the user may take everyone to another room)';

  /// The action in the model's answer ([json] is the value of its `action`
  /// key), or null when it names no action, an id outside the list, extra
  /// keys, or a value that fails the checks. [question] is what the user
  /// typed: a link is accepted only when the user wrote it there. [offered]
  /// are the page's own actions the user is allowed to use right now.
  static MobyAction? parse(Object? json, {required String question, Set<MobyActionId> offered = const {}}) {
    if (json is! Map) return null;
    // Only these two keys exist; "confirmed", "auto" and the like void it.
    if (json.keys.any((k) => k != 'id' && k != 'value')) return null;
    final wire = json['id'];
    if (wire is! String) return null;
    final id = MobyActionId.values.where((a) => a.wire == wire).firstOrNull;
    if (id == null) return null;
    if (id.onlyWhereOffered && !offered.contains(id)) return null;
    final raw = json['value'];
    if (!id.takesValue) return raw == null || raw == '' ? MobyAction._(id) : null;
    if (raw is! String) return null;
    final value = switch (id) {
      MobyActionId.searchBrowse => _plainText(raw, maxTitleChars),
      MobyActionId.createGroup => _plainText(raw, maxGroupNameChars),
      MobyActionId.downloadLink => _link(raw, question),
      _ => null,
    };
    return value == null ? null : MobyAction._(id, value);
  }

  static final _control = RegExp(r'[\x00-\x1F\x7F\u200B-\u200F\u202A-\u202E\u2066-\u2069]');
  static final _markup = RegExp(r'[<>`{}\[\]\\|*]');
  static final _linkLike = RegExp(r'://|www\.|\b[\w-]+\.(?:com|net|org|io|tv|to|cc|me|xyz|site|online|app|ru|co)\b', caseSensitive: false);

  /// A short one-line name: no line breaks or hidden characters, no markup,
  /// no links. Refused (not repaired) when it has any.
  static String? _plainText(String raw, int max) {
    final text = raw.trim();
    if (text.isEmpty || text.length > max) return null;
    if (_control.hasMatch(text) || _markup.hasMatch(text) || _linkLike.hasMatch(text)) return null;
    return text.replaceAll(RegExp(r'\s+'), ' ');
  }

  /// An https link to one of [downloadHosts] that the user wrote in
  /// [question].
  static String? _link(String raw, String question) {
    final url = raw.trim();
    if (url.isEmpty || url.length > maxLinkChars) return null;
    if (_control.hasMatch(url) || RegExp(r'''[\s<>"'`\\]''').hasMatch(url)) return null;
    if (!question.contains(url)) return null;
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.userInfo.isNotEmpty || uri.hasPort) return null;
    final host = uri.host.toLowerCase();
    if (!downloadHosts.any((h) => host == h || host.endsWith('.$h'))) return null;
    return url;
  }

  @override
  bool operator ==(Object other) => other is MobyAction && other.id == id && other.value == value;

  @override
  int get hashCode => Object.hash(id, value);

  @override
  String toString() => 'MobyAction(${id.wire}${value == null ? '' : ', $value'})';
}

/// Moby's answer in the helper: text to show and, sometimes, one action the
/// app offers to do.
class MobyHelp {
  const MobyHelp(this.text, [this.action]);
  final String text;
  final MobyAction? action;
}

/// Runs a [MobyAction] on this phone. An action that changes something goes
/// through [confirm] first, and runs only when the user agreed there.
class MobyActionRunner {
  const MobyActionRunner({required this.confirm, required this.perform});

  /// Asks the user to agree to [action]; true only when they tapped yes.
  final Future<bool> Function(MobyAction action) confirm;

  /// Does [action] in the app.
  final Future<void> Function(MobyAction action) perform;

  /// True when the action ran.
  Future<bool> run(MobyAction action) async {
    if (action.needsConfirmation && !await confirm(action)) return false;
    await perform(action);
    return true;
  }
}
