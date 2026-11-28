import 'package:flutter/material.dart';

import '../../models/producto.dart';
import '../../services/catalogo_service.dart';
import 'producto_form_screen.dart';

class ProductosScreen extends StatefulWidget {
  const ProductosScreen({super.key});

  @override
  State<ProductosScreen> createState() => _ProductosScreenState();
}

class _ProductosScreenState extends State<ProductosScreen> {
  List<Producto> _productos = [];
  List<String> _categorias = [];

  String _categoriaSeleccionada = 'Todas';
  String _busqueda = '';
  final TextEditingController _busquedaController = TextEditingController();

  bool _cargando = true;
  String? _error;

  static const Map<String, IconData> _iconos = {
    'Todas': Icons.grid_view_rounded,
    'Abarrotes': Icons.shopping_basket_outlined,
    'Bebidas': Icons.local_drink_outlined,
    'Lácteos': Icons.egg_alt_outlined,
    'Snacks y galletas': Icons.cookie_outlined,
    'Limpieza': Icons.cleaning_services_outlined,
    'Cuidado personal': Icons.spa_outlined,
    'Hogar': Icons.home_outlined,
  };

  @override
  void initState() {
    super.initState();
    _cargarCatalogo();
  }

  @override
  void dispose() {
    _busquedaController.dispose();
    super.dispose();
  }

  // CARGAR PRODUCTOS Y CATEGORIAS
  Future<void> _cargarCatalogo() async {
    try {
      final resultados = await CatalogoService.obtenerProductos();
      final categorias = await CatalogoService.obtenerCategorias();

      if (!mounted) return;

      setState(() {
        _productos = resultados;
        _categorias = categorias;
        _cargando = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _cargando = false;
        _error = e.toString();
      });
    }
  }

  // FILTRAR PRODUCTOS
  List<Producto> get _productosFiltrados {
    return _productos.where((producto) {
      final texto = _busqueda.trim().toLowerCase();
      final coincideCategoria =
          texto.isNotEmpty ||
          _categoriaSeleccionada == 'Todas' ||
          producto.categoria == _categoriaSeleccionada;

      final coincideTexto =
          texto.isEmpty ||
          producto.nombre.toLowerCase().contains(texto) ||
          producto.marca.toLowerCase().contains(texto) ||
          producto.categoria.toLowerCase().contains(texto) ||
          producto.presentacion.toLowerCase().contains(texto) ||
          (producto.codigoBarras ?? '').contains(texto);

      return coincideCategoria && coincideTexto;
    }).toList();
  }

  // CONTAR PRODUCTOS POR CATEGORIA
  int _cantidadEnCategoria(String categoria) {
    if (categoria == 'Todas') return _productos.length;

    return _productos
        .where((producto) => producto.categoria == categoria)
        .length;
  }

  // SELECCIONAR CATEGORIA
  void _seleccionarCategoria(String categoria) {
    setState(() {
      _categoriaSeleccionada = categoria;
    });
  }

