import 'package:flutter/material.dart';

class AjusteItem extends StatelessWidget {
  final IconData icono;
  final String titulo;
  final String detalle;

  const AjusteItem({
    super.key,
    required this.icono,
    required this.titulo,
    required this.detalle,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(
          color: Color(0xFFE8EBF2),
        ),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.all(12),
        leading: CircleAvatar(
          backgroundColor: const Color(0xFFE7E7FF),
          child: Icon(
            icono,
            color: const Color(0xFF4F46E5),
          ),
        ),
        title: Text(
          titulo,
          style: const TextStyle(
            fontWeight: FontWeight.bold,
          ),
        ),
        subtitle: Text(detalle),
        trailing: const Icon(Icons.chevron_right),
      ),
    );
  }
}
