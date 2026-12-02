import 'package:flutter/material.dart';

import '../../servicios/servicio_notificaciones.dart';
import 'asistencia_estudiante.dart';
import 'historial_estudiante.dart';
import 'home_estudiante.dart';
import 'perfil_estudiante.dart';

class NavegacionEstudiante extends StatefulWidget {
  const NavegacionEstudiante({super.key});

  @override
  State<NavegacionEstudiante> createState() => _EstadoNavegacionEstudiante();
}

class _EstadoNavegacionEstudiante extends State<NavegacionEstudiante> {
  int _indiceActual = 0;
  static const Color _colorEstudiante = Color(0xFFB02A37);

  final List<Widget> _pantallas = const [
    HomeEstudiante(),
    HistorialEstudiante(),
    PerfilEstudiante(),
  ];

  @override
  void initState() {
    super.initState();
    ServicioNotificaciones.instancia.inicializar(
      alAbrirNotificacion: (_) {
        if (!mounted) return;
        setState(() => _indiceActual = 0);
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => const AsistenciaEstudiante(
              enfocarTokenAlAbrir: true,
              cerrarAlRegistrar: true,
            ),
          ),
        );
      },
    );
    ServicioNotificaciones.instancia.iniciarEscuchaEstudiante();
  }

  @override
  void dispose() {
    ServicioNotificaciones.instancia.detenerEscuchaEstudiante();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF9F9FF),
      body: _pantallas[_indiceActual],
      bottomNavigationBar: BottomNavigationBar(
        type: BottomNavigationBarType.fixed,
        currentIndex: _indiceActual,
        onTap: (indice) => setState(() => _indiceActual = indice),
        selectedItemColor: _colorEstudiante,
        unselectedItemColor: Colors.black54,
        selectedLabelStyle: const TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 11,
        ),
        unselectedLabelStyle: const TextStyle(
          fontWeight: FontWeight.w600,
          fontSize: 10,
        ),
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.book_outlined),
            activeIcon: Icon(Icons.book),
            label: 'Cursos',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.history_outlined),
            activeIcon: Icon(Icons.history),
            label: 'Historial',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.person_outline),
            activeIcon: Icon(Icons.person),
            label: 'Perfil',
          ),
        ],
      ),
    );
  }
}
