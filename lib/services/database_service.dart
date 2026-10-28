import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import '../models/producto.dart';

class DatabaseService {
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
      version: 2,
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
            activo INTEGER NOT NULL DEFAULT 1
          )
        ''');

        await _insertarProductosIniciales(db);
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

          // Los productos anteriores se conservan.
          await _insertarProductosIniciales(db);
        }
      },
    );
  }

  Future<void> _insertarProductosIniciales(DatabaseExecutor db) async {
    const productos = <Producto>[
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
        categoria: 'Bebidas y lácteos',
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
        categoria: 'Bebidas y lácteos',
        marca: 'Ideal',
        presentacion: '400 g',
      ),
      Producto(
        id: 'PROD022',
        nombre: 'Leche UHT',
        precioCentimos: 520,
        categoria: 'Bebidas y lácteos',
        marca: 'Gloria',
        presentacion: '1 litro',
      ),
      Producto(
        id: 'PROD023',
        nombre: 'Yogur de fresa',
        precioCentimos: 650,
        categoria: 'Bebidas y lácteos',
        marca: 'Gloria',
        presentacion: '1 litro',
      ),
      Producto(
        id: 'PROD024',
        nombre: 'Queso edam',
        precioCentimos: 1250,
        categoria: 'Bebidas y lácteos',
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

    final batch = db.batch();

    for (final producto in productos) {
      batch.insert(
        'productos',
        producto.toMap(),
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }

    await batch.commit(noResult: true);
  }

  Future<void> cerrar() async {
    final db = _database;
    if (db != null) {
      await db.close();
      _database = null;
    }
  }
}
