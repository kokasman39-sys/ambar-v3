import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

class ProductRecord {
  final int id;
  final String name;
  final String? barcode;
  final String unit;
  final int initialQty;
  final int inQty;
  final int outQty;
  final int currentQty;
  final String updatedAt;

  ProductRecord({
    required this.id,
    required this.name,
    this.barcode,
    required this.unit,
    required this.initialQty,
    required this.inQty,
    required this.outQty,
    required this.currentQty,
    required this.updatedAt,
  });

  factory ProductRecord.fromMap(Map<String, dynamic> m) => ProductRecord(
        id: m['id'] as int,
        name: m['name'] as String,
        barcode: m['barcode'] as String?,
        unit: m['unit'] as String,
        initialQty: m['initial_qty'] as int,
        inQty: m['in_qty'] as int,
        outQty: m['out_qty'] as int,
        currentQty: m['current_qty'] as int,
        updatedAt: m['updated_at'] as String,
      );
}

class MovementRecord {
  final int id;
  final int productId;
  final String productName;
  final String unit;
  final String type;
  final int quantity;
  final String giver;
  final String receiver;
  final int balanceAfter;
  final String eventTime;
  final String? note;

  MovementRecord({
    required this.id,
    required this.productId,
    required this.productName,
    required this.unit,
    required this.type,
    required this.quantity,
    required this.giver,
    required this.receiver,
    required this.balanceAfter,
    required this.eventTime,
    this.note,
  });

  factory MovementRecord.fromMap(Map<String, dynamic> m) => MovementRecord(
        id: m['id'] as int,
        productId: m['product_id'] as int,
        productName: m['product_name'] as String,
        unit: m['unit'] as String,
        type: m['type'] as String,
        quantity: m['quantity'] as int,
        giver: m['giver'] as String,
        receiver: m['receiver'] as String,
        balanceAfter: m['balance_after'] as int,
        eventTime: m['event_time'] as String,
        note: m['note'] as String?,
      );

