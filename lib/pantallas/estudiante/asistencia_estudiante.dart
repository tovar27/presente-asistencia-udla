import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../../servicios/servicio_asistencia.dart';

class AsistenciaEstudiante extends StatefulWidget {
  final VoidCallback? onVerHistorial;

  const AsistenciaEstudiante({super.key, this.onVerHistorial});

  @override
  State<AsistenciaEstudiante> createState() => _EstadoAsistenciaEstudiante();
}

class _EstadoAsistenciaEstudiante extends State<AsistenciaEstudiante> {
  static const Color _colorEstudiante = Color(0xFFB02A37);
  static const Color _colorFondo = Color(0xFFF8F9FA);
  static const Color _colorVerdeOscuro = Color(0xFF0F5132);
  static const Color _colorVerdeSuave = Color(0xFFE8F5EE);
  static const Color _colorTarjetaLila = Color(0xFFEEF0F8);
  static const Color _colorJustificada = Color(0xFF3949AB);

  final User? _usuarioActual = FirebaseAuth.instance.currentUser;

  final TextEditingController _tokenController = TextEditingController();
  final FocusNode _tokenFocusNode = FocusNode();

  Stream<QuerySnapshot>? _inscripcionesStream;
  String _documentoStreamActual = '';

  String _nombreEstudiante = 'Estudiante';
  String _documentoEstudiante = '';
  bool _cargandoPerfil = true;
  bool _validandoToken = false;

  @override
  void initState() {
    super.initState();
    _tokenFocusNode.addListener(_alCambiarFocoToken);
    _cargarPerfilEstudiante();
  }

