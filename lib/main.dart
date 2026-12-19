import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import 'src/data/app_state.dart';
import 'src/data/database.dart';
import 'src/net/network_guard.dart';
import 'src/ui/app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  installNetworkGuard();
  final database = await AppDatabase.open(databaseFactory);
  runApp(ChatApp(state: await AppState.load(database)));
}
