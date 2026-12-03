// Pantalla de registro inicial para estudiantes (Paso 1 de 2): valida el correo
// institucional @udla.edu.co, requisitos de contraseña segura, datos ciudadanos y programa
// académico, crea la cuenta en Firebase Auth, guarda el perfil en Firestore y envía verificación.
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'registro_estudiante_paso2.dart';

class RegistroEstudiante extends StatefulWidget {
  const RegistroEstudiante({super.key});

  @override
  State<RegistroEstudiante> createState() => _EstadoRegistroEstudiante();
}

class _EstadoRegistroEstudiante extends State<RegistroEstudiante> {
  static const Color _colorEstudiante = Color(0xFFB02A37);
  static const Color _colorFondoCampo = Color(0xFFF4F6F9);
  static const Color _colorError = Color(0xFFB3261E);

  // Catálogo oficial de programas académicos disponibles en la Universidad de la Amazonia
  static const List<String> _programasUniamazonia = [
    'Administración de Empresas',
    'Administración Financiera',
    'Biología',
    'Contaduría Pública',
    'Derecho',
    'Enfermería',
    'Ingeniería Agroecológica',
    'Ingeniería de Alimentos',
    'Ingeniería de Sistemas',
    'Licenciatura en Ciencias Sociales',
    'Licenciatura en Educación Artística',
    'Licenciatura en Educación Física, Deportes y Recreación',
    'Licenciatura en Educación Infantil',
    'Licenciatura en Lenguas Extranjeras con Énfasis en Inglés',
    'Licenciatura en Literatura y Lengua Castellana',
    'Licenciatura en Matemáticas',
    'Medicina Veterinaria y Zootecnia',
    'Mercadeo',
    'Psicología',
    'Química',
    'Tecnología en Criminalística',
    'Tecnología en Desarrollo de Software',
    'Tecnología en Informática y Sistemas',
  ];

  // Controladores y nodos de foco para navegar automáticamente al primer campo con error
  final TextEditingController _controladorNombre = TextEditingController();
  final TextEditingController _controladorCorreo = TextEditingController();
  final TextEditingController _controladorDocumento = TextEditingController();
  final TextEditingController _controladorTelefono = TextEditingController();
  final TextEditingController _controladorClave = TextEditingController();
  final TextEditingController _controladorConfirmarClave =
      TextEditingController();

  final FocusNode _focoNombre = FocusNode();
  final FocusNode _focoCorreo = FocusNode();
  final FocusNode _focoPrograma = FocusNode();
  final FocusNode _focoDocumento = FocusNode();
  final FocusNode _focoTelefono = FocusNode();
  final FocusNode _focoClave = FocusNode();
  final FocusNode _focoConfirmarClave = FocusNode();

  // Mensajes de error por campo y estados visuales del formulario
  String? _errorNombre;
  String? _errorCorreo;
  String? _errorPrograma;
  String? _errorDocumento;
  String? _errorTelefono;
  String? _errorClave;
  String? _errorConfirmarClave;
  bool _errorTerminos = false;

  String? _programaSeleccionado;
  String _tipoDocumentoSeleccionado = 'C.C.';
  bool _ocultarClave = true;
  bool _ocultarConfirmarClave = true;
  bool _terminosAceptados = false;
  bool _cargando = false;

  // Reglas en tiempo real para validar la seguridad de la contraseña y el dominio institucional
  bool get _tiene8Caracteres => _controladorClave.text.length >= 8;
  bool get _tieneMayuscula => _controladorClave.text.contains(RegExp(r'[A-Z]'));
  bool get _tieneNumero => _controladorClave.text.contains(RegExp(r'[0-9]'));
  bool get _tieneEspecial =>
      _controladorClave.text.contains(RegExp(r'[!@#$%^&*(),.?":{}|<>]'));
  bool get _clavesCoinciden =>
      _controladorClave.text == _controladorConfirmarClave.text &&
      _controladorClave.text.isNotEmpty;

  bool get _correoValido {
    final String correo = _controladorCorreo.text.trim().toLowerCase();
    return RegExp(r'^[a-z0-9._\-+]+@udla\.edu\.co$').hasMatch(correo);
  }

