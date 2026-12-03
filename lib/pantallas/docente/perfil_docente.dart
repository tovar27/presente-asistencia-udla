// Pantalla de perfil del docente: muestra sus datos personales e institucionales,
// el resumen de cursos, estudiantes y horas semanales, permite editar el celular,
// activar o apagar las alertas de inicio de clase y cerrar sesión de forma segura.
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../../servicios/servicio_notificaciones.dart';
import '../pantalla_inicio_sesion.dart';

class PerfilDocenteScreen extends StatefulWidget {
  const PerfilDocenteScreen({super.key});

  @override
  State<PerfilDocenteScreen> createState() => _PerfilDocenteScreenState();
}

class _PerfilDocenteScreenState extends State<PerfilDocenteScreen> {
  // Estado del interruptor de alertas y colores principales de la pantalla
  bool _alertasClase = true;

  final Color _colorPrimario = const Color(0xFF00382A);
  final Color _colorFondo = const Color(0xFFF9F9FF);
  final Color _colorTarjeta = Colors.white;

  final User? _usuarioActual = FirebaseAuth.instance.currentUser;

  // Datos personales y contadores que se llenan apenas carga la información de Firebase
  String _nombreDocente = 'Cargando...';
  String _correoDocente = '';
  String _documentoIdentidad = 'Cargando...';
  String _departamento = 'Cargando...';
  String _telefono = 'Cargando...';

  int _cantidadCursos = 0;
  int _totalEstudiantes = 0;
  int _horasSemanales = 0;

  bool _cargandoDatos = true;

  @override
  void initState() {
    super.initState();
    _cargarDatosDocenteDesdeFirestore();
  }

  // Trae los datos del profesor desde Firebase y suma sus cursos, estudiantes y horas por semana
  Future<void> _cargarDatosDocenteDesdeFirestore() async {
    try {
      if (_usuarioActual != null) {
        final docSnapshot = await FirebaseFirestore.instance
            .collection('usuarios')
            .doc(_usuarioActual.uid)
            .get();

        if (!mounted) return;

        if (docSnapshot.exists && docSnapshot.data() != null) {
          final data = docSnapshot.data()!;
          final String tel = (data['telefono'] ?? '').toString().trim();

          setState(() {
            _nombreDocente = (data['nombre'] ?? 'Sin nombre registrado')
                .toString()
                .trim();
            _correoDocente = (data['correo'] ?? _usuarioActual.email ?? '')
                .toString()
                .trim();
            _documentoIdentidad =
                '${data['tipo_documento'] ?? 'C.C.'} ${data['documento'] ?? ''}'
                    .trim();
            _departamento = (data['departamento'] ?? 'Ingeniería de Sistemas')
                .toString()
                .trim();
            _telefono = tel.isNotEmpty ? tel : 'No registrado';
            _alertasClase = data['alertasClase'] is bool
                ? data['alertasClase'] as bool
                : true;
          });
        }

        int cursosCount = 0;
        int estudiantesCount = 0;
        int horasCount = 0;

        final cursosSnapshot = await FirebaseFirestore.instance
            .collection('cursos')
            .where('docenteUid', isEqualTo: _usuarioActual.uid)
            .get();

        cursosCount = cursosSnapshot.docs.length;

        // Recorre cada materia del docente para contar los inscritos y calcular las horas semanales
        for (var cursoDoc in cursosSnapshot.docs) {
          final estudiantesSnapshot = await cursoDoc.reference
              .collection('estudiantes')
              .get();

          estudiantesCount += estudiantesSnapshot.docs.length;

          final data = cursoDoc.data();
          if (data['diasSemana'] is List &&
              (data['diasSemana'] as List).isNotEmpty) {
            final int diasClase = (data['diasSemana'] as List).length;
            horasCount += (diasClase * 2);
          } else if (data['horarios'] is List &&
              (data['horarios'] as List).isNotEmpty) {
            final int bloques = (data['horarios'] as List).length;
            horasCount += (bloques * 2);
          } else if (data['intensidadHoras'] is num) {
            final int intensidad = (data['intensidadHoras'] as num).toInt();
            if (intensidad > 0) {
              horasCount += (intensidad / 18).round().clamp(1, 20);
            }
          }
        }

        if (!mounted) return;
        setState(() {
          _cantidadCursos = cursosCount;
          _totalEstudiantes = estudiantesCount;
          _horasSemanales = horasCount;
          _cargandoDatos = false;
        });

        return;
      }
    } catch (e) {
      debugPrint("Error cargando perfil: $e");
    }

    if (!mounted) return;
    setState(() {
      _nombreDocente = _usuarioActual?.displayName ?? 'Docente Uniamazonia';
      _correoDocente = _usuarioActual?.email ?? '';
      _cargandoDatos = false;
    });
  }