  String get summarySentence {
    if (type == 'IN') {
      return '$giver ➔ $receiver غا «$productName» دىن $quantity $unit ئەكىردى. ھازىر ئامباردا $balanceAfter $unit بولدى.\nۋاقىت: $eventTime';
    } else if (type == 'OUT') {
      return '$giver ➔ $receiver غا «$productName» دىن $quantity $unit چىقاردى. ھازىر ئامباردا $balanceAfter $unit قالدى.\nۋاقىت: $eventTime';
    } else {
      return '$giver ➔ $receiver غا «$productName» دىن $quantity $unit ئەسلى بار مال قىلىپ تاپشۇردى. ھازىر ئامباردا $balanceAfter $unit بار.\nۋاقىت: $eventTime';
    }
  }
}

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;

  DatabaseHelper._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('ambar_v3.db');
    return _database!;
  }

  Future<Database> _initDB(String fileName) async {
    final dbPath = await getDatabasesPath();
    final path = p.join(dbPath, fileName);
    return await openDatabase(
      path,
      version: 1,
      onConfigure: (db) async => await db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, version) async {
        await db.execute('CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
        await db.execute('''
          CREATE TABLE products (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT UNIQUE NOT NULL,
            barcode TEXT,
            unit TEXT NOT NULL DEFAULT 'دانە',
            initial_qty INTEGER NOT NULL DEFAULT 0,
            in_qty INTEGER NOT NULL DEFAULT 0,
            out_qty INTEGER NOT NULL DEFAULT 0,
            current_qty INTEGER NOT NULL DEFAULT 0,
            updated_at TEXT NOT NULL
          )
        ''');
        await db.execute('CREATE UNIQUE INDEX IF NOT EXISTS idx_products_barcode ON products(barcode)');
        await db.execute('''
          CREATE TABLE movements (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            product_id INTEGER NOT NULL,
            product_name TEXT NOT NULL,
            unit TEXT NOT NULL DEFAULT 'دانە',
            type TEXT NOT NULL,
            quantity INTEGER NOT NULL,
            giver TEXT NOT NULL,
            receiver TEXT NOT NULL,
            balance_after INTEGER NOT NULL,
            event_time TEXT NOT NULL,
            note TEXT,
            FOREIGN KEY (product_id) REFERENCES products (id) ON DELETE CASCADE
          )
        ''');
      },
    );
  }

  Future<String> getWarehouseName() async {
    final db = await database;
    final res = await db.query('settings', where: 'key = ?', whereArgs: ['warehouse_name']);
    return res.isEmpty ? 'مېنىڭ ئامبىرىم' : res.first['value'] as String;
  }

  Future<void> setWarehouseName(String name) async {
    final db = await database;
    await db.insert(
      'settings',
      {'key': 'warehouse_name', 'value': name.trim().isEmpty ? 'مېنىڭ ئامبىرىم' : name.trim()},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<String?> getCoverImagePath() async {
    final db = await database;
    final res = await db.query('settings', where: 'key = ?', whereArgs: ['cover_image']);
    if (res.isEmpty) return null;
    final imgPath = res.first['value'] as String;
    return File(imgPath).existsSync() ? imgPath : null;
  }

  Future<String> saveCoverImage(String sourcePath) async {
    final dbPath = await getDatabasesPath();
    final targetPath = p.join(dbPath, 'warehouse_cover_${DateTime.now().millisecondsSinceEpoch}.jpg');
    final savedFile = await File(sourcePath).copy(targetPath);
    final db = await database;
    await db.insert('settings', {'key': 'cover_image', 'value': savedFile.path},
        conflictAlgorithm: ConflictAlgorithm.replace);
    return savedFile.path;
  }

  Future<MovementRecord> addMovement({
    required String type,
    required String productName,
    String? barcode,
    required String unit,
    required int quantity,
    required String giver,
    required String receiver,
    required String eventTime,
    String? note,
  }) async {
    final cleanName = productName.trim();
    final cleanBarcode = (barcode == null || barcode.trim().isEmpty) ? null : barcode.trim();
    final cleanUnit = unit.trim().isEmpty ? 'دانە' : unit.trim();
    final cleanGiver = giver.trim().isEmpty ? 'نامەلۇم' : giver.trim();
    final cleanReceiver = receiver.trim().isEmpty ? 'نامەلۇم' : receiver.trim();

    if (cleanName.isEmpty) throw Exception('تاۋار نامىنى كىرگۈزۈڭ!');
    if (quantity <= 0) throw Exception('سانى 0 دىن چوڭ بولسۇن!');

    final db = await database;
    return await db.transaction((txn) async {
      List<Map<String, dynamic>> existing = [];
      if (cleanBarcode != null) {
        existing = await txn.query('products', where: 'barcode = ?', whereArgs: [cleanBarcode], limit: 1);
      }
      if (existing.isEmpty) {
        existing = await txn.query('products', where: 'name = ?', whereArgs: [cleanName], limit: 1);
      }

      int productId, initialQty = 0, inQty = 0, outQty = 0, currentQty = 0;
      String finalUnit = cleanUnit, finalName = cleanName;

      if (existing.isEmpty) {
        if (type == 'OUT') throw Exception('«$cleanName» ئامباردا مەۋجۇت ئەمەس!');
        if (type == 'INITIAL') initialQty = quantity;
        if (type == 'IN') inQty = quantity;
        currentQty = quantity;
        productId = await txn.insert('products', {
          'name': finalName,
          'barcode': cleanBarcode,
          'unit': finalUnit,
          'initial_qty': initialQty,
          'in_qty': inQty,
          'out_qty': outQty,
          'current_qty': currentQty,
          'updated_at': eventTime,
        });
      } else {
        final prod = ProductRecord.fromMap(existing.first);
        productId = prod.id;
        finalName = prod.name;
        finalUnit = prod.unit;
        initialQty = prod.initialQty;
        inQty = prod.inQty;
        outQty = prod.outQty;
        currentQty = prod.currentQty;

        if (type == 'INITIAL') {
          initialQty += quantity;
          currentQty += quantity;
        } else if (type == 'IN') {
          inQty += quantity;
          currentQty += quantity;
        } else if (type == 'OUT') {
          if (currentQty < quantity) throw Exception('ئامباردا يېتەرلىك مال يوق! قالدۇق: $currentQty $finalUnit');
          outQty += quantity;
          currentQty -= quantity;
        }

        await txn.update(
          'products',
          {
            if (cleanBarcode != null && (prod.barcode == null || prod.barcode!.isEmpty)) 'barcode': cleanBarcode,
            'initial_qty': initialQty,
            'in_qty': inQty,
            'out_qty': outQty,
            'current_qty': currentQty,
            'updated_at': eventTime,
          },
          where: 'id = ?',
          whereArgs: [productId],
        );
      }

      final movId = await txn.insert('movements', {
        'product_id': productId,
        'product_name': finalName,
        'unit': finalUnit,
        'type': type,
        'quantity': quantity,
        'giver': cleanGiver,
        'receiver': cleanReceiver,
        'balance_after': currentQty,
        'event_time': eventTime,
        'note': note?.trim(),
      });

      return MovementRecord(
        id: movId,
        productId: productId,
        productName: finalName,
        unit: finalUnit,
        type: type,
        quantity: quantity,
        giver: cleanGiver,
        receiver: cleanReceiver,
        balanceAfter: currentQty,
        eventTime: eventTime,
        note: note?.trim(),
      );
    });
  }

  Future<ProductRecord?> getProductByBarcode(String barcode) async {
    final db = await database;
    final res = await db.query('products', where: 'barcode = ?', whereArgs: [barcode.trim()], limit: 1);
    return res.isEmpty ? null : ProductRecord.fromMap(res.first);
  }

  Future<List<ProductRecord>> getAllProducts({String? query}) async {
    final db = await database;
    final res = (query != null && query.trim().isNotEmpty)
        ? await db.query('products',
            where: 'name LIKE ? OR barcode LIKE ?',
            whereArgs: ['%${query.trim()}%', '%${query.trim()}%'],
            orderBy: 'id DESC')
        : await db.query('products', orderBy: 'id DESC');
    return res.map(ProductRecord.fromMap).toList();
  }

  Future<List<MovementRecord>> getMovements({String? type, int? productId}) async {
    final db = await database;
    String where = '1=1';
    List<dynamic> args = [];
    if (type != null) {
      where += ' AND type = ?';
      args.add(type);
    }
    if (productId != null) {
      where += ' AND product_id = ?';
      args.add(productId);
    }
    final res = await db.query('movements', where: where, whereArgs: args, orderBy: 'id DESC');
    return res.map(MovementRecord.fromMap).toList();
  }

  Future<Map<String, dynamic>> getSummaryStats() async {
    final db = await database;
    final pStats = await db.rawQuery('''
      SELECT COUNT(*) as product_count, COALESCE(SUM(initial_qty), 0) as total_initial,
        COALESCE(SUM(in_qty), 0) as total_in, COALESCE(SUM(out_qty), 0) as total_out,
        COALESCE(SUM(current_qty), 0) as total_current FROM products
    ''');
    final latestIn = await getMovements(type: 'IN');
    final latestOut = await getMovements(type: 'OUT');
    final latestInitial = await getMovements(type: 'INITIAL');
    final latestAll = await getMovements();
    return {
      'counts': pStats.first,
      'latest_in': latestIn.isNotEmpty ? latestIn.first : null,
      'latest_out': latestOut.isNotEmpty ? latestOut.first : null,
      'latest_initial': latestInitial.isNotEmpty ? latestInitial.first : null,
      'latest_any': latestAll.isNotEmpty ? latestAll.first : null,
    };
  }
}
