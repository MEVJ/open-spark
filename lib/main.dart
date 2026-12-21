import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show databaseFactoryFfi;

import 'src/data/app_state.dart';
import 'src/data/database.dart';
import 'src/data/task_scheduler.dart';
import 'src/net/network_guard.dart';
import 'src/platform.dart';
import 'src/ui/app.dart';

Future<void> main() async {
  final database = await _open();
  runApp(ChatApp(state: await AppState.load(database), database: database));
}

/// Where Android starts the app for a scheduled task while it is closed.
@pragma('vm:entry-point')
Future<void> runTasks() async => runTasksInBackground(await _open());

Future<AppDatabase> _open() async {
  WidgetsFlutterBinding.ensureInitialized();
  installNetworkGuard();
  return isDesktop
      ? AppDatabase.open(
          databaseFactoryFfi,
          path: p.join(
            (await getApplicationSupportDirectory()).path,
            'chat.db',
          ),
        )
      : AppDatabase.open(databaseFactory);
}
