import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/dio_provider.dart';
import '../models/checklist_models.dart';

final checklistsRepositoryProvider = Provider<ChecklistsRepository>((ref) {
  return ChecklistsRepository(ref.watch(dioProvider));
});

/// HTTP access to `jarz_pos.api.checklists.*`.
///
/// Every call is a POST (reads too, like the Task Board), except the photo,
/// which streams bytes. `save_template` takes its payload as one JSON string,
/// which `frappe.parse_json` accepts everywhere.
class ChecklistsRepository {
  final Dio _dio;
  ChecklistsRepository(this._dio);

  Future<ChecklistContext> fetchContext() async {
    final message = await _post(ApiEndpoints.checklistsContext, const {});
    return ChecklistContext.fromJson(message);
  }

  Future<MyChecklist> fetchMine({String? location}) async {
    final message = await _post(ApiEndpoints.checklistsMine, {
      if (location != null && location.isNotEmpty) 'location': location,
    });
    return MyChecklist.fromJson(message);
  }

  /// Ticks [name]. [value] for a Reading, [photo] when the checkpoint needs
  /// one. Answers with the updated item.
  Future<ChecklistItem> completeItem(
    String name, {
    double? value,
    String? note,
    ({String filename, Uint8List bytes})? photo,
  }) async {
    final message = await _post(ApiEndpoints.checklistsCompleteItem, {
      'name': name,
      if (value != null) 'value': value,
      if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
      if (photo != null) 'photo_data': base64Encode(photo.bytes),
      if (photo != null) 'photo_filename': photo.filename,
    });
    return ChecklistItem.fromJson(_itemFrom(message));
  }

  Future<ChecklistItem> undoItem(String name) async {
    final message = await _post(ApiEndpoints.checklistsUndoItem, {
      'name': name,
    });
    return ChecklistItem.fromJson(_itemFrom(message));
  }

  /// The item's private photo, through the authenticated client.
  Future<Uint8List> fetchItemPhoto(String name) async {
    final response = await _dio.get<List<int>>(
      ApiEndpoints.checklistsItemPhoto,
      queryParameters: {'name': name},
      options: Options(
        responseType: ResponseType.bytes,
        headers: {'Accept': '*/*'},
      ),
    );
    final data = response.data;
    if (data == null || data.isEmpty) throw Exception('Empty photo response');
    return data is Uint8List ? data : Uint8List.fromList(data);
  }

  Future<List<ChecklistTemplate>> listTemplates({
    String? location,
    bool includeInactive = true,
  }) async {
    final message = await _post(ApiEndpoints.checklistsListTemplates, {
      if (location != null && location.isNotEmpty) 'location': location,
      'include_inactive': includeInactive ? 1 : 0,
    });
    final raw = message['templates'];
    return (raw is List ? raw : const [])
        .whereType<Map>()
        .map((e) => ChecklistTemplate.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<ChecklistTemplate> saveTemplate(ChecklistTemplate template) async {
    final message = await _post(ApiEndpoints.checklistsSaveTemplate, {
      'data': jsonEncode(template.toSaveJson()),
    });
    final inner = message['template'];
    return ChecklistTemplate.fromJson(
      inner is Map ? Map<String, dynamic>.from(inner) : message,
    );
  }

  Future<void> setTemplateActive(String name, bool active) async {
    await _post(ApiEndpoints.checklistsSetTemplateActive, {
      'name': name,
      'active': active ? 1 : 0,
    });
  }

  Future<ComplianceReport> fetchCompliance(ComplianceQuery query) async {
    final message = await _post(
      ApiEndpoints.checklistsCompliance,
      query.toParams(),
    );
    return ComplianceReport.fromJson(message);
  }

  /// An item answer may come bare or wrapped as `{item: {...}}`.
  static Map<String, dynamic> _itemFrom(Map<String, dynamic> message) {
    final inner = message['item'];
    return inner is Map ? Map<String, dynamic>.from(inner) : message;
  }

  /// Frappe wraps a whitelisted method's return in `{"message": ...}`.
  Future<Map<String, dynamic>> _post(
    String endpoint,
    Map<String, dynamic> body,
  ) async {
    final response = await _dio.post(endpoint, data: body);
    final payload = response.data;
    if (payload is Map && payload['message'] is Map) {
      return Map<String, dynamic>.from(payload['message'] as Map);
    }
    if (payload is Map) return Map<String, dynamic>.from(payload);
    throw Exception('Unexpected checklist response');
  }
}
