import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'navegacion_docente.dart';

typedef JsonMap = Map<String, dynamic>;

class RegistroDocentePaso2 extends StatefulWidget {
  final JsonMap datosUsuario;
  final String clave;

  const RegistroDocentePaso2({
    super.key,
    required this.datosUsuario,
    required this.clave,
  });

  @override
  State<RegistroDocentePaso2> createState() => _EstadoRegistroDocentePaso2();
}

class _EstadoRegistroDocentePaso2 extends State<RegistroDocentePaso2> {
  static const Color _colorDocente = Color(0xFF00382A);

  final List<TextEditingController> _controladoresOTP = List.generate(
    6,
    (_) => TextEditingController(),
  );
  final List<FocusNode> _focosOTP = List.generate(6, (_) => FocusNode());

  Timer? _temporizador;
  int _segundosRestantes = 60;
  bool _puedeReenviar = false;
  bool _cargando = false;

  @override
  void initState() {
    super.initState();
    _iniciarTemporizador();
    Future.delayed(const Duration(milliseconds: 300), () {
      if (mounted) _focosOTP[0].requestFocus();
    });
  }

  @override
  void dispose() {
    _temporizador?.cancel();
    for (final c in _controladoresOTP) {
      c.dispose();
    }
    for (final f in _focosOTP) {
      f.dispose();
    }
    super.dispose();
  }

