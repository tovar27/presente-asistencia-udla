import 'package:flutter/material.dart';

import '../../servicios/servicio_notificaciones.dart';
import 'home_docente.dart';
import 'registrar_curso.dart';
import 'lista_cursos_reporte.dart';
import 'perfil_docente.dart';

class NavegacionDocente extends StatefulWidget {
  const NavegacionDocente({super.key});

  @override
  State<NavegacionDocente> createState() => _EstadoNavegacionDocente();
}

class _EstadoNavegacionDocente extends State<NavegacionDocente> {
  int _indiceActual = 0;
  static const Color _colorDocente = Color(0xFF00382A);

  final List<Widget> _pantallas = const [
    HomeDocente(),
    ListaCursosReporte(),
    PerfilDocenteScreen(),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ServicioNotificaciones.instancia.inicializar(
        alAbrirNotificacion: (_) {
          if (mounted) {
            setState(() => _indiceActual = 0);
          }
        },
      );
      ServicioNotificaciones.instancia.iniciarEscuchaDocente();
    });
  }

  @override
  void dispose() {
    ServicioNotificaciones.instancia.detenerEscuchaDocente();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF9F9FF),
      body: _pantallas[_indiceActual],
      floatingActionButton: _indiceActual == 0
          ? FloatingActionButton.extended(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const RegistrarCurso(),
                  ),
                );
              },
              backgroundColor: _colorDocente,
              icon: const Icon(Icons.add, color: Colors.white),
              label: const Text(
                'Nueva Sesión',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            )
          : null,
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      bottomNavigationBar: BottomNavigationBar(
        type: BottomNavigationBarType.fixed,
        currentIndex: _indiceActual,
        onTap: (indice) => setState(() => _indiceActual = indice),
        selectedItemColor: _colorDocente,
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
            icon: Icon(Icons.bar_chart_outlined),
            activeIcon: Icon(Icons.bar_chart),
            label: 'Reportes',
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
