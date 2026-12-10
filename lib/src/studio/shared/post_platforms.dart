/// One post can go to two platforms (Instagram and TikTok). The server sends
/// `platforms` and `platform_status`. The calendar and the post screen no longer
/// draw one chip per platform: they show one status and the `where` label.
const platformInstagram = 'Instagram';
const platformTikTok = 'TikTok';

/// The platforms a post goes to, never null.
List<String> platformsOf(List<String>? platforms) => platforms ?? const [];

/// True when the post carries the TikTok part as well as Instagram.
bool hasTikTokPart(List<String>? platforms) {
  final list = platformsOf(platforms);
  return list.contains(platformTikTok) && list.length > 1;
}

/// The state of one platform: planned | posted | by hand | failed. A platform
/// the server did not give a state for counts as planned.
String platformState(Map<String, String>? status, String platform) =>
    status?[platform] ?? 'planned';
