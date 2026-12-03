// Pantalla de registro de asistencia para el estudiante: detecta si tiene una clase
// activa o pausada, permite ingresar el token numérico de 6 dígitos del docente o abrir
// el escáner QR de respaldo, muestra el estado de tolerancia y sus últimas 3 sesiones.
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../servicios/servicio_asistencia.dart';
import 'escaner_qr_estudiante.dart';
import 'historial_estudiante.dart';

class AsistenciaEstudiante extends StatefulWidget {
  final String? cursoIdInicial;
  final String? sesionIdInicial;
  final bool enfocarTokenAlAbrir;
  final bool cerrarAlRegistrar;

  const AsistenciaEstudiante({
    super.key,
    this.cursoIdInicial,
    this.sesionIdInicial,
    this.enfocarTokenAlAbrir = false,
    this.cerrarAlRegistrar = false,
  });

  @override
  State<AsistenciaEstudiante> createState() => _EstadoAsistenciaEstudiante();
}

class _EstadoAsistenciaEstudiante extends State<AsistenciaEstudiante> {
  static const Color _colorEstudiante = Color(0xFFB02A37);
  static const Color _colorVerdeOscuro = Color(0xFF004D36);
  static const Color _colorFondo = Color(0xFFF6F7FA);

  // Usuario autenticado y controladores para las 6 casillas individuales del token
  final User? _usuarioActual = FirebaseAuth.instance.currentUser;
  final List<TextEditingController> _controladoresOtp = List.generate(
    6,
    (_) => TextEditingController(),
  );
  final List<FocusNode> _nodosOtp = List.generate(6, (_) => FocusNode());

  // Documento del estudiante usado para cruzar inscripciones y asistencias en Firestore
  String _documentoEstudiante = '';
  bool _cargandoPerfil = true;
  bool _validandoToken = false;
  Timer? _relojTimer;

