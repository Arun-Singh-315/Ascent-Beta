import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../database/app_database.dart';
import '../providers/database_provider.dart';
import 'library_service.dart';

final libraryServiceProvider = Provider<LibraryService>(
  (ref) => LibraryService(
    ref.watch(databaseProvider),
    folder: getApplicationDocumentsDirectory,
  ),
);

/// Every Library item, last opened first.
final libraryItemsProvider = StreamProvider.autoDispose<List<LibraryItemRow>>(
  (ref) => ref.watch(libraryServiceProvider).watchAll(),
);

final libraryItemProvider = StreamProvider.autoDispose.family<LibraryItemRow?, String>(
  (ref, id) => ref.watch(libraryServiceProvider).watch(id),
);
