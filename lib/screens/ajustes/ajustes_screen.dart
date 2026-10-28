import 'package:flutter/material.dart';
import '../../widgets/ajuste_item.dart';

class PantallaAjustes extends StatelessWidget {
  const PantallaAjustes({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(22),
      children: const [
        Text(
          'Ajustes',
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.bold,
            color: Color(0xFF172033),
          ),
        ),
        SizedBox(height: 8),
        Text(
          'Configura las preferencias de la aplicación.',
          style: TextStyle(color: Color(0xFF64748B)),
        ),
        SizedBox(height: 28),
        AjusteItem(
          icono: Icons.palette_outlined,
          titulo: 'Apariencia',
          detalle: 'Tema y colores de la aplicación',
        ),
        AjusteItem(
          icono: Icons.text_fields,
          titulo: 'Tamaño de texto',
          detalle: 'Legibilidad de los contenidos',
        ),
        AjusteItem(
          icono: Icons.payments_outlined,
          titulo: 'Métodos de pago',
          detalle: 'Tarjeta, billetera digital y efectivo',
        ),
        AjusteItem(
          icono: Icons.info_outline,
          titulo: 'Acerca de la aplicación',
          detalle: 'Caja inteligente',
        ),
      ],
    );
  }
}
