import 'package:equatable/equatable.dart';

/// One mirror the viewer can pick between, from `GET /api/topcinema/hosts`.
///
/// The list is admin-managed on the server rather than compiled into the app:
/// the site rotates its serving subdomain every few weeks, and a hardcoded list
/// meant the feature stayed broken until everyone updated.
class TopcinemaHost extends Equatable {
  const TopcinemaHost({required this.id, required this.url, this.label});

  final int id;

  /// Base url, passed back as `host` to pin the search to this mirror.
  final String url;

  /// Optional admin-set name; the picker numbers the entry when absent.
  final String? label;

  factory TopcinemaHost.fromJson(Map<String, dynamic> json) => TopcinemaHost(
    id: (json['id'] is num) ? (json['id'] as num).toInt() : 0,
    url: json['url']?.toString() ?? '',
    label: (json['label'] as String?)?.trim().isEmpty ?? true
        ? null
        : json['label'].toString().trim(),
  );

  @override
  List<Object?> get props => [id, url, label];
}
