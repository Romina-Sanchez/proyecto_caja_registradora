import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:firebase_ai/firebase_ai.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_commons/google_mlkit_commons.dart';
import 'package:http/http.dart' as http;

import '../../models/producto.dart';
import '../../models/scan_result.dart';
import '../../services/camera_service.dart';
import '../../services/codigo_barras_service.dart';
import '../../services/carrito_service.dart';
import '../../services/catalogo_service.dart';
import '../../services/reconocimiento_service.dart';
import '../../widgets/producto_imagen.dart';

class PantallaEscaneo extends StatefulWidget {
  const PantallaEscaneo({super.key});

  @override
  State<PantallaEscaneo> createState() => _PantallaEscaneoState();
}

class _PantallaEscaneoState extends State<PantallaEscaneo>
    with WidgetsBindingObserver {
  CameraController? _camera;
  final ReconocimientoService _reconocimiento = ReconocimientoService();
  final CodigoBarrasService _codigoBarras = CodigoBarrasService();
  final Map<String, int> _seleccionados = {};
  final Map<String, Producto> _productosSeleccionados = {};
  String? _errorCamara;
  String? _errorReconocimiento;
  XFile? _fotoCapturada;
  ResultadoReconocimiento? _resultado;
  String? _alternativaElegidaId;
  bool _iniciandoCamara = false;
  bool _appActiva = true;
  bool _reanudarCamaraAlFinalizar = false;
  bool _capturando = false;
  bool _analizando = false;
  bool _modoCodigoBarras = false;
  bool _procesandoCodigo = false;
  bool _codigoNoEncontrado = false;
  bool _formatoCodigoNoCompatible = false;
  String? _codigoEscaneado;
  String? _errorCodigo;
  Producto? _productoCodigoEncontrado;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _appActiva = false;
      final camara = _camera;
      if (camara != null) {
        setState(() => _camera = null);
        unawaited(_liberarCamaraDespuesDelFrame(camara));
      }
    } else if (state == AppLifecycleState.resumed) {
      _appActiva = true;
      if (_fotoCapturada != null) return;
      if (_iniciandoCamara) {
        _reanudarCamaraAlFinalizar = true;
      } else {
        _activarCamara();
      }
    }
  }

  Future<void> _activarCamara({bool iniciarLectorCodigo = false}) async {
    if (!_appActiva || _iniciandoCamara || _camera != null) return;
    setState(() {
      _iniciandoCamara = true;
      _errorCamara = null;
    });
    try {
      final camara = await CameraService.crearControlador();
      if (!mounted || !_appActiva) {
        await _liberarCamara(camara);
        return;
      }
      setState(() => _camera = camara);
      if (iniciarLectorCodigo && _modoCodigoBarras) {
        await _iniciarStreamCodigo(camara);
      }
    } on CameraException catch (error) {
      if (mounted) {
        setState(() => _errorCamara = CameraService.mensajeError(error));
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _errorCamara = 'No se pudo encontrar o iniciar una cámara. Puedes buscar el producto manualmente.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _iniciandoCamara = false);
        final reanudar = _reanudarCamaraAlFinalizar;
        _reanudarCamaraAlFinalizar = false;
        if (reanudar && _appActiva && _fotoCapturada == null) {
          _activarCamara();
        }
      }
    }
  }

  Future<void> _cambiarModoEscaneo(bool usarCodigoBarras) async {
    if (_seleccionados.isNotEmpty || _analizando || _capturando) return;
    final camara = _camera;
    if (_modoCodigoBarras && camara != null) {
      await _detenerStreamCodigo(camara);
    }
    if (!mounted) return;
    setState(() {
      _modoCodigoBarras = usarCodigoBarras;
      _fotoCapturada = null;
      _resultado = null;
      _codigoEscaneado = null;
      _productoCodigoEncontrado = null;
      _codigoNoEncontrado = false;
      _errorCodigo = null;
      _formatoCodigoNoCompatible = false;
      _errorReconocimiento = null;
    });
  }

  Future<void> _iniciarStreamCodigo(CameraController camara) async {
    if (!mounted ||
        !identical(_camera, camara) ||
        !_appActiva ||
        !camara.value.isInitialized ||
        camara.value.isStreamingImages) {
      return;
    }
    try {
      await camara.startImageStream(_procesarFrameCodigo);
    } on CameraException catch (error) {
      if (mounted) {
        setState(() => _errorCodigo = CameraService.mensajeError(error));
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _errorCodigo = 'No se pudo iniciar la lectura de códigos.',
        );
      }
    }
  }

  Future<void> _detenerStreamCodigo(CameraController camara) async {
    if (!camara.value.isStreamingImages) return;
    try {
      await camara.stopImageStream();
    } on CameraException {
      // La cámara puede haberse detenido al cambiar el ciclo de vida.
    }
  }

  Future<void> _liberarCamara(CameraController camara) async {
    try {
      await camara.dispose();
    } on CameraException catch (error) {
      debugPrint('No se pudo liberar el controlador de cámara: $error');
    } catch (error) {
      debugPrint('Error al liberar el controlador de cámara: $error');
    }
  }

  Future<void> _liberarCamaraDespuesDelFrame(CameraController camara) async {
    // CameraPreview escucha el controlador. Espera a que setState quite ese
    // widget del árbol antes de destruir el ValueNotifier de la cámara.
    await WidgetsBinding.instance.endOfFrame;
    await _liberarCamara(camara);
  }

  void _procesarFrameCodigo(CameraImage imagen) {
    final camara = _camera;
    if (!_modoCodigoBarras ||
        _procesandoCodigo ||
        _productoCodigoEncontrado != null ||
        _codigoNoEncontrado ||
        _errorCodigo != null ||
        camara == null) {
      return;
    }
    final inputImage = CodigoBarrasService.convertirImagen(
      imagen,
      camara.description,
      camara.value.deviceOrientation,
    );
    if (inputImage == null) {
      if (!_formatoCodigoNoCompatible) {
        _formatoCodigoNoCompatible = true;
        setState(() {
          _errorCodigo = 'El formato de imagen de esta cámara no es compatible. Puedes buscar el producto manualmente.';
        });
        unawaited(_detenerStreamCodigo(camara));
      }
      return;
    }
    _procesandoCodigo = true;
    unawaited(_analizarFrameCodigo(inputImage, camara));
  }

  Future<void> _analizarFrameCodigo(
    InputImage inputImage,
    CameraController camara,
  ) async {
    try {
      final valores = await _codigoBarras.detectar(inputImage);
      if (!mounted || valores.isEmpty) return;
      String? codigo;
      for (final valor in valores) {
        codigo = CodigoBarrasService.validarCodigo(valor);
        if (codigo != null) break;
      }
      await _detenerStreamCodigo(camara);
      if (!mounted) return;
      if (codigo == null) {
        setState(() {
          _errorCodigo =
              'Código vacío o inválido. Intenta con un código comercial.';
        });
        return;
      }
      setState(() {
        _codigoEscaneado = codigo;
        _errorCodigo = null;
      });
      final producto = await CatalogoService.obtenerPorCodigoBarras(codigo);
      if (!mounted) return;
      setState(() {
        _productoCodigoEncontrado = producto;
        _codigoNoEncontrado = producto == null;
      });
    } catch (_) {
      if (mounted) {
        await _detenerStreamCodigo(camara);
        setState(() => _errorCodigo = 'No se pudo leer o buscar el código.');
      }
    } finally {
      _procesandoCodigo = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _reiniciarLecturaCodigo({bool iniciarLector = true}) async {
    setState(() {
      _codigoEscaneado = null;
      _productoCodigoEncontrado = null;
      _codigoNoEncontrado = false;
      _errorCodigo = null;
      _formatoCodigoNoCompatible = false;
    });
    final camara = _camera;
    if (iniciarLector && camara != null && _modoCodigoBarras) {
      await _iniciarStreamCodigo(camara);
    }
  }

  Future<void> _confirmarProductoCodigo() async {
    final candidato = _productoCodigoEncontrado;
    if (candidato == null) return;
    try {
      final producto = await CatalogoService.obtenerPorId(candidato.id);
      if (!mounted) return;
      if (producto == null || !producto.activo) {
        setState(() {
          _productoCodigoEncontrado = null;
          _codigoNoEncontrado = true;
        });
        return;
      }
      final errorStock = await carritoService.agregarProducto(producto);
      if (!mounted) return;
      if (errorStock != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorStock)));
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Producto agregado al carrito.')),
      );
      await _reiniciarLecturaCodigo(iniciarLector: false);
    } catch (_) {
      if (mounted) {
        setState(
          () => _errorCodigo = 'No se pudo comprobar el producto en SQLite.',
        );
      }
    }
  }

  Future<void> _capturarProducto() async {
    final camara = _camera;
    if (_modoCodigoBarras ||
        camara == null ||
        !camara.value.isInitialized ||
        _capturando) {
      return;
    }

    setState(() {
      _capturando = true;
      _errorReconocimiento = null;
      _resultado = null;
      _alternativaElegidaId = null;
      _seleccionados.clear();
      _productosSeleccionados.clear();
    });
    try {
      await _detenerStreamCodigo(camara);
      await CameraService.prepararCaptura(camara);
      if (!mounted || !identical(_camera, camara) || !_appActiva) return;
      final foto = await camara.takePicture();
      if (!mounted || !identical(_camera, camara) || !_appActiva) return;
      setState(() {
        _fotoCapturada = foto;
        _camera = null;
      });
      await _liberarCamaraDespuesDelFrame(camara);
      await _analizarFoto(foto);
    } on CameraException catch (error) {
      if (mounted) {
        setState(() => _errorCamara = CameraService.mensajeError(error));
      }
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              _errorCamara = 'No se pudo capturar la foto. Inténtalo otra vez.',
        );
      }
    } finally {
      if (mounted) setState(() => _capturando = false);
    }
  }

  Future<void> _analizarFoto(XFile foto) async {
    setState(() {
      _analizando = true;
      _errorReconocimiento = null;
    });
    try {
      final resultado = await _reconocimiento.analizarFotografia(
        rutaFoto: foto.path,
        bytesFoto: await foto.readAsBytes(),
      );
      if (!mounted) return;
      setState(() {
        _resultado = resultado;
        for (final producto in resultado.coincidencias) {
          _productosSeleccionados[producto.id] = producto;
          _seleccionados.update(
            producto.id,
            (cantidad) => cantidad + 1,
            ifAbsent: () => 1,
          );
        }
        for (final producto in resultado.alternativas) {
          _productosSeleccionados[producto.id] = producto;
        }
      });
    } on TimeoutException {
      if (mounted) {
        setState(
          () => _errorReconocimiento = 'Gemini tardó demasiado en responder. Revisa tu conexión e inténtalo otra vez.',
        );
      }
    } on SocketException {
      if (mounted) {
        setState(
          () => _errorReconocimiento = 'No hay conexión a internet. Puedes buscar el producto manualmente.',
        );
      }
    } on http.ClientException {
      if (mounted) {
        setState(
          () => _errorReconocimiento = 'No se pudo conectar con Gemini. Revisa tu conexión e inténtalo otra vez.',
        );
      }
    } on HttpException catch (error) {
      if (mounted) {
        setState(() => _errorReconocimiento = _mensajeHttp(error.message));
      }
    } on FirebaseAIException catch (error) {
      if (kDebugMode) {
        debugPrint('Firebase AI Logic falló: ${error.message}');
      }
      if (mounted) {
        setState(() => _errorReconocimiento = _mensajeAi(error.message));
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _errorReconocimiento = error is StateError
              ? error.message.toString()
              : 'No se pudo analizar la fotografía. Puedes buscar el producto manualmente.',
        );
      }
    } finally {
      if (mounted) setState(() => _analizando = false);
    }
  }

  String _mensajeHttp(String mensaje) {
    final lower = mensaje.toLowerCase();
    if (lower.contains('no está configurado')) {
      return 'Gemini no está configurado en el backend. Puedes buscar el producto manualmente.';
    }
    if (lower.contains('api key') || lower.contains('api_key')) {
      return 'El servidor no pudo autorizar la solicitud Gemini. Revisa su configuración.';
    }
    if (lower.contains('not found') || lower.contains('not supported')) {
      return 'El modelo de Gemini no está disponible para esta API key.';
    }
    if (lower.contains('quota') || lower.contains('rate limit')) {
      return 'Se alcanzó el límite de solicitudes de Gemini. Inténtalo más tarde.';
    }
    return 'Gemini respondió con un error. Puedes buscar el producto manualmente.';
  }

  String _mensajeAi(String mensaje) {
    final texto = mensaje.toLowerCase();
    if (texto.contains('app check') ||
        texto.contains('appcheck') ||
        texto.contains('attestation') ||
        texto.contains('debug token')) {
      return 'Firebase AI Logic necesita autorizar esta instalación. Revisa App Check y registra el token de depuración.';
    }
    if (texto.contains('genai config not found') ||
        texto.contains('firebase ai logic has not been set up') ||
        texto.contains('enable firebase ai logic')) {
      return 'Falta terminar la configuración de Firebase AI Logic en Firebase Console. Revisa que Gemini Developer API esté habilitada.';
    }
    if (texto.contains('not found') ||
        texto.contains('model') && texto.contains('404')) {
      return 'El modelo de Gemini configurado no está disponible. Actualiza la app a la versión más reciente.';
    }
    if (texto.contains('quota') ||
        texto.contains('resource_exhausted') ||
        texto.contains('429')) {
      return 'Se alcanzó el límite gratuito de Gemini. Inténtalo más tarde.';
    }
    if (texto.contains('api_key_invalid') || texto.contains('invalid api key')) {
      return 'La clave de Firebase de esta app no coincide con el proyecto. Revisa firebase_options.dart y google-services.json.';
    }
    if (texto.contains('permission') ||
        texto.contains('403') ||
        texto.contains('api has not been used') ||
        texto.contains('blocked')) {
      return 'Activa Firebase AI Logic y Gemini Developer API en Firebase Console.';
    }
    return 'Gemini no pudo analizar la fotografía. Revisa internet e inténtalo otra vez.';
  }

  Future<Producto?> _elegirProducto({
    String titulo = 'Selecciona un producto',
  }) async {
    final catalogo = await CatalogoService.obtenerProductos();
    if (!mounted) return null;
    return showModalBottomSheet<Producto>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.72,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    titulo,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
              ),
              Expanded(
                child: catalogo.isEmpty
                    ? const Center(child: Text('No hay productos activos.'))
                    : ListView.builder(
                        itemCount: catalogo.length,
                        itemBuilder: (context, index) {
                          final producto = catalogo[index];
                          return ListTile(
                            leading: ProductoImagen(
                              producto: producto,
                              width: 48,
                              height: 48,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            title: Text(producto.nombreCompleto),
                            subtitle: Text(
                              '${producto.categoria} · ${producto.precioFormateado}',
                            ),
                            onTap: () => Navigator.pop(context, producto),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _corregirProducto(String id) async {
    final producto = await _elegirProducto(titulo: 'Corrige el producto');
    if (producto == null || !mounted) return;
    setState(() {
      final cantidad = _seleccionados.remove(id);
      _productosSeleccionados.remove(id);
      _productosSeleccionados[producto.id] = producto;
      if (cantidad != null && cantidad > 0) {
        _seleccionados.update(
          producto.id,
          (actual) => actual + cantidad,
          ifAbsent: () => cantidad,
        );
      }
    });
  }

  Future<void> _buscarManualmente({bool paraCodigoBarras = false}) async {
    final producto = await showModalBottomSheet<Producto>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _BusquedaCatalogoSheet(),
    );
    if (producto == null || !mounted) return;
    if (paraCodigoBarras) {
      setState(() {
        _productoCodigoEncontrado = producto;
        _codigoNoEncontrado = false;
        _errorCodigo = null;
      });
    } else {
      _sumarSeleccion(producto);
    }
  }

  void _sumarSeleccion(Producto producto) {
    setState(() {
      _productosSeleccionados[producto.id] = producto;
      _seleccionados.update(
        producto.id,
        (cantidad) => cantidad + 1,
        ifAbsent: () => 1,
      );
    });
  }

  void _elegirAlternativa(Producto producto) {
    setState(() {
      for (final alternativa
          in _resultado?.alternativas ?? const <Producto>[]) {
        if (alternativa.id == producto.id) continue;
        _seleccionados.remove(alternativa.id);
        _productosSeleccionados.remove(alternativa.id);
      }
      _alternativaElegidaId = producto.id;
      _productosSeleccionados[producto.id] = producto;
      _seleccionados[producto.id] = 1;
    });
  }

  void _cambiarCantidad(String id, int delta) {
    setState(() {
      final nuevaCantidad = (_seleccionados[id] ?? 0) + delta;
      if (nuevaCantidad <= 0) {
        _seleccionados.remove(id);
      } else {
        _seleccionados[id] = nuevaCantidad;
      }
    });
  }

  Future<void> _confirmarYAgregar() async {
    if (_seleccionados.isEmpty) return;
    try {
      // Comprueba una vez más los IDs y el estado activo en SQLite justo antes
      // de tocar el carrito.
      final cantidades = Map<String, int>.of(_seleccionados);
      final unidadesAgregadas = cantidades.values.fold<int>(0, (a, b) => a + b);
      final errorStock = await carritoService.agregarCantidades(cantidades);
      if (!mounted) return;
      if (errorStock != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorStock)));
        return;
      }
      final etiqueta = unidadesAgregadas == 1 ? 'producto' : 'productos';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$unidadesAgregadas $etiqueta agregado(s) al carrito.'),
        ),
      );
      _limpiarResultado();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo comprobar el catálogo.')),
        );
      }
    }
  }

  void _limpiarResultado() {
    setState(() {
      _resultado = null;
      _alternativaElegidaId = null;
      _fotoCapturada = null;
      _errorReconocimiento = null;
      _seleccionados.clear();
      _productosSeleccionados.clear();
      _codigoEscaneado = null;
      _productoCodigoEncontrado = null;
      _codigoNoEncontrado = false;
      _errorCodigo = null;
      _formatoCodigoNoCompatible = false;
    });
    final camara = _camera;
    if (_modoCodigoBarras && camara != null) {
      unawaited(_iniciarStreamCodigo(camara));
    }
  }

  @override
  void dispose() {
    _appActiva = false;
    WidgetsBinding.instance.removeObserver(this);
    final camara = _camera;
    _camera = null;
    if (camara != null) unawaited(_liberarCamaraDespuesDelFrame(camara));
    unawaited(_reconocimiento.dispose());
    unawaited(_codigoBarras.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final colores = tema.colorScheme;
    final foto = _fotoCapturada;
    final camara = _camera;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'CAJA INTELIGENTE',
                    style: tema.textTheme.labelLarge?.copyWith(
                      color: colores.primary,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.5,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Escanea tus productos',
                    style: tema.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 10),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(
                        value: false,
                        icon: Icon(Icons.photo_camera_outlined),
                        label: Text('Foto Gemini'),
                      ),
                      ButtonSegment(
                        value: true,
                        icon: Icon(Icons.qr_code_scanner),
                        label: Text('Código de barras'),
                      ),
                    ],
                    selected: {_modoCodigoBarras},
                    onSelectionChanged:
                        _seleccionados.isEmpty && !_analizando && !_capturando
                        ? (seleccion) =>
                              unawaited(_cambiarModoEscaneo(seleccion.first))
                        : null,
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final mostrarPanel =
                        _analizando ||
                        _errorCamara != null ||
                        _errorReconocimiento != null ||
                        _errorCodigo != null ||
                        _codigoNoEncontrado ||
                        _productoCodigoEncontrado != null ||
                        _procesandoCodigo ||
                        _resultado != null ||
                        _seleccionados.isNotEmpty;
                    // Keep the camera/photo viewport at a stable height. The
                    // results panel below it can appear/disappear without
                    // changing the preview's size.
                    final altoVisor = constraints.maxHeight * 0.68;

                    return Column(
                      children: [
                        SizedBox(
                          height: altoVisor,
                          child: _construirVisor(context, camara, foto),
                        ),
                        if (mostrarPanel) ...[
                          const SizedBox(height: 10),
                          Expanded(
                            child: ListView(
                              padding: const EdgeInsets.only(bottom: 8),
                              children: [
                                if (_modoCodigoBarras) ...[
                                  if (_procesandoCodigo)
                                    const LinearProgressIndicator(),
                                  _construirResultadoCodigo(context),
                                ] else if (_analizando) ...[
                                  const LinearProgressIndicator(),
                                  const SizedBox(height: 8),
                                  const Text(
                                    'Analizando la foto con ML Kit y Gemini…',
                                  ),
                                ],
                                if (_errorCamara != null)
                                  _mensaje(
                                    context,
                                    _errorCamara!,
                                    Icons.camera_alt_outlined,
                                  ),
                                if (_errorReconocimiento != null) ...[
                                  _mensaje(
                                    context,
                                    _errorReconocimiento!,
                                    Icons.error_outline,
                                    error: true,
                                  ),
                                  if (foto != null)
                                    TextButton.icon(
                                      onPressed: _analizando
                                          ? null
                                          : () => _analizarFoto(foto),
                                      icon: const Icon(Icons.refresh),
                                      label: const Text('Volver a analizar'),
                                    ),
                                ],
                                if (_resultado != null)
                                  _construirResultados(context, _resultado!),
                                if (_seleccionados.isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  SizedBox(
                                    width: double.infinity,
                                    child: FilledButton.icon(
                                      onPressed: _confirmarYAgregar,
                                      icon: const Icon(Icons.add_shopping_cart),
                                      label: Text(
                                        'Agregar al carrito (${_seleccionados.values.fold<int>(0, (suma, cantidad) => suma + cantidad)})',
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ] else
                          const Expanded(child: SizedBox.shrink()),
                      ],
                    );
                  },
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _analizando
                          ? null
                          : _modoCodigoBarras
                          ? () => _buscarManualmente(paraCodigoBarras: true)
                          : _buscarManualmente,
                      icon: const Icon(Icons.search),
                      label: Text(
                        _modoCodigoBarras ? 'Buscar en catálogo' : 'Buscar',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _analizando || _capturando || _iniciandoCamara
                          ? null
                          : _modoCodigoBarras
                          ? camara == null
                                ? () => _activarCamara(
                                    iniciarLectorCodigo: true,
                                  )
                                : _productoCodigoEncontrado != null ||
                                      _codigoNoEncontrado ||
                                      _errorCodigo != null
                                ? _reiniciarLecturaCodigo
                                : camara.value.isStreamingImages
                                ? null
                                : () => _iniciarStreamCodigo(camara)
                          : foto != null
                          ? _limpiarResultado
                          : camara == null
                          ? _activarCamara
                          : _capturarProducto,
                      icon: Icon(
                        _modoCodigoBarras
                            ? Icons.qr_code_scanner
                            : foto != null
                            ? Icons.refresh
                            : camara == null
                            ? Icons.camera_alt_outlined
                            : Icons.photo_camera,
                      ),
                      label: Text(
                        _iniciandoCamara
                            ? 'Iniciando…'
                            : _modoCodigoBarras
                            ? camara == null
                                  ? 'Activar lector'
                                  : _productoCodigoEncontrado != null ||
                                        _codigoNoEncontrado ||
                                        _errorCodigo != null
                                  ? 'Leer otro código'
                                  : camara.value.isStreamingImages
                                  ? 'Lector activo'
                                  : 'Reanudar lector'
                            : _capturando
                            ? 'Capturando…'
                            : foto != null
                            ? 'Tomar otra foto'
                            : camara == null
                            ? 'Activar cámara'
                            : 'Capturar foto',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _estadoCamara(BuildContext context) {
    final colores = Theme.of(context).colorScheme;
    return ColoredBox(
      color: colores.surfaceContainerHighest,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _errorCamara == null
                    ? _modoCodigoBarras
                          ? Icons.qr_code_scanner
                          : Icons.center_focus_strong
                    : Icons.no_photography_outlined,
                size: 56,
                color: colores.primary,
              ),
              const SizedBox(height: 12),
              Text(
                _errorCamara == null
                    ? _modoCodigoBarras
                          ? 'Activa la cámara para leer un código de barras'
                          : 'Activa la cámara para capturar un producto'
                    : 'Cámara no disponible',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _construirVisor(
    BuildContext context,
    CameraController? camara,
    XFile? foto,
  ) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final ancho = constraints.maxWidth;
          final alto = constraints.maxHeight;
          if (foto != null) {
            return SizedBox.expand(
              child: Image.file(File(foto.path), fit: BoxFit.cover),
            );
          }
          if (camara == null || !camara.value.isInitialized) {
            return SizedBox.expand(child: _estadoCamara(context));
          }

          final orientacion = camara.value.deviceOrientation;
          final horizontal =
              orientacion == DeviceOrientation.landscapeLeft ||
              orientacion == DeviceOrientation.landscapeRight;
          final aspectoVista = horizontal
              ? camara.value.aspectRatio
              : 1 / camara.value.aspectRatio;
          final aspectoDisponible = ancho / alto;
          final anchoVista = aspectoDisponible > aspectoVista
              ? ancho
              : alto * aspectoVista;
          final altoVista = aspectoDisponible > aspectoVista
              ? ancho / aspectoVista
              : alto;

          return ColoredBox(
            color: Colors.black,
            child: ClipRect(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  OverflowBox(
                    alignment: Alignment.center,
                    minWidth: anchoVista,
                    maxWidth: anchoVista,
                    minHeight: altoVista,
                    maxHeight: altoVista,
                    child: CameraPreview(camara),
                  ),
                  if (_modoCodigoBarras) ...[
                    Center(
                      child: Container(
                        width: ancho * 0.78,
                        height: alto * 0.32,
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.white, width: 2.5),
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 12,
                      right: 12,
                      bottom: 18,
                      child: Text(
                        'Centra el código dentro del recuadro',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: Colors.white,
                          shadows: const [
                            Shadow(color: Colors.black, blurRadius: 6),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _mensaje(
    BuildContext context,
    String mensaje,
    IconData icono, {
    bool error = false,
  }) {
    final colores = Theme.of(context).colorScheme;
    return Card(
      color: error ? colores.errorContainer : colores.secondaryContainer,
      child: ListTile(
        leading: Icon(
          icono,
          color: error
              ? colores.onErrorContainer
              : colores.onSecondaryContainer,
        ),
        title: Text(mensaje),
      ),
    );
  }

  Widget _construirResultadoCodigo(BuildContext context) {
    final colores = Theme.of(context).colorScheme;
    final producto = _productoCodigoEncontrado;
    if (producto != null) {
      return Card(
        color: colores.surfaceContainerLow,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              Row(
                children: [
                  ProductoImagen(
                    producto: producto,
                    width: 72,
                    height: 82,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          producto.nombreCompleto,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 4),
                        Text(producto.presentacion),
                        Text(
                          producto.precioFormateado,
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(color: colores.primary),
                        ),
                        if (_codigoEscaneado != null)
                          Text('Código: $_codigoEscaneado'),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _reiniciarLecturaCodigo,
                      child: const Text('Cancelar'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _confirmarProductoCodigo,
                      icon: const Icon(Icons.add_shopping_cart),
                      label: const Text('Confirmar y agregar'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    if (_codigoNoEncontrado) {
      return Card(
        color: colores.errorContainer,
        child: Column(
          children: [
            ListTile(
              leading: Icon(Icons.search_off, color: colores.onErrorContainer),
              title: Text(
                'Producto no encontrado',
                style: TextStyle(color: colores.onErrorContainer),
              ),
              subtitle: _codigoEscaneado == null
                  ? null
                  : Text('Código: $_codigoEscaneado'),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () =>
                          _buscarManualmente(paraCodigoBarras: true),
                      icon: const Icon(Icons.search),
                      label: const Text('Buscar manualmente'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: _reiniciarLecturaCodigo,
                    child: const Text('Cancelar'),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    if (_errorCodigo != null) {
      return Card(
        color: colores.errorContainer,
        child: ListTile(
          leading: Icon(Icons.error_outline, color: colores.onErrorContainer),
          title: Text(
            _errorCodigo!,
            style: TextStyle(color: colores.onErrorContainer),
          ),
          trailing: IconButton(
            tooltip: 'Reintentar lectura',
            onPressed: _reiniciarLecturaCodigo,
            icon: const Icon(Icons.refresh),
          ),
        ),
      );
    }

    if (_procesandoCodigo) {
      return const Card(
        child: ListTile(
          leading: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          title: Text('Buscando el código en el catálogo local…'),
        ),
      );
    }

    return const SizedBox.shrink();
  }

  Widget _construirResultados(
    BuildContext context,
    ResultadoReconocimiento reconocimiento,
  ) {
    final resultado = reconocimiento.resultado;
    final colores = Theme.of(context).colorScheme;
    final hayCoincidencias = reconocimiento.coincidencias.isNotEmpty;
    final hayAlternativas = reconocimiento.alternativas.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Card(
          color: colores.surfaceContainerLow,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  switch (resultado.status) {
                    ScanStatus.match => 'Revisa las coincidencias',
                    ScanStatus.ambiguous => 'Elige la coincidencia correcta',
                    ScanStatus.notFound => 'No se encontró una coincidencia',
                  },
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                if (resultado.detectedDescription.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    resultado.detectedDescription,
                    style: TextStyle(color: colores.onSurfaceVariant),
                  ),
                ],
                if (resultado.status != ScanStatus.notFound) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Confianza estimada: ${(resultado.confidence * 100).round()}%',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: colores.onSurfaceVariant),
                  ),
                ],
                if (reconocimiento.objetosDetectados > 0) ...[
                  const SizedBox(height: 4),
                  Text(
                    'ML Kit detectó ${reconocimiento.objetosDetectados} objeto(s).',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: colores.onSurfaceVariant),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (hayCoincidencias) ...[
          const SizedBox(height: 12),
          Text(
            'Productos reconocidos',
            style: Theme.of(context).textTheme.titleSmall
                ?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          ..._agruparProductos(reconocimiento.coincidencias).entries.map(
            (entrada) => _tarjetaSeleccionada(
              context,
              entrada.value.$1,
              entrada.value.$2,
            ),
          ),
        ],
        if (hayAlternativas) ...[
          const SizedBox(height: 12),
          Text(
            'Alternativas ambiguas · elige una opción',
            style: Theme.of(context).textTheme.titleSmall
                ?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          ...reconocimiento.alternativas.map(
            (producto) => Card(
              color: colores.surfaceContainerLow,
              child: ListTile(
                leading: ProductoImagen(
                  producto: producto,
                  width: 48,
                  height: 48,
                  borderRadius: BorderRadius.circular(10),
                ),
                title: Text(producto.nombreCompleto),
                subtitle: Text(
                  '${producto.categoria} · ${producto.precioFormateado}',
                ),
                trailing: Icon(
                  _alternativaElegidaId == producto.id
                      ? Icons.check_circle
                      : Icons.radio_button_unchecked,
                  color: _alternativaElegidaId == producto.id
                      ? colores.primary
                      : colores.onSurfaceVariant,
                ),
                onTap: () => _elegirAlternativa(producto),
              ),
            ),
          ),
        ],
        if (!hayCoincidencias && !hayAlternativas)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Puedes buscarlo manualmente en el catálogo.',
              style: TextStyle(color: colores.onSurfaceVariant),
            ),
          ),
      ],
    );
  }

  Map<String, (Producto, int)> _agruparProductos(List<Producto> productos) {
    final agrupados = <String, (Producto, int)>{};
    for (final producto in productos) {
      final actual = agrupados[producto.id];
      agrupados[producto.id] = (producto, (actual?.$2 ?? 0) + 1);
    }
    return agrupados;
  }

  Widget _tarjetaSeleccionada(
    BuildContext context,
    Producto producto,
    int cantidadDetectada,
  ) {
    final colores = Theme.of(context).colorScheme;
    final cantidad = _seleccionados[producto.id] ?? 0;
    return Card(
      color: colores.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 4, 6),
        child: Row(
          children: [
            Checkbox(
              value: cantidad > 0,
              onChanged: (seleccionado) {
                setState(() {
                  if (seleccionado == true) {
                    _seleccionados[producto.id] = cantidadDetectada;
                    _productosSeleccionados[producto.id] = producto;
                  } else {
                    _seleccionados.remove(producto.id);
                  }
                });
              },
            ),
            ProductoImagen(
              producto: producto,
              width: 40,
              height: 48,
              borderRadius: BorderRadius.circular(8),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    producto.nombreCompleto,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    '${producto.precioFormateado} · ${cantidadDetectada > 1 ? 'Detectados: $cantidadDetectada' : producto.categoria}',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: colores.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Corregir producto',
              onPressed: () => _corregirProducto(producto.id),
              icon: Icon(Icons.edit_outlined, color: colores.primary),
            ),
            if (cantidad > 0) ...[
              IconButton(
                tooltip: 'Quitar una unidad',
                visualDensity: VisualDensity.compact,
                onPressed: () => _cambiarCantidad(producto.id, -1),
                icon: const Icon(Icons.remove_circle_outline),
              ),
              Text('$cantidad'),
              IconButton(
                tooltip: 'Agregar una unidad',
                visualDensity: VisualDensity.compact,
                onPressed: () => _cambiarCantidad(producto.id, 1),
                icon: Icon(Icons.add_circle_outline, color: colores.primary),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _BusquedaCatalogoSheet extends StatefulWidget {
  const _BusquedaCatalogoSheet();

  @override
  State<_BusquedaCatalogoSheet> createState() => _BusquedaCatalogoSheetState();
}

class _BusquedaCatalogoSheetState extends State<_BusquedaCatalogoSheet> {
  final TextEditingController _busqueda = TextEditingController();

  @override
  void dispose() {
    _busqueda.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        8,
        16,
        MediaQuery.viewInsetsOf(context).bottom + 16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _busqueda,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Buscar en el catálogo',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 300,
            child: FutureBuilder<List<Producto>>(
              future: CatalogoService.buscar(_busqueda.text),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Center(
                    child: Text('No se pudo cargar el catálogo.'),
                  );
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final productos = snapshot.data!;
                if (productos.isEmpty) {
                  return const Center(child: Text('No hay coincidencias.'));
                }
                return ListView.builder(
                  itemCount: productos.length,
                  itemBuilder: (context, index) {
                    final producto = productos[index];
                    return ListTile(
                      leading: ProductoImagen(
                        producto: producto,
                        width: 48,
                        height: 48,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      title: Text(producto.nombreCompleto),
                      subtitle: Text(
                        '${producto.categoria} · ${producto.precioFormateado}',
                      ),
                      onTap: () => Navigator.pop(context, producto),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}