  @override
  void dispose() {
    _controladorNombre.dispose();
    _controladorCorreo.dispose();
    _controladorDocumento.dispose();
    _controladorTelefono.dispose();
    _controladorClave.dispose();
    _controladorConfirmarClave.dispose();

    _focoNombre.dispose();
    _focoCorreo.dispose();
    _focoPrograma.dispose();
    _focoDocumento.dispose();
    _focoTelefono.dispose();
    _focoClave.dispose();
    _focoConfirmarClave.dispose();
    super.dispose();
  }

  // Valida todos los campos, crea la cuenta en Auth, guarda el perfil en Firestore y pasa al paso 2
  Future<void> _registrarEstudiante() async {
    final String documentoLimpio = _controladorDocumento.text.trim();
    final String telefonoLimpio = _controladorTelefono.text.trim().replaceAll(
      RegExp(r'\s+'),
      '',
    );

    setState(() {
      _errorNombre = _controladorNombre.text.trim().isEmpty
          ? 'Requerido'
          : null;
      _errorCorreo = _controladorCorreo.text.trim().isEmpty
          ? 'Requerido'
          : (!_correoValido ? 'Debe ser un correo @udla.edu.co' : null);
      _errorPrograma =
          (_programaSeleccionado == null || _programaSeleccionado!.isEmpty)
          ? 'Requerido'
          : null;
      _errorDocumento = documentoLimpio.isEmpty
          ? 'Requerido'
          : (!RegExp(r'^[0-9A-Za-z]{5,15}$').hasMatch(documentoLimpio)
                ? 'Documento inválido'
                : null);
      _errorTelefono = telefonoLimpio.isEmpty
          ? 'Requerido'
          : (!RegExp(r'^[0-9]{7,10}$').hasMatch(telefonoLimpio)
                ? 'Ingresa entre 7 y 10 dígitos'
                : null);

      final bool claveFuerte =
          _tiene8Caracteres &&
          _tieneMayuscula &&
          _tieneNumero &&
          _tieneEspecial;
      _errorClave = _controladorClave.text.isEmpty
          ? 'Requerido'
          : (!claveFuerte ? 'No cumple los requisitos' : null);
      _errorConfirmarClave = _controladorConfirmarClave.text.isEmpty
          ? 'Requerido'
          : (!_clavesCoinciden ? 'No coinciden' : null);

      _errorTerminos = !_terminosAceptados;
    });

    // Enfoca el primer campo con error para que el estudiante lo corrija de inmediato
    FocusNode? primerFocoError;
    if (_errorNombre != null) primerFocoError ??= _focoNombre;
    if (_errorCorreo != null) primerFocoError ??= _focoCorreo;
    if (_errorPrograma != null) primerFocoError ??= _focoPrograma;
    if (_errorDocumento != null) primerFocoError ??= _focoDocumento;
    if (_errorTelefono != null) primerFocoError ??= _focoTelefono;
    if (_errorClave != null) primerFocoError ??= _focoClave;
    if (_errorConfirmarClave != null) primerFocoError ??= _focoConfirmarClave;

    if (primerFocoError != null) {
      primerFocoError.requestFocus();
      return;
    }

    if (_errorTerminos) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Debes aceptar la política de datos.'),
          backgroundColor: _colorError,
        ),
      );
      return;
    }

    setState(() => _cargando = true);
    User? usuarioCreado;

    try {
      final String correoNormalizado = _controladorCorreo.text
          .trim()
          .toLowerCase();

      final UserCredential credencial = await FirebaseAuth.instance
          .createUserWithEmailAndPassword(
            email: correoNormalizado,
            password: _controladorClave.text,
          );
      usuarioCreado = credencial.user;

      // El campo 'documento' es la clave con la que se vincula al estudiante
      // en las listas de cursos cargadas por los docentes mediante collectionGroup.
      await FirebaseFirestore.instance
          .collection('usuarios')
          .doc(usuarioCreado!.uid)
          .set({
            'nombre': _controladorNombre.text.trim(),
            'correo': correoNormalizado,
            'programa': _programaSeleccionado,
            'rol': 'estudiante',
            'tipo_documento': _tipoDocumentoSeleccionado,
            'documento': documentoLimpio,
            'telefono': 'co +57 $telefonoLimpio',
            'fecha_registro': FieldValue.serverTimestamp(),
            'estado': 'pendiente',
          });

      await usuarioCreado.sendEmailVerification();

      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (context) =>
              RegistroEstudiantePaso2(correo: correoNormalizado),
        ),
      );
    } on FirebaseAuthException catch (e) {
      String mensaje = 'Error al registrarse.';
      if (e.code == 'email-already-in-use') {
        mensaje = 'Este correo ya está registrado.';
      } else if (e.code == 'invalid-email') {
        mensaje = 'El formato del correo no es válido.';
      } else if (e.code == 'network-request-failed') {
        mensaje = 'Sin conexión a internet. Revisa tu red.';
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(mensaje), backgroundColor: _colorError),
        );
      }
    } catch (_) {
      // Si falló la escritura en Firestore tras crear la cuenta en Auth,
      // eliminamos el usuario Auth para evitar cuentas huérfanas sin perfil.
      try {
        await usuarioCreado?.delete();
      } catch (_) {}

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No se pudo guardar tu perfil. Verifica tu conexión e intenta de nuevo.',
            ),
            backgroundColor: _colorError,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  // Organiza el formulario por bloques: progreso, credenciales, datos ciudadanos y seguridad
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF9F9FF),
      appBar: _construirAppBar(),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              _construirIndicadorPaso(),
              const SizedBox(height: 16),
              _construirSeccionCredenciales(),
              const SizedBox(height: 16),
              _construirSeccionCiudadana(),
              const SizedBox(height: 16),
              _construirSeccionSeguridad(),
              const SizedBox(height: 16),
              _construirCheckboxTerminos(),
              const SizedBox(height: 24),
              _construirBotonContinuar(),
              const SizedBox(height: 24),
              _construirEnlaceLogin(),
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
      title: const Column(
        children: [
          Text(
            'Registro De Estudiante',
            style: TextStyle(
              color: Colors.black87,
              fontWeight: FontWeight.bold,
              fontSize: 18,
            ),
          ),
          Text(
            'PRESENTE • UNIAMAZONIA',
            style: TextStyle(
              color: _colorEstudiante,
              fontWeight: FontWeight.bold,
              fontSize: 10,
              letterSpacing: 1,
            ),
          ),
        ],
      ),
      centerTitle: true,
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 16),
          child: SizedBox(
            height: 32,
            width: 32,
            child: Image.asset('recursos/imagenes/logo_presente.png'),
          ),
        ),
      ],
    );
  }

  // Tarjeta superior que indica el avance del Paso 1 de 2 (50%)
  Widget _construirIndicadorPaso() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: _colorEstudiante,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text(
                  'PASO 1 DE 2',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 10,
                  ),
                ),
              ),
              const Expanded(
                child: Text(
                  'Datos Personales e\nInstitucionales',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Colors.black87,
                    height: 1.2,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFFDECEE),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text(
                  '50%',
                  style: TextStyle(
                    color: _colorEstudiante,
                    fontWeight: FontWeight.bold,
                    fontSize: 10,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          LinearProgressIndicator(
            value: 0.5,
            backgroundColor: const Color(0xFFFDECEE),
            valueColor: const AlwaysStoppedAnimation<Color>(_colorEstudiante),
            borderRadius: BorderRadius.circular(4),
            minHeight: 6,
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF9F9FF),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Row(
              children: [
                Icon(
                  Icons.verified_user_outlined,
                  color: _colorEstudiante,
                  size: 20,
                ),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Ingresa tus datos oficiales registrados ante la Universidad de la Amazonia para validar tu matrícula activa.',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.black54,
                      height: 1.3,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Sección de nombre, correo institucional y selector de programa académico
  Widget _construirSeccionCredenciales() {
    return _construirTarjeta(
      titulo: 'CREDENCIALES ACADÉMICAS',
      icono: Icons.badge_outlined,
      hijos: [
        _construirCampoTexto(
          'Nombre Completo *',
          Icons.person_outline,
          _controladorNombre,
          _focoNombre,
          _errorNombre,
          alCambiar: () {
            if (_errorNombre != null) setState(() => _errorNombre = null);
          },
        ),
        const SizedBox(height: 16),
        _construirCampoCorreo(),
        const SizedBox(height: 16),
        _construirCampoPrograma(),
      ],
    );
  }

  Widget _construirCampoPrograma() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Programa Académico *',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            color: _errorPrograma != null ? _colorError : Colors.black87,
          ),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          value: _programaSeleccionado,
          focusNode: _focoPrograma,
          isExpanded: true,
          icon: const Icon(Icons.keyboard_arrow_down, color: Colors.black54),
          hint: const Text(
            'Selecciona tu programa académico',
            style: TextStyle(fontSize: 14, color: Colors.black45),
            overflow: TextOverflow.ellipsis,
          ),
          items: _programasUniamazonia
              .map(
                (String programa) => DropdownMenuItem<String>(
                  value: programa,
                  child: Text(
                    programa,
                    style: const TextStyle(fontSize: 14, color: Colors.black87),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              )
              .toList(),
          onChanged: (String? valor) {
            setState(() {
              _programaSeleccionado = valor;
              _errorPrograma = null;
            });
          },
          decoration: InputDecoration(
            errorText: _errorPrograma,
            prefixIcon: Icon(
              Icons.school_outlined,
              color: _errorPrograma != null ? _colorError : Colors.black54,
            ),
            filled: true,
            fillColor: _colorFondoCampo,
            contentPadding: const EdgeInsets.symmetric(
              vertical: 14,
              horizontal: 12,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide.none,
            ),
            errorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _colorError, width: 1.5),
            ),
            focusedErrorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _colorError, width: 2),
            ),
          ),
        ),
      ],
    );
  }

  // Sección de documento de identidad y teléfono celular
  Widget _construirSeccionCiudadana() {
    return _construirTarjeta(
      titulo: 'INFORMACIÓN CIUDADANA',
      icono: Icons.contact_mail_outlined,
      hijos: [
        _construirCampoDocumento(),
        const SizedBox(height: 16),
        _construirCampoTelefono(),
      ],
    );
  }

  // Sección de contraseña y lista interactiva de requisitos cumplidos
  Widget _construirSeccionSeguridad() {
    return _construirTarjeta(
      titulo: 'SEGURIDAD DE LA CUENTA',
      icono: Icons.security_outlined,
      hijos: [
        _construirCampoClave(
          'Contraseña Institucional *',
          _controladorClave,
          _focoClave,
          _errorClave,
          _ocultarClave,
          () => setState(() => _ocultarClave = !_ocultarClave),
        ),
        const SizedBox(height: 16),
        _construirCampoClave(
          'Confirmar Contraseña *',
          _controladorConfirmarClave,
          _focoConfirmarClave,
          _errorConfirmarClave,
          _ocultarConfirmarClave,
          () =>
              setState(() => _ocultarConfirmarClave = !_ocultarConfirmarClave),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: _colorFondoCampo,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'REQUISITOS DE SEGURIDAD',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: Colors.black54,
                ),
              ),
              const SizedBox(height: 8),
              _construirRequisitoClave(
                'Mínimo 8 caracteres',
                _tiene8Caracteres,
              ),
              _construirRequisitoClave(
                'Al menos una letra mayúscula',
                _tieneMayuscula,
              ),
              _construirRequisitoClave('Al menos un número', _tieneNumero),
              _construirRequisitoClave(
                'Al menos un carácter especial (@, \$, !, etc.)',
                _tieneEspecial,
              ),
              _construirRequisitoClave(
                'Las contraseñas coinciden',
                _clavesCoinciden,
              ),
            ],
          ),
        ),
      ],
    );
  }

  // Casilla de autorización de tratamiento de datos y botones finales del registro
  Widget _construirCheckboxTerminos() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 24,
          height: 24,
          child: Checkbox(
            value: _terminosAceptados,
            onChanged: (val) => setState(() {
              _terminosAceptados = val ?? false;
              if (_terminosAceptados) _errorTerminos = false;
            }),
            activeColor: _colorEstudiante,
            isError: _errorTerminos,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text.rich(
            TextSpan(
              style: TextStyle(
                fontSize: 12,
                color: _errorTerminos ? _colorError : Colors.black87,
                height: 1.4,
              ),
              children: const [
                TextSpan(text: 'Acepto la '),
                TextSpan(
                  text: 'política de tratamiento de datos personales',
                  style: TextStyle(
                    decoration: TextDecoration.underline,
                    color: _colorEstudiante,
                  ),
                ),
                TextSpan(
                  text: ' de la Universidad de la Amazonia para control de asistencia académica.',
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _construirBotonContinuar() {
    return SizedBox(
      width: double.infinity,
      height: 54,
      child: ElevatedButton(
        onPressed: _cargando ? null : _registrarEstudiante,
        style: ElevatedButton.styleFrom(
          backgroundColor: _colorEstudiante,
          foregroundColor: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        child: _cargando
            ? const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  color: Colors.white,
                  strokeWidth: 2,
                ),
              )
            : const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'Crear Cuenta y Continuar',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  SizedBox(width: 8),
                  Icon(Icons.arrow_forward, size: 20),
                ],
              ),
      ),
    );
  }

  Widget _construirEnlaceLogin() {
    return Center(
      child: GestureDetector(
        onTap: () => Navigator.pop(context),
        child: const Text.rich(
          TextSpan(
            style: TextStyle(color: Colors.black54, fontSize: 13),
            children: [
              TextSpan(text: '¿Ya tienes cuenta? '),
              TextSpan(
                text: 'Inicia sesión ->',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: _colorEstudiante,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // Widgets reutilizables para tarjetas y campos personalizados del formulario
  Widget _construirTarjeta({
    required String titulo,
    required IconData icono,
    required List<Widget> hijos,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icono, color: _colorEstudiante, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  titulo,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ...hijos,
        ],
      ),
    );
  }

  Widget _construirCampoTexto(
    String etiqueta,
    IconData icono,
    TextEditingController controlador,
    FocusNode foco,
    String? error, {
    required VoidCallback alCambiar,
    TextInputType tipoTeclado = TextInputType.text,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          etiqueta,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            color: error != null ? _colorError : Colors.black87,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: controlador,
          focusNode: foco,
          keyboardType: tipoTeclado,
          onChanged: (_) => alCambiar(),
          decoration: InputDecoration(
            errorText: error,
            prefixIcon: Icon(
              icono,
              color: error != null ? _colorError : Colors.black54,
            ),
            filled: true,
            fillColor: _colorFondoCampo,
            contentPadding: const EdgeInsets.symmetric(vertical: 14),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide.none,
            ),
            errorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _colorError, width: 1.5),
            ),
            focusedErrorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _colorError, width: 2),
            ),
          ),
        ),
      ],
    );
  }

  Widget _construirCampoCorreo() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Correo Institucional *',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: _errorCorreo != null ? _colorError : Colors.black87,
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: const Color(0xFFFDECEE),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text(
                'Dominio requerido',
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.bold,
                  color: _colorEstudiante,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _controladorCorreo,
          focusNode: _focoCorreo,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          onChanged: (_) => setState(() => _errorCorreo = null),
          decoration: InputDecoration(
            errorText: _errorCorreo,
            prefixIcon: Icon(
              Icons.mail_outline,
              color: _errorCorreo != null ? _colorError : Colors.black54,
            ),
            filled: true,
            fillColor: _colorFondoCampo,
            contentPadding: const EdgeInsets.symmetric(vertical: 14),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide.none,
            ),
            errorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _colorError, width: 1.5),
            ),
            focusedErrorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _colorError, width: 2),
            ),
          ),
        ),
        if (_errorCorreo == null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              children: [
                Icon(
                  Icons.check_box_outlined,
                  size: 12,
                  color: _correoValido ? _colorEstudiante : Colors.black45,
                ),
                const SizedBox(width: 4),
                Text(
                  'Debe terminar en @udla.edu.co',
                  style: TextStyle(
                    fontSize: 11,
                    color: _correoValido ? _colorEstudiante : Colors.black54,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _construirCampoDocumento() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Documento de Identidad *',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            color: _errorDocumento != null ? _colorError : Colors.black87,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: _colorFondoCampo,
            borderRadius: BorderRadius.circular(10),
            border: _errorDocumento != null
                ? Border.all(color: _colorError, width: 1.5)
                : null,
          ),
          child: Row(
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 12, right: 4),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _tipoDocumentoSeleccionado,
                    icon: const Icon(
                      Icons.keyboard_arrow_down,
                      size: 18,
                      color: Colors.black54,
                    ),
                    items: ['C.C.', 'T.I.', 'C.E.', 'Pasaporte']
                        .map(
                          (String valor) => DropdownMenuItem<String>(
                            value: valor,
                            child: Text(
                              valor,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) =>
                        setState(() => _tipoDocumentoSeleccionado = v!),
                  ),
                ),
              ),
              const SizedBox(
                height: 24,
                child: VerticalDivider(width: 1, color: Colors.black12),
              ),
              Expanded(
                child: TextField(
                  controller: _controladorDocumento,
                  focusNode: _focoDocumento,
                  keyboardType: TextInputType.number,
                  onChanged: (_) {
                    if (_errorDocumento != null) {
                      setState(() => _errorDocumento = null);
                    }
                  },
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 14,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_errorDocumento != null)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 12),
            child: Text(
              _errorDocumento!,
              style: const TextStyle(color: _colorError, fontSize: 12),
            ),
          ),
      ],
    );
  }

  Widget _construirCampoTelefono() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Teléfono Móvil *',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            color: _errorTelefono != null ? _colorError : Colors.black87,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: _colorFondoCampo,
            borderRadius: BorderRadius.circular(10),
            border: _errorTelefono != null
                ? Border.all(color: _colorError, width: 1.5)
                : null,
          ),
          child: Row(
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Text(
                  'co +57',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Colors.black87,
                  ),
                ),
              ),
              const SizedBox(
                height: 24,
                child: VerticalDivider(width: 1, color: Colors.black12),
              ),
              Expanded(
                child: TextField(
                  controller: _controladorTelefono,
                  focusNode: _focoTelefono,
                  keyboardType: TextInputType.phone,
                  onChanged: (_) {
                    if (_errorTelefono != null) {
                      setState(() => _errorTelefono = null);
                    }
                  },
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 14,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_errorTelefono != null)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 12),
            child: Text(
              _errorTelefono!,
              style: const TextStyle(color: _colorError, fontSize: 12),
            ),
          ),
      ],
    );
  }

  Widget _construirCampoClave(
    String etiqueta,
    TextEditingController controlador,
    FocusNode foco,
    String? error,
    bool oculto,
    VoidCallback alPresionar,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          etiqueta,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            color: error != null ? _colorError : Colors.black87,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: controlador,
          focusNode: foco,
          obscureText: oculto,
          onChanged: (_) => setState(() {
            _errorClave = null;
            _errorConfirmarClave = null;
          }),
          decoration: InputDecoration(
            errorText: error,
            prefixIcon: Icon(
              Icons.lock_outline,
              color: error != null ? _colorError : Colors.black54,
            ),
            suffixIcon: IconButton(
              icon: Icon(
                oculto
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                color: Colors.black54,
              ),
              onPressed: alPresionar,
            ),
            filled: true,
            fillColor: _colorFondoCampo,
            contentPadding: const EdgeInsets.symmetric(vertical: 14),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide.none,
            ),
            errorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _colorError, width: 1.5),
            ),
            focusedErrorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _colorError, width: 2),
            ),
          ),
        ),
      ],
    );
  }

  Widget _construirRequisitoClave(String texto, bool cumplido) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              cumplido ? Icons.check_circle : Icons.radio_button_unchecked,
              size: 14,
              color: cumplido ? _colorEstudiante : Colors.black38,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              texto,
              style: TextStyle(
                fontSize: 12,
                color: cumplido ? Colors.black87 : Colors.black54,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
