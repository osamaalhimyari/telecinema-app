import 'package:equatable/equatable.dart';

import '/core/errors/exceptions.dart';

/// One title the site has for a searched name, shown to the user when the
/// search is not sure which one is meant (`Dune (2021)`, `Dune Part Two (2024)`).
///
/// [url] is the title's page: a movie page (give it to `resolveEpisode`) or a
/// season page (give it to `series(url:)`).
class TopcinemaCandidate extends Equatable {
  const TopcinemaCandidate({required this.title, required this.url, required this.isSeries});

  final String title;
  final String url;
  final bool isSeries;

  @override
  List<Object?> get props => [title, url, isSeries];
}

/// The search found the name but is not sure which title is meant: the same
/// name with another year, or only titles that share its words. This is an
/// answer, not a failure: show [candidates] (best first) and go on with the
/// picked one.
///
/// It is a [ServerException] (message `topcinema_choice_needed`) so code that
/// does not know it treats it as "nothing was added", never as a result.
class TopcinemaChoiceNeeded extends ServerException {
  const TopcinemaChoiceNeeded(this.candidates) : super(key);

  static const key = 'topcinema_choice_needed';

  final List<TopcinemaCandidate> candidates;
}
