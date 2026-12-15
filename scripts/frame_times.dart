// Prints Flutter frame times from a running profile build.
// Usage: dart scripts/frame_times.dart <vm-service ws url> <seconds>
import 'dart:async';
import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> args) async {
  final socket = await WebSocket.connect(args[0]);
  final build = <double>[], raster = <double>[];
  socket.listen((message) {
    final json = jsonDecode(message as String) as Map<String, dynamic>;
    if (json['method'] != 'streamNotify') return;
    final event = (json['params'] as Map)['event'] as Map;
    if (event['extensionKind'] != 'Flutter.Frame') return;
    final data = event['extensionData'] as Map;
    build.add((data['build'] as num) / 1000);
    raster.add((data['raster'] as num) / 1000);
  });
  socket.add(
    jsonEncode({
      'jsonrpc': '2.0',
      'id': '1',
      'method': 'streamListen',
      'params': {'streamId': 'Extension'},
    }),
  );
  await Future<void>.delayed(Duration(seconds: int.parse(args[1])));
  String spread(List<double> times) {
    final sorted = [...times]..sort();
    String at(double q) => sorted.isEmpty
        ? '-'
        : sorted[((sorted.length - 1) * q).round()].toStringAsFixed(1);
    return 'p50 ${at(.5)} p90 ${at(.9)} p99 ${at(.99)} max ${at(1)}';
  }

  final slow = [
    for (var i = 0; i < build.length; i++)
      if (build[i] > 16 || raster[i] > 16) i,
  ].length;
  stdout.writeln(
    'frames ${build.length} | build ${spread(build)} | '
    'raster ${spread(raster)} | over 16 ms: $slow',
  );
  exit(0);
}
