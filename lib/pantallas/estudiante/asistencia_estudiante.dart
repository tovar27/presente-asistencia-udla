import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../servicios/servicio_asistencia.dart';
import 'escaner_qr_estudiante.dart';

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
  static const Color _colorFondo = Color(0xFFF8F9FA);

  final User? _usuarioActual = FirebaseAuth.instance.currentUser;
  final List<TextEditingController> _controladoresOtp = List.generate(
    6,
    (_) => TextEditingController(),
  );
  final List<FocusNode> _nodosOtp = List.generate(6, (_) => FocusNode());

  String _documentoEstudiante = '';
  bool _cargandoPerfil = true;
  bool _validandoToken = false;
  Timer? _relojTimer;

  @override
  void initState() {
    super.initState();
    _cargarDocumentoEstudiante();
    _relojTimer = Timer.periodic(const Duration(seconds: 15), (_) {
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

      if (doc.exists && mounted) {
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

  String _obtenerTokenIngresado() {
    return _controladoresOtp.map((c) => c.text.trim()).join();
  }

  void _limpiarCamposOtp() {
    for (final c in _controladoresOtp) {
      c.clear();
    }
    if (mounted) _nodosOtp.first.requestFocus();
  }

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
      await _mostrarDialogoConfirmacion(
        resultado: resultado,
        nombreAsignatura: nombreAsignatura,
      );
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

  Future<void> _mostrarDialogoConfirmacion({
    required ResultadoAsistencia resultado,
    required String nombreAsignatura,
  }) async {
    final DateTime hora = resultado.horaMarcacion ?? DateTime.now();
    final String horaTxt =
        '${hora.hour.toString().padLeft(2, '0')}:${hora.minute.toString().padLeft(2, '0')}:${hora.second.toString().padLeft(2, '0')}';

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: resultado.fueRetardo
                    ? const Color(0xFFFEF3C7)
                    : const Color(0xFFD1E7DD),
                shape: BoxShape.circle,
              ),
              child: Icon(
                resultado.fueRetardo
                    ? Icons.schedule_rounded
                    : Icons.check_circle_rounded,
                size: 42,
                color: resultado.fueRetardo
                    ? const Color(0xFFB45309)
                    : const Color(0xFF198754),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              resultado.mensaje,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Colors.black87,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '$nombreAsignatura\nHora de registro: $horaTxt',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12.5, color: Colors.black54),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => Navigator.pop(dialogContext),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _colorEstudiante,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  widget.cerrarAlRegistrar
                      ? 'Listo, volver a Inicio'
                      : 'Entendido',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _calcularTextoTolerancia(Map<String, dynamic> datosSesion) {
    final dynamic rawInicio = datosSesion['horaInicioRegistro'];
    final int toleranciaMin = (datosSesion['tolerancia'] is num)
        ? (datosSesion['tolerancia'] as num).toInt()
        : 15;

    if (rawInicio is Timestamp) {
      final DateTime inicio = rawInicio.toDate();
      final DateTime limite = inicio.add(Duration(minutes: toleranciaMin));
      final int restantes = limite.difference(DateTime.now()).inMinutes;

      if (restantes > 0) {
        return 'Quedan $restantes min de tolerancia';
      } else {
        return 'Tiempo de tolerancia vencido';
      }
    }
    return 'Tolerancia: $toleranciaMin min';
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
          Icon(Icons.hourglass_top_rounded, color: _colorEstudiante, size: 22),
          SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Presente',
                  style: TextStyle(
                    color: Colors.black87,
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                    height: 1.1,
                  ),
                ),
                Text(
                  'Universidad de la Amazonia',
                  style: TextStyle(
                    color: Colors.black54,
                    fontWeight: FontWeight.w600,
                    fontSize: 11,
                    height: 1.1,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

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
        if (snapshot.connectionState == ConnectionState.waiting) {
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
            subtitulo: 'Cuando tu docente inicie el llamado a lista, aparecerá automáticamente aquí para escanear el QR o ingresar el token.',
          ),
        );
      },
    );
  }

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
        if (!cursoSnap.data!.exists) {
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
            if (!sesionSnap.data!.exists) {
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

                return SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _construirTarjetaClaseActiva(
                        cursoId: cursoId,
                        sesionId: sesionId,
                        datosCurso: datosCurso,
                        datosSesion: datosSesion,
                        yaRegistrado: yaRegistrado,
                      ),
                      const SizedBox(height: 14),
                      _construirTarjetaValidacionAula(),
                      const SizedBox(height: 16),
                      _construirTarjetaTokenDocente(
                        cursoId: cursoId,
                        sesionId: sesionId,
                        datosSesion: datosSesion,
                        nombreAsignatura:
                            datosCurso['nombreAsignatura'] ?? 'Asignatura',
                        yaRegistrado: yaRegistrado,
                      ),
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

  Widget _construirTarjetaClaseActiva({
    required String cursoId,
    required String sesionId,
    required Map<String, dynamic> datosCurso,
    required Map<String, dynamic> datosSesion,
    required bool yaRegistrado,
  }) {
    final String nombreAsignatura =
        datosCurso['nombreAsignatura'] ?? 'Asignatura en curso';
    final String salon = datosCurso['salon'] ?? 'Salón por definir';
    final String horarioCompleto =
        datosCurso['horario'] ?? 'En horario de clase';
    final String horarioLimpio = horarioCompleto.split('(').first.trim();
    final String docenteUid = datosCurso['docenteUid'] ?? '';

    final String estadoSesion = (datosSesion['estado'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    final bool sesionPausada = estadoSesion == 'pausado';
    final bool sesionAbierta =
        estadoSesion == 'activa' || estadoSesion == 'abierta';
    final bool puedeEscanear = sesionAbierta && !sesionPausada && !yaRegistrado;

    final String textoTolerancia = yaRegistrado
        ? 'Asistencia confirmada'
        : (sesionPausada
              ? 'El docente pausó temporalmente el código'
              : (sesionAbierta
                    ? _calcularTextoTolerancia(datosSesion)
                    : 'Sesión finalizada'));

    return Container(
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
        children: [
          Container(
            height: 6,
            decoration: BoxDecoration(
              color: yaRegistrado
                  ? const Color(0xFF198754)
                  : (sesionPausada
                        ? const Color(0xFFD97706)
                        : _colorEstudiante),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(20),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFDECEE),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.circle,
                              size: 8,
                              color: _colorEstudiante,
                            ),
                            SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'Clase en curso ahora',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: _colorEstudiante,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.access_time,
                            size: 14,
                            color: _colorEstudiante,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              horarioLimpio,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: _colorEstudiante,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Text(
                  'ASIGNATURA EN CURSO',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: _colorEstudiante,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        nombreAsignatura,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: Colors.black87,
                          height: 1.2,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFDECEE),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.hub_outlined,
                        color: _colorEstudiante,
                        size: 24,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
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
                      final data =
                          docSnap.data!.data() as Map<String, dynamic>?;
                      if (data?['nombre'] != null) {
                        nombreDocente = 'Prof. ${data!['nombre']}';
                      }
                    }
                    return Row(
                      children: [
                        const Icon(
                          Icons.person_outline,
                          size: 14,
                          color: Colors.black54,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            nombreDocente,
                            style: const TextStyle(
                              fontSize: 13,
                              color: Colors.black87,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(
                      Icons.business_outlined,
                      size: 14,
                      color: Colors.black54,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        salon,
                        style: const TextStyle(
                          fontSize: 13,
                          color: Colors.black87,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: yaRegistrado
                        ? const Color(0xFFD1E7DD)
                        : (sesionPausada
                              ? const Color(0xFFFEF3C7)
                              : const Color(0xFFE8EAF6)),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        yaRegistrado
                            ? Icons.check_circle_outline
                            : (sesionPausada
                                  ? Icons.pause_circle_outline
                                  : Icons.alarm),
                        size: 18,
                        color: yaRegistrado
                            ? const Color(0xFF0F5132)
                            : (sesionPausada
                                  ? const Color(0xFFB45309)
                                  : _colorEstudiante),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        yaRegistrado
                            ? 'Marcado'
                            : (sesionPausada
                                  ? 'Registro pausado'
                                  : (sesionAbierta
                                        ? 'Registro abierto'
                                        : 'Finalizada')),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Colors.black87,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          textoTolerancia,
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: yaRegistrado
                                ? const Color(0xFF0F5132)
                                : (sesionPausada
                                      ? const Color(0xFFB45309)
                                      : _colorEstudiante),
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton.icon(
                    onPressed: puedeEscanear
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
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _colorEstudiante,
                      disabledBackgroundColor: yaRegistrado
                          ? const Color(0xFF198754)
                          : const Color(0xFFE5E7EB),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      elevation: 0,
                    ),
                    icon: Icon(
                      yaRegistrado
                          ? Icons.check_circle_rounded
                          : Icons.qr_code_scanner_rounded,
                      color: (yaRegistrado || puedeEscanear)
                          ? Colors.white
                          : Colors.black45,
                    ),
                    label: Text(
                      yaRegistrado
                          ? 'Asistencia ya registrada'
                          : 'Escanear Código QR en Aula',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: (yaRegistrado || puedeEscanear)
                            ? Colors.white
                            : Colors.black54,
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

  Widget _construirTarjetaValidacionAula() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: const BoxDecoration(
              color: Color(0xFFD1E7DD),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.verified_user_rounded,
              color: Color(0xFF198754),
              size: 18,
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Validación por código en aula',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                    color: Colors.black87,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  'Escanea el QR o digita el token de 6 dígitos',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF198754),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _construirTarjetaTokenDocente({
    required String cursoId,
    required String sesionId,
    required Map<String, dynamic> datosSesion,
    required String nombreAsignatura,
    required bool yaRegistrado,
  }) {
    final String estadoSesion = (datosSesion['estado'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    final bool sesionHabilitada =
        (estadoSesion == 'activa' || estadoSesion == 'abierta') &&
        !yaRegistrado;

    return Container(
      padding: const EdgeInsets.all(18),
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
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: const BoxDecoration(
              color: Color(0xFFE8EAF6),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.pin_outlined,
              color: Color(0xFF3949AB),
              size: 24,
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Token Numérico de Docente',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: Colors.black87,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Respaldo en caso de no poder escanear el código QR',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Colors.black54),
          ),
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: List.generate(6, (index) {
              return SizedBox(
                width: 44,
                height: 52,
                child: Focus(
                  onKeyEvent: (node, event) {
                    if (event is KeyDownEvent &&
                        event.logicalKey == LogicalKeyboardKey.backspace &&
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
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Colors.black87,
                    ),
                    decoration: InputDecoration(
                      counterText: '',
                      filled: true,
                      fillColor: const Color(0xFFF3F4F6),
                      contentPadding: EdgeInsets.zero,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(
                          color: _colorEstudiante,
                          width: 1.5,
                        ),
                      ),
                    ),
                    onChanged: (valor) => _onCambioDigitoOtp(index, valor),
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton.icon(
              onPressed: (sesionHabilitada && !_validandoToken)
                  ? () => _validarTokenDocente(
                      cursoId: cursoId,
                      sesionId: sesionId,
                      nombreAsignatura: nombreAsignatura,
                    )
                  : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFF3F4F6),
                foregroundColor: Colors.black87,
                disabledBackgroundColor: const Color(0xFFF3F4F6),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: _validandoToken
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: _colorEstudiante,
                      ),
                    )
                  : const Icon(
                      Icons.verified_user_outlined,
                      size: 18,
                      color: Colors.black87,
                    ),
              label: Text(
                _validandoToken
                    ? 'Validando token...'
                    : (yaRegistrado
                          ? 'Asistencia ya registrada'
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
    );
  }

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
                  Icons.qr_code_2_rounded,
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
