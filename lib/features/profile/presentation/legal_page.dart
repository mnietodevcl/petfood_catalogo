
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_colors.dart';

class LegalPage extends StatelessWidget {
  const LegalPage({super.key});

  // ABRIR ENLACES OFICIALES
  Future<void> _openUrl(
    BuildContext context,
    String url,
  ) async {
    try {
      final uri = Uri.parse(url);

      final opened = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );

      if (!opened && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No se pudo abrir el enlace.'),
          ),
        );
      }
    } catch (_) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Ocurrió un error al abrir el enlace.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,

      appBar: AppBar(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Información legal',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),

      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 30),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // INTRODUCCIÓN
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: AppColors.beige,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.gavel_rounded,
                              color: AppColors.primary,
                            ),
                            SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Transparencia y protección',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 10),
                        Text(
                          'Aquí encontrarás información sobre '
                          'tus derechos, el uso de tus datos '
                          'y las condiciones de PetFood Catálogo.',
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.5,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 20),

                  // DERECHOS DEL CONSUMIDOR
                  _LegalCard(
                    icon: Icons.balance_rounded,
                    title: 'Derechos del consumidor',
                    children: [
                      const Text(
                        'En Chile, la Ley N.º 19.496 '
                        'protege los derechos de las personas '
                        'consumidoras en las relaciones '
                        'de consumo correspondientes.',
                      ),
                      const SizedBox(height: 12),
                      const _LegalBullet(
                        text:
                            'Derecho a recibir información '
                            'veraz y oportuna sobre productos '
                            'y servicios.',
                      ),
                      const _LegalBullet(
                        text:
                            'Derecho a la seguridad en el '
                            'consumo de bienes y servicios.',
                      ),
                      const _LegalBullet(
                        text:
                            'Garantía legal de seis meses '
                            'para productos nuevos defectuosos, '
                            'cuando corresponda.',
                      ),
                      const _LegalBullet(
                        text:
                            'Derecho a retracto en compras '
                            'a distancia, según las condiciones '
                            'y excepciones establecidas por ley.',
                      ),
                      const _LegalBullet(
                        text:
                            'Derecho a presentar reclamos '
                            'ante los proveedores y el SERNAC.',
                      ),

                      const SizedBox(height: 12),

                      const Text(
                        'PetFood Catálogo es una herramienta '
                        'de registro y consulta. No realiza '
                        'ventas, cobros ni despachos. '
                        'Las garantías y devoluciones '
                        'relacionadas con una compra deben '
                        'gestionarse con el proveedor '
                        'correspondiente.',
                      ),

                      const SizedBox(height: 10),

                      _LegalLink(
                        title: 'Consultar derechos en SERNAC',
                        onTap: () => _openUrl(
                          context,
                          'https://www.sernac.cl/portal/617/'
                          'w3-propertyvalue-8321.html',
                        ),
                      ),

                      _LegalLink(
                        title: 'Información sobre garantía legal',
                        onTap: () => _openUrl(
                          context,
                          'https://www.sernac.cl/portal/618/'
                          'w3-propertyvalue-8062.html',
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 14),

                  // PRIVACIDAD
                  _LegalCard(
                    icon: Icons.shield_outlined,
                    title: 'Privacidad y datos personales',
                    children: [
                      const Text(
                        'PetFood Catálogo utiliza Google '
                        'Sign-In y Firebase Authentication '
                        'para el inicio de sesión.',
                      ),

                      const SizedBox(height: 12),

                      const _LegalBullet(
                        text:
                            'La aplicación puede mostrar '
                            'tu nombre, correo electrónico '
                            'y fotografía asociados a Google.',
                      ),
                      const _LegalBullet(
                        text:
                            'Los productos y sus datos '
                            'nutricionales se almacenan '
                            'localmente mediante SQLite.',
                      ),
                      const _LegalBullet(
                        text:
                            'Las fotografías seleccionadas '
                            'desde la galería se conservan '
                            'en el almacenamiento de la app.',
                      ),
                      const _LegalBullet(
                        text:
                            'El catálogo no se sincroniza '
                            'automáticamente con la nube.',
                      ),
                      const _LegalBullet(
                        text:
                            'Los archivos CSV y ZIP permiten '
                            'realizar respaldos y transferencias '
                            'seleccionadas por el usuario.',
                      ),

                      const SizedBox(height: 12),

                      const Text(
                        'Importante: los respaldos exportados '
                        'no están cifrados. Deben guardarse '
                        'en lugares seguros y compartirse '
                        'únicamente con personas de confianza.',
                      ),

                      const SizedBox(height: 10),

                      const Text(
                        'El catálogo está asociado al '
                        'dispositivo, no a una cuenta '
                        'individual. Cerrar sesión no elimina '
                        'los productos, que podrían seguir '
                        'disponibles para otra persona que '
                        'utilice la aplicación en el '
                        'mismo dispositivo.',
                      ),

                      const SizedBox(height: 10),

                      const Text(
                        'La autenticación con Google y '
                        'Firebase implica tratamiento de '
                        'datos por parte de estos proveedores. '
                        'Además, las fotografías cargadas '
                        'desde URLs externas requieren '
                        'conectarse a sus servidores.',
                      ),

                      const SizedBox(height: 10),

                      _LegalLink(
                        title: 'Protección de datos en Chile',
                        onTap: () => _openUrl(
                          context,
                          'https://www.bcn.cl/leychile/'
                          'Navegar?idNorma=141599',
                        ),
                      ),

                      _LegalLink(
                        title: 'Privacidad de Firebase',
                        onTap: () => _openUrl(
                          context,
                          'https://firebase.google.com/'
                          'support/privacy',
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 14),

                  // TÉRMINOS DE USO
                  const _LegalCard(
                    icon: Icons.description_outlined,
                    title: 'Términos de uso',
                    children: [
                      Text(
                        'PetFood Catálogo es una aplicación '
                        'destinada a registrar, organizar '
                        'y consultar información sobre '
                        'alimentos para mascotas.',
                      ),

                      SizedBox(height: 12),

                      _LegalBullet(
                        text:
                            'El usuario es responsable de '
                            'la información que registre '
                            'en su catálogo.',
                      ),
                      _LegalBullet(
                        text:
                            'Los precios registrados tienen '
                            'carácter informativo y no '
                            'constituyen ofertas de venta.',
                      ),
                      _LegalBullet(
                        text:
                            'La información nutricional puede '
                            'provenir de etiquetas, fabricantes '
                            'o registros ingresados por '
                            'el usuario.',
                      ),
                      _LegalBullet(
                        text:
                            'La aplicación no sustituye '
                            'la orientación de profesionales '
                            'veterinarios.',
                      ),
                      _LegalBullet(
                        text:
                            'El usuario puede exportar sus '
                            'datos locales y conservar '
                            'copias de respaldo.',
                      ),

                      SizedBox(height: 12),

                      Text(
                        'Ninguna de estas condiciones '
                        'pretende limitar los derechos '
                        'irrenunciables reconocidos '
                        'por la legislación aplicable.',
                      ),
                    ],
                  ),

                  const SizedBox(height: 14),

                  // LICENCIAS
                  _LegalCard(
                    icon: Icons.code_rounded,
                    title: 'Licencias y atribuciones',
                    children: [
                      const Text(
                        'PetFood Catálogo está desarrollado '
                        'con Flutter y utiliza diferentes '
                        'bibliotecas de terceros.',
                      ),

                      const SizedBox(height: 10),

                      const Text(
                        'Las marcas comerciales, nombres '
                        'de alimentos, fotografías y otros '
                        'materiales de terceros pertenecen '
                        'a sus respectivos titulares.',
                      ),

                      const SizedBox(height: 12),

                      OutlinedButton.icon(
                        onPressed: () {
                          showLicensePage(
                            context: context,
                            applicationName:
                                'PetFood Catálogo',
                          );
                        },
                        icon: const Icon(
                          Icons.article_outlined,
                        ),
                        label: const Text(
                          'Ver licencias de software',
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 22),

                  const Center(
                    child: Text(
                      'PetFood Catálogo',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                    ),
                  ),

                  const SizedBox(height: 4),

                  const Text(
                    'Información general · Chile\n'
                    'Última revisión: noviembre de 2026',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================
// TARJETA DE INFORMACIÓN LEGAL
// ============================================================

class _LegalCard extends StatelessWidget {
  const _LegalCard({
    required this.icon,
    required this.title,
    required this.children,
  });

  final IconData icon;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: const Color(0xFFE7EBE6),
        ),
      ),
      child: DefaultTextStyle(
        style: const TextStyle(
          fontSize: 13,
          height: 1.55,
          color: AppColors.textPrimary,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor:
                      const Color(0xFFEAF4EE),
                  child: Icon(
                    icon,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 14),

            ...children,
          ],
        ),
      ),
    );
  }
}

// ============================================================
// VIÑETAS
// ============================================================

class _LegalBullet extends StatelessWidget {
  const _LegalBullet({
    required this.text,
  });

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 5),
            child: Icon(
              Icons.circle,
              size: 6,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// ENLACES OFICIALES
// ============================================================

class _LegalLink extends StatelessWidget {
  const _LegalLink({
    required this.title,
    required this.onTap,
  });

  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: onTap,
      icon: const Icon(
        Icons.open_in_new_rounded,
        size: 17,
      ),
      label: Text(
        title,
        textAlign: TextAlign.left,
      ),
      style: TextButton.styleFrom(
        foregroundColor: AppColors.primary,
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(
          vertical: 8,
          horizontal: 4,
        ),
      ),
    );
  }
}
