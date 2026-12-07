/// One Google Maps photo of a lead's venue, from `get_lead_photos`.
///
/// [url] is an ABSOLUTE, short-lived Google URL: load it straight into
/// `Image.network` and never persist it (no Hive) — it expires, and each view
/// is billed. [credit] is the photographer Google requires us to name.
class LeadPhoto {
  const LeadPhoto({
    required this.url,
    this.width,
    this.height,
    this.credit = '',
  });

  final String url;
  final int? width;
  final int? height;
  final String credit;

  /// Width over height when both are known, else null (caller picks a ratio).
  double? get aspectRatio {
    final w = width, h = height;
    if (w == null || h == null || w <= 0 || h <= 0) return null;
    return w / h;
  }

  factory LeadPhoto.fromJson(Map<String, dynamic> json) => LeadPhoto(
    url: (json['url'] ?? '').toString().trim(),
    width: _looseInt(json['width']),
    height: _looseInt(json['height']),
    credit: (json['credit'] ?? '').toString().trim(),
  );
}

/// The `get_lead_photos` envelope: up to `limit` photos, and when there are
/// none, why (`no_place_id` | `no_api_key` | `google_error`; null when Google
/// simply has no photos for the place).
class LeadPhotos {
  const LeadPhotos({this.photos = const <LeadPhoto>[], this.reason});

  final List<LeadPhoto> photos;
  final String? reason;

  static const reasonNoPlaceId = 'no_place_id';
  static const reasonNoApiKey = 'no_api_key';
  static const reasonGoogleError = 'google_error';

  /// Nothing was ever going to load (no place linked / no key configured).
  /// The screen shows nothing at all rather than a "no photos" line.
  bool get isNotConfigured =>
      reason == reasonNoPlaceId || reason == reasonNoApiKey;

  bool get isError => reason == reasonGoogleError;

  factory LeadPhotos.fromJson(Map<String, dynamic> json) {
    final raw = json['photos'];
    final photos = raw is List
        ? raw
              .whereType<Map>()
              .map((e) => LeadPhoto.fromJson(Map<String, dynamic>.from(e)))
              .where((p) => p.url.isNotEmpty)
              .toList(growable: false)
        : const <LeadPhoto>[];
    final reason = json['reason'];
    return LeadPhotos(
      photos: photos,
      reason: reason == null || reason.toString().trim().isEmpty
          ? null
          : reason.toString().trim(),
    );
  }
}

int? _looseInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim());
  return null;
}
