import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rahmoon_web/profile_access.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late SupabaseClient client;
  late MockClient transport;

  tearDown(() {
    client.auth.dispose();
    transport.close();
  });

  test('loads the profile by id and grants only the exact admin role', () async {
    final requests = <http.Request>[];
    transport = MockClient((request) async {
      requests.add(request);
      if (request.url.path.endsWith('/user_roles')) {
        return http.Response(
          jsonEncode({'role': 'admin'}),
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response(
        jsonEncode({'id': 'user-id', 'display_name': 'Test'}),
        200,
        request: request,
        headers: {'content-type': 'application/json'},
      );
    });
    client = SupabaseClient(
      'https://unit-test.supabase.co',
      'test-publishable-key',
      httpClient: transport,
    );

    final result = await ProfileAccess(client).load('user-id');

    expect(result.isAdmin, isTrue);
    expect(result.profile['display_name'], 'Test');
    expect(requests, hasLength(2));
    expect(requests[0].url.path, '/rest/v1/user_roles');
    expect(requests[0].url.queryParameters['select'], 'role');
    expect(requests[0].url.queryParameters['user_id'], 'eq.user-id');
    expect(requests[1].url.path, '/rest/v1/profiles');
    expect(requests[1].url.queryParameters['select'], 'id,display_name');
    expect(requests[1].url.queryParameters['id'], 'eq.user-id');
  });

  test('does not grant admin for a different role or a missing role', () async {
    String? role = 'moderator';
    transport = MockClient((request) async {
      if (request.url.path.endsWith('/user_roles')) {
        if (role == null) {
          return http.Response(
            '[]',
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          jsonEncode({'role': role}),
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response(
        jsonEncode({'id': 'user-id'}),
        200,
        request: request,
        headers: {'content-type': 'application/json'},
      );
    });
    client = SupabaseClient(
      'https://unit-test.supabase.co',
      'test-publishable-key',
      httpClient: transport,
    );
    final access = ProfileAccess(client);

    expect((await access.load('user-id')).isAdmin, isFalse);

    role = null;
    final result = await access.load('user-id');
    expect(result.isAdmin, isFalse);
    expect(result.profile['id'], 'user-id');
  });

  test('fails when the profile record is missing', () async {
    transport = MockClient((request) async {
      if (request.url.path.endsWith('/user_roles')) {
        return http.Response(
          jsonEncode({'role': 'admin'}),
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response(
        '[]',
        200,
        request: request,
        headers: {'content-type': 'application/json'},
      );
    });
    client = SupabaseClient(
      'https://unit-test.supabase.co',
      'test-publishable-key',
      httpClient: transport,
    );

    await expectLater(
      ProfileAccess(client).load('user-id'),
      throwsA(isA<ProfileNotFoundException>()),
    );
  });

  test('propagates role query failures', () async {
    transport = MockClient((request) async {
      return http.Response(
        jsonEncode({'message': 'Database unavailable'}),
        500,
        request: request,
        headers: {'content-type': 'application/json'},
      );
    });
    client = SupabaseClient(
      'https://unit-test.supabase.co',
      'test-publishable-key',
      httpClient: transport,
    );

    await expectLater(
      ProfileAccess(client).load('user-id'),
      throwsA(isA<PostgrestException>()),
    );
  });

  test('propagates profile query failures', () async {
    transport = MockClient((request) async {
      if (request.url.path.endsWith('/user_roles')) {
        return http.Response(
          '[]',
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response(
        jsonEncode({'message': 'Database unavailable'}),
        500,
        request: request,
        headers: {'content-type': 'application/json'},
      );
    });
    client = SupabaseClient(
      'https://unit-test.supabase.co',
      'test-publishable-key',
      httpClient: transport,
    );

    await expectLater(
      ProfileAccess(client).load('user-id'),
      throwsA(isA<PostgrestException>()),
    );
  });

  test('propagates connection failures', () async {
    transport = MockClient((_) async {
      throw http.ClientException('Network unavailable');
    });
    client = SupabaseClient(
      'https://unit-test.supabase.co',
      'test-publishable-key',
      httpClient: transport,
    );

    await expectLater(
      ProfileAccess(client).load('user-id'),
      throwsA(isA<Exception>()),
    );
  });
}
