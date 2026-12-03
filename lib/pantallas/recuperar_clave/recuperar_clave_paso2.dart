import 'dart:async';

import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';

class RecuperarClavePaso2 extends StatefulWidget {
  final String rol;
  final String correo;

  const RecuperarClavePaso2({
    super.key,
    required this.rol,
    required this.correo,
  });

  @override
  State<RecuperarClavePaso2> createState() => _EstadoRecuperarClavePaso2();
}

class _EstadoRecuperarClavePaso2 extends State<RecuperarClavePaso2> {
  bool _reenviando = false;
  Timer? _timerReenvio;
  int _segundosRestantesReenvio = 45;

  Color get _colorTema => widget.rol == 'docente'
      ? const Color(0xFF00382A)
      : const Color(0xFFB02A37);

  @override
  void initState() {
    super.initState();
    _iniciarTemporizadorReenvio();
  }

  void _iniciarTemporizadorReenvio() {
    _timerReenvio?.cancel();
    _segundosRestantesReenvio = 45;

    _timerReenvio = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      setState(() {
        if (_segundosRestantesReenvio > 0) {
          _segundosRestantesReenvio--;
        } else {
          _timerReenvio?.cancel();
        }
      });
    });
  }

  Future<void> _reenviarEnlace() async {
    setState(() => _reenviando = true);

    try {
      await FirebaseAuth.instance.setLanguageCode('es');
      await FirebaseAuth.instance.sendPasswordResetEmail(email: widget.correo);

      _iniciarTemporizadorReenvio();

      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: const Text(
              'Enlace reenviado. Revisa tu bandeja de entrada o spam.',
            ),
            backgroundColor: _colorTema,
          ),
        );
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      final String mensaje = e.code == 'too-many-requests'
          ? 'Demasiados intentos. Espera unos minutos antes de reenviar.'
          : 'No se pudo reenviar el enlace. Verifica tu conexión.';
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(mensaje),
            backgroundColor: const Color(0xFFB3261E),
          ),
        );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Error al reenviar el enlace de recuperación.'),
            backgroundColor: Color(0xFFB3261E),
          ),
        );
    } finally {
      if (mounted) setState(() => _reenviando = false);
    }
  }

  @override
  void dispose() {
    _timerReenvio?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFCFCFF),
      appBar: _construirAppBar(),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _construirIndicadorProgreso(),
              const SizedBox(height: 32),
              _construirEncabezado(),
              const SizedBox(height: 28),
              _construirTarjetaConfirmacion(),
              const SizedBox(height: 28),
              GestureDetector(
                onTap: () => Navigator.pop(context),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.edit_outlined, size: 16, color: _colorTema),
                    const SizedBox(width: 6),
                    Text(
                      'Corregir correo institucional',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: _colorTema,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 32),
              const Column(
                children: [
                  Icon(Icons.business, color: Colors.black45, size: 20),
                  SizedBox(height: 4),
                  Text(
                    'Sistema de Control de Asistencia • v1.0.0',
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.black45,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _construirAppBar() {
    return AppBar(
      backgroundColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back, color: Colors.black87),
        onPressed: () => Navigator.pop(context),
      ),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'UNIVERSIDAD DE LA AMAZONIA',
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.bold,
              color: _colorTema,
              letterSpacing: 0.5,
            ),
          ),
          const Text(
            'Enlace Enviado',
            style: TextStyle(
              color: Colors.black87,
              fontWeight: FontWeight.bold,
              fontSize: 18,
            ),
          ),
        ],
      ),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 16.0),
          child: SizedBox(
            height: 28,
            width: 28,
            child: Image.asset('recursos/imagenes/logo_presente.png'),
          ),
        ),
      ],
    );
  }

  Widget _construirIndicadorProgreso() {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Paso 2 de 2: Enlace Enviado',
              style: TextStyle(
                color: _colorTema,
                fontWeight: FontWeight.bold,
                fontSize: 12,
              ),
            ),
            const Text(
              '100%',
              style: TextStyle(color: Colors.black54, fontSize: 12),
            ),
          ],
        ),
        const SizedBox(height: 8),
        LinearProgressIndicator(
          value: 1.0,
          backgroundColor: _colorTema.withValues(alpha: 0.1),
          valueColor: AlwaysStoppedAnimation<Color>(_colorTema),
          borderRadius: BorderRadius.circular(4),
          minHeight: 4,
        ),
      ],
    );
  }

  Widget _construirEncabezado() {
    return Column(
      children: [
        Stack(
          alignment: Alignment.bottomRight,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: _colorTema.withValues(alpha: 0.08),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.mark_email_read_outlined,
                color: _colorTema,
                size: 40,
              ),
            ),
            Container(
              padding: const EdgeInsets.all(2),
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.check_circle, color: _colorTema, size: 20),
            ),
          ],
        ),
        const SizedBox(height: 24),
        const Text(
          'Revisa tu correo institucional',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
            color: Colors.black87,
          ),
        ),
        const SizedBox(height: 12),
        Text.rich(
          TextSpan(
            style: const TextStyle(
              fontSize: 14,
              color: Colors.black54,
              height: 1.5,
            ),
            children: [
              const TextSpan(
                text: 'Hemos enviado un enlace de restablecimiento a\n',
              ),
              TextSpan(
                text: widget.correo,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  color: Colors.black87,
                ),
              ),
              const TextSpan(
                text: '. Ábrelo para crear tu nueva contraseña y luego inicia sesión.',
              ),
            ],
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  Widget _construirTarjetaConfirmacion() {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 15,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF4F6F9),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline, size: 18, color: Colors.black54),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Si no ves el mensaje en tu bandeja principal en unos minutos, revisa la carpeta de Correo no deseado (Spam).',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.black54,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.sync, size: 16, color: Colors.black45),
              const SizedBox(width: 8),
              Expanded(
                child: _segundosRestantesReenvio > 0
                    ? Text(
                        '¿No recibiste el correo? Reenviar enlace\n(disponible en ${_segundosRestantesReenvio}s)',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.black54,
                          height: 1.4,
                        ),
                      )
                    : GestureDetector(
                        onTap: _reenviando ? null : _reenviarEnlace,
                        child: Text(
                          _reenviando
                              ? 'Reenviando enlace...'
                              : '¿No recibiste el correo? Reenviar enlace',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: _colorTema,
                            decoration: TextDecoration.underline,
                            decorationColor: _colorTema,
                            height: 1.4,
                          ),
                        ),
                      ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            height: 54,
            child: ElevatedButton(
              onPressed: () =>
                  Navigator.popUntil(context, (route) => route.isFirst),
              style: ElevatedButton.styleFrom(
                backgroundColor: _colorTema,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.login_rounded, size: 18),
                  SizedBox(width: 8),
                  Text(
                    'Volver al Inicio de Sesión',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
