import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_routes.dart';
import '../data/models/b2b_models.dart';

/// Navigates into the existing POS cart flow with a B2B [binding] applied:
/// the returned customer is preselected and the order purpose / price list are
/// applied via the matching commercial policy. The order is then placed through
/// the SAME invoice-creation path so it lands on the dispatch Kanban.
///
/// With [deskProfile] ("Book from factory") the order is booked on that
/// Factory Desk instead of the address's branch, as B2B Supply.
Future<void> launchB2bOrderInPos(
  BuildContext context, {
  required OrderBinding binding,
  required Map<String, dynamic> selectedCustomer,
  String? customerName,
  String? mobileNo,
  String? deskProfile,
}) async {
  final desk = deskProfile?.trim() ?? '';
  await context.push<void>(
    '${AppRoutes.pos}?mode=b2b_order',
    extra: <String, dynamic>{
      'mode': 'b2b_order',
      'customer': binding.customer,
      // The desk takes B2B Supply only, whatever the binding said.
      'order_purpose': desk.isEmpty ? binding.orderPurpose : 'B2B Supply',
      if (desk.isNotEmpty) 'desk_profile': desk,
      'selected_customer': selectedCustomer,
      if (binding.priceList != null) 'price_list': binding.priceList,
      if (customerName != null) 'customer_name': customerName,
      if (mobileNo != null) 'mobile_no': mobileNo,
    },
  );
}
