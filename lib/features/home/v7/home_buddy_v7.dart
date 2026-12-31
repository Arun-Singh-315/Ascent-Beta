import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/services/haptics.dart';
import '../../../shared/widgets/panel_origin.dart';
import '../../buddy/buddy_quick_add.dart';
import '../../buddy/plan_pad_screen.dart';

/// Kept as the navigation helper to Riya AI (`/buddy`) after removing the
/// Buddy card from Home (Arun's call, 26 Dec 2026).
class HomeBuddySection {
  const HomeBuddySection._();

  /// Opens Riya AI (`/buddy`), sending [prompt] when given.
  static void open(BuildContext context, {String? prompt}) {
    AscentHaptics.lightImpact();
    if (prompt != null && buddyPlanAsk.hasMatch(prompt)) {
      return openPlanPad(context, prompt);
    }
    final origin = panelOriginOf(context);
    context.push(
      Uri(
        path: '/buddy',
        queryParameters: prompt == null ? null : {'prompt': prompt},
      ).toString(),
      extra: origin,
    );
  }
}
