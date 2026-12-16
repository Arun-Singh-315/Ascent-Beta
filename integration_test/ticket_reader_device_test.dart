// Reads real ticket files with the phone's own text reader, in the QA install.
//
// Put sample files in the QA app's files/samples folder first, then:
//   flutter test --no-uninstall integration_test/ticket_reader_device_test.dart \
//     -d emulator-5554 -P ascentDeviceQa=true
import 'dart:io';

import 'package:ascent/core/travel/ticket_parser.dart';
import 'package:ascent/core/travel/ticket_reader.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('samples', (t) async {
    expect(
      (await PackageInfo.fromPlatform()).packageName,
      'com.arun.ascent.qa',
    );
    final dir = Directory(
      p.join((await getApplicationSupportDirectory()).path, 'samples'),
    );
    final source = DeviceTicketSource();
    for (final f in dir.listSync().whereType<File>()) {
      final name = p.basename(f.path);
      // ignore: avoid_print
      void say(Object? x) => print('OCR[$name] $x');
      try {
        final text = await source.read(
          f.path,
          password: name.startsWith('locked') ? 'sample123' : null,
        );
        text.split('\n').forEach(say);
        final d = const TicketParser().parse(
          text,
          now: DateTime(2026, 12, 16),
          photo: true,
        );
        say(
          '=> ${d.kind.name} | ${d.number} | ${d.title} | ${d.ref} | ${d.from} > ${d.to} | ${d.start} | ${d.end} | ${d.price}/${d.priceOr} | ${d.address} | ${d.phone} | ${d.note} | ${[for (final s in d.seats) '${s.name}: ${s.label}']}',
        );
      } catch (e) {
        say('!! $e');
      }
    }
  });
}
