import 'dart:convert';
import 'dart:io';

import 'package:dexlanka_pro/erp/core/api.dart';
import 'package:dexlanka_pro/erp/core/crash.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a crash report never quotes what the server sent', () {
    expect(crashText(const ErpError('Shown to the user')), isNull);
    expect(
      crashText(const FormatException('bad', '{"customer":"Perera"}')),
      'FormatException',
    );
    expect(crashText(StateError('No element')), contains('No element'));
  });

  late HttpServer server;
  late ErpApi api;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    api = ErpApi(origin: 'http://127.0.0.1:${server.port}');
  });

  tearDown(() async {
    api.close();
    await server.close(force: true);
  });

  test(
    'rotates the session, encodes credentials, refreshes CSRF and handles expiry',
    () async {
      final paths = <String>[];
      var tokens = 0;
      var expired = false;
      api.onExpired = () => expired = true;
      server.listen((request) async {
        final response = request.response;
        response.headers.contentType = ContentType.json;
        paths.add(request.uri.path);
        final body = await utf8.decoder.bind(request).join();
        final session = request.cookies.isEmpty
            ? null
            : request.cookies.single.value;
        if (request.method == 'POST') {
          expect(request.headers.value('X-CSRF-TOKEN'), 'token$tokens');
        }
        switch (request.uri.path) {
          case '/api/auth/csrf':
            if (tokens++ == 0) {
              expect(session, isNull);
              response.cookies.add(Cookie('SESSION', 'initial'));
            } else {
              expect(session, 'password');
            }
            response.write(
              jsonEncode({
                'token': 'token$tokens',
                'headerName': 'X-CSRF-TOKEN',
              }),
            );
          case '/api/auth/login':
            expect(session, 'initial');
            expect(Uri.splitQueryString(body), {
              'email': 'a+b@test.example',
              'password': ' x=1&+ ',
            });
            response.cookies.add(Cookie('SESSION', 'password'));
            response.write('{"authenticated":true,"mfaRequired":true}');
          case '/api/auth/mfa/verify':
            expect(session, 'password');
            expect(jsonDecode(body), {'code': '123456'});
            response.cookies.add(Cookie('SESSION', 'verified'));
            response.write('{"authenticated":true}');
          case '/api/inventory/lots':
            expect(session, 'verified');
            expect(request.uri.queryParameters['q'], 'A & B');
            expect(request.uri.queryParameters['before'], 'abc+123');
            response.statusCode = 401;
          default:
            response.statusCode = 404;
        }
        await response.close();
      });
      expect(
        (await api.login('a+b@test.example', ' x=1&+ '))['mfaRequired'],
        true,
      );
      await api.verify('123456');
      await expectLater(
        api.lots(search: 'A & B', before: 'abc+123'),
        throwsA(isA<ErpError>()),
      );
      expect(expired, isTrue);
      expect(paths, [
        '/api/auth/csrf',
        '/api/auth/login',
        '/api/auth/csrf',
        '/api/auth/mfa/verify',
        '/api/inventory/lots',
      ]);
    },
  );

  test('does not follow redirects out of the ERP API', () async {
    var requests = 0;
    server.listen((request) async {
      requests++;
      await request.response.redirect(Uri.parse('/other'), status: 307);
    });
    await expectLater(api.identity(), throwsA(isA<ErpError>()));
    expect(requests, 1);
  });
}
