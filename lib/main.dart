import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'firebase_options.dart';
import 'servicios/preferencias_sesion.dart';
import 'pantallas/pantalla_inicio_sesion.dart';
import 'pantallas/docente/navegacion_docente.dart';
import 'pantallas/estudiante/navegacion_estudiante.dart';
import 'pantallas/estudiante/registro_estudiante_paso2.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(const AplicacionPresente());
}

class AplicacionPresente extends StatelessWidget {
  const AplicacionPresente({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      title: 'Presente',
      debugShowCheckedModeBanner: false,
      home: _PuertaAutenticacion(),
    );
  }
}

/// Resuelve la pantalla inicial en cada arranque verificando persistencia local,
/// estado de verificación del correo en Firebase Auth y rol en Firestore.
class _PuertaAutenticacion extends StatefulWidget {
  const _PuertaAutenticacion();

  @override
  State<_PuertaAutenticacion> createState() => _EstadoPuertaAutenticacion();
}

class _EstadoPuertaAutenticacion extends State<_PuertaAutenticacion> {
  late final Future<Widget> _destinoInicial;

  @override
  void initState() {
    super.initState();
    _destinoInicial = _resolverPantallaInicial();
  }

  Future<Widget> _resolverPantallaInicial() async {
    User? usuario = FirebaseAuth.instance.currentUser;
    if (usuario == null) {
      return const PantallaInicioSesion();
    }

    // Si el usuario desmarcó "Recordar sesión" en su último ingreso, cerramos sesión.
    final bool mantenerSesion = await PreferenciasSesion.debeRecordarSesion();
    if (!mantenerSesion) {
      await FirebaseAuth.instance.signOut();
      return const PantallaInicioSesion();
    }

    try {
      // Sincroniza el token local con el servidor por si verificó el correo externamente.
      await usuario.reload();
      usuario = FirebaseAuth.instance.currentUser;
      if (usuario == null) return const PantallaInicioSesion();

      final docUsuario = await FirebaseFirestore.instance
          .collection('usuarios')
          .doc(usuario.uid)
          .get();

      final Map<String, dynamic>? datos = docUsuario.data();
      final String? rol = datos?['rol'] as String?;
      final String estado = (datos?['estado'] as String?) ?? 'pendiente';

      if (rol == 'docente') {
        if (!usuario.emailVerified) {
          await FirebaseAuth.instance.signOut();
          return const PantallaInicioSesion();
        }
        return const NavegacionDocente();
      }

      if (rol == 'estudiante') {
        // Si aún no confirma su enlace institucional, lo retenemos en el paso 2.
        if (!usuario.emailVerified) {
          return RegistroEstudiantePaso2(correo: usuario.email ?? '');
        }
        if (estado != 'activo') {
          await FirebaseFirestore.instance
              .collection('usuarios')
              .doc(usuario.uid)
              .update({'estado': 'activo'});
        }
        return const NavegacionEstudiante();
      }

      await FirebaseAuth.instance.signOut();
      return const PantallaInicioSesion();
    } catch (_) {
      // Ante fallos de red o lectura en arranque, enviamos al login de forma segura.
      return const PantallaInicioSesion();
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Widget>(
      future: _destinoInicial,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.done &&
            snapshot.hasData) {
          return snapshot.data!;
        }
        return const Scaffold(
          backgroundColor: Color(0xFFF9F9FF),
          body: Center(
            child: CircularProgressIndicator(color: Color(0xFF00382A)),
          ),
        );
      },
    );
  }
}
