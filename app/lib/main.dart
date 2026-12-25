import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'app.dart';
import 'core/time/clock.dart';
import 'data/db/app_database.dart';
import 'data/media/photo_store.dart';
import 'data/repositories/sqlite_medicine_repository.dart';
import 'platform/native_bridge.dart';
import 'platform/notification_service.dart';
import 'state/app_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LucideIcons.forceCompileTimeTreeShaking();
  await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
    DeviceOrientation.portraitUp,
  ]);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.white,
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );

  final db = await AppDatabase.openDefault();
  final appFiles = await getApplicationDocumentsDirectory();
  final photoDir = Directory(p.join(appFiles.path, 'medicine_photos'));
  final photoStore = PhotoStore(photoDir);
  await photoStore.ensureExists();

  final controller = AppController(
    repository: SqliteMedicineRepository(db),
    clock: const SystemClock(),
    nativeBridge: const MethodChannelNativeBridge(),
    notificationService: NotificationService(),
    photoStore: photoStore,
    enableAutoBackup: true,
  );

  runApp(MedicineReminderApp(controller: controller));
  await controller.initialize();
}
