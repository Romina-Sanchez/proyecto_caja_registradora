import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/widgets.dart';

import 'central_api_service.dart';
import 'ventas_service.dart';

class SincronizacionVentasService extends ChangeNotifier
    with WidgetsBindingObserver {
  SincronizacionVentasService._();

  static final SincronizacionVentasService instance =
      SincronizacionVentasService._();
  final VentasService _ventas = VentasService();
  Timer? _timer;
  bool _iniciada = false;
  bool _sincronizando = false;
  int _pendientes = 0;
  int _conflictos = 0;
  String? _error;

  bool get sincronizando => _sincronizando;
  int get pendientes => _pendientes;
  int get conflictos => _conflictos;
  String? get error => _error;

  Future<void> iniciar() async {
    if (_iniciada || !centralSyncEnabled) return;
    _iniciada = true;
    WidgetsBinding.instance.addObserver(this);
    await actualizarEstado();
    _timer = Timer.periodic(const Duration(seconds: 20), (_) {
      sincronizarAhora();
    });
    if (_pendientes > 0) sincronizarAhora();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) sincronizarAhora();
  }

  Future<void> actualizarEstado() async {
    if (!centralSyncEnabled) return;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    _pendientes = await _ventas.contarVentasPendientes(cajeroUid: uid);
    _conflictos = await _ventas.contarConflictosPendientes();
    try {
      _conflictos =
          (await CentralApiService.instance.obtenerConflictosInventario())
              .length;
    } catch (_) {}
    notifyListeners();
  }

  Future<void> sincronizarAhora() async {
    if (!centralSyncEnabled || _sincronizando) return;
    _sincronizando = true;
    _error = null;
    notifyListeners();
    try {
      await _ventas.sincronizarVentasPendientes();
    } on CentralApiException catch (error) {
      _error = error.message;
    } catch (_) {
      _error = 'No se pudieron sincronizar las ventas pendientes.';
    } finally {
      _sincronizando = false;
      try {
        await actualizarEstado();
      } catch (_) {}
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _ventas.close();
    super.dispose();
  }
}
