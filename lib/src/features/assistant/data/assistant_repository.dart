import 'dart:convert';
import 'dart:ui' show PlatformDispatcher;

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/api_endpoints.dart';
import '../../../core/localization/locale_notifier.dart';
import '../../../core/network/dio_provider.dart';
import 'assistant_models.dart';

/// `jarz_pos.api.assistant.search_refs` (Release 2). Kept here until it moves
/// next to the other assistant paths in `ApiEndpoints`.
const assistantSearchRefsPath =
    '/api/method/jarz_pos.api.assistant.search_refs';

/// `jarz_pos.api.assistant.get_request` and `.briefing` (Version 3).
const assistantGetRequestPath =
    '/api/method/jarz_pos.api.assistant.get_request';
const assistantBriefingPath = '/api/method/jarz_pos.api.assistant.briefing';

/// `jarz_pos.api.assistant.threads` / `.get_thread` (v8 conversations).
const assistantThreadsPath = '/api/method/jarz_pos.api.assistant.threads';
const assistantGetThreadPath = '/api/method/jarz_pos.api.assistant.get_thread';

final assistantRepositoryProvider = Provider<AssistantRepository>((ref) {
  final dio = ref.watch(dioProvider);
  return AssistantRepository(
    dio,
    // The app's own language (its chosen locale, else the phone's): the server
    // answers in the language of the person's words and uses this only when
    // there are none (a photo alone, the Briefing button).
    languageCode: () =>
        ref.read(localeNotifierProvider)?.languageCode ??
        PlatformDispatcher.instance.locale.languageCode,
  );
});

/// Talks to `jarz_pos.api.assistant.*`. Every call is excluded from offline
/// replay (`kOfflineReplayExcludedPrefixes`): a failure must surface, never be
/// re-sent later behind the user's back.
class AssistantRepository {
  AssistantRepository(this._dio, {String? Function()? languageCode})
    : _languageCode = languageCode;

  final Dio _dio;
  final String? Function()? _languageCode;

  /// `en` / `ar` for the app's language, else null (the server then falls back
  /// to the user's profile language, then Arabic).
  String? get lang => normalizeAssistantLang(_languageCode?.call());

  /// Transcription + a model call, and an invoice photo upload: well past the
  /// app's default receive timeout.
  static const interpretReceiveTimeout = Duration(seconds: 150);

  /// Up to ~14 MB of base64 audio on a slow branch connection.
  static const interpretSendTimeout = Duration(seconds: 120);

  /// Posting a purchase invoice / reconciliation in-process.
  static const confirmTimeout = Duration(seconds: 90);

  /// The `message` payload, or the bare body when it is not enveloped.
  dynamic _payload(Response response) {
    final data = response.data;
    if (data is Map && data.containsKey('message')) return data['message'];
    return data;
  }

  Map<String, dynamic> _map(Response response) {
    final payload = _payload(response);
    if (payload is Map<String, dynamic>) return payload;
    if (payload is Map) return Map<String, dynamic>.from(payload);
    return const <String, dynamic>{};
  }

  Future<AssistantBootstrap> bootstrap() async {
    final response = await _dio.get(ApiEndpoints.assistantBootstrap);
    return AssistantBootstrap.fromJson(_map(response));
  }

  /// [audioData] / [imageData] are base64 (no data: prefix).
  Future<AssistantInterpretResult> interpret({
    String? text,
    String? audioData,
    String? audioMime,
    String? imageData,
    String? imageMime,
    String? kind,
    String? posProfile,
    String? followUpOf,
    String? thread,
    List<AssistantImageInput>? images,
  }) async {
    final response = await _dio.post(
      ApiEndpoints.assistantInterpret,
      data: buildInterpretPayload(
        text: text,
        audioData: audioData,
        audioMime: audioMime,
        imageData: imageData,
        imageMime: imageMime,
        kind: kind,
        posProfile: posProfile,
        followUpOf: followUpOf,
        thread: thread,
        images: images,
        lang: lang,
      ),
      options: Options(
        receiveTimeout: interpretReceiveTimeout,
        sendTimeout: interpretSendTimeout,
      ),
    );
    return AssistantInterpretResult.fromJson(_map(response));
  }

  /// One of the caller's own requests, in the shape `interpret` returns: the
  /// WhatsApp deep link opens the app on it.
  Future<AssistantInterpretResult> getRequest(String request) async {
    final response = await _dio.get(
      assistantGetRequestPath,
      queryParameters: {'request': request, if (lang != null) 'lang': lang},
    );
    return AssistantInterpretResult.fromJson(_map(response));
  }

  /// The caller's conversations, newest activity first (v8).
  Future<AssistantThreadPage> threads({
    int limit = 30,
    int start = 0,
    String search = '',
  }) async {
    final response = await _dio.get(
      assistantThreadsPath,
      queryParameters: {
        'limit': limit,
        'start': start,
        if (search.trim().isNotEmpty) 'search': search.trim(),
      },
    );
    return AssistantThreadPage.fromJson(_map(response));
  }

