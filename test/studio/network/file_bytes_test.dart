import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/studio/core/network/studio_api.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.respond);
  final ResponseBody Function(RequestOptions o) respond;
  final seen = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    seen.add(options);
    return respond(options);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test(
    'fileBytes reads share.file: bytes, name from the header, type',
    () async {
      final a = _Adapter(
        (_) => ResponseBody.fromBytes(
          [1, 2, 3],
          200,
          headers: {
            'content-type': ['image/jpeg'],
            'content-disposition': ['attachment; filename="Box_1.jpg"'],
          },
        ),
      );
      final api = DioStudioApi(Dio()..httpClientAdapter = a);
      final f = await api.fileBytes('MED-1');
      expect(f.bytes, [1, 2, 3]);
      expect(f.name, 'Box_1.jpg');
      expect(f.mime, 'image/jpeg');
      final o = a.seen.single;
      expect(o.method, 'GET');
      expect(o.path, '/api/method/jarz_social.api.studio.share.file');
      expect(o.queryParameters, {'media_id': 'MED-1', 'purpose': 'download'});
    },
  );

  test('an error answer becomes a StudioError, not a broken file', () async {
    final a = _Adapter(
      (_) => ResponseBody.fromBytes(
        utf8.encode(
          jsonEncode({
            'error': {
              'code': 'NOT_FOUND',
              'message': 'This file is no longer there.',
            },
          }),
        ),
        404,
        headers: {
          'content-type': ['application/json'],
        },
      ),
    );
    final api = DioStudioApi(Dio()..httpClientAdapter = a);
    await expectLater(api.fileBytes('MED-1'), throwsA(isA<StudioError>()));
  });
}
