import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show databaseFactoryFfi;

import 'src/data/app_state.dart';
import 'src/data/database.dart';
import 'src/net/network_guard.dart';
import 'src/platform.dart';
import 'src/ui/app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  installNetworkGuard();
  final database = isDesktop
      ? await AppDatabase.open(
          databaseFactoryFfi,
          path: p.join(
            (await getApplicationSupportDirectory()).path,
            'chat.db',
          ),
        )
      : await AppDatabase.open(databaseFactory);
  runApp(ChatApp(state: await AppState.load(database)));
}