  // Carga el documento del perfil y refresca la vista cada 20 segundos para actualizar tiempos
  @override
  void initState() {
    super.initState();
    _cargarDocumentoEstudiante();
    _relojTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() {});
    });

    if (widget.enfocarTokenAlAbrir) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _nodosOtp.first.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _relojTimer?.cancel();
    for (final c in _controladoresOtp) {
      c.dispose();
    }
    for (final n in _nodosOtp) {
      n.dispose();
    }
    super.dispose();
  }

  // Consulta el documento de identidad del estudiante desde su perfil en Firestore
  Future<void> _cargarDocumentoEstudiante() async {
    if (_usuarioActual == null) {
      if (mounted) setState(() => _cargandoPerfil = false);
      return;
    }

    try {
      final DocumentSnapshot doc = await FirebaseFirestore.instance
          .collection('usuarios')
          .doc(_usuarioActual.uid)
          .get();

      if (doc.exists && doc.data() != null && mounted) {
        final Map<String, dynamic> data = doc.data() as Map<String, dynamic>;
        setState(() {
          _documentoEstudiante = (data['documento'] ?? '').toString().trim();
          _cargandoPerfil = false;
        });
      } else if (mounted) {
        setState(() => _cargandoPerfil = false);
      }
    } catch (_) {
      if (mounted) setState(() => _cargandoPerfil = false);
    }
  }

  // Formatea fechas y horas en formato legible de 12 horas para el historial y tolerancia
  String _formatearHora12h(DateTime fecha) {
    final int hora24 = fecha.hour;
    final String periodo = hora24 >= 12 ? 'PM' : 'AM';
    int hora12 = hora24 % 12;
    if (hora12 == 0) hora12 = 12;
    return '${hora12.toString().padLeft(2, '0')}:${fecha.minute.toString().padLeft(2, '0')} $periodo';
  }

  String _formatearFechaCorta(DateTime fecha) {
    const List<String> meses = [
      'Ene',
      'Feb',
      'Mar',
      'Abr',
      'May',
      'Jun',
      'Jul',
      'Ago',
      'Sep',
      'Oct',
      'Nov',
      'Dic',
    ];
    final String dia = fecha.day.toString().padLeft(2, '0');
    final String mes = meses[(fecha.month - 1).clamp(0, 11)];
    return '$dia $mes • ${_formatearHora12h(fecha)}';
  }

  // Une los 6 dígitos ingresados en las casillas o las limpia tras validar
  String _obtenerTokenIngresado() {
    return _controladoresOtp.map((c) => c.text.trim()).join();
  }

  void _limpiarCamposOtp() {
    for (final c in _controladoresOtp) {
      c.clear();
    }
  }

  // Gestiona el avance automático entre casillas y el pegado completo de los 6 dígitos
  void _onCambioDigitoOtp(int index, String valor) {
    final String soloDigitos = valor.replaceAll(RegExp(r'[^0-9]'), '');

    if (soloDigitos.length > 1) {
      final String recortado = soloDigitos.substring(0, 6);
      for (int i = 0; i < 6; i++) {
        _controladoresOtp[i].text = i < recortado.length ? recortado[i] : '';
      }
      final int ultimoIndice = (recortado.length - 1).clamp(0, 5);
      _nodosOtp[ultimoIndice].requestFocus();
      return;
    }

    if (soloDigitos.isNotEmpty) {
      if (_controladoresOtp[index].text != soloDigitos) {
        _controladoresOtp[index].text = soloDigitos;
        _controladoresOtp[index].selection = const TextSelection.collapsed(
          offset: 1,
        );
      }
      if (index < 5) {
        _nodosOtp[index + 1].requestFocus();
      } else {
        _nodosOtp[index].unfocus();
      }
    } else if (index > 0) {
      _nodosOtp[index - 1].requestFocus();
    }
  }

  // Envía el token de 6 dígitos al servicio de asistencia para registrar la marcación
  Future<void> _validarTokenDocente({
    required String cursoId,
    required String sesionId,
    required String nombreAsignatura,
  }) async {
    final String token = _obtenerTokenIngresado();
    if (token.length < 6) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Ingresa los 6 dígitos del token proyectado en aula.',
            ),
            backgroundColor: _colorEstudiante,
          ),
        );
      return;
    }

    setState(() => _validandoToken = true);

    final ResultadoAsistencia resultado =
        await ServicioAsistencia.registrarAsistencia(
          cursoId: cursoId,
          sesionId: sesionId,
          codigoIngresado: token,
          metodo: 'token',
        );

    if (!mounted) return;
    setState(() => _validandoToken = false);

    if (resultado.exito) {
      _limpiarCamposOtp();
      if (mounted && widget.cerrarAlRegistrar) {
        Navigator.pop(context, true);
      }
    } else {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(resultado.mensaje),
            backgroundColor: _colorEstudiante,
            duration: const Duration(seconds: 4),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _colorFondo,
      appBar: _construirAppBar(),
      body: SafeArea(
        child: _cargandoPerfil
            ? const Center(
                child: CircularProgressIndicator(color: _colorEstudiante),
              )
            : _construirContenido(),
      ),
    );
  }

  PreferredSizeWidget _construirAppBar() {
    final bool puedeVolver = Navigator.canPop(context);
    return AppBar(
      backgroundColor: _colorFondo,
      elevation: 0,
      automaticallyImplyLeading: false,
      leading: puedeVolver
          ? IconButton(
              icon: const Icon(Icons.arrow_back, color: Colors.black87),
              onPressed: () => Navigator.pop(context),
            )
          : null,
      titleSpacing: puedeVolver ? 0 : 16,
      title: const Row(
        children: [
          Icon(Icons.hourglass_top_rounded, color: _colorVerdeOscuro, size: 22),
          SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Presente',
                  style: TextStyle(
                    color: _colorVerdeOscuro,
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                    height: 1.1,
                  ),
                ),
                Text(
                  'Registro de asistencia',
                  style: TextStyle(
                    color: Colors.black54,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                    height: 1.1,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Decide si muestra una sesión específica o busca automáticamente una clase activa del estudiante
  Widget _construirContenido() {
    if (_documentoEstudiante.isEmpty) {
      return _construirPantallaSinClase(
        titulo: 'Documento no configurado',
        subtitulo: 'No encontramos tu número de documento en tu perfil para verificar tus sesiones activas.',
      );
    }

    if (widget.cursoIdInicial != null && widget.sesionIdInicial != null) {
      return _construirVistaParaCursoYSesion(
        cursoId: widget.cursoIdInicial!,
        sesionId: widget.sesionIdInicial!,
      );
    }

    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collectionGroup('estudiantes')
          .where('documento', isEqualTo: _documentoEstudiante)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Center(
            child: CircularProgressIndicator(color: _colorEstudiante),
          );
        }

        final List<QueryDocumentSnapshot> inscripciones =
            snapshot.data?.docs ?? [];
        if (inscripciones.isEmpty) {
          return _construirPantallaSinClase(
            titulo: 'Sin cursos inscritos',
            subtitulo: 'Cuando un docente te inscriba en una asignatura, aquí podrás registrar tu asistencia.',
          );
        }

        return _BuscadorSesionActiva(
          inscripciones: inscripciones,
          construirConSesion: (cursoId, sesionId) =>
              _construirVistaParaCursoYSesion(
                cursoId: cursoId,
                sesionId: sesionId,
              ),
          construirSinSesion: () => _construirPantallaSinClase(
            titulo: 'No hay clase activa en este momento',
            subtitulo: 'Cuando tu docente inicie el llamado a lista, aparecerá automáticamente aquí para ingresar el token o escanear el QR.',
          ),
        );
      },
    );
  }

  // Escucha en tiempo real los datos del curso, la sesión activa y si el estudiante ya marcó
  Widget _construirVistaParaCursoYSesion({
    required String cursoId,
    required String sesionId,
  }) {
    final DocumentReference refCurso = FirebaseFirestore.instance
        .collection('cursos')
        .doc(cursoId);
    final DocumentReference refSesion = refCurso
        .collection('sesiones')
        .doc(sesionId);

    return StreamBuilder<DocumentSnapshot>(
      stream: refCurso.snapshots(),
      builder: (context, cursoSnap) {
        if (!cursoSnap.hasData) {
          return const Center(
            child: CircularProgressIndicator(color: _colorEstudiante),
          );
        }
        if (!cursoSnap.data!.exists || cursoSnap.data!.data() == null) {
          return _construirPantallaSinClase(
            titulo: 'Curso no disponible',
            subtitulo: 'No se encontró la información de esta asignatura.',
          );
        }

        final Map<String, dynamic> datosCurso =
            cursoSnap.data!.data() as Map<String, dynamic>;

        return StreamBuilder<DocumentSnapshot>(
          stream: refSesion.snapshots(),
          builder: (context, sesionSnap) {
            if (!sesionSnap.hasData) {
              return const Center(
                child: CircularProgressIndicator(color: _colorEstudiante),
              );
            }
            if (!sesionSnap.data!.exists || sesionSnap.data!.data() == null) {
              return _construirPantallaSinClase(
                titulo: 'Sesión no disponible',
                subtitulo: 'Esta sesión de asistencia ya no existe.',
              );
            }

            final Map<String, dynamic> datosSesion =
                sesionSnap.data!.data() as Map<String, dynamic>;

            return StreamBuilder<DocumentSnapshot>(
              stream: refSesion
                  .collection('asistencias')
                  .doc(_documentoEstudiante)
                  .snapshots(),
              builder: (context, asistSnap) {
                final bool yaRegistrado =
                    asistSnap.hasData && asistSnap.data!.exists;
                final Map<String, dynamic>? datosAsistencia = yaRegistrado
                    ? (asistSnap.data!.data() as Map<String, dynamic>?)
                    : null;

                return SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _construirFilaRolYEstado(datosSesion),
                      const SizedBox(height: 10),
                      _construirTarjetaPrincipalToken(
                        cursoId: cursoId,
                        sesionId: sesionId,
                        datosCurso: datosCurso,
                        datosSesion: datosSesion,
                        yaRegistrado: yaRegistrado,
                      ),
                      const SizedBox(height: 14),
                      _construirTarjetaEstadoYTolerancia(
                        datosSesion: datosSesion,
                        yaRegistrado: yaRegistrado,
                        datosAsistencia: datosAsistencia,
                      ),
                      const SizedBox(height: 14),
                      _construirTarjetaUltimasSesiones(),
                      const SizedBox(height: 24),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  // Muestra la etiqueta del rol estudiante y si la sesión está en vivo o pausada
  Widget _construirFilaRolYEstado(Map<String, dynamic> datosSesion) {
    final String estado = (datosSesion['estado'] ?? '')
        .toString()
        .toLowerCase();
    final bool pausada = estado == 'pausado';

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: const Color(0xFFFDECEE),
            borderRadius: BorderRadius.circular(20),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.school_outlined, size: 15, color: _colorEstudiante),
              SizedBox(width: 6),
              Text(
                'Estudiante',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: _colorEstudiante,
                ),
              ),
            ],
          ),
        ),
        Text(
          pausada ? 'Registro Pausado' : 'Sesión en Vivo',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.bold,
            color: pausada ? const Color(0xFFB45309) : _colorEstudiante,
          ),
        ),
      ],
    );
  }

  // Tarjeta principal con datos de la materia, acceso al escáner QR y casillas del token
  Widget _construirTarjetaPrincipalToken({
    required String cursoId,
    required String sesionId,
    required Map<String, dynamic> datosCurso,
    required Map<String, dynamic> datosSesion,
    required bool yaRegistrado,
  }) {
    final String nombreAsignatura =
        (datosCurso['nombreAsignatura'] ?? 'Asignatura en curso').toString();
    final String salon = (datosCurso['salon'] ?? 'Salón asignado').toString();
    final String docenteUid = (datosCurso['docenteUid'] ?? '').toString();

    final String estadoSesion = (datosSesion['estado'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    final bool sesionHabilitada =
        (estadoSesion == 'activa' || estadoSesion == 'abierta') &&
        !yaRegistrado;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            nombreAsignatura,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: Colors.black87,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 8),
          FutureBuilder<DocumentSnapshot>(
            future: docenteUid.isNotEmpty
                ? FirebaseFirestore.instance
                      .collection('usuarios')
                      .doc(docenteUid)
                      .get()
                : null,
            builder: (context, docSnap) {
              String nombreDocente = 'Docente asignado';
              if (docSnap.hasData &&
                  docSnap.data != null &&
                  docSnap.data!.exists) {
                final data = docSnap.data!.data() as Map<String, dynamic>?;
                if (data?['nombre'] != null &&
                    data!['nombre'].toString().trim().isNotEmpty) {
                  nombreDocente = 'Prof. ${data['nombre'].toString().trim()}';
                }
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Icon(
                      Icons.business_outlined,
                      size: 14,
                      color: _colorEstudiante,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '$salon • Docente: $nombreDocente',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: Colors.black54,
                        height: 1.3,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFAFAFC),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.qr_code_2_outlined,
                      size: 16,
                      color: _colorEstudiante,
                    ),
                    const SizedBox(width: 6),
                    const Expanded(
                      child: Text(
                        '¿Problemas con el código QR?',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                          color: Colors.black87,
                        ),
                      ),
                    ),
                    GestureDetector(
                      onTap: sesionHabilitada
                          ? () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => EscanerQrEstudiante(
                                    cursoId: cursoId,
                                    sesionId: sesionId,
                                    datosCurso: datosCurso,
                                    datosSesion: datosSesion,
                                  ),
                                ),
                              );
                            }
                          : null,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFDECEE),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Text(
                          'Respaldo',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: _colorEstudiante,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: List.generate(6, (index) {
                    return SizedBox(
                      width: 42,
                      height: 48,
                      child: Focus(
                        onKeyEvent: (node, event) {
                          if (event is KeyDownEvent &&
                              event.logicalKey ==
                                  LogicalKeyboardKey.backspace &&
                              _controladoresOtp[index].text.isEmpty &&
                              index > 0) {
                            _controladoresOtp[index - 1].clear();
                            _nodosOtp[index - 1].requestFocus();
                            return KeyEventResult.handled;
                          }
                          return KeyEventResult.ignored;
                        },
                        child: TextField(
                          controller: _controladoresOtp[index],
                          focusNode: _nodosOtp[index],
                          enabled: sesionHabilitada && !_validandoToken,
                          textAlign: TextAlign.center,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Colors.black87,
                          ),
                          decoration: InputDecoration(
                            counterText: '',
                            filled: true,
                            fillColor: Colors.white,
                            contentPadding: EdgeInsets.zero,
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(
                                color: Color(0xFFD1D5DB),
                              ),
                            ),
                            disabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(
                                color: Color(0xFFE5E7EB),
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(
                                color: _colorEstudiante,
                                width: 1.8,
                              ),
                            ),
                          ),
                          onChanged: (valor) =>
                              _onCambioDigitoOtp(index, valor),
                        ),
                      ),
                    );
                  }),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: (sesionHabilitada && !_validandoToken)
                        ? () => _validarTokenDocente(
                            cursoId: cursoId,
                            sesionId: sesionId,
                            nombreAsignatura: nombreAsignatura,
                          )
                        : null,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _colorEstudiante,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: yaRegistrado
                          ? _colorVerdeOscuro
                          : const Color(0xFFE5E7EB),
                      disabledForegroundColor: yaRegistrado
                          ? Colors.white
                          : Colors.black45,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: _validandoToken
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Icon(
                            yaRegistrado
                                ? Icons.check_circle_outline
                                : Icons.pin_outlined,
                            size: 18,
                          ),
                    label: Text(
                      _validandoToken
                          ? 'Validando token...'
                          : (yaRegistrado
                                ? 'Asistencia Registrada'
                                : 'Validar Token de Docente'),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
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

  // Informa el límite de tolerancia o confirma si la asistencia quedó a tiempo o con retardo
  Widget _construirTarjetaEstadoYTolerancia({
    required Map<String, dynamic> datosSesion,
    required bool yaRegistrado,
    required Map<String, dynamic>? datosAsistencia,
  }) {
    final int toleranciaMin = (datosSesion['tolerancia'] is num)
        ? (datosSesion['tolerancia'] as num).toInt()
        : 15;

    DateTime? horaInicio;
    if (datosSesion['horaInicioRegistro'] is Timestamp) {
      horaInicio = (datosSesion['horaInicioRegistro'] as Timestamp).toDate();
    }
    final String horaLimiteTxt = horaInicio != null
        ? _formatearHora12h(horaInicio.add(Duration(minutes: toleranciaMin)))
        : 'Según configuración de sesión';

    if (yaRegistrado) {
      final String estadoAsist = (datosAsistencia?['estado'] ?? 'presente')
          .toString()
          .toLowerCase();
      final bool fueRetardo = estadoAsist == 'retardo';

      DateTime horaMarcacion = DateTime.now();
      if (datosAsistencia?['horaMarcacion'] is Timestamp) {
        horaMarcacion = (datosAsistencia!['horaMarcacion'] as Timestamp)
            .toDate();
      } else if (datosAsistencia?['horaRegistro'] is Timestamp) {
        horaMarcacion = (datosAsistencia!['horaRegistro'] as Timestamp)
            .toDate();
      }

      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: fueRetardo ? const Color(0xFFFEF3C7) : const Color(0xFFEAF7F0),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: fueRetardo
                ? const Color(0xFFFDE68A)
                : const Color(0xFFC3E6D5),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    fueRetardo
                        ? Icons.schedule_rounded
                        : Icons.verified_outlined,
                    color: fueRetardo
                        ? const Color(0xFFB45309)
                        : _colorVerdeOscuro,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        fueRetardo
                            ? '¡Asistencia registrada con retardo!'
                            : '¡Asistencia registrada a tiempo!',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: Colors.black87,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        fueRetardo
                            ? '${_formatearHora12h(horaMarcacion)} • Fuera de la tolerancia de $toleranciaMin min'
                            : '${_formatearHora12h(horaMarcacion)} • Dentro de la tolerancia de $toleranciaMin min',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: fueRetardo
                              ? const Color(0xFFB45309)
                              : _colorVerdeOscuro,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: fueRetardo
                        ? const Color(0xFFB45309)
                        : _colorVerdeOscuro,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.circle, size: 6, color: Colors.white),
                      const SizedBox(width: 5),
                      Text(
                        fueRetardo ? 'Retardo' : 'A tiempo',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const Divider(height: 22),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.access_time,
                  size: 15,
                  color: fueRetardo
                      ? const Color(0xFFB45309)
                      : _colorVerdeOscuro,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Tolerancia límite: $horaLimiteTxt. Marcaciones posteriores registrarán como Fuera de tolerancia.',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Colors.black87,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.access_time, size: 18, color: _colorEstudiante),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Tolerancia límite: $horaLimiteTxt ($toleranciaMin min). Marcaciones posteriores registrarán como Fuera de tolerancia.',
              style: const TextStyle(
                fontSize: 12,
                color: Colors.black87,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Lista las 3 asistencias más recientes del estudiante y enlaza al historial completo
  Widget _construirTarjetaUltimasSesiones() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Últimas 3 sesiones',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: Colors.black87,
                ),
              ),
              GestureDetector(
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const HistorialEstudiante(),
                    ),
                  );
                },
                child: const Text(
                  'Ver historial completo',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: _colorEstudiante,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance
                .collectionGroup('asistencias')
                .where('documento', isEqualTo: _documentoEstudiante)
                .snapshots(),
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting &&
                  !snap.hasData) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Center(
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: _colorEstudiante,
                    ),
                  ),
                );
              }

              final List<QueryDocumentSnapshot> docs = List.of(
                snap.data?.docs ?? [],
              );

              if (docs.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    'Aún no tienes sesiones registradas en tu historial.',
                    style: TextStyle(fontSize: 12.5, color: Colors.black54),
                  ),
                );
              }

              docs.sort((a, b) {
                final DateTime fechaA = _extraerFechaAsistencia(a);
                final DateTime fechaB = _extraerFechaAsistencia(b);
                return fechaB.compareTo(fechaA);
              });

              final List<QueryDocumentSnapshot> ultimas3 = docs
                  .take(3)
                  .toList();

              return Column(
                children: ultimas3
                    .map((doc) => _itemSesionReciente(doc))
                    .toList(),
              );
            },
          ),
        ],
      ),
    );
  }

  // Extrae la fecha de marcación y construye cada fila del resumen de últimas sesiones
  DateTime _extraerFechaAsistencia(QueryDocumentSnapshot doc) {
    final Map<String, dynamic> data =
        (doc.data() as Map<String, dynamic>?) ?? {};
    if (data['horaMarcacion'] is Timestamp) {
      return (data['horaMarcacion'] as Timestamp).toDate();
    }
    if (data['horaRegistro'] is Timestamp) {
      return (data['horaRegistro'] as Timestamp).toDate();
    }
    return DateTime.fromMillisecondsSinceEpoch(0);
  }

  Widget _itemSesionReciente(QueryDocumentSnapshot doc) {
    final Map<String, dynamic> data =
        (doc.data() as Map<String, dynamic>?) ?? {};
    final String estado = (data['estado'] ?? 'presente')
        .toString()
        .toLowerCase();
    final bool esRetardo = estado == 'retardo';
    final DateTime fecha = _extraerFechaAsistencia(doc);

    final DocumentReference? refSesion = doc.reference.parent.parent;
    final DocumentReference? refCurso = refSesion?.parent.parent;

    return FutureBuilder<List<DocumentSnapshot>>(
      future: (refCurso != null && refSesion != null)
          ? Future.wait([refCurso.get(), refSesion.get()])
          : null,
      builder: (context, infoSnap) {
        String titulo = 'Sesión registrada';
        if (infoSnap.hasData && infoSnap.data != null) {
          final Map<String, dynamic>? cData =
              infoSnap.data![0].data() as Map<String, dynamic>?;
          final Map<String, dynamic>? sData =
              infoSnap.data![1].data() as Map<String, dynamic>?;
          final String asignatura = (cData?['nombreAsignatura'] ?? '')
              .toString()
              .trim();
          final String tema = (sData?['tema'] ?? sData?['titulo'] ?? '')
              .toString()
              .trim();

          if (asignatura.isNotEmpty && tema.isNotEmpty) {
            titulo = '$asignatura • $tema';
          } else if (asignatura.isNotEmpty) {
            titulo = asignatura;
          } else if (tema.isNotEmpty) {
            titulo = tema;
          }
        }

        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFFF8F9FA),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Icon(
                Icons.circle,
                size: 8,
                color: esRetardo ? _colorEstudiante : _colorVerdeOscuro,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      titulo,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: Colors.black87,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _formatearFechaCorta(fecha),
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Colors.black54,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: esRetardo
                      ? const Color(0xFFFDECEE)
                      : const Color(0xFFD1E7DD),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  esRetardo ? 'Retardo' : 'A tiempo',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: esRetardo ? _colorEstudiante : _colorVerdeOscuro,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // Mensaje informativo cuando el estudiante no tiene cursos o sesiones activas en curso
  Widget _construirPantallaSinClase({
    required String titulo,
    required String subtitulo,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.03),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: const BoxDecoration(
                  color: Color(0xFFFDECEE),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.pin_outlined,
                  color: _colorEstudiante,
                  size: 36,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                titulo,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Colors.black87,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                subtitulo,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: Colors.black54,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Recorre las inscripciones del estudiante hasta encontrar una sesión abierta, activa o pausada
class _BuscadorSesionActiva extends StatelessWidget {
  final List<QueryDocumentSnapshot> inscripciones;
  final Widget Function(String cursoId, String sesionId) construirConSesion;
  final Widget Function() construirSinSesion;

  const _BuscadorSesionActiva({
    required this.inscripciones,
    required this.construirConSesion,
    required this.construirSinSesion,
  });

  @override
  Widget build(BuildContext context) {
    return _evaluarIndice(0);
  }

  Widget _evaluarIndice(int index) {
    if (index >= inscripciones.length) {
      return construirSinSesion();
    }

    final DocumentReference? refCurso =
        inscripciones[index].reference.parent.parent;
    if (refCurso == null) {
      return _evaluarIndice(index + 1);
    }

    return StreamBuilder<QuerySnapshot>(
      stream: refCurso
          .collection('sesiones')
          .where('estado', whereIn: ['activa', 'abierta', 'pausado'])
          .limit(1)
          .snapshots(),
      builder: (context, sesionSnap) {
        if (sesionSnap.connectionState == ConnectionState.waiting &&
            !sesionSnap.hasData) {
          return const Center(
            child: CircularProgressIndicator(color: Color(0xFFB02A37)),
          );
        }

        if (sesionSnap.hasData && sesionSnap.data!.docs.isNotEmpty) {
          final String sesionId = sesionSnap.data!.docs.first.id;
          return construirConSesion(refCurso.id, sesionId);
        }

        return _evaluarIndice(index + 1);
      },
    );
  }
}