  void _alCambiarFocoToken() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _tokenFocusNode.removeListener(_alCambiarFocoToken);
    _tokenController.dispose();
    _tokenFocusNode.dispose();
    super.dispose();
  }

  Stream<QuerySnapshot> _obtenerStreamInscripciones(String documento) {
    if (_inscripcionesStream == null || _documentoStreamActual != documento) {
      _documentoStreamActual = documento;
      _inscripcionesStream = FirebaseFirestore.instance
          .collectionGroup('estudiantes')
          .where('documento', isEqualTo: documento)
          .snapshots();
    }
    return _inscripcionesStream!;
  }

  String _obtenerIniciales(String nombre) {
    final List<String> partes = nombre
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (partes.isEmpty) return 'ES';
    if (partes.length == 1) {
      return partes[0]
          .substring(0, partes[0].length >= 2 ? 2 : 1)
          .toUpperCase();
    }
    return '${partes[0][0]}${partes[1][0]}'.toUpperCase();
  }

  Future<void> _cargarPerfilEstudiante() async {
    if (_usuarioActual == null) {
      setState(() => _cargandoPerfil = false);
      return;
    }

    try {
      final DocumentSnapshot doc = await FirebaseFirestore.instance
          .collection('usuarios')
          .doc(_usuarioActual.uid)
          .get();

      if (doc.exists && mounted) {
        final Map<String, dynamic>? datos = doc.data() as Map<String, dynamic>?;
        setState(() {
          _nombreEstudiante = (datos?['nombre'] ?? 'Estudiante')
              .toString()
              .trim();
          _documentoEstudiante = (datos?['documento'] ?? '').toString().trim();
          _cargandoPerfil = false;
        });
      } else if (mounted) {
        setState(() => _cargandoPerfil = false);
      }
    } catch (_) {
      if (mounted) setState(() => _cargandoPerfil = false);
    }
  }

  String _formatearHora12h(DateTime fecha) {
    final int hora24 = fecha.hour;
    final String periodo = hora24 >= 12 ? 'PM' : 'AM';
    int hora12 = hora24 % 12;
    if (hora12 == 0) hora12 = 12;
    final String horaStr = hora12.toString().padLeft(2, '0');
    final String minStr = fecha.minute.toString().padLeft(2, '0');
    return '$horaStr:$minStr $periodo';
  }

  String _calcularHoraLimiteTolerancia(Map<String, dynamic>? datosSesion) {
    if (datosSesion == null) return '--:--';
    final dynamic rawInicio = datosSesion['horaInicioRegistro'];
    final int toleranciaMin = (datosSesion['tolerancia'] is num)
        ? (datosSesion['tolerancia'] as num).toInt()
        : 15;

    if (rawInicio is Timestamp) {
      final DateTime limite = rawInicio.toDate().add(
        Duration(minutes: toleranciaMin),
      );
      return _formatearHora12h(limite);
    }
    return '--:--';
  }

  void _mostrarDialogoExitoToken({
    required String nombreAsignatura,
    required String horaMarcacion,
    required bool fueRetardo,
    required int toleranciaMin,
  }) {
    final bool puedeVolverAtras = Navigator.canPop(context);

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        contentPadding: const EdgeInsets.all(24),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: fueRetardo
                    ? const Color(0xFFFDECEE)
                    : const Color(0xFFD1E7DD),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.check_circle_rounded,
                size: 48,
                color: fueRetardo ? _colorEstudiante : _colorVerdeOscuro,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              fueRetardo
                  ? '¡Asistencia registrada con retardo!'
                  : '¡Asistencia registrada a tiempo!',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: fueRetardo ? _colorEstudiante : _colorVerdeOscuro,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              nombreAsignatura,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: Colors.black87,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              fueRetardo
                  ? '$horaMarcacion • Fuera de los $toleranciaMin min de tolerancia'
                  : '$horaMarcacion • Dentro de la tolerancia de $toleranciaMin min',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
            const SizedBox(height: 22),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                onPressed: () {
                  Navigator.pop(dialogContext);
                  if (puedeVolverAtras && mounted) {
                    Navigator.pop(context);
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: fueRetardo
                      ? _colorEstudiante
                      : _colorVerdeOscuro,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  elevation: 0,
                ),
                child: Text(
                  puedeVolverAtras ? 'Listo, volver a Inicio' : 'Entendido',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _validarToken({
    required bool haySesionActiva,
    required String? cursoId,
    required String? sesionId,
    required String nombreAsignatura,
  }) async {
    if (!haySesionActiva || cursoId == null || sesionId == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'No hay ninguna sesión de clase activa en este momento.',
            ),
            backgroundColor: _colorEstudiante,
          ),
        );
      return;
    }

    final String tokenIngresado = _tokenController.text.trim();

    if (tokenIngresado.length < 6) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Ingresa los 6 dígitos del token entregado por el docente.',
            ),
            backgroundColor: _colorEstudiante,
          ),
        );
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _validandoToken = true);

    final ResultadoAsistencia resultado =
        await ServicioAsistencia.registrarAsistencia(
          cursoId: cursoId,
          sesionId: sesionId,
          codigoIngresado: tokenIngresado,
          metodo: 'token',
        );

    if (!mounted) return;
    setState(() => _validandoToken = false);

    if (!resultado.exito) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(resultado.mensaje),
            backgroundColor: _colorEstudiante,
          ),
        );
      return;
    }

    _tokenController.clear();

    _mostrarDialogoExitoToken(
      nombreAsignatura: nombreAsignatura,
      horaMarcacion: _formatearHora12h(
        resultado.horaMarcacion ?? DateTime.now(),
      ),
      fueRetardo: resultado.fueRetardo,
      toleranciaMin: resultado.toleranciaMin,
    );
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
            : _documentoEstudiante.isEmpty
            ? _construirContenidoSinCurso()
            : StreamBuilder<QuerySnapshot>(
                stream: _obtenerStreamInscripciones(_documentoEstudiante),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting &&
                      !snapshot.hasData) {
                    return const Center(
                      child: CircularProgressIndicator(color: _colorEstudiante),
                    );
                  }

                  if (snapshot.hasError) {
                    return _construirContenidoSinCurso();
                  }

                  final List<QueryDocumentSnapshot> inscripciones =
                      snapshot.data?.docs ?? [];

                  if (inscripciones.isEmpty) {
                    return _construirContenidoSinCurso();
                  }

                  final List<DocumentReference> cursosRefs = [];
                  final Set<String> idsVistos = {};
                  for (final doc in inscripciones) {
                    final DocumentReference? ref = doc.reference.parent.parent;
                    if (ref != null && idsVistos.add(ref.id)) {
                      cursosRefs.add(ref);
                    }
                  }

                  if (cursosRefs.isEmpty) {
                    return _construirContenidoSinCurso();
                  }

                  return _resolverCursoActivoRecursivo(
                    cursosRefs: cursosRefs,
                    indice: 0,
                    cursoFallback: cursosRefs.first,
                  );
                },
              ),
      ),
    );
  }

  Widget _resolverCursoActivoRecursivo({
    required List<DocumentReference> cursosRefs,
    required int indice,
    required DocumentReference cursoFallback,
  }) {
    if (indice >= cursosRefs.length) {
      return _construirVistaConCurso(
        refCurso: cursoFallback,
        sesionActivaDoc: null,
      );
    }

    final DocumentReference cursoActual = cursosRefs[indice];

    return StreamBuilder<QuerySnapshot>(
      stream: cursoActual
          .collection('sesiones')
          .where('estado', whereIn: ['activa', 'abierta'])
          .limit(1)
          .snapshots(),
      builder: (context, sesionSnap) {
        if (sesionSnap.hasData && sesionSnap.data!.docs.isNotEmpty) {
          return _construirVistaConCurso(
            refCurso: cursoActual,
            sesionActivaDoc: sesionSnap.data!.docs.first,
          );
        }

        return _resolverCursoActivoRecursivo(
          cursosRefs: cursosRefs,
          indice: indice + 1,
          cursoFallback: cursoFallback,
        );
      },
    );
  }

  PreferredSizeWidget _construirAppBar() {
    final String iniciales = _obtenerIniciales(_nombreEstudiante);
    final bool mostrarBotonAtras = Navigator.canPop(context);

    return AppBar(
      backgroundColor: _colorFondo,
      elevation: 0,
      automaticallyImplyLeading: false,
      leading: mostrarBotonAtras
          ? IconButton(
              icon: const Icon(Icons.arrow_back, color: Colors.black87),
              onPressed: () => Navigator.pop(context),
            )
          : null,
      titleSpacing: mostrarBotonAtras ? 0 : 16,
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
      actions: [
        IconButton(
          icon: const Icon(
            Icons.notifications_none_outlined,
            color: Colors.black87,
          ),
          onPressed: () {
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(
                const SnackBar(
                  content: Text(
                    'Ingresa el código de 6 dígitos cuando tu docente active la sesión.',
                  ),
                  backgroundColor: _colorEstudiante,
                  duration: Duration(seconds: 2),
                ),
              );
          },
        ),
        Padding(
          padding: const EdgeInsets.only(right: 16, left: 4),
          child: CircleAvatar(
            radius: 16,
            backgroundColor: const Color(0xFFFDECEE),
            child: Text(
              iniciales,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: _colorEstudiante,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _construirContenidoSinCurso() {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        children: [
          _construirTarjetaValidacionToken(
            cursoId: null,
            sesionId: null,
            nombreAsignatura: 'Sin curso activo asignado',
            salon: 'Salón por definir',
            bloque: '',
            docenteUid: '',
            requiereGPS: true,
            haySesionActiva: false,
            yaRegistrado: false,
          ),
          const SizedBox(height: 16),
          _construirTarjetaEstadoMarcacion(
            datosSesion: null,
            datosAsistencia: null,
          ),
          const SizedBox(height: 16),
          _construirTarjetaUltimasSesiones(refCurso: null),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _construirVistaConCurso({
    required DocumentReference refCurso,
    required QueryDocumentSnapshot? sesionActivaDoc,
  }) {
    final bool haySesionActiva = sesionActivaDoc != null;
    final Map<String, dynamic>? datosSesion = haySesionActiva
        ? (sesionActivaDoc.data() as Map<String, dynamic>)
        : null;

    return StreamBuilder<DocumentSnapshot>(
      stream: refCurso.snapshots(),
      builder: (context, cursoSnap) {
        final Map<String, dynamic> datosCurso =
            (cursoSnap.hasData && cursoSnap.data!.exists)
            ? (cursoSnap.data!.data() as Map<String, dynamic>)
            : {};

        final String nombreAsignatura =
            (datosCurso['nombreAsignatura'] ?? 'Asignatura').toString();
        final String salon = (datosCurso['salon'] ?? 'Salón por definir')
            .toString();
        final String bloque = (datosCurso['bloque'] ?? '').toString();
        final String docenteUid = (datosCurso['docenteUid'] ?? '').toString();
        final bool requiereGPS = datosCurso['requiereGPS'] is bool
            ? datosCurso['requiereGPS'] as bool
            : true;

        if (!haySesionActiva || _documentoEstudiante.isEmpty) {
          return SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _construirTarjetaValidacionToken(
                  cursoId: refCurso.id,
                  sesionId: null,
                  nombreAsignatura: nombreAsignatura,
                  salon: salon,
                  bloque: bloque,
                  docenteUid: docenteUid,
                  requiereGPS: requiereGPS,
                  haySesionActiva: false,
                  yaRegistrado: false,
                ),
                const SizedBox(height: 16),
                _construirTarjetaEstadoMarcacion(
                  datosSesion: null,
                  datosAsistencia: null,
                ),
                const SizedBox(height: 16),
                _construirTarjetaUltimasSesiones(refCurso: refCurso),
                const SizedBox(height: 24),
              ],
            ),
          );
        }

        return StreamBuilder<DocumentSnapshot>(
          stream: refCurso
              .collection('sesiones')
              .doc(sesionActivaDoc.id)
              .collection('asistencias')
              .doc(_documentoEstudiante)
              .snapshots(),
          builder: (context, asistenciaSnap) {
            final bool yaRegistrado =
                asistenciaSnap.hasData && asistenciaSnap.data!.exists;
            final Map<String, dynamic>? datosAsistencia = yaRegistrado
                ? (asistenciaSnap.data!.data() as Map<String, dynamic>)
                : null;

            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _construirTarjetaValidacionToken(
                    cursoId: refCurso.id,
                    sesionId: sesionActivaDoc.id,
                    nombreAsignatura: nombreAsignatura,
                    salon: salon,
                    bloque: bloque,
                    docenteUid: docenteUid,
                    requiereGPS: requiereGPS,
                    haySesionActiva: true,
                    yaRegistrado: yaRegistrado,
                  ),
                  const SizedBox(height: 16),
                  _construirTarjetaEstadoMarcacion(
                    datosSesion: datosSesion,
                    datosAsistencia: datosAsistencia,
                  ),
                  const SizedBox(height: 16),
                  _construirTarjetaUltimasSesiones(refCurso: refCurso),
                  const SizedBox(height: 24),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _construirCampoPinEstable(bool habilitarEntrada) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: habilitarEntrada ? () => _tokenFocusNode.requestFocus() : null,
      child: Stack(
        alignment: Alignment.center,
        children: [
          AnimatedBuilder(
            animation: _tokenController,
            builder: (context, _) {
              final String textoActual = _tokenController.text;
              final bool tieneFoco = _tokenFocusNode.hasFocus;

              return Row(
                children: List.generate(6, (index) {
                  final bool tieneDigito = index < textoActual.length;
                  final String digito = tieneDigito ? textoActual[index] : '•';
                  final bool esCasillaActiva =
                      habilitarEntrada &&
                      tieneFoco &&
                      (index == textoActual.length ||
                          (textoActual.length == 6 && index == 5));

                  return Expanded(
                    child: Container(
                      height: 48,
                      margin: EdgeInsets.only(right: index < 5 ? 6 : 0),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: habilitarEntrada
                            ? const Color(0xFFFAFAFC)
                            : const Color(0xFFF3F4F6),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: esCasillaActiva
                              ? _colorEstudiante
                              : (habilitarEntrada
                                    ? const Color(0xFFD1D5DB)
                                    : const Color(0xFFE5E7EB)),
                          width: esCasillaActiva ? 1.8 : 1.2,
                        ),
                      ),
                      child: Text(
                        digito,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: tieneDigito ? Colors.black87 : Colors.black45,
                        ),
                      ),
                    ),
                  );
                }),
              );
            },
          ),
          Positioned.fill(
            child: Opacity(
              opacity: 0.0,
              child: TextField(
                enabled: habilitarEntrada,
                controller: _tokenController,
                focusNode: _tokenFocusNode,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                maxLength: 6,
                enableInteractiveSelection: false,
                showCursor: false,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  counterText: '',
                  border: InputBorder.none,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _construirTarjetaValidacionToken({
    required String? cursoId,
    required String? sesionId,
    required String nombreAsignatura,
    required String salon,
    required String bloque,
    required String docenteUid,
    required bool requiereGPS,
    required bool haySesionActiva,
    required bool yaRegistrado,
  }) {
    final String ubicacionTexto = bloque.isNotEmpty
        ? '$salon • $bloque'
        : salon;
    final bool habilitarEntrada =
        haySesionActiva && !yaRegistrado && !_validandoToken;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _colorTarjetaLila,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFFDECEE),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.school_outlined,
                      size: 13,
                      color: _colorEstudiante,
                    ),
                    SizedBox(width: 5),
                    Text(
                      'Estudiante',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: _colorEstudiante,
                      ),
                    ),
                  ],
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (haySesionActiva) ...[
                    const Icon(Icons.circle, size: 8, color: _colorEstudiante),
                    const SizedBox(width: 5),
                  ],
                  Text(
                    haySesionActiva ? 'Sesión en Vivo' : 'Esperando Sesión',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                      color: _colorEstudiante,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            nombreAsignatura,
            style: const TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.bold,
              color: Colors.black87,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 6),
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
                final Map<String, dynamic>? data =
                    docSnap.data!.data() as Map<String, dynamic>?;
                final String rawNombre = (data?['nombre'] ?? '')
                    .toString()
                    .trim();
                if (rawNombre.isNotEmpty) {
                  nombreDocente = 'Prof. $rawNombre';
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
                      '$ubicacionTexto • Docente: $nombreDocente',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.black54,
                        height: 1.3,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: const BoxDecoration(
                    color: Color(0xFFD1E7DD),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.my_location,
                    size: 15,
                    color: _colorVerdeOscuro,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    requiereGPS
                        ? 'Validación GPS requerida: Campus Florencia (150m)'
                        : 'Validación por código habilitada en aula',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _colorVerdeOscuro,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 2),
                      child: Icon(
                        Icons.pin_outlined,
                        size: 16,
                        color: _colorEstudiante,
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Validación con Token de 6 dígitos',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                          color: Colors.black87,
                          height: 1.25,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFDECEE),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Text(
                        'Respaldo',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: _colorEstudiante,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                _construirCampoPinEstable(habilitarEntrada),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: habilitarEntrada
                        ? () => _validarToken(
                            haySesionActiva: haySesionActiva,
                            cursoId: cursoId,
                            sesionId: sesionId,
                            nombreAsignatura: nombreAsignatura,
                          )
                        : null,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: yaRegistrado
                          ? _colorVerdeOscuro
                          : _colorEstudiante,
                      disabledBackgroundColor: yaRegistrado
                          ? _colorVerdeOscuro.withValues(alpha: 0.85)
                          : const Color(0xFFD1D5DB),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      elevation: 0,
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
                            color: Colors.white,
                            size: 19,
                          ),
                    label: Text(
                      yaRegistrado
                          ? 'Asistencia ya registrada'
                          : (!haySesionActiva
                                ? 'Sin sesión activa'
                                : (_validandoToken
                                      ? 'Validando...'
                                      : 'Validar Token de Docente')),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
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

  Widget _construirTarjetaEstadoMarcacion({
    required Map<String, dynamic>? datosSesion,
    required Map<String, dynamic>? datosAsistencia,
  }) {
    final int toleranciaMin = (datosSesion?['tolerancia'] is num)
        ? (datosSesion!['tolerancia'] as num).toInt()
        : 15;
    final String horaLimiteTexto = _calcularHoraLimiteTolerancia(datosSesion);

    final bool yaRegistrado = datosAsistencia != null;
    final String estadoRegistrado = (datosAsistencia?['estado'] ?? '')
        .toString();
    final bool mostrarRetardo =
        yaRegistrado &&
        (estadoRegistrado == 'retardo' || estadoRegistrado == 'tardanza');

    String horaMarcacionTexto = '';
    if (datosAsistencia?['horaRegistro'] is Timestamp) {
      horaMarcacionTexto = _formatearHora12h(
        (datosAsistencia!['horaRegistro'] as Timestamp).toDate(),
      );
    } else if (yaRegistrado) {
      horaMarcacionTexto = _formatearHora12h(DateTime.now());
    }

    final String tituloEstado = !yaRegistrado
        ? 'Pendiente por registrar asistencia'
        : (mostrarRetardo
              ? '¡Asistencia registrada con retardo!'
              : '¡Asistencia registrada a tiempo!');

    final String subtituloEstado = !yaRegistrado
        ? (datosSesion == null
              ? 'Esperando que el docente inicie la sesión'
              : 'Ingresa el token de 6 dígitos • Tolerancia de $toleranciaMin min')
        : '$horaMarcacionTexto • ${mostrarRetardo ? 'Fuera de tolerancia' : 'Dentro de la tolerancia de $toleranciaMin min'}';

    final String badgeTexto = !yaRegistrado
        ? 'En espera'
        : (mostrarRetardo ? 'Retardo' : 'A tiempo');

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _colorVerdeSuave,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: mostrarRetardo ? _colorEstudiante : _colorVerdeOscuro,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  yaRegistrado
                      ? Icons.check_circle_outline
                      : Icons.hourglass_bottom_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tituloEstado,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: mostrarRetardo
                            ? _colorEstudiante
                            : _colorVerdeOscuro,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtituloEstado,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: _colorVerdeOscuro,
                        height: 1.3,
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
                  color: mostrarRetardo ? _colorEstudiante : _colorVerdeOscuro,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.circle, size: 6, color: Colors.white),
                    const SizedBox(width: 5),
                    Text(
                      badgeTexto,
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
          const SizedBox(height: 12),
          const Divider(height: 1, color: Color(0xFFC5E1D2)),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 1),
                child: Icon(
                  Icons.access_time,
                  size: 14,
                  color: _colorEstudiante,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: RichText(
                  text: TextSpan(
                    style: const TextStyle(
                      fontSize: 11,
                      color: Colors.black87,
                      height: 1.35,
                    ),
                    children: [
                      const TextSpan(text: 'Tolerancia límite: '),
                      TextSpan(
                        text: '$horaLimiteTexto. ',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const TextSpan(
                        text: 'Marcaciones posteriores registrarán como ',
                      ),
                      const TextSpan(
                        text: 'Fuera de tolerancia.',
                        style: TextStyle(fontStyle: FontStyle.italic),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _construirTarjetaUltimasSesiones({
    required DocumentReference? refCurso,
  }) {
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
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: Colors.black87,
                ),
              ),
              GestureDetector(
                onTap: widget.onVerHistorial,
                child: const Text(
                  'Ver historial completo',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                    color: _colorEstudiante,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (refCurso == null)
            _construirEstadoVacioSesiones()
          else
            StreamBuilder<QuerySnapshot>(
              stream: refCurso.collection('sesiones').snapshots(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting &&
                    !snapshot.hasData) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(
                      child: CircularProgressIndicator(color: _colorEstudiante),
                    ),
                  );
                }

                final List<QueryDocumentSnapshot> todas = List.of(
                  snapshot.data?.docs ?? [],
                );

                if (todas.isEmpty) {
                  return _construirEstadoVacioSesiones();
                }

                todas.sort((a, b) => b.id.compareTo(a.id));
                final List<QueryDocumentSnapshot> docs = todas.take(3).toList();

                return ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: docs.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final QueryDocumentSnapshot doc = docs[index];
                    final Map<String, dynamic> data =
                        doc.data() as Map<String, dynamic>;
                    final String fechaSesion = doc.id;
                    final String estadoSesion = (data['estado'] ?? 'finalizada')
                        .toString()
                        .toLowerCase();

                    String horaTexto = 'Sesión programada';
                    if (data['horaInicioRegistro'] is Timestamp) {
                      horaTexto = _formatearHora12h(
                        (data['horaInicioRegistro'] as Timestamp).toDate(),
                      );
                    }

                    final bool esActiva =
                        estadoSesion == 'activa' || estadoSesion == 'abierta';

                    return FutureBuilder<DocumentSnapshot>(
                      future: _documentoEstudiante.isNotEmpty
                          ? doc.reference
                                .collection('asistencias')
                                .doc(_documentoEstudiante)
                                .get()
                          : null,
                      builder: (context, asistSnap) {
                        String est = '';
                        if (asistSnap.hasData &&
                            asistSnap.data != null &&
                            asistSnap.data!.exists) {
                          final Map<String, dynamic>? aData =
                              asistSnap.data!.data() as Map<String, dynamic>?;
                          est = (aData?['estado'] ?? 'presente')
                              .toString()
                              .toLowerCase();
                        } else if (data['registrosAsistencia'] is Map &&
                            _documentoEstudiante.isNotEmpty) {
                          final Map<dynamic, dynamic> manualMap =
                              data['registrosAsistencia']
                                  as Map<dynamic, dynamic>;
                          if (manualMap.containsKey(_documentoEstudiante)) {
                            final dynamic val = manualMap[_documentoEstudiante];
                            est =
                                (val is Map
                                        ? (val['estado'] ?? '')
                                        : val.toString())
                                    .toLowerCase();
                          }
                        }

                        String etiqueta = esActiva ? 'En curso' : 'Sin marcar';
                        Color colorPunto = esActiva
                            ? _colorVerdeOscuro
                            : _colorEstudiante;
                        Color colorBadgeFondo = esActiva
                            ? const Color(0xFFD1E7DD)
                            : const Color(0xFFFDECEE);

                        if (est == 'presente' || est == 'asistio') {
                          etiqueta = 'A tiempo';
                          colorPunto = _colorVerdeOscuro;
                          colorBadgeFondo = const Color(0xFFD1E7DD);
                        } else if (est == 'retardo' || est == 'tardanza') {
                          etiqueta = 'Retardo';
                          colorPunto = const Color(0xFFB45309);
                          colorBadgeFondo = const Color(0xFFFEF3C7);
                        } else if (est == 'justificada' || est == 'excusa') {
                          etiqueta = 'Justificada';
                          colorPunto = _colorJustificada;
                          colorBadgeFondo = const Color(0xFFE8EAF6);
                        }

                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF4F6FA),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.circle, size: 8, color: colorPunto),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Sesión • $fechaSesion',
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.black87,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      horaTexto,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: Colors.black54,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: colorBadgeFondo,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  etiqueta,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.bold,
                                    color: colorPunto,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    );
                  },
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _construirEstadoVacioSesiones() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F6FA),
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Text(
        'Aún no hay sesiones anteriores registradas en este curso.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12, color: Colors.black54),
      ),
    );
  }
}