  // REGISTRAR UN PRODUCTO NUEVO
  Future<void> _nuevoProducto() async {
    final resultado = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (context) => const ProductoFormScreen()),
    );

    if (resultado == true) {
      await _cargarCatalogo();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Producto registrado correctamente')),
      );
    }
  }

  // EDITAR UN PRODUCTO EXISTENTE
  Future<void> _editarProducto(Producto producto) async {
    final resultado = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (context) => ProductoFormScreen(producto: producto),
      ),
    );

    if (resultado == true) {
      await _cargarCatalogo();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Producto actualizado correctamente')),
      );
    }
  }

  // RETIRAR UN PRODUCTO DEL CATALOGO
  Future<void> _eliminarProducto(Producto producto) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Retirar producto'),
          content: Text('¿Deseas retirar "${producto.nombre}" del catálogo?'),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext, false);
              },
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(dialogContext, true);
              },
              child: const Text('Retirar'),
            ),
          ],
        );
      },
    );

    if (confirmar != true) return;

    try {
      await CatalogoService.desactivarProducto(producto.id);
      await _cargarCatalogo();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Producto retirado del catálogo')),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo retirar el producto: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final productos = _productosFiltrados;

    if (_cargando) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 48, color: Colors.red),
              const SizedBox(height: 12),
              const Text('No se pudo cargar el catálogo'),
              const SizedBox(height: 8),
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () {
                  setState(() => _cargando = true);
                  _cargarCatalogo();
                },
                icon: const Icon(Icons.refresh),
                label: const Text('Reintentar'),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _cargarCatalogo,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          // ENCABEZADO
          Row(
            children: [
              Expanded(
                child: Text(
                  'Catálogo de productos',
                  style: tema.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Actualizar catálogo',
                onPressed: _cargarCatalogo,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),

          const SizedBox(height: 4),

          Text(
            '${_productos.length} productos registrados',
            style: tema.textTheme.bodyMedium?.copyWith(
              color: tema.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Los precios iniciales son referenciales y pueden editarse.',
            style: tema.textTheme.bodySmall?.copyWith(
              color: tema.colorScheme.onSurfaceVariant,
            ),
          ),

          const SizedBox(height: 16),

          // BOTON PARA AGREGAR PRODUCTOS
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _nuevoProducto,
              icon: const Icon(Icons.add),
              label: const Text('Nuevo producto'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ),

          const SizedBox(height: 20),

          // BUSCADOR
          TextField(
            controller: _busquedaController,
            onChanged: (valor) {
              setState(() => _busqueda = valor);
            },
            decoration: InputDecoration(
              hintText: 'Buscar nombre, marca o código...',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _busqueda.isEmpty
                  ? null
                  : IconButton(
                      onPressed: () {
                        _busquedaController.clear();
                        setState(() {
                          _busqueda = '';
                          _categoriaSeleccionada = 'Todas';
                        });
                      },
                      icon: const Icon(Icons.close),
                    ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              filled: true,
            ),
          ),

          if (_busqueda.trim().isEmpty) ...[
            const SizedBox(height: 24),

            // CATEGORIAS
            Text(
              'Categorías',
              style: tema.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 12),

            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _categorias.length + 1,
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 180,
                mainAxisExtent: 112,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
              ),
              itemBuilder: (context, index) {
                final categoria = index == 0 ? 'Todas' : _categorias[index - 1];

                final seleccionada = _categoriaSeleccionada == categoria;

                return Card(
                  elevation: seleccionada ? 2 : 0,
                  color: seleccionada
                      ? tema.colorScheme.primaryContainer
                      : tema.colorScheme.surfaceContainerLow,
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _seleccionarCategoria(categoria),
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            _iconos[categoria] ?? Icons.category_outlined,
                            size: 28,
                            color: seleccionada
                                ? tema.colorScheme.onPrimaryContainer
                                : tema.colorScheme.primary,
                          ),
                          const SizedBox(height: 7),
                          Text(
                            categoria,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: tema.textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: seleccionada
                                  ? tema.colorScheme.onPrimaryContainer
                                  : null,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${_cantidadEnCategoria(categoria)} productos',
                            style: tema.textTheme.bodySmall?.copyWith(
                              color: seleccionada
                                  ? tema.colorScheme.onPrimaryContainer
                                  : tema.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ],

          const SizedBox(height: 16),

          // TITULO DE LA LISTA
          Row(
            children: [
              Expanded(
                child: Text(
                  _busqueda.trim().isNotEmpty
                      ? 'Resultados de búsqueda'
                      : _categoriaSeleccionada == 'Todas'
                      ? 'Todos los productos'
                      : _categoriaSeleccionada,
                  style: tema.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Text(
                _busqueda.trim().isNotEmpty
                    ? '${productos.length} coincidencias'
                    : '${productos.length} productos',
              ),
            ],
          ),

          const SizedBox(height: 12),

          // PRODUCTOS
          if (productos.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 36),
              child: Center(child: Text('No se encontraron productos.')),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final ancho = constraints.maxWidth;

                final columnas = ancho >= 800
                    ? 4
                    : ancho >= 520
                    ? 3
                    : 2;

                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: productos.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columnas,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    mainAxisExtent: 258,
                  ),
                  itemBuilder: (context, index) {
                    final producto = productos[index];

                    return Card(
                      clipBehavior: Clip.antiAlias,
                      elevation: 0,
                      color: tema.colorScheme.surfaceContainerLow,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // IMAGEN DEL PRODUCTO
                          Expanded(
                            child: Container(
                              width: double.infinity,
                              color: tema.colorScheme.surfaceContainerHighest,
                              child:
                                  producto.imagenPath != null &&
                                      producto.imagenPath!.startsWith('http')
                                  ? Image.network(
                                      producto.imagenPath!,
                                      fit: BoxFit.contain,
                                      errorBuilder:
                                          (context, error, stackTrace) {
                                            return Icon(
                                              Icons.inventory_2_outlined,
                                              size: 48,
                                              color: tema
                                                  .colorScheme
                                                  .onSurfaceVariant,
                                            );
                                          },
                                    )
                                  : Icon(
                                      Icons.inventory_2_outlined,
                                      size: 48,
                                      color: tema.colorScheme.onSurfaceVariant,
                                    ),
                            ),
                          ),

                          // INFORMACION Y ACCIONES
                          Padding(
                            padding: const EdgeInsets.fromLTRB(10, 9, 10, 4),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  producto.nombre,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: tema.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),

                                const SizedBox(height: 3),

                                Text(
                                  [
                                    if (producto.marca.isNotEmpty)
                                      producto.marca,
                                    if (producto.presentacion.isNotEmpty)
                                      producto.presentacion,
                                  ].join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: tema.textTheme.bodySmall?.copyWith(
                                    color: tema.colorScheme.onSurfaceVariant,
                                  ),
                                ),

                                const SizedBox(height: 6),

                                Text(
                                  producto.precioFormateado,
                                  style: tema.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: tema.colorScheme.primary,
                                  ),
                                ),

                                // BOTONES EDITAR Y RETIRAR
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    IconButton(
                                      tooltip: 'Editar producto',
                                      visualDensity: VisualDensity.compact,
                                      icon: const Icon(
                                        Icons.edit_outlined,
                                        size: 20,
                                      ),
                                      onPressed: () {
                                        _editarProducto(producto);
                                      },
                                    ),
                                    IconButton(
                                      tooltip: 'Retirar producto',
                                      visualDensity: VisualDensity.compact,
                                      icon: Icon(
                                        Icons.delete_outline,
                                        size: 20,
                                        color: tema.colorScheme.error,
                                      ),
                                      onPressed: () {
                                        _eliminarProducto(producto);
                                      },
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
        ],
      ),
    );
  }
}
