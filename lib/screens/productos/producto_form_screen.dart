import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/producto.dart';
import '../../services/catalogo_service.dart';
import '../../utils/validadores.dart';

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
  late final TextEditingController _stockMinimoController;

  final List<String> _categorias = [
    'Bebidas',
    'Lácteos',
    'Snacks y galletas',
    'Abarrotes',
    'Limpieza',
    'Cuidado personal',
    'Hogar',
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
    _stockMinimoController = TextEditingController(
      text: '${p?.stockMinimo ?? 0}',
    );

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
    _stockMinimoController.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _guardando = true);

    try {
      if (!_formKey.currentState!.validate()) return;
      final precioCentimos = Validadores.precioCentimos(_precioController.text);

      final producto = Producto(
        id:
            widget.producto?.id ??
            'PROD_${DateTime.now().microsecondsSinceEpoch}',
        nombre: _nombreController.text.trim(),
        precioCentimos: precioCentimos,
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
        stockActual: widget.producto?.stockActual ?? 0,
        stockMinimo: int.tryParse(_stockMinimoController.text) ?? 0,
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
          autovalidateMode: AutovalidateMode.onUserInteraction,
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
                maxLength: 50,
                inputFormatters: [LengthLimitingTextInputFormatter(50)],
                decoration: const InputDecoration(
                  labelText: 'Nombre del producto *',
                  hintText: 'Ej. Coca-Cola Original',
                  prefixIcon: Icon(Icons.shopping_bag_outlined),
                  border: OutlineInputBorder(),
                ),
                validator: _obligatorio,
                textCapitalization: TextCapitalization.sentences,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _marcaController,
                maxLength: 50,
                inputFormatters: [LengthLimitingTextInputFormatter(50)],
                decoration: const InputDecoration(
                  labelText: 'Marca',
                  hintText: 'Marca comercial del producto',
                  helperText: 'Ej. Coca-Cola, Gloria, Laive o Nestlé',
                  prefixIcon: Icon(Icons.sell_outlined),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _presentacionController,
                maxLength: 50,
                inputFormatters: [LengthLimitingTextInputFormatter(50)],
                decoration: const InputDecoration(
                  labelText: 'Presentación',
                  hintText: 'Contenido, peso o formato del producto',
                  helperText:
                      'Ej. botella de 500 ml, bolsa de 1 kg, lata de 400 g',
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
                inputFormatters: [
                  LengthLimitingTextInputFormatter(20),
                  FilteringTextInputFormatter.allow(
                    RegExp(r'[0-9.,+\-/:;a-zA-Z]'),
                  ),
                ],
                decoration: const InputDecoration(
                  labelText: 'Precio *',
                  hintText: 'Ej. 3.50',
                  prefixText: 'S/ ',
                  prefixIcon: Icon(Icons.payments_outlined),
                  border: OutlineInputBorder(),
                ),
                validator: Validadores.precio,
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
                maxLength: 14,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(14),
                ],
                validator: (valor) {
                  if (valor == null || valor.isEmpty) return null;
                  if (!RegExp(r'^(\d{8}|\d{12}|\d{13}|\d{14})$')
                      .hasMatch(valor)) {
                    return 'Ingresa un código comercial de 8, 12, 13 o 14 dígitos.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _imagenController,
                maxLength: 500,
                decoration: const InputDecoration(
                  labelText: 'Ruta local o URL de imagen (opcional)',
                  hintText: 'https://... o assets/images/products/...',
                  helperText: 'Las fotos locales se muestran sin conexión.',
                  prefixIcon: Icon(Icons.image_outlined),
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.url,
              ),
              const SizedBox(height: 16),
              InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Stock actual',
                  prefixIcon: Icon(Icons.inventory_2_outlined),
                  border: OutlineInputBorder(),
                  helperText: 'El stock se cambia registrando movimientos en Inventario.',
                ),
                child: Text('${widget.producto?.stockActual ?? 0} unidades'),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _stockMinimoController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'Stock mínimo',
                  prefixIcon: Icon(Icons.warning_amber_outlined),
                  border: OutlineInputBorder(),
                  helperText: 'Usado para señalar pocas existencias.',
                ),
                validator: (value) => int.tryParse(value ?? '') == null
                    ? 'Ingresa un número entero igual o mayor que cero.'
                    : null,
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
