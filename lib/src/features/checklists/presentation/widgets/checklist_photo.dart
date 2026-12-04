import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../../tasks/data/tasks_repository.dart' show taskAttachmentMaxBytes;
import '../../state/checklist_providers.dart';

/// A checkpoint photo taken on the device, ready to send.
typedef ChecklistPhoto = ({String filename, Uint8List bytes});

/// Image types the server accepts for a checkpoint photo.
const kChecklistPhotoExtensions = {'jpg', 'jpeg', 'png', 'webp', 'heic'};

/// [name] with an extension the server accepts: a camera file without one
/// (or with an odd one) is sent as a JPEG, which is what the picker writes.
String checklistPhotoFilename(String name) {
  final trimmed = name.trim();
  final dot = trimmed.lastIndexOf('.');
  if (dot > 0 && dot < trimmed.length - 1) {
    final ext = trimmed.substring(dot + 1).toLowerCase();
    if (kChecklistPhotoExtensions.contains(ext)) return trimmed;
  }
  return 'checkpoint.jpg';
}

/// Opens the CAMERA straight away (no "camera / gallery / file" chooser: a
/// checkpoint photo is proof of the thing in front of you). Where there is no
/// camera (a desktop browser), the gallery is offered instead.
///
/// Same compression and limits as Task Board attachments: a phone photo is
/// 5-12 MB, this keeps it readable and well under the server's 10 MB.
Future<ChecklistPhoto?> pickChecklistPhoto(BuildContext context) async {
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.of(context);
  final picker = ImagePicker();
  XFile? image;
  try {
    image = await picker.pickImage(
      source: ImageSource.camera,
      preferredCameraDevice: CameraDevice.rear,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 75,
    );
  } catch (_) {
    try {
      image = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 75,
      );
    } catch (_) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.checklistCameraUnavailable)),
      );
      return null;
    }
  }
  if (image == null) return null;
  final bytes = await image.readAsBytes();
  if (bytes.isEmpty) {
    messenger.showSnackBar(SnackBar(content: Text(l10n.tasksFileEmpty)));
    return null;
  }
  if (bytes.length > taskAttachmentMaxBytes) {
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.tasksErrorFileTooLarge)),
    );
    return null;
  }
  return (filename: checklistPhotoFilename(image.name), bytes: bytes);
}

/// The item's photo from the server, fitted to [height]. Tap to zoom.
class ChecklistPhotoView extends ConsumerWidget {
  final String itemName;
  final double height;
  final double? width;
  final BoxFit fit;

  const ChecklistPhotoView({
    super.key,
    required this.itemName,
    this.height = 220,
    this.width,
    this.fit = BoxFit.cover,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bytes = ref.watch(checklistPhotoBytesProvider(itemName));
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: bytes.hasValue
            ? () => showChecklistPhotoDialog(context, bytes.value!)
            : null,
        child: SizedBox(
          height: height,
          width: width ?? double.infinity,
          child: bytes.when(
            loading: () => const Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
            error: (_, _) => const Icon(Icons.broken_image_outlined),
            data: (data) => Image.memory(
              data,
              fit: fit,
              cacheWidth: width == null ? null : (width! * 2).round(),
              errorBuilder: (_, _, _) =>
                  const Icon(Icons.broken_image_outlined),
            ),
          ),
        ),
      ),
    );
  }
}

/// Full-screen zoomable view of photo [bytes] (taken or downloaded).
Future<void> showChecklistPhotoDialog(BuildContext context, Uint8List bytes) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => Dialog(
      insetPadding: const EdgeInsets.all(12),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          InteractiveViewer(
            maxScale: 5,
            child: Image.memory(bytes, fit: BoxFit.contain),
          ),
          PositionedDirectional(
            top: 4,
            end: 4,
            child: IconButton.filledTonal(
              tooltip: context.l10n.commonClose,
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.of(dialogContext).pop(),
            ),
          ),
        ],
      ),
    ),
  );
}
