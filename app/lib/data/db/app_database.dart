import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'db_schema.dart';

/// Opens and migrates the SQLite database with strict foreign keys & WAL mode.
abstract final class AppDatabase {
  static Database? _instance;

  static Future<Database> openDefault() async {
    if (_instance != null && _instance!.isOpen) return _instance!;
    final dir = await getDatabasesPath();
    final path = p.join(dir, DbSchema.databaseName);
    _instance = await openAtPath(path);
    return _instance!;
  }

  static Future<Database> openAtPath(String path) async {
    return openDatabase(
      path,
      version: DbSchema.currentVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON;');
        try {
          await db.rawQuery('PRAGMA journal_mode = WAL;');
          await db.execute('PRAGMA synchronous = FULL;');
        } on Object {
          // Some host/in-memory drivers ignore WAL PRAGMA cleanly.
        }
      },
      onCreate: (db, version) async {
        await db.transaction((txn) async {
          await DbSchema.createAll(txn);
        });
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        await db.transaction((txn) async {
          // Non-destructive step-by-step migration runner.
          if (oldVersion < 1) {
            await DbSchema.createAll(txn);
          } else if (oldVersion < 2) {
            await DbSchema.migrateV1ToV2(txn);
          }
        });
      },
    );
  }

  static Future<void> closeDefault() async {
    if (_instance != null && _instance!.isOpen) {
      await _instance!.close();
    }
    _instance = null;
  }
}
