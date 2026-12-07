import 'package:intl/intl.dart';

import '../../core/database/app_database.dart';

/// A place as a message: name, area, when, the note and a map link.
String placeShareText(VisitRow v) {
  final lines = <String>[
    '📍 ${v.name}',
    if (v.area?.trim().isNotEmpty ?? false) v.area!.trim(),
    DateFormat('EEE d MMM yyyy, h:mm a').format(v.at),
    if (v.note?.trim().isNotEmpty ?? false) ...['', v.note!.trim()],
    if (v.lat != null && v.lon != null) ...[
      '',
      'https://maps.google.com/?q=${v.lat!.toStringAsFixed(6)},'
          '${v.lon!.toStringAsFixed(6)}',
    ],
  ];
  return lines.join('\n');
}
