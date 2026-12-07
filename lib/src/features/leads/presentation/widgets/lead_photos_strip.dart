import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/lead_photo.dart';
import '../../state/lead_photos_provider.dart';
import '../leads_theme.dart';

// The strip's few strings are inline (English/Arabic by locale) rather than in
// the .arb files: an .arb edit regenerates the localisation package and forces
// a full APK, while this stays a Shorebird-patchable Dart change.
bool _isArabic(BuildContext context) =>
    Localizations.maybeLocaleOf(context)?.languageCode == 'ar';

String _noPhotosLabel(BuildContext context) =>
    _isArabic(context) ? 'لا توجد صور' : 'No photos';

String _unavailableLabel(BuildContext context) => _isArabic(context)
    ? 'الصور غير متاحة الآن'
    : 'Photos unavailable right now';

String _photoSemantics(BuildContext context) =>
    _isArabic(context) ? 'صورة المكان' : 'Venue photo';

/// The attribution Google requires beside every Places photo. "Google Maps"
/// stays in Latin script in both languages: it is the attributed brand.
String leadPhotoAttribution(BuildContext context, String credit) {
  final c = credit.trim();
  if (_isArabic(context)) {
    return c.isEmpty ? 'صورة: Google Maps' : 'صورة: $c · Google Maps';
  }
  return c.isEmpty ? 'Photo: Google Maps' : 'Photo: $c · Google Maps';
}

/// A horizontal, swipeable strip of the lead's Google Maps photos (up to two),
/// for the lead detail screen only — each fetch is billed, so the list never
/// shows these.
///
/// Renders nothing when the lead has no linked place (or the server has no
/// key configured), a quiet line when Google has no photos or failed, and a
/// placeholder while loading. The strip brings its own top spacing, so it
/// takes no room at all when it renders nothing.
class LeadPhotosStrip extends ConsumerWidget {
  const LeadPhotosStrip({
    super.key,
    required this.leadName,
    required this.placeId,
  });

  final String leadName;

  /// The lead's Google place. Null/blank means nothing to look up, so the
  /// strip skips the (billed) request entirely.
  final String? placeId;

  static const double photoHeight = 150;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if ((placeId ?? '').trim().isEmpty) return const SizedBox.shrink();

    final async = ref.watch(leadPhotosProvider(leadName));
    return async.when(
      skipLoadingOnRefresh: true,
      loading: () => const Padding(
        padding: EdgeInsets.only(top: 12),
        child: _LoadingPlaceholder(height: photoHeight),
      ),
      error: (_, _) => _QuietLine(text: _unavailableLabel(context)),
      data: (result) {
        if (result.photos.isEmpty) {
          if (result.isNotConfigured) return const SizedBox.shrink();
          return _QuietLine(
            text: result.isError
                ? _unavailableLabel(context)
                : _noPhotosLabel(context),
          );
        }
        return Padding(
          padding: const EdgeInsets.only(top: 12),
          child: _PhotoRow(photos: result.photos.take(2).toList()),
        );
      },
    );
  }
}

class _PhotoRow extends StatelessWidget {
  const _PhotoRow({required this.photos});

  final List<LeadPhoto> photos;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 360.0;
        // One photo fills the row; two leave the second peeking so the row
        // reads as swipeable on a phone.
        final width = photos.length == 1
            ? available
            : (available * 0.78).clamp(160.0, 320.0);
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < photos.length; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                SizedBox(
                  width: width,
                  child: _PhotoTile(photo: photos[i]),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _PhotoTile extends StatelessWidget {
  const _PhotoTile({required this.photo});

  final LeadPhoto photo;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          label: _photoSemantics(context),
          child: GestureDetector(
            onTap: () => _openPhoto(context, photo),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                height: LeadPhotosStrip.photoHeight,
                width: double.infinity,
                child: Image.network(
                  photo.url,
                  fit: BoxFit.cover,
                  frameBuilder: (context, child, frame, sync) =>
                      sync || frame != null
                      ? child
                      : const _LoadingPlaceholder(
                          height: LeadPhotosStrip.photoHeight,
                        ),
                  errorBuilder: (context, error, stackTrace) =>
                      const _BrokenPhoto(),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          leadPhotoAttribution(context, photo.credit),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: LeadsTheme.bodyMuted.copyWith(fontSize: 11),
        ),
      ],
    );
  }
}

/// Opens the photo full-screen with pinch-zoom, attribution kept underneath.
Future<void> _openPhoto(BuildContext context, LeadPhoto photo) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black87,
    builder: (dialogContext) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: InteractiveViewer(
              minScale: 1,
              maxScale: 4,
              child: Image.network(
                photo.url,
                fit: BoxFit.contain,
                errorBuilder: (context, error, stackTrace) =>
                    const _BrokenPhoto(),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  leadPhotoAttribution(dialogContext, photo.credit),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ),
              IconButton(
                tooltip: MaterialLocalizations.of(
                  dialogContext,
                ).closeButtonTooltip,
                icon: const Icon(Icons.close, color: Colors.white),
                onPressed: () => Navigator.of(dialogContext).pop(),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _LoadingPlaceholder extends StatelessWidget {
  const _LoadingPlaceholder({required this.height});

  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('lead-photos-loading'),
      height: height,
      decoration: BoxDecoration(
        color: LeadsTheme.line.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
      ),
      alignment: Alignment.center,
      child: const Icon(
        Icons.photo_outlined,
        color: LeadsTheme.muted,
        size: 28,
      ),
    );
  }
}

class _BrokenPhoto extends StatelessWidget {
  const _BrokenPhoto();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: LeadsTheme.line.withValues(alpha: 0.6),
      alignment: Alignment.center,
      child: const Icon(
        Icons.broken_image_outlined,
        color: LeadsTheme.muted,
        size: 28,
      ),
    );
  }
}

class _QuietLine extends StatelessWidget {
  const _QuietLine({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          const Icon(
            Icons.photo_library_outlined,
            size: 16,
            color: LeadsTheme.muted,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: LeadsTheme.bodyMuted.copyWith(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
