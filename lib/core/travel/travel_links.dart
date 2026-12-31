import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/widgets/ascent_snack_bar.dart';
import '../actions/open_apps.dart';

/// Opens the phone dialer cleanly via [openAppsProvider].
Future<void> callNumber(
  BuildContext context,
  WidgetRef ref,
  String phone,
) async {
  final clean = phone.replaceAll(RegExp(r'[^0-9+]'), '');
  if (clean.isEmpty) return;
  final ok = await ref
      .read(openAppsProvider)
      .view(Uri(scheme: 'tel', path: clean));
  if (!ok && context.mounted) {
    AscentSnackBar.show(context, message: 'Could not open the phone app.');
  }
}

/// Opens Google Maps for directions or a search query via [openAppsProvider].
Future<void> openMaps(
  BuildContext context,
  WidgetRef ref, {
  String? from,
  String? to,
  String? search,
}) async {
  final uri = search != null && search.trim().isNotEmpty
      ? Uri.https('www.google.com', '/maps/search/', {
          'api': '1',
          'query': search.trim(),
        })
      : Uri.https('www.google.com', '/maps/dir/', {
          'api': '1',
          if (from != null && from.trim().isNotEmpty) 'origin': from.trim(),
          if (to != null && to.trim().isNotEmpty) 'destination': to.trim(),
        });
  final ok = await ref
      .read(openAppsProvider)
      .view(uri, package: 'com.google.android.apps.maps');
  if (!ok && context.mounted) {
    AscentSnackBar.show(context, message: 'Could not open Maps.');
  }
}