  // Guarda en Firebase si el docente activó o desactivó el interruptor de alertas
  Future<void> _actualizarPreferencia(String campo, bool valor) async {
    if (_usuarioActual == null) return;
    try {
      await FirebaseFirestore.instance
          .collection('usuarios')
          .doc(_usuarioActual.uid)
          .set({campo: valor}, SetOptions(merge: true));
    } catch (e) {
      debugPrint('Error al guardar preferencia $campo: $e');
    }
  }

  void _mostrarDialogoEditarTelefono() {
    final TextEditingController controlador = TextEditingController(
      text: _telefono == 'No registrado' ? '' : _telefono,
    );

    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Actualizar teléfono móvil',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        content: TextField(
          controller: controlador,
          keyboardType: TextInputType.phone,
          decoration: InputDecoration(
            labelText: 'Número de celular',
            prefixIcon: Icon(Icons.phone_outlined, color: _colorPrimario),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text(
              'Cancelar',
              style: TextStyle(color: Colors.black54),
            ),
          ),
          ElevatedButton(
            onPressed: () async {
              final String nuevo = controlador.text.trim();
              if (nuevo.isNotEmpty && _usuarioActual != null) {
                Navigator.pop(dialogContext);
                try {
                  await FirebaseFirestore.instance
                      .collection('usuarios')
                      .doc(_usuarioActual.uid)
                      .set({'telefono': nuevo}, SetOptions(merge: true));
                  if (!mounted) return;
                  setState(() => _telefono = nuevo);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Teléfono actualizado correctamente'),
                      backgroundColor: Color(0xFF008040),
                      duration: Duration(seconds: 2),
                    ),
                  );
                } catch (e) {
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Error al actualizar teléfono: $e'),
                      backgroundColor: Colors.red.shade700,
                    ),
                  );
                }
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: _colorPrimario,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: const Text('Guardar', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  // Pide confirmación, apaga las alertas en segundo plano, cierra sesión y vuelve al inicio de sesión
  Future<void> _confirmarCerrarSesion(BuildContext context) async {
    final bool? confirmar = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Cerrar sesión',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
        ),
        content: const Text(
          '¿Estás seguro de que deseas salir de tu cuenta institucional?',
          style: TextStyle(fontSize: 13, color: Colors.black87),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text(
              'Cancelar',
              style: TextStyle(color: Colors.black54),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: _colorPrimario,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: const Text(
              'Cerrar sesión',
              style: TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );

    if (confirmar == true && context.mounted) {
      ServicioNotificaciones.instancia.detenerEscuchaDocente();
      ServicioNotificaciones.instancia.detenerEscuchaEstudiante();

      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) =>
            Center(child: CircularProgressIndicator(color: _colorPrimario)),
      );

      await FirebaseAuth.instance.signOut();

      if (context.mounted) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (context) => const PantallaInicioSesion()),
          (route) => false,
        );
      }
    }
  }

  // Muestra el círculo de carga al entrar y luego dibuja todas las secciones del perfil
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _colorFondo,
      appBar: _construirAppBar(),
      body: _cargandoDatos
          ? Center(child: CircularProgressIndicator(color: _colorPrimario))
          : ListView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              children: [
                _construirTarjetaPrincipal(),
                const SizedBox(height: 16),
                _construirEstadisticas(),
                const SizedBox(height: 24),
                _construirDatosInstitucionales(),
                const SizedBox(height: 16),
                _construirDatosContacto(),
                const SizedBox(height: 16),
                _construirPreferencias(),
                const SizedBox(height: 24),
                _construirBotonCerrarSesion(context),
                const SizedBox(height: 30),
              ],
            ),
    );
  }

  // Barra superior con el título Mi Perfil y el logo de Presente a la derecha
  PreferredSizeWidget _construirAppBar() {
    return AppBar(
      backgroundColor: _colorFondo,
      elevation: 0,
      automaticallyImplyLeading: false,
      title: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Mi Perfil',
            style: TextStyle(
              color: Colors.black87,
              fontWeight: FontWeight.bold,
              fontSize: 18,
            ),
          ),
        ],
      ),
      actions: const [
        Padding(
          padding: EdgeInsets.only(right: 16.0),
          child: CircleAvatar(
            backgroundColor: Colors.transparent,
            radius: 18,
            backgroundImage: AssetImage('recursos/imagenes/logo_presente.png'),
          ),
        ),
      ],
    );
  }

  // Tarjeta verde principal con el avatar, nombre del profesor, departamento y correo
  Widget _construirTarjetaPrincipal() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: _colorPrimario,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          Stack(
            children: [
              Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  shape: BoxShape.circle,
                ),
                child: const Center(
                  child: Icon(Icons.person, size: 45, color: Colors.black26),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            _nombreDocente,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.bold,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.circle, color: Colors.white, size: 8),
                SizedBox(width: 6),
                Text(
                  'Docente Activo',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '$_departamento ',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.8),
              fontSize: 11,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.school_outlined,
                  color: Colors.white.withValues(alpha: 0.9),
                  size: 14,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    _correoDocente,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.9),
                      fontSize: 12,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 6),
                const Icon(Icons.check_circle, color: Colors.white, size: 14),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Fila con los tres cuadros de resumen: cursos activos, estudiantes a cargo y horas semanales
  Widget _construirEstadisticas() {
    return Row(
      children: [
        Expanded(
          child: _cuadroEstadistica(
            Icons.menu_book,
            '$_cantidadCursos',
            'Cursos Activos',
            'Asignados\neste ciclo',
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _cuadroEstadistica(
            Icons.people_alt_outlined,
            '$_totalEstudiantes',
            'Estudiantes',
            'A cargo este\nciclo',
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _cuadroEstadistica(
            Icons.access_time,
            '${_horasSemanales}h',
            'Horas / Sem.',
            'Cátedra\ndirecta',
          ),
        ),
      ],
    );
  }

  Widget _cuadroEstadistica(
    IconData icono,
    String valor,
    String titulo,
    String subtitulo,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
      decoration: BoxDecoration(
        color: _colorTarjeta,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: const BoxDecoration(
              color: Color(0xFFEEF0FF),
              shape: BoxShape.circle,
            ),
            child: Icon(icono, color: const Color(0xFF3B3B6D), size: 18),
          ),
          const SizedBox(height: 12),
          Text(
            valor,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Colors.black87,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            titulo,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: Colors.black87,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitulo,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 9,
              color: Colors.black54,
              height: 1.2,
            ),
          ),
        ],
      ),
    );
  }

  // Tarjeta blanca con documento de identidad, dominio institucional y departamento
  Widget _construirDatosInstitucionales() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _colorTarjeta,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Row(
                children: [
                  Icon(
                    Icons.badge_outlined,
                    color: Color(0xFF00382A),
                    size: 20,
                  ),
                  SizedBox(width: 8),
                  Text(
                    'Datos Institucionales',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: Colors.black87,
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFEEF0FF),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'Oficial',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF3B3B6D),
                  ),
                ),
              ),
            ],
          ),
          const Divider(height: 24),
          _itemDato(
            Icons.fingerprint,
            'Documento de Identidad',
            _documentoIdentidad,
            trailing: const Icon(
              Icons.shield_outlined,
              size: 16,
              color: Colors.black45,
            ),
          ),
          const SizedBox(height: 16),
          _itemDato(
            Icons.alternate_email,
            'Dominio Institucional',
            _correoDocente,
            trailing: _badgeActivo(),
          ),
          const SizedBox(height: 16),
          _itemDato(
            Icons.account_tree_outlined,
            'Departamento Académico',
            _departamento,
          ),
        ],
      ),
    );
  }

  // Tarjeta blanca con el número de celular (con opción Editar) y correo verificado
  Widget _construirDatosContacto() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _colorTarjeta,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          const Row(
            children: [
              Icon(
                Icons.contact_phone_outlined,
                color: Color(0xFF00382A),
                size: 20,
              ),
              SizedBox(width: 8),
              Text(
                'Datos de Contacto',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: Colors.black87,
                ),
              ),
            ],
          ),
          const Divider(height: 24),
          _itemDato(
            Icons.phone_iphone,
            'Móvil Personal',
            _telefono,
            trailing: InkWell(
              onTap: _mostrarDialogoEditarTelefono,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFEEF0FF),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.edit, size: 12, color: Color(0xFF3B3B6D)),
                    SizedBox(width: 4),
                    Text(
                      'Editar',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF3B3B6D),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          _itemDato(
            Icons.email_outlined,
            'Correo Principal Verificado',
            _correoDocente,
            trailing: const Icon(
              Icons.verified_user,
              size: 18,
              color: Color(0xFF00382A),
            ),
          ),
        ],
      ),
    );
  }

  // Fila reutilizable para mostrar un ícono, etiqueta gris y el dato principal del docente
  Widget _itemDato(
    IconData icono,
    String titulo,
    String valor, {
    Widget? trailing,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Icon(icono, size: 18, color: Colors.black45),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                titulo,
                style: const TextStyle(fontSize: 10, color: Colors.black54),
              ),
              const SizedBox(height: 2),
              Text(
                valor,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Colors.black87,
                ),
              ),
            ],
          ),
        ),
        ?trailing,
      ],
    );
  }

  Widget _badgeActivo() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFFE8F5EE),
        borderRadius: BorderRadius.circular(8),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.check, size: 12, color: Color(0xFF008040)),
          SizedBox(width: 4),
          Text(
            'Activo',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: Color(0xFF008040),
            ),
          ),
        ],
      ),
    );
  }

  // Tarjeta con el interruptor para activar o apagar las alertas cuando empieza una clase
  Widget _construirPreferencias() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _colorTarjeta,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.notifications_active_outlined,
                color: Color(0xFF00382A),
                size: 20,
              ),
              SizedBox(width: 8),
              Text(
                'Preferencias y Notificaciones',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: Colors.black87,
                ),
              ),
            ],
          ),
          const Divider(height: 24),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Alertas de inicio de clase',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: Colors.black87,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Aviso si ya es hora de clase y aún no has iniciado la gestión de asistencia en vivo.',
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.grey.shade600,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              Switch(
                value: _alertasClase,
                activeThumbColor: Colors.white,
                activeTrackColor: _colorPrimario,
                onChanged: (val) {
                  setState(() => _alertasClase = val);
                  _actualizarPreferencia('alertasClase', val);
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  // Botón inferior verde para salir de la cuenta institucional
  Widget _construirBotonCerrarSesion(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 54,
      child: ElevatedButton.icon(
        onPressed: () => _confirmarCerrarSesion(context),
        icon: const Icon(Icons.logout, color: Colors.white),
        label: const Text(
          'Cerrar Sesión Segura',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 15,
            color: Colors.white,
          ),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: _colorPrimario,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          elevation: 0,
        ),
      ),
    );
  }
}
