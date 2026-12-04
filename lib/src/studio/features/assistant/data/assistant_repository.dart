import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/studio_api.dart';
import '../../../core/upload/picked_file.dart';
import '../../../core/upload/upload_engine.dart';
import '../../../core/upload/upload_job.dart';
import 'assistant_models.dart';

const _p = 'jarz_social.api.studio.assistant.';

/// The POS assistant v8's timeouts for the model calls.
const interpretSendTimeout = Duration(seconds: 120);
const interpretReceiveTimeout = Duration(seconds: 150);
const confirmTimeout = Duration(seconds: 90);

/// How long a reference screenshot may take to upload before Confirm gives up.
const assistantUploadTimeout = Duration(seconds: 90);

/// The `jarz_social.api.studio.assistant.*` endpoints (phase 1). They are not
/// in the frozen contract, so they are called through the API's raw door
/// ([StudioApiCore.call]): the same Dio, session, envelope and
/// [StudioError]s as every generated method. Tests subclass this and
/// override the methods.
class StudioAssistantRepository {
  const StudioAssistantRepository([this._api]);
  final StudioApi? _api;

  Future<Map<String, dynamic>> _call(
    String fn, {
    Map<String, dynamic>? params,
    bool get = false,
    Duration? send,
    Duration? receive,
  }) async {
    final api = _api;
    if (api == null) throw StateError('No Studio API');
    // Only the model calls get longer timeouts (POS assistant v8's); every
    // other Studio call keeps the Dio's 30 s.
    final d = await api.callWith(
      '$_p$fn',
      params: params,
      get: get,
      sendTimeout: send,
      receiveTimeout: receive,
    );
    return d is Map ? Map<String, dynamic>.from(d) : <String, dynamic>{};
  }

  Future<StudioAssistantBootstrap> bootstrap({String? lang}) async =>
      StudioAssistantBootstrap.fromJson(
        await _call('bootstrap', params: {'lang': ?lang}, get: true),
      );

  /// One message: typed [text], a voice note ([audioData] base64 + mime) and
  /// up to four [photos], together. [kind] forces a mode; [thread] continues a
  /// conversation; [followUpOf] answers a card's question.
  Future<StudioAssistantResult> interpret({
    String? text,
    String? audioData,
    String? audioMime,
    List<AssistantPhoto> photos = const [],
    String? kind,
    String? thread,
    String? followUpOf,
    String? lang,
  }) async {
    final j = await _call(
      'interpret',
      params: {
        if (text != null && text.trim().isNotEmpty) 'text': text.trim(),
        'audio_data': ?audioData,
        'audio_mime': ?audioMime,
        if (photos.isNotEmpty) 'images': encodePhotos(photos),
        'kind': ?kind,
        'thread': ?thread,
        'follow_up_of': ?followUpOf,
        'lang': ?lang,
      },
      send: interpretSendTimeout,
      receive: interpretReceiveTimeout,
    );
    return _withMore(j);
  }

  StudioAssistantResult _withMore(Map<String, dynamic> j) =>
      StudioAssistantResult.fromJson(j);

  Future<StudioAssistantResult> confirm(
    String request,
    Map<String, dynamic> draft,
  ) async => StudioAssistantResult.fromJson(
    await _call(
      'confirm',
      params: {'request': request, 'draft': draft},
      send: confirmTimeout,
      receive: confirmTimeout,
    ),
  );

  Future<StudioAssistantResult> discard(String request) async =>
      StudioAssistantResult.fromJson(
        await _call('discard', params: {'request': request}),
      );

  Future<StudioAssistantResult> getRequest(String request) async =>
      StudioAssistantResult.fromJson(
        await _call('get_request', params: {'request': request}, get: true),
      );

  Future<AssistantThreadPage> threads({
    int limit = 30,
    int start = 0,
    String search = '',
  }) async => AssistantThreadPage.fromJson(
    await _call(
      'threads',
      params: {
        'limit': limit,
        'start': start,
        if (search.trim().isNotEmpty) 'search': search.trim(),
      },
      get: true,
    ),
  );

  Future<AssistantThreadDetail> getThread(String thread) async =>
      AssistantThreadDetail.fromJson(
        await _call('get_thread', params: {'thread': thread}, get: true),
      );

  /// [kind] is `day` (default) or `week` (the Sunday review).
  Future<StudioAssistantResult> briefing({
    String? date,
    String? kind,
    String? lang,
  }) async {
    final j = await _call(
      'briefing',
      params: {'date': ?date, 'kind': ?kind, 'lang': ?lang},
      get: true,
    );
    return StudioAssistantResult.fromJson({'kind': 'briefing', ...j});
  }
}

final studioAssistantRepositoryProvider = Provider<StudioAssistantRepository>(
  (ref) => StudioAssistantRepository(ref.watch(studioApiProvider)),
);

/// Uploads a reference screenshot through the existing Studio media flow
/// (`media.begin_upload` / `complete_upload`, the same engine the Library and
/// Pieces screens use, purpose `reference_image`) and returns the media id.
/// Tests override this provider.
abstract class AssistantImageUploader {
  Future<String> upload(Uint8List bytes, String mime);
}

class EngineAssistantImageUploader implements AssistantImageUploader {
  EngineAssistantImageUploader(this._ref);
  final Ref _ref;

  @override
  Future<String> upload(Uint8List bytes, String mime) async {
    final engine = _ref.read(studioUploadEngineProvider.notifier);
    final ext = mime.contains('png')
        ? 'png'
        : mime.contains('webp')
        ? 'webp'
        : 'jpg';
    final name = 'reference-${DateTime.now().millisecondsSinceEpoch}.$ext';
    final r = await engine.enqueue(
      MemoryPickedFile(
        name: name,
        bytes: bytes,
        mime: mime,
        modifiedMs: DateTime.now().millisecondsSinceEpoch,
      ),
      purpose: 'reference_image',
    );
    final job = r.job;
    if (job == null) throw StateError('upload rejected');
    final done = await engine
        .whenSettled(job.id)
        .timeout(
          assistantUploadTimeout,
          onTimeout: () async {
            // Paused (offline) or stuck: drop the job, never spin forever.
            await engine.cancel(job.id);
            throw TimeoutException('upload', assistantUploadTimeout);
          },
        );
    final id = done.media?.id;
    if (done.status != UploadStatus.done || id == null) {
      throw StateError('upload failed');
    }
    // The picture belongs to the reference now: take its row off the tray.
    await engine.cancel(job.id);
    return id;
  }
}

final assistantImageUploaderProvider = Provider<AssistantImageUploader>(
  EngineAssistantImageUploader.new,
);
