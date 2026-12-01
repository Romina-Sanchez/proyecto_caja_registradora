import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import '../models/producto.dart';

class DatabaseService {
  static const Set<String> productosDemo70Ids = {
    'PROD006',
    'PROD009',
    'PROD011',
    'PROD014',
    'PROD015',
    'PROD016',
    'PROD017',
    'PROD018',
    'PROD021',
    'PROD022',
    'PROD023',
    'PROD025',
    'PROD026',
    'PROD027',
    'PROD028',
    'PROD029',
    'PROD030',
    'PROD031',
    'PROD032',
    'PROD033',
    'PROD034',
    'PROD035',
    'PROD037',
    'PROD038',
    'PROD039',
    'PROD040',
    'PROD041',
    'PROD043',
    'PROD044',
    'PROD045',
    'PROD046',
    'PROD047',
    'PROD049',
    'PROD051',
    'PROD052',
    'PROD053',
    'PROD054',
    'PROD055',
    'PROD059',
    'PROD064',
    'PROD065',
    'PROD066',
    'PROD068',
    'PROD070',
    'PROD071',
    'PROD073',
    'PROD075',
    'PROD076',
    'PROD077',
    'PROD078',
    'PROD080',
    'PROD085',
    'PROD086',
    'PROD088',
    'PROD089',
    'PROD092',
    'PROD094',
    'PROD096',
    'PROD098',
    'PROD100',
    'PROD102',
    'PROD103',
    'PROD104',
    'PROD106',
    'PROD109',
    'PROD110',
    'PROD112',
    'PROD113',
    'PROD114',
    'PROD118',
  };

  DatabaseService._();

  static final DatabaseService instance = DatabaseService._();
  static Database? _database;

  Future<Database> get database async {
    if (_database != null) return _database!;

    _database = await _inicializarBaseDatos();
    return _database!;
  }

  Future<Database> _inicializarBaseDatos() async {
    final rutaBase = await getDatabasesPath();
    final ruta = join(rutaBase, 'caja_registradora.db');

    return openDatabase(
      ruta,
      version: 8,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE productos (
            id TEXT PRIMARY KEY,
            nombre TEXT NOT NULL,
            precio_centimos INTEGER NOT NULL CHECK (precio_centimos >= 0),
            categoria TEXT NOT NULL,
            codigo_barras TEXT,
            marca TEXT NOT NULL DEFAULT '',
            presentacion TEXT NOT NULL DEFAULT '',
            imagen_path TEXT,
            activo INTEGER NOT NULL DEFAULT 1,
            es_demo INTEGER NOT NULL DEFAULT 0,
            stock_actual INTEGER NOT NULL DEFAULT 0 CHECK (stock_actual >= 0),
            stock_minimo INTEGER NOT NULL DEFAULT 0 CHECK (stock_minimo >= 0)
          )
        ''');

        await _normalizarCategorias(db);
        await _insertarProductosIniciales(db);
        await crearTablasVentas(db);
        await crearTablaMovimientosInventario(db);
        await crearTablaSincronizacionVentas(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute(
            "ALTER TABLE productos ADD COLUMN marca TEXT NOT NULL DEFAULT ''",
          );
          await db.execute(
            "ALTER TABLE productos ADD COLUMN presentacion TEXT NOT NULL DEFAULT ''",
          );
          await db.execute('ALTER TABLE productos ADD COLUMN imagen_path TEXT');
          await db.execute(
            'ALTER TABLE productos ADD COLUMN activo INTEGER NOT NULL DEFAULT 1',
          );
        }
        if (oldVersion < 3) {
          await _normalizarCategorias(db);
        }
        if (oldVersion < 4) {
          await db.execute(
            'ALTER TABLE productos ADD COLUMN es_demo INTEGER NOT NULL DEFAULT 0',
          );
          await _insertarProductosIniciales(db, reducirA70: true);
        }
        if (oldVersion < 5) {
          await crearTablasVentas(db);
        }
        if (oldVersion < 6) {
          await migrarInventarioV6(db, versionAnterior: oldVersion);
        }
        if (oldVersion < 7) {
          await db.execute('''
            UPDATE productos
            SET imagen_path = CASE id
              WHEN 'PROD035' THEN 'assets/images/products/PROD035_sublime_chocolate.jpg'
              WHEN 'PROD054' THEN 'assets/images/products/PROD054_coca_cola_15l.jpg'
            END
            WHERE (imagen_path IS NULL OR imagen_path = '')
              AND ((id = 'PROD035' AND nombre = 'Chocolate con leche' AND marca = 'Sublime' AND presentacion = 'barra')
                OR (id = 'PROD054' AND nombre = 'Gaseosa Coca-Cola regular' AND marca = 'Coca-Cola' AND presentacion = '1.5 L'))
          ''');
        }
        if (oldVersion < 8) {
          await crearTablaSincronizacionVentas(db);
        }
      },
    );
  }

  @visibleForTesting
  static void usarBaseDatosDePrueba(Database? database) {
    _database = database;
  }

  @visibleForTesting
  static Future<void> crearTablasVentas(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE ventas (
        id TEXT PRIMARY KEY,
        fecha TEXT NOT NULL,
        cajero_uid TEXT NOT NULL,
        cajero_nombre TEXT,
        subtotal_centimos INTEGER NOT NULL CHECK (subtotal_centimos >= 0),
        total_centimos INTEGER NOT NULL CHECK (total_centimos >= 0),
        estado TEXT NOT NULL CHECK (estado IN ('approved')),
        medio_pago TEXT NOT NULL CHECK (medio_pago IN ('cash', 'card', 'qr')),
        importe_recibido_centimos INTEGER NOT NULL CHECK (importe_recibido_centimos >= 0),
        vuelto_centimos INTEGER NOT NULL CHECK (vuelto_centimos >= 0),
        estado_pago TEXT NOT NULL CHECK (estado_pago IN ('approved'))
      )
    ''');
    await db.execute('''
      CREATE TABLE detalles_venta (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        venta_id TEXT NOT NULL REFERENCES ventas(id) ON DELETE CASCADE,
        producto_id TEXT NOT NULL,
        producto_nombre TEXT NOT NULL,
        producto_marca TEXT NOT NULL DEFAULT '',
        producto_presentacion TEXT NOT NULL DEFAULT '',
        producto_categoria TEXT NOT NULL DEFAULT '',
        cantidad INTEGER NOT NULL CHECK (cantidad > 0),
        precio_unitario_centimos INTEGER NOT NULL CHECK (precio_unitario_centimos >= 0),
        subtotal_centimos INTEGER NOT NULL CHECK (subtotal_centimos >= 0)
      )
    ''');
    await db.execute('''
      CREATE TABLE pagos (
        id TEXT PRIMARY KEY,
        venta_id TEXT NOT NULL UNIQUE REFERENCES ventas(id) ON DELETE CASCADE,
        operacion_id TEXT NOT NULL UNIQUE,
        medio_pago TEXT NOT NULL CHECK (medio_pago IN ('cash', 'card', 'qr')),
        importe_recibido_centimos INTEGER NOT NULL CHECK (importe_recibido_centimos >= 0),
        vuelto_centimos INTEGER NOT NULL CHECK (vuelto_centimos >= 0),
        estado TEXT NOT NULL CHECK (estado IN ('approved')),
        fecha TEXT NOT NULL
      )
    ''');
    await db.execute('CREATE INDEX idx_ventas_fecha ON ventas(fecha DESC)');
    await db.execute('CREATE INDEX idx_ventas_estado ON ventas(estado)');
  }

