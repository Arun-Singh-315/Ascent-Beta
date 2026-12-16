import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/database_provider.dart';
import '../../core/travel/travel_providers.dart';
import '../../core/travel/travel_service.dart';
import 'booking/travel_look.dart';

/// The first name friends know you by, or "me".
final myNameProvider = FutureProvider<String>((ref) async {
  final p = await ref.watch(databaseProvider).userProfileDao.getProfile();
  final n = p?.name.trim().split(' ').first ?? '';
  return n.isEmpty ? 'me' : n;
});

/// The trip behind a page, or a quiet page when it is gone.
class TripBuilder extends ConsumerWidget {
  const TripBuilder({super.key, required this.id, required this.builder});
  final String id;
  final Widget Function(BuildContext, TripView) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(tripProvider(id));
    if (t.value case final trip?) return builder(context, trip);
    return TravelPage(
      title: t.isLoading ? null : 'This trip was deleted',
      children: const [],
    );
  }
}
