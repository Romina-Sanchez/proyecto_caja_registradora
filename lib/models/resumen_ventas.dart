class DatoResumen {
  final String etiqueta;
  final int cantidad;
  final int importeCentimos;
  const DatoResumen({
    required this.etiqueta,
    this.cantidad = 0,
    this.importeCentimos = 0,
  });
}

class EstadoStockResumen {
  final String nombre;
  final int stockActual;
  final int stockMinimo;
  final bool agotado;
  const EstadoStockResumen({
    required this.nombre,
    required this.stockActual,
    required this.stockMinimo,
    required this.agotado,
  });
}

class ResumenVentas {
  final int totalCentimos;
  final int ventasCompletadas;
  final int unidadesVendidas;
  final List<DatoResumen> porMedioPago;
  final List<DatoResumen> porCajero;
  final List<DatoResumen> productosMasVendidos;
  final List<DatoResumen> evolucionDiaria;
  final List<DatoResumen> unidadesPorCategoria;
  final List<DatoResumen> movimientosPorProducto;
  final List<EstadoStockResumen> stockBajo;

  const ResumenVentas({
    required this.totalCentimos,
    required this.ventasCompletadas,
    required this.unidadesVendidas,
    required this.porMedioPago,
    required this.porCajero,
    required this.productosMasVendidos,
    required this.evolucionDiaria,
    required this.unidadesPorCategoria,
    required this.movimientosPorProducto,
    required this.stockBajo,
  });

  int get promedioCentimos =>
      ventasCompletadas == 0 ? 0 : totalCentimos ~/ ventasCompletadas;
}