  /// Every turn of one of the caller's conversations (v8).
  Future<AssistantThreadDetail> getThread(String thread) async {
    final response = await _dio.get(
      assistantGetThreadPath,
      queryParameters: {'thread': thread},
    );
    return AssistantThreadDetail.fromJson(_map(response));
  }

  /// The morning briefing (sections the user may see, plus a sentence to read).
  Future<AssistantBriefing> briefing() async {
    final response = await _dio.get(
      assistantBriefingPath,
      queryParameters: {if (lang != null) 'lang': lang},
      options: Options(receiveTimeout: interpretReceiveTimeout),
    );
    return AssistantBriefing.fromJson(_map(response));
  }

  Future<AssistantConfirmResult> confirm({
    required String request,
    required AssistantDraft draft,
  }) async {
    final response = await _dio.post(
      ApiEndpoints.assistantConfirm,
      data: buildConfirmPayload(request: request, draft: draft),
      options: Options(
        receiveTimeout: confirmTimeout,
        sendTimeout: confirmTimeout,
      ),
    );
    return AssistantConfirmResult.fromJson(_map(response));
  }

  /// Item search for the pickers (G2), scoped by the card's [kind].
  Future<List<AssistantItemHit>> searchItems({
    String query = '',
    String? kind,
    String? posProfile,
  }) async {
    final response = await _dio.get(
      ApiEndpoints.assistantSearchItems,
      queryParameters: buildSearchItemsParams(
        query: query,
        kind: kind,
        posProfile: posProfile,
      ),
    );
    final items = _map(response)['items'];
    if (items is! List) return const [];
    return [
      for (final row in items)
        if (row is Map)
          AssistantItemHit.fromJson(Map<String, dynamic>.from(row)),
    ].where((hit) => hit.itemCode.isNotEmpty).toList();
  }

  /// Reference search for the Release 2 cards: `kind` is one of `recurring`,
  /// `employee`, `party`, `user`, `invoice`, `label`, `shift_type`. Each is
  /// gated server-side like the draft kind that uses it.
  Future<List<AssistantRefHit>> searchRefs({
    required String kind,
    String query = '',
    int limit = 20,
  }) async {
    final response = await _dio.get(
      assistantSearchRefsPath,
      queryParameters: {'kind': kind, 'query': query.trim(), 'limit': limit},
    );
    final results = _map(response)['results'];
    if (results is! List) return const [];
    return [
      for (final row in results)
        if (row is Map)
          AssistantRefHit.fromJson(Map<String, dynamic>.from(row)),
    ].where((hit) => hit.value.isNotEmpty).toList();
  }

  Future<void> discard(String request) async {
    await _dio.post(ApiEndpoints.assistantDiscard, data: {'request': request});
  }
}

/// The interpret body: only the fields that are set.
Map<String, dynamic> buildInterpretPayload({
  String? text,
  String? audioData,
  String? audioMime,
  String? imageData,
  String? imageMime,
  String? kind,
  String? posProfile,
  String? followUpOf,
  String? thread,
  List<AssistantImageInput>? images,
  String? lang,
}) {
  final trimmed = text?.trim() ?? '';
  return {
    if (trimmed.isNotEmpty) 'text': trimmed,
    if (audioData != null && audioData.isNotEmpty) ...{
      'audio_data': audioData,
      'audio_mime': audioMime,
    },
    if (imageData != null && imageData.isNotEmpty) ...{
      'image_data': imageData,
      'image_mime': imageMime,
    },
    if (kind != null && kind.isNotEmpty) 'kind': kind,
    if (posProfile != null && posProfile.isNotEmpty) 'pos_profile': posProfile,
    if (followUpOf != null && followUpOf.isNotEmpty) 'follow_up_of': followUpOf,
    if (thread != null && thread.isNotEmpty) 'thread': thread,
    if (images != null && images.isNotEmpty)
      'images': [for (final i in images) i.toJson()],
    if (lang != null && lang.isNotEmpty) 'lang': lang,
  };
}

/// `en` / `ar` for a language code like `en`, `en_US`, `AR-EG`; null otherwise.
String? normalizeAssistantLang(String? code) {
  final base = (code ?? '').toLowerCase().split(RegExp('[-_]')).first;
  return (base == 'en' || base == 'ar') ? base : null;
}

/// The confirm body. The draft goes as a JSON string (the contract accepts a
/// string or a dict); a string survives Frappe's form handling unchanged.
Map<String, dynamic> buildConfirmPayload({
  required String request,
  required AssistantDraft draft,
}) => {'request': request, 'draft': jsonEncode(draft.toJson())};

/// `search_items` params: `{query, kind, limit: 20}`.
Map<String, dynamic> buildSearchItemsParams({
  String query = '',
  String? kind,
  String? posProfile,
}) => {
  'query': query.trim(),
  'kind': kind ?? '',
  'limit': 20,
  if (posProfile != null && posProfile.isNotEmpty) 'pos_profile': posProfile,
};