  void _iniciarTemporizador() {
    setState(() {
      _segundosRestantes = 60;
      _puedeReenviar = false;
    });
    _temporizador?.cancel();
    _temporizador = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_segundosRestantes > 0) {
        setState(() => _segundosRestantes--);
      } else {
        setState(() => _puedeReenviar = true);
        _temporizador?.cancel();
      }
    });
  }

  void _reenviarCodigo() {
    if (_puedeReenviar) {
      for (final c in _controladoresOTP) {
        c.clear();
      }
      _focosOTP[0].requestFocus();
      _iniciarTemporizador();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Nuevo código enviado al correo.'),
          backgroundColor: _colorDocente,
        ),
      );
    }
  }

  // --- LÓGICA DE FIREBASE ---
  Future<void> _verificarYCrearCuenta() async {
    final String codigoIngresado = _controladoresOTP.map((c) => c.text).join();

    if (codigoIngresado.length < 6) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Por favor ingresa los 6 dígitos.'),
          backgroundColor: Color(0xFFB3261E),
        ),
      );
      return;
    }

    setState(() => _cargando = true);

    try {
      final String correo = (widget.datosUsuario['correo'] ?? '')
          .toString()
          .trim();

      // 1. Crear el usuario en Firebase Authentication
      final UserCredential credencial = await FirebaseAuth.instance
          .createUserWithEmailAndPassword(
            email: correo,
            password: widget.clave,
          );

      // 2. Guardar el resto de los datos en Firestore (vinculados al UID)
      await FirebaseFirestore.instance
          .collection('usuarios')
          .doc(credencial.user!.uid)
          .set(widget.datosUsuario);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('¡Cuenta creada con éxito! Bienvenido.'),
          backgroundColor: _colorDocente,
        ),
      );

      // 3. Ir al Home y borrar el historial de pantallas
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (context) => const NavegacionDocente()),
        (ruta) => false,
      );
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      String mensajeError = 'Ocurrió un error al crear la cuenta.';
      if (e.code == 'email-already-in-use') {
        mensajeError = 'Este correo ya está registrado en el sistema.';
      } else if (e.code == 'network-request-failed') {
        mensajeError = 'Revisa tu conexión a internet.';
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(mensajeError),
          backgroundColor: const Color(0xFFB3261E),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se pudo completar el registro. Intenta de nuevo.'),
          backgroundColor: Color(0xFFB3261E),
        ),
      );
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF9F9FF),
      appBar: _construirAppBar(),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _construirCabecera(),
              const SizedBox(height: 24),
              _construirTarjetaOTP(),
              const SizedBox(height: 24),
              _construirBotones(),
              const SizedBox(height: 32),
              const Text(
                'Universidad de la Amazonia • Florencia, Caquetá • Presente • v1.0.0',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: Colors.black45,
                ),
              ),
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
      leading: IconButton(
        icon: const Icon(Icons.arrow_back, color: Colors.black87),
        onPressed: () => Navigator.pop(context),
      ),
      title: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xFFE5E7EB).withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.circle, size: 8, color: _colorDocente),
            SizedBox(width: 6),
            Text(
              'Paso 2 de 2',
              style: TextStyle(
                color: Colors.black87,
                fontWeight: FontWeight.bold,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
      centerTitle: true,
      actions: const [
        Padding(
          padding: EdgeInsets.only(right: 16),
          child: Icon(Icons.help_outline, color: Colors.black54),
        ),
      ],
    );
  }

  Widget _construirCabecera() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Image.asset(
              'recursos/imagenes/logo_presente.png',
              height: 24,
              width: 24,
            ),
            const SizedBox(width: 8),
            const Text(
              'UDLA • DOCENTE',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.bold,
                color: _colorDocente,
                letterSpacing: 1,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        const Text(
          'Registro Docente',
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.bold,
            color: Color(0xFF111827),
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Ingresa el código enviado a tu correo institucional UDLA',
          style: TextStyle(fontSize: 14, color: Colors.black54),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Container(
                height: 4,
                decoration: BoxDecoration(
                  color: _colorDocente,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Container(
                height: 4,
                decoration: BoxDecoration(
                  color: _colorDocente,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _construirTarjetaOTP() {
    final String correoMostrado = (widget.datosUsuario['correo'] ?? '')
        .toString();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: const BoxDecoration(
              color: Color(0xFFE6F0ED),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.mail_outline,
              size: 32,
              color: _colorDocente,
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Verificación de Correo Institucional',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: Colors.black87,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Te hemos enviado un código institucional de 6 dígitos a:',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: Colors.black54),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFF4F4FA),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              correoMostrado,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: Color(0xFF5C5C96),
              ),
            ),
          ),
          const SizedBox(height: 24),
          const Text(
            'Introduce el código OTP recibido',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: Colors.black87,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: List.generate(6, (index) => _construirCasillaOTP(index)),
          ),
          const SizedBox(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.timer_outlined, size: 16, color: Colors.black54),
              const SizedBox(width: 4),
              Text(
                'Reenviar código en 00:${_segundosRestantes.toString().padLeft(2, '0')}',
                style: const TextStyle(fontSize: 13, color: Colors.black54),
              ),
            ],
          ),
          const SizedBox(height: 8),
          GestureDetector(
            onTap: _reenviarCodigo,
            child: Text(
              '¿No lo recibiste? Solicitar nuevo código',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: _puedeReenviar ? _colorDocente : Colors.black26,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _construirCasillaOTP(int indice) {
    final bool tieneFoco = _focosOTP[indice].hasFocus;
    return Container(
      width: 45,
      height: 55,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: tieneFoco ? _colorDocente : const Color(0xFFE5E7EB),
          width: tieneFoco ? 2 : 1,
        ),
      ),
      child: Center(
        child: TextField(
          controller: _controladoresOTP[indice],
          focusNode: _focosOTP[indice],
          textAlign: TextAlign.center,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          maxLength: 1,
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
            color: Colors.black87,
          ),
          decoration: const InputDecoration(
            counterText: '',
            border: InputBorder.none,
          ),
          onChanged: (valor) {
            if (valor.isNotEmpty) {
              if (indice < 5) {
                _focosOTP[indice + 1].requestFocus();
              } else {
                _focosOTP[indice].unfocus();
              }
            } else {
              if (indice > 0) {
                _focosOTP[indice - 1].requestFocus();
              }
            }
            setState(() {});
          },
        ),
      ),
    );
  }

  Widget _construirBotones() {
    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          height: 54,
          child: ElevatedButton(
            onPressed: _cargando ? null : _verificarYCrearCuenta,
            style: ElevatedButton.styleFrom(
              backgroundColor: _colorDocente,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: _cargando
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2,
                    ),
                  )
                : const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.login, size: 20),
                      SizedBox(width: 8),
                      Text(
                        'Verificar e Ingresar al Sistema',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          height: 54,
          child: TextButton(
            onPressed: _cargando ? null : () => Navigator.pop(context),
            style: TextButton.styleFrom(
              backgroundColor: const Color(0xFFEFF0FB),
              foregroundColor: Colors.black87,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.edit_outlined, size: 18),
                SizedBox(width: 8),
                Text(
                  'Modificar datos de registro',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
