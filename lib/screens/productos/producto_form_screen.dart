import 'package:flutter/material.dart';

import '../../models/producto.dart';
import '../../services/catalogo_service.dart';

class ProductoFormScreen extends StatefulWidget {
  final Producto? producto;

  const ProductoFormScreen({super.key, this.producto});

  @override
  State<ProductoFormScreen> createState() => _ProductoFormScreenState();
}

class _ProductoFormScreenState extends State<ProductoFormScreen> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _nombreController;
  late final TextEditingController _marcaController;
  late final TextEditingController _presentacionController;
  late final TextEditingController _precioController;
  late final TextEditingController _codigoController;
  late final TextEditingController _imagenController;

  final List<String> _categorias = [
    'Bebidas',
    'Lácteos',
    'Snacks',
    'Abarrotes',
    'Limpieza',
    'Cuidado personal',
    'Cocina',
    'Otros',
  ];

  late String _categoria;
  bool _guardando = false;

  bool get _editando => widget.producto != null;

  @override
  void initState() {
    super.initState();

    final p = widget.producto;

    _nombreController = TextEditingController(text: p?.nombre ?? '');
    _marcaController = TextEditingController(text: p?.marca ?? '');
    _presentacionController = TextEditingController(
      text: p?.presentacion ?? '',
    );
    _precioController = TextEditingController(
      text: p == null ? '' : p.precio.toStringAsFixed(2),
    );
    _codigoController = TextEditingController(text: p?.codigoBarras ?? '');
    _imagenController = TextEditingController(text: p?.imagenPath ?? '');

    _categoria = p?.categoria ?? 'Abarrotes';

    if (!_categorias.contains(_categoria)) {
      _categorias.add(_categoria);
    }
  }

  @override
  void dispose() {
    _nombreController.dispose();
    _marcaController.dispose();
    _presentacionController.dispose();
    _precioController.dispose();
    _codigoController.dispose();
    _imagenController.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _guardando = true);

    try {
      final precio = double.parse(
        _precioController.text.trim().replaceAll(',', '.'),
      );

      final producto = Producto(
        id:
            widget.producto?.id ??
            'PROD_${DateTime.now().microsecondsSinceEpoch}',
        nombre: _nombreController.text.trim(),
        precioCentimos: (precio * 100).round(),
        categoria: _categoria,
        codigoBarras: _codigoController.text.trim().isEmpty
            ? null
            : _codigoController.text.trim(),
        marca: _marcaController.text.trim(),
        presentacion: _presentacionController.text.trim(),
        imagenPath: _imagenController.text.trim().isEmpty
            ? null
            : _imagenController.text.trim(),
        activo: widget.producto?.activo ?? true,
      );

      if (_editando) {
        await CatalogoService.actualizarProducto(producto);
      } else {
        await CatalogoService.insertarProducto(producto);
      }

      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo guardar el producto: $e')),
      );
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  String? _obligatorio(String? valor) {
    if (valor == null || valor.trim().isEmpty) {
      return 'Este campo es obligatorio';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(_editando ? 'Editar producto' : 'Nuevo producto'),
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Center(
                child: CircleAvatar(
                  radius: 38,
                  backgroundColor: tema.colorScheme.primaryContainer,
                  child: Icon(
                    Icons.inventory_2_outlined,
                    size: 38,
                    color: tema.colorScheme.onPrimaryContainer,
                  ),
                ),
              ),
              const SizedBox(height: 24),
              TextFormField(
                controller: _nombreController,
                decoration: const InputDecoration(
                  labelText: 'Nombre del producto *',
                  prefixIcon: Icon(Icons.shopping_bag_outlined),
                  border: OutlineInputBorder(),
                ),
                validator: _obligatorio,
                textCapitalization: TextCapitalization.sentences,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _marcaController,
                decoration: const InputDecoration(
                  labelText: 'Marca',
                  prefixIcon: Icon(Icons.sell_outlined),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _presentacionController,
                decoration: const InputDecoration(
                  labelText: 'Presentación',
                  hintText: 'Ej. 500 ml, 1 kg, paquete de 6',
                  prefixIcon: Icon(Icons.scale_outlined),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _precioController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Precio en soles *',
                  prefixText: 'S/ ',
                  prefixIcon: Icon(Icons.payments_outlined),
                  border: OutlineInputBorder(),
                ),
                validator: (valor) {
                  if (valor == null || valor.trim().isEmpty) {
                    return 'Ingresa el precio';
                  }

                  final precio = double.tryParse(
                    valor.trim().replaceAll(',', '.'),
                  );

                  if (precio == null || precio < 0) {
                    return 'Ingresa un precio válido';
                  }

                  return null;
                },
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: _categoria,
                decoration: const InputDecoration(
                  labelText: 'Categoría',
                  prefixIcon: Icon(Icons.category_outlined),
                  border: OutlineInputBorder(),
                ),
                items: _categorias
                    .map(
                      (categoria) => DropdownMenuItem(
                        value: categoria,
                        child: Text(categoria),
                      ),
                    )
                    .toList(),
                onChanged: (valor) {
                  if (valor != null) {
                    setState(() => _categoria = valor);
                  }
                },
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _codigoController,
                decoration: const InputDecoration(
                  labelText: 'Código de barras (opcional)',
                  prefixIcon: Icon(Icons.qr_code_scanner),
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _imagenController,
                decoration: const InputDecoration(
                  labelText: 'URL de imagen (opcional)',
                  hintText: 'https://...',
                  prefixIcon: Icon(Icons.image_outlined),
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.url,
              ),
              const SizedBox(height: 28),
              FilledButton.icon(
                onPressed: _guardando ? null : _guardar,
                icon: _guardando
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_outlined),
                label: Text(_guardando ? 'Guardando...' : 'Guardar producto'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
