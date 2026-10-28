import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import '../../models/producto.dart';
import '../../services/camera_service.dart';
import '../../services/carrito_service.dart';
import '../../services/catalogo_service.dart';

class PantallaEscaneo extends StatefulWidget {
  const PantallaEscaneo({super.key});

  @override
  State<PantallaEscaneo> createState() => _PantallaEscaneoState();
}

class _PantallaEscaneoState extends State<PantallaEscaneo>
    with WidgetsBindingObserver {
  CameraController? _camera;
  String? _errorCamara;
  XFile? _fotoCapturada;
  Producto? _productoDetectado;
  int _siguienteProducto = 0;
  bool _iniciandoCamara = false;
  bool _capturando = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final camera = _camera;
    if (camera == null) return;

    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      camera.dispose();
      _camera = null;
    } else if (state == AppLifecycleState.resumed && _fotoCapturada == null) {
      _activarCamara();
    }
  }

  Future<void> _activarCamara() async {
    if (_iniciandoCamara || _camera != null) return;
    setState(() {
      _iniciandoCamara = true;
      _errorCamara = null;
    });

    try {
      final camera = await CameraService.crearControlador();
      if (!mounted) {
        await camera.dispose();
        return;
      }
      setState(() => _camera = camera);
    } on CameraException catch (error) {
      if (mounted) {
        setState(() => _errorCamara = CameraService.mensajeError(error));
      }
    } catch (_) {
      if (mounted) setState(() => _errorCamara = 'No se pudo encontrar o iniciar una cámara.');
    } finally {
      if (mounted) setState(() => _iniciandoCamara = false);
    }
  }

  Future<void> _capturarProducto() async {
    final camera = _camera;
    if (camera == null || !camera.value.isInitialized || _capturando) return;
    setState(() => _capturando = true);
    try {
      final foto = await camera.takePicture();
      if (!mounted) return;
      final productos = CatalogoService.productos;
      setState(() {
        _fotoCapturada = foto;
        _productoDetectado = productos[_siguienteProducto % productos.length];
        _siguienteProducto++;
      });
      await camera.dispose();
      if (mounted) setState(() => _camera = null);
    } on CameraException catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo capturar la foto. Inténtalo otra vez.')),
        );
      }
    } finally {
      if (mounted) setState(() => _capturando = false);
    }
  }

  Future<void> _corregirProducto() async {
    final seleccionado = await showModalBottomSheet<Producto>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(8, 8, 8, 12),
              child: Text('Selecciona el producto correcto', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ),
            ...CatalogoService.productos.map(
              (producto) => ListTile(
                leading: const CircleAvatar(child: Icon(Icons.inventory_2_outlined)),
                title: Text(producto.nombre),
                subtitle: Text('${producto.categoria} · ${producto.precioFormateado}'),
                onTap: () => Navigator.pop(context, producto),
              ),
            ),
          ],
        ),
      ),
    );
    if (seleccionado != null && mounted) setState(() => _productoDetectado = seleccionado);
  }

  void _agregarAlCarrito() {
    final producto = _productoDetectado;
    if (producto == null) return;
    carritoService.agregarProducto(producto);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${producto.nombre} agregado al carrito.')),
    );
    setState(() {
      _productoDetectado = null;
      _fotoCapturada = null;
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _camera?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final producto = _productoDetectado;
    final camera = _camera;

    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FB),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('CAJA INTELIGENTE', style: TextStyle(color: Color(0xFF6366F1), fontWeight: FontWeight.bold, letterSpacing: 1.5, fontSize: 12)),
              const SizedBox(height: 8),
              const Text('Escanea tus productos', style: TextStyle(fontSize: 27, fontWeight: FontWeight.bold, color: Color(0xFF172033))),
              const SizedBox(height: 8),
              const Text('Captura el producto y confirma el resultado antes de agregarlo.', style: TextStyle(color: Color(0xFF64748B), height: 1.5)),
              const SizedBox(height: 20),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: Container(
                    width: double.infinity,
                    decoration: BoxDecoration(color: const Color(0xFFE9ECF4), border: Border.all(color: const Color(0xFFD8DDEA))),
                    child: _fotoCapturada != null
                        ? Image.file(File(_fotoCapturada!.path), fit: BoxFit.cover)
                        : camera != null && camera.value.isInitialized
                            ? CameraPreview(camera)
                            : _construirEstadoCamara(),
                  ),
                ),
              ),
              if (producto != null) ...[
                const Padding(
                  padding: EdgeInsets.only(top: 10),
                  child: Text(
                    'Identificación de prueba: verifica el resultado',
                    style: TextStyle(color: Color(0xFF64748B), fontSize: 12),
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                  child: Row(
                    children: [
                      const CircleAvatar(backgroundColor: Color(0xFFE7E7FF), child: Icon(Icons.inventory_2_outlined, color: Color(0xFF4F46E5))),
                      const SizedBox(width: 10),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(producto.nombre, style: const TextStyle(fontWeight: FontWeight.bold)), Text('${producto.categoria} · ${producto.precioFormateado}', style: const TextStyle(color: Color(0xFF64748B)))])),
                      IconButton(tooltip: 'Corregir producto', onPressed: _corregirProducto, icon: const Icon(Icons.edit_outlined, color: Color(0xFF4F46E5))),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(width: double.infinity, height: 50, child: FilledButton.icon(onPressed: _agregarAlCarrito, icon: const Icon(Icons.add_shopping_cart), label: const Text('Confirmar y agregar al carrito'))),
              ],
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton.icon(
                  onPressed: _capturando || _iniciandoCamara
                      ? null
                      : _fotoCapturada != null
                          ? () => setState(() { _fotoCapturada = null; _productoDetectado = null; })
                          : camera == null
                              ? _activarCamara
                              : _capturarProducto,
                  icon: Icon(_fotoCapturada != null ? Icons.refresh : camera == null ? Icons.camera_alt_outlined : Icons.photo_camera),
                  label: Text(_iniciandoCamara ? 'Iniciando cámara…' : _capturando ? 'Capturando…' : _fotoCapturada != null ? 'Tomar otra foto' : camera == null ? 'Activar cámara' : 'Capturar producto'),
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFF4F46E5), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _construirEstadoCamara() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(_errorCamara == null ? Icons.center_focus_strong : Icons.no_photography_outlined, size: 68, color: const Color(0xFF4F46E5)),
            const SizedBox(height: 14),
            Text(_errorCamara == null ? 'La cámara está lista para iniciar' : 'Cámara no disponible', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold, color: Color(0xFF172033)), textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(_errorCamara ?? 'Al activar la cámara podrás capturar una foto del producto.', textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF64748B), height: 1.5)),
          ],
        ),
      ),
    );
  }
}
