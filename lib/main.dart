import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import 'firebase_options.dart';
import 'pantallas/pantalla_inicio_sesion.dart';

@pragma('vm:entry-point')
Future<void> _manejadorNotificacionSegundoPlano(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  if (!kIsWeb) {
    FirebaseMessaging.onBackgroundMessage(_manejadorNotificacionSegundoPlano);
  }

  runApp(const AplicacionPresente());
}

class AplicacionPresente extends StatelessWidget {
  const AplicacionPresente({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      title: 'Presente',
      debugShowCheckedModeBanner: false,
      home: PantallaInicioSesion(),
    );
  }
}
