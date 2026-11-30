import 'package:supabase_flutter/supabase_flutter.dart';

class ProfileAccessResult {
  const ProfileAccessResult({required this.profile, required this.isAdmin});

  final Map<String, dynamic> profile;
  final bool isAdmin;
}

class ProfileNotFoundException implements Exception {
  const ProfileNotFoundException();

  @override
  String toString() => 'No profile record found.';
}

class ProfileAccess {
  const ProfileAccess(this._client);

  final SupabaseClient _client;

  Future<ProfileAccessResult> load(String userId) async {
    final role = await _client
        .from('user_roles')
        .select('role')
        .eq('user_id', userId)
        .maybeSingle();
    final profile = await _client
        .from('profiles')
        .select('id, display_name')
        .eq('id', userId)
        .maybeSingle();

    if (profile == null) throw const ProfileNotFoundException();

    return ProfileAccessResult(
      profile: profile,
      isAdmin: role?['role'] == 'admin',
    );
  }
}
