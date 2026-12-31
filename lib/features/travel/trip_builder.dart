import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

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
    final loading = t.isLoading;
    return TravelPage(
      onBack: () {
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).maybePop();
        } else {
          context.go('/travel');
        }
      },
      title: loading ? null : (t.hasError ? 'Couldn’t load trip' : 'Trip not found'),
      lead: loading
          ? null
          : (t.hasError
              ? 'Something went wrong while loading this trip.'
              : 'This trip may have been deleted.'),
      footer: loading
          ? null
          : TravelButton(
              'Go to Travel',
              onTap: () => context.go('/travel'),
            ),
      children: loading
          ? const [SizedBox(height: 80), Center(child: CircularProgressIndicator())]
          : const [],
    );
  }
}