  @visibleForTesting
  static Future<void> crearTablaSincronizacionVentas(
    DatabaseExecutor db,
  ) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sincronizacion_ventas (
        venta_id TEXT PRIMARY KEY REFERENCES ventas(id) ON DELETE CASCADE,
        dispositivo_id TEXT NOT NULL,
        estado TEXT NOT NULL CHECK (estado IN ('pending', 'synced', 'conflict')),
        intentos INTEGER NOT NULL DEFAULT 0 CHECK (intentos >= 0),
        conflicto_json TEXT,
        actualizado_en TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_sincronizacion_ventas_estado
      ON sincronizacion_ventas(estado, actualizado_en)
    ''');
  }

  @visibleForTesting
  static Future<void> migrarInventarioV6(
    DatabaseExecutor db, {
    required int versionAnterior,
  }) async {
    await db.execute('''
      ALTER TABLE productos ADD COLUMN stock_actual
      INTEGER NOT NULL DEFAULT 0 CHECK (stock_actual >= 0)
    ''');
    await db.execute('''
      ALTER TABLE productos ADD COLUMN stock_minimo
      INTEGER NOT NULL DEFAULT 0 CHECK (stock_minimo >= 0)
    ''');
    // En la transición directa v4->v6, ventas se crea dentro de la misma
    // actualización y ya incluye el campo de categoría histórica.
    if (versionAnterior >= 5) {
      await db.execute('''
        ALTER TABLE detalles_venta ADD COLUMN producto_categoria
        TEXT NOT NULL DEFAULT ''
      ''');
    }
    await crearTablaMovimientosInventario(db);
  }

  @visibleForTesting
  static Future<void> crearTablaMovimientosInventario(
    DatabaseExecutor db,
  ) async {
    await db.execute('''
      CREATE TABLE movimientos_inventario (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        producto_id TEXT NOT NULL REFERENCES productos(id),
        tipo TEXT NOT NULL CHECK (tipo IN ('entrada', 'salida_manual', 'ajuste', 'salida_venta')),
        cantidad INTEGER NOT NULL CHECK (cantidad > 0),
        stock_anterior INTEGER NOT NULL CHECK (stock_anterior >= 0),
        stock_resultante INTEGER NOT NULL CHECK (stock_resultante >= 0),
        fecha TEXT NOT NULL,
        usuario_uid TEXT NOT NULL,
        usuario_nombre TEXT NOT NULL,
        motivo TEXT NOT NULL DEFAULT '',
        es_demo INTEGER NOT NULL DEFAULT 0 CHECK (es_demo IN (0, 1))
      )
    ''');
    await db.execute('''
      CREATE INDEX idx_movimientos_producto_fecha
      ON movimientos_inventario(producto_id, fecha DESC)
    ''');
  }

  Future<void> _insertarProductosIniciales(
    DatabaseExecutor db, {
    bool reducirA70 = false,
  }) async {
    const productosBase = <Producto>[
      Producto(
        id: 'PROD001',
        nombre: 'Arroz',
        precioCentimos: 450,
        categoria: 'Abarrotes',
        marca: 'Genérico',
        presentacion: '1 kg',
      ),
      Producto(
        id: 'PROD002',
        nombre: 'Aceite vegetal',
        precioCentimos: 990,
        categoria: 'Abarrotes',
        marca: 'Primor',
        presentacion: '1 litro',
      ),
      Producto(
        id: 'PROD003',
        nombre: 'Detergente',
        precioCentimos: 790,
        categoria: 'Limpieza',
        marca: 'Bolívar',
        presentacion: '800 g',
      ),
      Producto(
        id: 'PROD004',
        nombre: 'Agua embotellada',
        precioCentimos: 250,
        categoria: 'Bebidas',
        marca: 'Genérico',
        presentacion: '625 ml',
      ),
      Producto(
        id: 'PROD005',
        nombre: 'Leche evaporada',
        precioCentimos: 420,
        categoria: 'Lácteos',
        marca: 'Gloria',
        presentacion: '400 g',
      ),

      Producto(
        id: 'PROD006',
        nombre: 'Arroz',
        precioCentimos: 520,
        categoria: 'Abarrotes',
        marca: 'Costeño',
        presentacion: '1 kg',
      ),
      Producto(
        id: 'PROD007',
        nombre: 'Azúcar rubia',
        precioCentimos: 420,
        categoria: 'Abarrotes',
        marca: 'Genérico',
        presentacion: '1 kg',
      ),
      Producto(
        id: 'PROD008',
        nombre: 'Azúcar blanca',
        precioCentimos: 450,
        categoria: 'Abarrotes',
        marca: 'Genérico',
        presentacion: '1 kg',
      ),
      Producto(
        id: 'PROD009',
        nombre: 'Fideos spaghetti',
        precioCentimos: 350,
        categoria: 'Abarrotes',
        marca: 'Don Vittorio',
        presentacion: '500 g',
      ),
      Producto(
        id: 'PROD010',
        nombre: 'Fideos tallarín',
        precioCentimos: 330,
        categoria: 'Abarrotes',
        marca: 'Lavaggi',
        presentacion: '500 g',
      ),
      Producto(
        id: 'PROD011',
        nombre: 'Harina sin preparar',
        precioCentimos: 450,
        categoria: 'Abarrotes',
        marca: 'Nicolini',
        presentacion: '1 kg',
      ),
      Producto(
        id: 'PROD012',
        nombre: 'Sal de mesa',
        precioCentimos: 180,
        categoria: 'Abarrotes',
        marca: 'Genérico',
        presentacion: '1 kg',
      ),
      Producto(
        id: 'PROD013',
        nombre: 'Lentejas',
        precioCentimos: 480,
        categoria: 'Abarrotes',
        marca: 'Genérico',
        presentacion: '500 g',
      ),
      Producto(
        id: 'PROD014',
        nombre: 'Atún en agua',
        precioCentimos: 550,
        categoria: 'Abarrotes',
        marca: 'Florida',
        presentacion: '170 g',
      ),
      Producto(
        id: 'PROD015',
        nombre: 'Avena',
        precioCentimos: 420,
        categoria: 'Abarrotes',
        marca: '3 Ositos',
        presentacion: '300 g',
      ),
      Producto(
        id: 'PROD016',
        nombre: 'Café instantáneo',
        precioCentimos: 1250,
        categoria: 'Abarrotes',
        marca: 'Nescafé',
        presentacion: '100 g',
      ),
      Producto(
        id: 'PROD017',
        nombre: 'Mayonesa',
        precioCentimos: 650,
        categoria: 'Abarrotes',
        marca: 'Alacena',
        presentacion: ' x 500 g',
      ),
      Producto(
        id: 'PROD018',
        nombre: 'Ketchup',
        precioCentimos: 580,
        categoria: 'Abarrotes',
        marca: 'Alacena',
        presentacion: '400 g',
      ),
      Producto(
        id: 'PROD019',
        nombre: 'Aceite vegetal',
        precioCentimos: 550,
        categoria: 'Abarrotes',
        marca: 'Primor',
        presentacion: '500 ml',
      ),
      Producto(
        id: 'PROD020',
        nombre: 'Aceite vegetal',
        precioCentimos: 1850,
        categoria: 'Abarrotes',
        marca: 'Primor',
        presentacion: '2 litros',
      ),

      Producto(
        id: 'PROD021',
        nombre: 'Leche evaporada',
        precioCentimos: 450,
        categoria: 'Lácteos',
        marca: 'Ideal',
        presentacion: '400 g',
      ),
      Producto(
        id: 'PROD022',
        nombre: 'Leche UHT',
        precioCentimos: 520,
        categoria: 'Lácteos',
        marca: 'Gloria',
        presentacion: '1 litro',
      ),
      Producto(
        id: 'PROD023',
        nombre: 'Yogur de fresa',
        precioCentimos: 650,
        categoria: 'Lácteos',
        marca: 'Gloria',
        presentacion: '1 litro',
      ),
      Producto(
        id: 'PROD024',
        nombre: 'Queso edam',
        precioCentimos: 1250,
        categoria: 'Lácteos',
        marca: 'Genérico',
        presentacion: '250 g',
      ),
      Producto(
        id: 'PROD025',
        nombre: 'Agua sin gas',
        precioCentimos: 200,
        categoria: 'Bebidas',
        marca: 'San Luis',
        presentacion: '625 ml',
      ),
      Producto(
        id: 'PROD026',
        nombre: 'Agua con gas',
        precioCentimos: 250,
        categoria: 'Bebidas',
        marca: 'San Luis',
        presentacion: '625 ml',
      ),
      Producto(
        id: 'PROD027',
        nombre: 'Gaseosa cola',
        precioCentimos: 350,
        categoria: 'Bebidas',
        marca: 'Coca-Cola',
        presentacion: '500 ml',
      ),
      Producto(
        id: 'PROD028',
        nombre: 'Gaseosa amarilla',
        precioCentimos: 300,
        categoria: 'Bebidas',
        marca: 'Inca Kola',
        presentacion: '500 ml',
      ),
      Producto(
        id: 'PROD029',
        nombre: 'Jugo de durazno',
        precioCentimos: 250,
        categoria: 'Bebidas',
        marca: 'Frugos',
        presentacion: '300 ml',
      ),
      Producto(
        id: 'PROD030',
        nombre: 'Bebida hidratante',
        precioCentimos: 450,
        categoria: 'Bebidas',
        marca: 'Sporade',
        presentacion: '500 ml',
      ),

      Producto(
        id: 'PROD031',
        nombre: 'Galletas de vainilla',
        precioCentimos: 250,
        categoria: 'Snacks y galletas',
        marca: 'Field',
        presentacion: '6 unidades',
      ),
      Producto(
        id: 'PROD032',
        nombre: 'Galletas de chocolate',
        precioCentimos: 320,
        categoria: 'Snacks y galletas',
        marca: 'Casino',
        presentacion: 'paquete',
      ),
      Producto(
        id: 'PROD033',
        nombre: 'Galletas rellenas',
        precioCentimos: 280,
        categoria: 'Snacks y galletas',
        marca: 'Oreo',
        presentacion: 'paquete',
      ),
      Producto(
        id: 'PROD034',
        nombre: 'Papas fritas',
        precioCentimos: 250,
        categoria: 'Snacks y galletas',
        marca: 'Lays',
        presentacion: 'paquete',
      ),
      Producto(
        id: 'PROD035',
        nombre: 'Chocolate con leche',
        precioCentimos: 450,
        categoria: 'Snacks y galletas',
        marca: 'Sublime',
        presentacion: 'barra',
        imagenPath: 'assets/images/products/PROD035_sublime_chocolate.jpg',
      ),
      Producto(
        id: 'PROD036',
        nombre: 'Caramelos surtidos',
        precioCentimos: 200,
        categoria: 'Snacks y galletas',
        marca: 'Arcor',
        presentacion: 'bolsa',
      ),

      Producto(
        id: 'PROD037',
        nombre: 'Detergente en polvo',
        precioCentimos: 850,
        categoria: 'Limpieza',
        marca: 'Bolívar',
        presentacion: '800 g',
      ),
      Producto(
        id: 'PROD038',
        nombre: 'Detergente en polvo',
        precioCentimos: 900,
        categoria: 'Limpieza',
        marca: 'Ariel',
        presentacion: '800 g',
      ),
      Producto(
        id: 'PROD039',
        nombre: 'Lavavajillas',
        precioCentimos: 450,
        categoria: 'Limpieza',
        marca: 'Sapolio',
        presentacion: '750 ml',
      ),
      Producto(
        id: 'PROD040',
        nombre: 'Lejía',
        precioCentimos: 350,
        categoria: 'Limpieza',
        marca: 'Clorox',
        presentacion: '1 litro',
      ),
      Producto(
        id: 'PROD041',
        nombre: 'Limpiador multiusos',
        precioCentimos: 550,
        categoria: 'Limpieza',
        marca: 'Poett',
        presentacion: '900 ml',
      ),
      Producto(
        id: 'PROD042',
        nombre: 'Jabón para ropa',
        precioCentimos: 300,
        categoria: 'Limpieza',
        marca: 'Bolívar',
        presentacion: 'barra',
      ),

      Producto(
        id: 'PROD043',
        nombre: 'Champú',
        precioCentimos: 950,
        categoria: 'Cuidado personal',
        marca: 'Head & Shoulders',
        presentacion: '375 ml',
      ),
      Producto(
        id: 'PROD044',
        nombre: 'Pasta dental',
        precioCentimos: 650,
        categoria: 'Cuidado personal',
        marca: 'Colgate',
        presentacion: '150 g',
      ),
      Producto(
        id: 'PROD045',
        nombre: 'Jabón de tocador',
        precioCentimos: 300,
        categoria: 'Cuidado personal',
        marca: 'Protex',
        presentacion: 'barra',
      ),
      Producto(
        id: 'PROD046',
        nombre: 'Papel higiénico',
        precioCentimos: 750,
        categoria: 'Cuidado personal',
        marca: 'Elite',
        presentacion: '4 rollos',
      ),
      Producto(
        id: 'PROD047',
        nombre: 'Desodorante',
        precioCentimos: 950,
        categoria: 'Cuidado personal',
        marca: 'Rexona',
        presentacion: '150 ml',
      ),
      Producto(
        id: 'PROD048',
        nombre: 'Cepillo dental',
        precioCentimos: 450,
        categoria: 'Cuidado personal',
        marca: 'Colgate',
        presentacion: '1 unidad',
      ),

      Producto(
        id: 'PROD049',
        nombre: 'Pilas alcalinas',
        precioCentimos: 650,
        categoria: 'Hogar',
        marca: 'Duracell',
        presentacion: '2 unidades',
      ),
      Producto(
        id: 'PROD050',
        nombre: 'Fósforos',
        precioCentimos: 150,
        categoria: 'Hogar',
        marca: 'Genérico',
        presentacion: 'caja',
      ),
    ];

    const productosAdicionales = <Producto>[
      Producto(
        id: 'PROD051',
        nombre: 'Gaseosa Pepsi regular',
        marca: 'Pepsi',
        presentacion: '500 ml',
        categoria: 'Bebidas',
        precioCentimos: 300,
      ),
      Producto(
        id: 'PROD052',
        nombre: 'Agua sin gas',
        marca: 'Cielo',
        presentacion: '625 ml',
        categoria: 'Bebidas',
        precioCentimos: 180,
      ),
      Producto(
        id: 'PROD053',
        nombre: 'Néctar de durazno',
        marca: 'Pulp',
        presentacion: '300 ml',
        categoria: 'Bebidas',
        precioCentimos: 200,
      ),
      Producto(
        id: 'PROD054',
        nombre: 'Gaseosa Coca-Cola regular',
        marca: 'Coca-Cola',
        presentacion: '1.5 L',
        categoria: 'Bebidas',
        precioCentimos: 750,
        imagenPath: 'assets/images/products/PROD054_coca_cola_15l.jpg',
      ),
      Producto(
        id: 'PROD055',
        nombre: 'Gaseosa Inca Kola regular',
        marca: 'Inca Kola',
        presentacion: '1.5 L',
        categoria: 'Bebidas',
        precioCentimos: 700,
      ),
      Producto(
        id: 'PROD056',
        nombre: 'Gaseosa Pepsi regular',
        marca: 'Pepsi',
        presentacion: '1.5 L',
        categoria: 'Bebidas',
        precioCentimos: 650,
      ),
      Producto(
        id: 'PROD057',
        nombre: 'Agua San Luis sin gas',
        marca: 'San Luis',
        presentacion: '1.5 L',
        categoria: 'Bebidas',
        precioCentimos: 350,
      ),
      Producto(
        id: 'PROD058',
        nombre: 'Agua Cielo sin gas',
        marca: 'Cielo',
        presentacion: '2.5 L',
        categoria: 'Bebidas',
        precioCentimos: 400,
      ),
      Producto(
        id: 'PROD059',
        nombre: 'Jugo de naranja',
        marca: 'Frugos',
        presentacion: '1 L',
        categoria: 'Bebidas',
        precioCentimos: 650,
      ),
      Producto(
        id: 'PROD060',
        nombre: 'Bebida hidratante sabor frutas',
        marca: 'Gatorade',
        presentacion: '500 ml',
        categoria: 'Bebidas',
        precioCentimos: 450,
      ),
      Producto(
        id: 'PROD061',
        nombre: 'Néctar de durazno',
        marca: 'Pulp',
        presentacion: '1 L',
        categoria: 'Bebidas',
        precioCentimos: 500,
      ),
      Producto(
        id: 'PROD062',
        nombre: 'Manjar blanco',
        marca: 'Gloria',
        presentacion: '250 g',
        categoria: 'Lácteos',
        precioCentimos: 450,
      ),
      Producto(
        id: 'PROD063',
        nombre: 'Queso fresco',
        marca: 'Laive',
        presentacion: '250 g',
        categoria: 'Lácteos',
        precioCentimos: 440,
      ),
      Producto(
        id: 'PROD064',
        nombre: 'Leche UHT entera',
        marca: 'Laive',
        presentacion: '1 L',
        categoria: 'Lácteos',
        precioCentimos: 580,
      ),
      Producto(
        id: 'PROD065',
        nombre: 'Leche UHT entera',
        marca: 'Gloria',
        presentacion: '1 L sin lactosa',
        categoria: 'Lácteos',
        precioCentimos: 650,
      ),
      Producto(
        id: 'PROD066',
        nombre: 'Yogur bebible de fresa',
        marca: 'Laive',
        presentacion: '1 L',
        categoria: 'Lácteos',
        precioCentimos: 700,
      ),
      Producto(
        id: 'PROD067',
        nombre: 'Yogur bebible de vainilla',
        marca: 'Gloria',
        presentacion: '1 L',
        categoria: 'Lácteos',
        precioCentimos: 650,
      ),
      Producto(
        id: 'PROD068',
        nombre: 'Leche evaporada entera',
        marca: 'Bonlé',
        presentacion: '400 g',
        categoria: 'Lácteos',
        precioCentimos: 400,
      ),
      Producto(
        id: 'PROD069',
        nombre: 'Yogur bebible de fresa',
        marca: 'Bonlé',
        presentacion: '1 L',
        categoria: 'Lácteos',
        precioCentimos: 600,
      ),
      Producto(
        id: 'PROD070',
        nombre: 'Queso edam',
        marca: 'Laive',
        presentacion: '250 g',
        categoria: 'Lácteos',
        precioCentimos: 1500,
      ),
      Producto(
        id: 'PROD071',
        nombre: 'Arroz extra',
        marca: 'Costeño',
        presentacion: '5 kg',
        categoria: 'Abarrotes',
        precioCentimos: 2350,
      ),
      Producto(
        id: 'PROD072',
        nombre: 'Arroz extra',
        marca: 'Paisana',
        presentacion: '1 kg',
        categoria: 'Abarrotes',
        precioCentimos: 480,
      ),
      Producto(
        id: 'PROD073',
        nombre: 'Aceite vegetal',
        marca: 'Primor',
        presentacion: '900 ml',
        categoria: 'Abarrotes',
        precioCentimos: 850,
      ),
      Producto(
        id: 'PROD074',
        nombre: 'Aceite vegetal',
        marca: 'Cocinero',
        presentacion: '1 L',
        categoria: 'Abarrotes',
        precioCentimos: 780,
      ),
      Producto(
        id: 'PROD075',
        nombre: 'Fideos spaghetti',
        marca: 'Nicolini',
        presentacion: '500 g',
        categoria: 'Abarrotes',
        precioCentimos: 350,
      ),
      Producto(
        id: 'PROD076',
        nombre: 'Fideos codito',
        marca: 'Don Vittorio',
        presentacion: '250 g',
        categoria: 'Abarrotes',
        precioCentimos: 220,
      ),
      Producto(
        id: 'PROD077',
        nombre: 'Avena tradicional',
        marca: '3 Ositos',
        presentacion: '160 g',
        categoria: 'Abarrotes',
        precioCentimos: 250,
      ),
      Producto(
        id: 'PROD078',
        nombre: 'Café instantáneo clásico',
        marca: 'Nescafé',
        presentacion: '170 g',
        categoria: 'Abarrotes',
        precioCentimos: 2200,
      ),
      Producto(
        id: 'PROD079',
        nombre: 'Mayonesa clásica',
        marca: 'Alacena',
        presentacion: '350 g',
        categoria: 'Abarrotes',
        precioCentimos: 550,
      ),
      Producto(
        id: 'PROD080',
        nombre: 'Atún en aceite',
        marca: 'Florida',
        presentacion: '170 g',
        categoria: 'Abarrotes',
        precioCentimos: 580,
      ),
      Producto(
        id: 'PROD081',
        nombre: 'Azúcar rubia',
        marca: 'Cartavio',
        presentacion: '1 kg',
        categoria: 'Abarrotes',
        precioCentimos: 450,
      ),
      Producto(
        id: 'PROD082',
        nombre: 'Harina preparada',
        marca: 'Nicolini',
        presentacion: '1 kg',
        categoria: 'Abarrotes',
        precioCentimos: 500,
      ),
      Producto(
        id: 'PROD083',
        nombre: 'Sal de mesa yodada',
        marca: 'Emsal',
        presentacion: '1 kg',
        categoria: 'Abarrotes',
        precioCentimos: 220,
      ),
      Producto(
        id: 'PROD084',
        nombre: 'Lenteja',
        marca: 'Costeño',
        presentacion: '500 g',
        categoria: 'Abarrotes',
        precioCentimos: 550,
      ),
      Producto(
        id: 'PROD085',
        nombre: 'Galletas bañadas en chocolate',
        marca: 'Princesa',
        presentacion: 'paquete',
        categoria: 'Snacks y galletas',
        precioCentimos: 150,
      ),
      Producto(
        id: 'PROD086',
        nombre: 'Galletas de chocolate',
        marca: 'Pícaras',
        presentacion: 'paquete',
        categoria: 'Snacks y galletas',
        precioCentimos: 180,
      ),
      Producto(
        id: 'PROD087',
        nombre: 'Galletas Oreo clásicas',
        marca: 'Oreo',
        presentacion: 'paquete 6 unidades',
        categoria: 'Snacks y galletas',
        precioCentimos: 250,
      ),
      Producto(
        id: 'PROD088',
        nombre: 'Papas fritas sabor crema y cebolla',
        marca: 'Lay’s',
        presentacion: 'paquete',
        categoria: 'Snacks y galletas',
        precioCentimos: 350,
      ),
      Producto(
        id: 'PROD089',
        nombre: 'Papas fritas sabor queso',
        marca: 'Doritos',
        presentacion: 'paquete',
        categoria: 'Snacks y galletas',
        precioCentimos: 350,
      ),
      Producto(
        id: 'PROD090',
        nombre: 'Chocolate con leche',
        marca: 'Sublime',
        presentacion: 'barra grande',
        categoria: 'Snacks y galletas',
        precioCentimos: 550,
      ),
      Producto(
        id: 'PROD091',
        nombre: 'Galletas de vainilla',
        marca: 'Field',
        presentacion: 'paquete',
        categoria: 'Snacks y galletas',
        precioCentimos: 280,
      ),
      Producto(
        id: 'PROD092',
        nombre: 'Galletas wafer de chocolate',
        marca: 'Casino',
        presentacion: 'paquete',
        categoria: 'Snacks y galletas',
        precioCentimos: 300,
      ),
      Producto(
        id: 'PROD093',
        nombre: 'Chocolate con maní',
        marca: 'Sublime',
        presentacion: 'barra',
        categoria: 'Snacks y galletas',
        precioCentimos: 350,
      ),
      Producto(
        id: 'PROD094',
        nombre: 'Detergente en polvo',
        marca: 'Ace',
        presentacion: '800 g',
        categoria: 'Limpieza',
        precioCentimos: 850,
      ),
      Producto(
        id: 'PROD095',
        nombre: 'Detergente en polvo',
        marca: 'Bolívar',
        presentacion: '2 kg',
        categoria: 'Limpieza',
        precioCentimos: 1850,
      ),
      Producto(
        id: 'PROD096',
        nombre: 'Detergente líquido',
        marca: 'Ariel',
        presentacion: '700 ml',
        categoria: 'Limpieza',
        precioCentimos: 1200,
      ),
      Producto(
        id: 'PROD097',
        nombre: 'Lavavajillas líquido',
        marca: 'Sapolio',
        presentacion: '500 ml',
        categoria: 'Limpieza',
        precioCentimos: 350,
      ),
      Producto(
        id: 'PROD098',
        nombre: 'Lejía tradicional',
        marca: 'Clorox',
        presentacion: '2 L',
        categoria: 'Limpieza',
        precioCentimos: 650,
      ),
      Producto(
        id: 'PROD099',
        nombre: 'Limpiador de pisos floral',
        marca: 'Poett',
        presentacion: '900 ml',
        categoria: 'Limpieza',
        precioCentimos: 550,
      ),
      Producto(
        id: 'PROD100',
        nombre: 'Suavizante de ropa',
        marca: 'Bolívar',
        presentacion: '700 ml',
        categoria: 'Limpieza',
        precioCentimos: 650,
      ),
      Producto(
        id: 'PROD101',
        nombre: 'Acondicionador reparación',
        marca: 'Head & Shoulders',
        presentacion: '375 ml',
        categoria: 'Cuidado personal',
        precioCentimos: 1200,
      ),
      Producto(
        id: 'PROD102',
        nombre: 'Champú reparación',
        marca: 'Pantene',
        presentacion: '400 ml',
        categoria: 'Cuidado personal',
        precioCentimos: 1400,
      ),
      Producto(
        id: 'PROD103',
        nombre: 'Champú hidratación',
        marca: 'Sedal',
        presentacion: '340 ml',
        categoria: 'Cuidado personal',
        precioCentimos: 900,
      ),
      Producto(
        id: 'PROD104',
        nombre: 'Pasta dental triple acción',
        marca: 'Colgate',
        presentacion: '90 g',
        categoria: 'Cuidado personal',
        precioCentimos: 450,
      ),
      Producto(
        id: 'PROD105',
        nombre: 'Jabón antibacterial',
        marca: 'Protex',
        presentacion: 'barra 110 g',
        categoria: 'Cuidado personal',
        precioCentimos: 350,
      ),
      Producto(
        id: 'PROD106',
        nombre: 'Desodorante roll-on',
        marca: 'Rexona',
        presentacion: '50 ml',
        categoria: 'Cuidado personal',
        precioCentimos: 1100,
      ),
      Producto(
        id: 'PROD107',
        nombre: 'Servilletas de papel',
        marca: 'Elite',
        presentacion: 'paquete de 100 unidades',
        categoria: 'Hogar',
        precioCentimos: 550,
      ),
      Producto(
        id: 'PROD108',
        nombre: 'Cepillo dental medio',
        marca: 'Colgate',
        presentacion: '1 unidad',
        categoria: 'Cuidado personal',
        precioCentimos: 350,
      ),
      Producto(
        id: 'PROD109',
        nombre: 'Jabón de tocador',
        marca: 'Dove',
        presentacion: 'barra 90 g',
        categoria: 'Cuidado personal',
        precioCentimos: 500,
      ),
      Producto(
        id: 'PROD110',
        nombre: 'Papel toalla',
        marca: 'Elite',
        presentacion: '2 rollos',
        categoria: 'Hogar',
        precioCentimos: 750,
      ),
      Producto(
        id: 'PROD111',
        nombre: 'Pilas alcalinas AA',
        marca: 'Duracell',
        presentacion: '2 unidades',
        categoria: 'Hogar',
        precioCentimos: 850,
      ),
      Producto(
        id: 'PROD112',
        nombre: 'Fósforos de seguridad',
        marca: 'Inti',
        presentacion: 'caja',
        categoria: 'Hogar',
        precioCentimos: 180,
      ),
      Producto(
        id: 'PROD113',
        nombre: 'Esponja multiuso',
        marca: 'Scotch-Brite',
        presentacion: '1 unidad',
        categoria: 'Hogar',
        precioCentimos: 350,
      ),
      Producto(
        id: 'PROD114',
        nombre: 'Bolsa para basura',
        marca: 'Rey',
        presentacion: 'paquete 10 unidades',
        categoria: 'Hogar',
        precioCentimos: 600,
      ),
      Producto(
        id: 'PROD115',
        nombre: 'Vela blanca',
        marca: 'Gloria',
        presentacion: '1 unidad',
        categoria: 'Hogar',
        precioCentimos: 250,
      ),
      Producto(
        id: 'PROD116',
        nombre: 'Taza de vidrio',
        marca: 'Récord',
        presentacion: '1 unidad',
        categoria: 'Cocina',
        precioCentimos: 500,
      ),
      Producto(
        id: 'PROD117',
        nombre: 'Contenedor plástico para alimentos',
        marca: 'Rey',
        presentacion: '1 unidad',
        categoria: 'Cocina',
        precioCentimos: 700,
      ),
      Producto(
        id: 'PROD118',
        nombre: 'Papel aluminio',
        marca: 'Rey',
        presentacion: 'rollo 7.5 m',
        categoria: 'Cocina',
        precioCentimos: 550,
      ),
      Producto(
        id: 'PROD119',
        nombre: 'Film plástico para alimentos',
        marca: 'Rey',
        presentacion: 'rollo',
        categoria: 'Cocina',
        precioCentimos: 500,
      ),
      Producto(
        id: 'PROD120',
        nombre: 'Vasos descartables',
        marca: 'Rey',
        presentacion: '50 unidades',
        categoria: 'Cocina',
        precioCentimos: 500,
      ),
    ];
    final productosCatalogo = [...productosBase, ...productosAdicionales];
    final idsDemostracion = reducirA70
        ? await _retirarSemillasNoSeleccionadas(db, productosCatalogo)
        : productosDemo70Ids;

    final filas = await db.query(
      'productos',
      columns: ['id', 'nombre', 'marca', 'presentacion'],
    );
    final ids = filas.map((fila) => fila['id'] as String).toSet();
    String identidad(String nombre, String marca, String presentacion) =>
        '${nombre.trim().toLowerCase()}|${marca.trim().toLowerCase()}|${presentacion.trim().toLowerCase()}';
    final identidades = filas
        .map(
          (fila) => identidad(
            fila['nombre'] as String,
            fila['marca'] as String? ?? '',
            fila['presentacion'] as String? ?? '',
          ),
        )
        .toSet();
    final batch = db.batch();
    for (final producto in productosCatalogo) {
      if (!idsDemostracion.contains(producto.id)) continue;
      final clave = identidad(
        producto.nombre,
        producto.marca,
        producto.presentacion,
      );
      if (!ids.contains(producto.id) && !identidades.contains(clave)) {
        final datos = producto.toMap()..['es_demo'] = 1;
        batch.insert(
          'productos',
          datos,
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        ids.add(producto.id);
        identidades.add(clave);
      }
    }
    await batch.commit(noResult: true);
  }

  Future<Set<String>> _retirarSemillasNoSeleccionadas(
    DatabaseExecutor db,
    List<Producto> productosCatalogo,
  ) async {
    final semillas = {
      for (final producto in productosCatalogo) producto.id: producto,
    };
    final idsIniciales = semillas.keys.toList(growable: false);
    final filas = (await db.query(
      'productos',
      where: 'id IN (${List.filled(idsIniciales.length, '?').join(',')})',
      whereArgs: idsIniciales,
    )).toList();
    final idsDemostracion = Set<String>.of(productosDemo70Ids);
    filas.sort((a, b) {
      final aSeleccionado = productosDemo70Ids.contains(a['id']);
      final bSeleccionado = productosDemo70Ids.contains(b['id']);
      return aSeleccionado == bSeleccionado
          ? (a['id'] as String).compareTo(b['id'] as String)
          : (aSeleccionado ? -1 : 1);
    });
    final batch = db.batch();

    for (final fila in filas) {
      final id = fila['id'] as String;
      final datosSemilla = semillas[id]!.toMap();
      const camposProtegidos = [
        'nombre',
        'precio_centimos',
        'categoria',
        'codigo_barras',
        'marca',
        'presentacion',
        'imagen_path',
        'activo',
      ];
      final sinCambios = camposProtegidos.every(
        (campo) => fila[campo] == datosSemilla[campo],
      );
      if (productosDemo70Ids.contains(id)) {
        if (!sinCambios || (fila['activo'] as int? ?? 1) == 0) {
          // Se conserva la personalización o desactivación del usuario y se
          // usa otra semilla intacta cuando está disponible.
          idsDemostracion.remove(id);
          batch.update(
            'productos',
            {'es_demo': 0},
            where: 'id = ?',
            whereArgs: [id],
          );
        } else {
          batch.update(
            'productos',
            {'es_demo': 1},
            where: 'id = ?',
            whereArgs: [id],
          );
        }
        continue;
      }

      // Solo se retiran las filas de demostración intactas. Si alguien editó
      // precio, imagen, código, estado u otro dato, la fila se conserva.
      if (sinCambios && idsDemostracion.length < productosDemo70Ids.length) {
        idsDemostracion.add(id);
        batch.update(
          'productos',
          {'es_demo': 1},
          where: 'id = ?',
          whereArgs: [id],
        );
      } else if (sinCambios) {
        batch.delete('productos', where: 'id = ?', whereArgs: [id]);
      } else {
        // Una semilla editada deja de contar como demostración, pero conserva
        // su fila, identificador, precio, código, imagen y estado.
        batch.update(
          'productos',
          {'es_demo': 0},
          where: 'id = ?',
          whereArgs: [id],
        );
      }
    }

    await batch.commit(noResult: true);
    return idsDemostracion;
  }

  Future<void> _normalizarCategorias(DatabaseExecutor db) async {
    await db.update(
      'productos',
      {'categoria': 'Snacks y galletas'},
      where: 'LOWER(categoria) = ?',
      whereArgs: ['snacks'],
    );
    await db.rawUpdate('''
      UPDATE productos SET categoria = CASE
        WHEN LOWER(nombre) LIKE '%leche%' OR LOWER(nombre) LIKE '%yogur%' OR LOWER(nombre) LIKE '%queso%' OR LOWER(nombre) LIKE '%mantequilla%' OR LOWER(marca) LIKE '%bonlé%' THEN 'Lácteos'
        WHEN LOWER(nombre) LIKE '%agua%' OR LOWER(nombre) LIKE '%gaseosa%' OR LOWER(nombre) LIKE '%jugo%' OR LOWER(nombre) LIKE '%bebida%' THEN 'Bebidas'
        ELSE 'Otros' END
      WHERE LOWER(categoria) IN ('bebidas y lácteos', 'bebidas y lacteos')
    ''');
  }

  Future<void> cerrar() async {
    final db = _database;
    if (db != null) {
      await db.close();
      _database = null;
    }
  }
}
