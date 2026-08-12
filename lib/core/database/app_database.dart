import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

abstract class DatabaseProvider {
  Future<Database> get database;
}

class AppDatabase implements DatabaseProvider {
  AppDatabase({
    this.databaseName = 'scanner.db',
  });

  static const databaseVersion = 5;

  final String databaseName;
  Database? _database;

  @override
  Future<Database> get database async {
    final existingDatabase = _database;
    if (existingDatabase != null) {
      return existingDatabase;
    }

    final openedDatabase = await _openDatabase();
    _database = openedDatabase;
    return openedDatabase;
  }

  Future<Database> _openDatabase() async {
    final documentsDirectory = await getApplicationDocumentsDirectory();
    final databasePath = path.join(documentsDirectory.path, databaseName);

    return openDatabase(
      databasePath,
      version: databaseVersion,
      onConfigure: (database) async {
        await database.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: _createSchema,
      onUpgrade: _upgradeSchema,
    );
  }

  Future<void> _createSchema(Database database, int version) async {
    final batch = database.batch();

    batch.execute('''
CREATE TABLE documents (
  id TEXT PRIMARY KEY,
  title TEXT NOT NULL,
  page_count INTEGER NOT NULL DEFAULT 0,
  latest_export_record_id TEXT,
  status TEXT NOT NULL DEFAULT 'ready',
  is_favorite INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  deleted_at INTEGER
)
''');

    batch.execute('''
CREATE TABLE scan_pages (
  id TEXT PRIMARY KEY,
  document_id TEXT NOT NULL,
  page_index INTEGER NOT NULL,
  original_image_path TEXT NOT NULL,
  cropped_image_path TEXT,
  corrected_image_path TEXT,
  thumbnail_path TEXT,
  crop_points_json TEXT,
  rotation_degrees INTEGER NOT NULL DEFAULT 0,
  enhancement_mode TEXT NOT NULL DEFAULT 'none',
  scan_status TEXT NOT NULL DEFAULT 'captured',
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  deleted_at INTEGER,
  FOREIGN KEY (document_id) REFERENCES documents(id) ON DELETE CASCADE,
  UNIQUE (document_id, page_index)
)
''');

    batch.execute('''
CREATE TABLE ocr_results (
  id TEXT PRIMARY KEY,
  document_id TEXT NOT NULL,
  page_id TEXT NOT NULL,
  page_index INTEGER NOT NULL,
  language TEXT NOT NULL DEFAULT 'mixed',
  plain_text TEXT NOT NULL,
  confidence REAL,
  status TEXT NOT NULL DEFAULT 'pending',
  error_message TEXT,
  recognized_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  FOREIGN KEY (document_id) REFERENCES documents(id) ON DELETE CASCADE,
  FOREIGN KEY (page_id) REFERENCES scan_pages(id) ON DELETE CASCADE,
  UNIQUE (page_id)
)
''');

    batch.execute('''
CREATE TABLE export_records (
  id TEXT PRIMARY KEY,
  document_id TEXT NOT NULL,
  file_name TEXT NOT NULL,
  file_path TEXT NOT NULL,
  page_count INTEGER NOT NULL,
  file_size_bytes INTEGER NOT NULL DEFAULT 0,
  include_ocr_text INTEGER NOT NULL DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'pending',
  error_message TEXT,
  exported_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  FOREIGN KEY (document_id) REFERENCES documents(id) ON DELETE CASCADE
)
''');

    batch.execute('''
CREATE TABLE page_edit_operations (
  id TEXT PRIMARY KEY,
  document_id TEXT NOT NULL,
  page_id TEXT NOT NULL,
  operation_type TEXT NOT NULL,
  payload_json TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  FOREIGN KEY (document_id) REFERENCES documents(id) ON DELETE CASCADE,
  FOREIGN KEY (page_id) REFERENCES scan_pages(id) ON DELETE CASCADE
)
''');

    batch.execute(
      'CREATE INDEX idx_documents_updated_at ON documents(updated_at)',
    );
    batch.execute(
      'CREATE INDEX idx_documents_deleted_at ON documents(deleted_at)',
    );
    batch.execute(
      'CREATE INDEX idx_scan_pages_document_order '
      'ON scan_pages(document_id, page_index)',
    );
    batch.execute(
      'CREATE INDEX idx_ocr_results_document_id '
      'ON ocr_results(document_id)',
    );
    batch.execute(
      'CREATE INDEX idx_export_records_document_id '
      'ON export_records(document_id)',
    );
    batch.execute(
      'CREATE INDEX idx_export_records_exported_at '
      'ON export_records(exported_at)',
    );
    batch.execute(
      'CREATE INDEX idx_page_edit_operations_page_id '
      'ON page_edit_operations(page_id)',
    );

    await batch.commit(noResult: true);
  }

  Future<void> _upgradeSchema(
    Database database,
    int oldVersion,
    int newVersion,
  ) async {
    if (oldVersion < 2) {
      await database.execute(
        'ALTER TABLE scan_pages ADD COLUMN corrected_image_path TEXT',
      );
    }
    if (oldVersion < 3) {
      await database.execute(
        'UPDATE scan_pages SET page_index = -page_index',
      );
      await database.execute(
        'UPDATE scan_pages SET page_index = -page_index - 1',
      );
      await database.execute(
        'UPDATE ocr_results SET page_index = page_index - 1',
      );
    }
    if (oldVersion < 4) {
      await database.execute(
        'ALTER TABLE documents '
        'ADD COLUMN is_favorite INTEGER NOT NULL DEFAULT 0',
      );
    }
    if (oldVersion < 5) {
      await database.execute('''
CREATE TABLE page_edit_operations (
  id TEXT PRIMARY KEY,
  document_id TEXT NOT NULL,
  page_id TEXT NOT NULL,
  operation_type TEXT NOT NULL,
  payload_json TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  FOREIGN KEY (document_id) REFERENCES documents(id) ON DELETE CASCADE,
  FOREIGN KEY (page_id) REFERENCES scan_pages(id) ON DELETE CASCADE
)
''');
      await database.execute(
        'CREATE INDEX idx_page_edit_operations_page_id '
        'ON page_edit_operations(page_id)',
      );
    }
  }
}
