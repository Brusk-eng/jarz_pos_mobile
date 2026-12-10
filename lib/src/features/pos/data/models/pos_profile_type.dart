/// What a POS Profile is: an ordinary branch, or the Factory Desk that books
/// B2B Supply orders on the factory store's stock.
///
/// `get_pos_profiles` sends it as `profile_type`; a server that predates the
/// desk sends nothing, and every profile then reads as a branch, which is
/// exactly what they all were.
abstract final class PosProfileType {
  static const branch = 'Branch';
  static const factoryDesk = 'Factory Desk';

  /// The map key the app keeps it under on a profile map.
  static const key = 'profile_type';

  /// Normalises whatever the server sent: `Factory Desk`, `factory desk` or
  /// `factory_desk` are the desk; anything else (including nothing) a branch.
  static String parse(dynamic raw) {
    final text =
        raw?.toString().trim().toLowerCase().replaceAll(RegExp(r'[\s_-]+'), ' ') ??
        '';
    return text == 'factory desk' ? factoryDesk : branch;
  }
}

/// Whether [profile] (a profile map from `get_pos_profiles`) is the Factory
/// Desk. Null, or a map without the key, is a branch.
bool isFactoryDeskProfile(Map<dynamic, dynamic>? profile) {
  if (profile == null) return false;
  return PosProfileType.parse(profile[PosProfileType.key]) ==
      PosProfileType.factoryDesk;
}

/// The branches among [profiles]: everything but the Factory Desk. The desk is
/// never "the only branch", so single-branch auto-selection counts these.
List<Map<String, dynamic>> branchProfilesOf(
  List<Map<String, dynamic>> profiles,
) => profiles.where((p) => !isFactoryDeskProfile(p)).toList(growable: false);
