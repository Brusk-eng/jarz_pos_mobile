import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

import '../../../materials/data/models/price_sheet.dart' show absoluteFileUrl;
import '../leads_theme.dart';

/// Makes a lead's site-relative logo path (`/files/x.png`) loadable by
/// resolving it against `ERP_BASE_URL`, via the same [absoluteFileUrl] the
/// price sheets use. An absolute URL passes through untouched.
///
/// Returns '' when there is nothing loadable: no path, or a relative path with
/// no known base URL (tests, a build without `.env`). The avatar renders the
/// initials for ''.
String leadImageUrl(String? path) {
  final trimmed = path?.trim() ?? '';
  if (trimmed.isEmpty) return '';
  var base = '';
  if (dotenv.isInitialized) {
    base = dotenv.get('ERP_BASE_URL', fallback: '').trim();
  }
  final resolved = absoluteFileUrl(base, trimmed);
  return resolved.startsWith('http://') || resolved.startsWith('https://')
      ? resolved
      : '';
}

/// Up to two initials for [name]: the first letter of each of its first two
/// words, upper-cased ("Café Corniche" -> "CC", "zooba" -> "Z"). Empty for a
/// blank name.
String leadInitials(String name) {
  final words = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .take(2);
  return words.map((w) => w.characters.first.toUpperCase()).join();
}

/// A lead's brand logo in a circle, or its initials when it has no logo or
/// the logo fails to load. The initials also stand in while the logo loads,
/// so a list row never flashes empty.
class LeadLogoAvatar extends StatelessWidget {
  const LeadLogoAvatar({
    super.key,
    required this.image,
    required this.name,
    this.size = 40,
  });

  /// Site-relative (`/files/x.png`) or absolute logo URL; null/blank for none.
  final String? image;

  /// The lead's display name, for the initials fallback.
  final String name;

  /// Diameter in logical pixels.
  final double size;

  @override
  Widget build(BuildContext context) {
    final url = leadImageUrl(image);
    final fallback = _Initials(name: name, size: size);
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;

    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        color: LeadsTheme.blush,
      ),
      foregroundDecoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: LeadsTheme.line),
      ),
      child: ClipOval(
        child: url.isEmpty
            ? fallback
            : Image.network(
                url,
                key: ValueKey(url),
                width: size,
                height: size,
                fit: BoxFit.cover,
                // Decode at the size it is drawn, not the upload's size: a
                // list of 2,000 leads must not hold full-size logos in memory.
                cacheWidth: (size * dpr).round(),
                frameBuilder: (context, child, frame, sync) =>
                    sync || frame != null ? child : fallback,
                errorBuilder: (context, error, stackTrace) => fallback,
              ),
      ),
    );
  }
}

class _Initials extends StatelessWidget {
  const _Initials({required this.name, required this.size});

  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final initials = leadInitials(name);
    return Center(
      child: initials.isEmpty
          ? Icon(
              Icons.storefront_outlined,
              size: size * 0.5,
              color: LeadsTheme.deepPlum,
            )
          : Text(
              initials,
              maxLines: 1,
              overflow: TextOverflow.clip,
              // Fixed size: the initials are a graphic sized to the circle,
              // not body text, so they must not grow with the text scale.
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                fontFamily: LeadsTheme.isArabic(initials)
                    ? LeadsTheme.arabicFont
                    : LeadsTheme.bodyFont,
                fontSize: size * 0.38,
                fontWeight: FontWeight.w700,
                color: LeadsTheme.deepPlum,
                height: 1,
              ),
            ),
    );
  }
}
