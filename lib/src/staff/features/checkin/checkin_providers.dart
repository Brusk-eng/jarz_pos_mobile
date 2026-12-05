import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/staff_api.dart';
import 'checkin_models.dart';

const checkinApi = 'jarz_pos.api.staff_checkin';

/// Current check-in state. Refreshed after a punch and when the app resumes.
final staffCheckinStateProvider = FutureProvider.autoDispose<CheckinState>((
  ref,
) async {
  final api = ref.watch(staffApiProvider);
  final j = await api.get('$checkinApi.get_checkin_state');
  if (j['ok'] == false) {
    throw StaffApiException(
      '${j['code'] ?? 'OTHER'}',
      '${j['message'] ?? 'Could not load check-in state.'}',
    );
  }
  return CheckinState.fromJson(j);
});
