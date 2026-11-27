import 'package:flutter/material.dart';

import '../../widgets/ajuste_item.dart';
import '../../services/auth_service.dart';
import '../../services/configuracion_service.dart';

class PantallaAjustes extends StatelessWidget {
  const PantallaAjustes({super.key});

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final colores = tema.colorScheme;

    return ListView(
      padding: const EdgeInsets.all(22),
      children: [
        Text(
          'Ajustes',
          style: tema.textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),

        const SizedBox(height: 8),

        Text(
          'Configura las preferencias de la aplicación.',
          style: tema.textTheme.bodyMedium?.copyWith(
            color: colores.onSurfaceVariant,
          ),
        ),

        const SizedBox(height: 28),

        // APARIENCIA
        AjusteItem(
          icono: Icons.palette_outlined,
          titulo: 'Apariencia',
          detalle: 'Tema y colores de la aplicación',
        ),

        const SizedBox(height: 12),

        ValueListenableBuilder<ThemeMode>(
          valueListenable: ConfiguracionService.tema,
          builder: (context, temaActual, child) {
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Selecciona el tema',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),

                    const SizedBox(height: 12),

                    DropdownButtonFormField<ThemeMode>(
                      key: ValueKey(temaActual),
                      initialValue: temaActual,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.brightness_6_outlined),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: ThemeMode.system,
                          child: Text('Automático'),
                        ),
                        DropdownMenuItem(
                          value: ThemeMode.light,
                          child: Text('Claro'),
                        ),
                        DropdownMenuItem(
                          value: ThemeMode.dark,
                          child: Text('Oscuro'),
                        ),
                      ],
                      onChanged: (nuevoTema) {
                        if (nuevoTema != null) {
                          ConfiguracionService.cambiarTema(nuevoTema);
                        }
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        ),

        const SizedBox(height: 24),

        // TAMAÑO DE TEXTO
        AjusteItem(
          icono: Icons.text_fields,
          titulo: 'Tamaño de texto',
          detalle: 'Legibilidad de los contenidos',
        ),

        const SizedBox(height: 12),

        ValueListenableBuilder<double>(
          valueListenable: ConfiguracionService.escalaTexto,
          builder: (context, escala, child) {
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Tamaño de letra',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          '${(escala * 100).round()}%',
                          style: TextStyle(
                            color: colores.primary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),

                    Slider(
                      value: escala,
                      min: 0.8,
                      max: 1.3,
                      divisions: 5,
                      label: '${(escala * 100).round()}%',
                      onChanged: (nuevoValor) {
                        ConfiguracionService.cambiarEscalaTexto(nuevoValor);
                      },
                    ),

                    const Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Pequeño'),
                        Text('Normal'),
                        Text('Grande'),
                      ],
                    ),

                    const SizedBox(height: 12),

                    Text(
                      'Este es un ejemplo del tamaño de texto seleccionado.',
                      style: TextStyle(fontSize: 16 * escala),
                    ),
                  ],
                ),
              ),
            );
          },
        ),

        const SizedBox(height: 24),

        // MÉTODOS DE PAGO
        AjusteItem(
          icono: Icons.payments_outlined,
          titulo: 'Métodos de pago',
          detalle: 'Tarjeta, billetera digital y efectivo',
        ),

        const SizedBox(height: 12),

        ValueListenableBuilder<Map<String, bool>>(
          valueListenable: ConfiguracionService.metodosPago,
          builder: (context, metodos, child) => Card(
            child: Column(
              children: [
                _MetodoPagoTile(
                  icono: Icons.money,
                  titulo: 'Efectivo',
                  detalle: 'Pago en efectivo',
                  activo: metodos['efectivo'] ?? true,
                  onChanged: (activo) => ConfiguracionService.cambiarMetodoPago(
                    'efectivo',
                    activo,
                  ),
                ),
                const Divider(height: 1),
                _MetodoPagoTile(
                  icono: Icons.credit_card,
                  titulo: 'Tarjeta',
                  detalle: 'Pago con tarjeta',
                  activo: metodos['tarjeta'] ?? true,
                  onChanged: (activo) => ConfiguracionService.cambiarMetodoPago(
                    'tarjeta',
                    activo,
                  ),
                ),
                const Divider(height: 1),
                _MetodoPagoTile(
                  icono: Icons.account_balance_wallet_outlined,
                  titulo: 'Billetera digital',
                  detalle: 'Yape, Plin u otras billeteras',
                  activo: metodos['billetera_digital'] ?? false,
                  onChanged: (activo) => ConfiguracionService.cambiarMetodoPago(
                    'billetera_digital',
                    activo,
                  ),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 8),

        Text(
          'La integración de pagos electrónicos se realizará posteriormente mediante una API.',
          style: tema.textTheme.bodySmall?.copyWith(
            color: colores.onSurfaceVariant,
          ),
        ),

        const SizedBox(height: 24),

        // INFORMACIÓN
        AjusteItem(
          icono: Icons.info_outline,
          titulo: 'Acerca de la aplicación',
          detalle: 'Caja inteligente',
        ),

        const SizedBox(height: 12),

        Card(
          child: ListTile(
            leading: Icon(
              Icons.point_of_sale_rounded,
              color: colores.primary,
              size: 32,
            ),
            title: const Text(
              'Caja Inteligente',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: const Text(
              'Aplicación de registro y gestión de ventas mediante reconocimiento inteligente de productos.',
            ),
            onTap: () {
              showAboutDialog(
                context: context,
                applicationName: 'Caja Inteligente',
                applicationLegalese: 'Proyecto académico',
                children: const [
                  Text(
                    'Sistema de caja registradora con catálogo de productos, '
                    'gestión de compras y funcionalidades inteligentes.',
                  ),
                ],
              );
            },
          ),
        ),

        const SizedBox(height: 28),

        // CERRAR SESIÓN
        FilledButton.tonalIcon(
          onPressed: () async {
            final confirmar = await showDialog<bool>(
              context: context,
              builder: (dialogContext) => AlertDialog(
                title: const Text('Cerrar sesión'),
                content: const Text('¿Deseas cerrar tu sesión actual?'),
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
                    child: const Text('Cerrar sesión'),
                  ),
                ],
              ),
            );

            if (confirmar == true) {
              await AuthService.cerrarSesion();
            }
          },
          icon: const Icon(Icons.logout),
          label: const Text('Cerrar sesión'),
        ),
      ],
    );
  }
}

class _MetodoPagoTile extends StatelessWidget {
  final IconData icono;
  final String titulo;
  final String detalle;
  final bool activo;
  final ValueChanged<bool> onChanged;

  const _MetodoPagoTile({
    required this.icono,
    required this.titulo,
    required this.detalle,
    required this.activo,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => SwitchListTile(
    secondary: Icon(icono),
    title: Text(titulo),
    subtitle: Text('$detalle · ${activo ? 'Activado' : 'Desactivado'}'),
    value: activo,
    onChanged: onChanged,
  );
}
