import 'dart:math' as math;

import 'entities/imdb_similar_result.dart';
import 'entities/imdb_title_card.dart';

/// Re-ranks IMDb's similar list for one title. Pure and deterministic.
///
/// Each candidate gets a score out of 105, best first:
///  * shared genres — up to 50 (share of the current title's genres it has)
///  * shared top-billed actors — up to 25 (3 or more shared = full marks)
///  * closeness of rating — up to 15 (0 once 5 or more points apart)
///  * its own rating — up to 10
///  * same kind (series vs movie) — 5
/// Equal scores keep IMDb's original order.
List<ImdbTitleCard> rankSimilarTitles({
  required List<String> genres,
  required Set<String> castIds,
  required double? rating,
  required bool isSeries,
  required List<ImdbSimilarCandidate> candidates,
}) {
  final wanted = genres.map((g) => g.toLowerCase()).toSet();
  final scored = <({int index, double score, ImdbTitleCard card})>[];
  for (var i = 0; i < candidates.length; i++) {
    scored.add((
      index: i,
      score: similarityScore(
        wanted: wanted,
        castIds: castIds,
        rating: rating,
        isSeries: isSeries,
        candidate: candidates[i],
      ),
      card: candidates[i].card,
    ));
  }
  scored.sort((a, b) {
    final byScore = b.score.compareTo(a.score);
    return byScore != 0 ? byScore : a.index.compareTo(b.index);
  });
  return [for (final s in scored) s.card];
}

/// The score [rankSimilarTitles] sorts by. [wanted] is the current title's
/// genres, lower-cased.
double similarityScore({
  required Set<String> wanted,
  required Set<String> castIds,
  required double? rating,
  required bool isSeries,
  required ImdbSimilarCandidate candidate,
}) {
  final card = candidate.card;

  var genreScore = 0.0;
  if (wanted.isNotEmpty) {
    final shared = card.genres.map((g) => g.toLowerCase()).toSet().intersection(wanted).length;
    genreScore = 50 * shared / wanted.length;
  }

  final sharedCast = candidate.castIds.intersection(castIds).length;
  final castScore = 25 * math.min(sharedCast, 3) / 3;

  var closeness = 0.0;
  if (rating != null && card.rating != null) {
    closeness = 15 * (1 - math.min((card.rating! - rating).abs(), 5) / 5);
  }

  final ratingScore = card.rating ?? 0;
  final kindScore = card.isSeries == isSeries ? 5 : 0;

  return genreScore + castScore + closeness + ratingScore + kindScore;
}
