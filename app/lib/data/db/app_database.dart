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
        // Check user_version BEFORE sqflite opens the implicit upgrade transaction.
        // SQLite silently ignores `PRAGMA foreign_keys = OFF` inside a transaction,
        // so disabling FKs here is mandatory to prevent `DROP TABLE medicines` from
        // cascade-deleting `dose_logs` and `day_overrides` during v2->v3 table rebuild.
        var userVersion = 0;
        var versionKnown = false;
        try {
          final rows = await db.rawQuery('PRAGMA user_version;');
          if (rows.isNotEmpty) {
            userVersion = (rows.first.values.first as int?) ?? 0;
            versionKnown = true;
          }
        } on Object {
          rethrow; // Never assume userVersion=0 and risk enabling FKs during a v2->v3 rebuild!
        }
        final needsRebuild =
            versionKnown && userVersion >= 1 && userVersion < DbSchema.currentVersion;
        await db.execute(
          needsRebuild ? 'PRAGMA foreign_keys = OFF;' : 'PRAGMA foreign_keys = ON;',
        );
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
        if (oldVersion < 1) {
          await DbSchema.createAll(db);
        } else {
          if (oldVersion < 2) {
            await DbSchema.migrateV1ToV2(db);
          }
          if (oldVersion < 3) {
            await DbSchema.migrateV2ToV3(db);
          }
        }
      },
      onOpen: (db) async {
        // Always enforce foreign keys once create/upgrade transactions commit.
        await db.execute('PRAGMA foreign_keys = ON;');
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
