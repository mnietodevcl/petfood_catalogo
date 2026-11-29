import 'package:file_picker/file_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/theme/app_colors.dart';
import '../../auth/data/auth_providers.dart';
import '../../products/data/product_providers.dart';
import '../data/catalog_backup_service.dart';
import 'legal_page.dart';

// ============================================================
// PERFIL DE USUARIO
// ============================================================

class ProfilePage extends ConsumerStatefulWidget {
  const ProfilePage({super.key});

  @override
  ConsumerState<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends ConsumerState<ProfilePage> {
  bool _isSigningOut = false;
  bool _isTransferring = false;

  // ==========================================================
  // MENSAJES
  // ==========================================================

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  // ==========================================================
  // CERRAR SESIÓN
  // ==========================================================

  Future<void> _signOut() async {
    if (_isSigningOut || _isTransferring) return;

    setState(() {
      _isSigningOut = true;
    });

    try {
      await ref.read(authRepositoryProvider).signOut();

      // GoRouter detecta el cambio de sesión
      // y redirige automáticamente al Login.
      //
      // Los productos guardados en SQLite
      // no se eliminan al cerrar sesión.
    } on FirebaseAuthException catch (error) {
      _showMessage(error.message ?? 'No se pudo cerrar la sesión.');
    } catch (_) {
      _showMessage('Ocurrió un error al cerrar la sesión.');
    } finally {
      if (mounted) {
        setState(() {
          _isSigningOut = false;
        });
      }
    }
  }

  // ==========================================================
  // EXPORTAR CATÁLOGO
  // ==========================================================

  Future<void> _exportCatalog() async {
    if (_isTransferring || _isSigningOut) return;

    // Seleccionar formato.
    final format = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return SimpleDialog(
          title: const Text('Formato de exportación'),
          children: [
            // EXPORTAR CSV
            SimpleDialogOption(
              onPressed: () {
                Navigator.pop(dialogContext, 'csv');
              },
              child: const ListTile(
                leading: Icon(
                  Icons.table_chart_outlined,
                  color: AppColors.primary,
                ),
                title: Text('CSV para Excel'),
                subtitle: Text(
                  'Exportar datos principales y URLs '
                  'de los productos.',
                ),
              ),
            ),

            // EXPORTAR ZIP
            SimpleDialogOption(
              onPressed: () {
                Navigator.pop(dialogContext, 'zip');
              },
              child: const ListTile(
                leading: Icon(Icons.archive_outlined, color: AppColors.primary),
                title: Text('Respaldo completo ZIP'),
                subtitle: Text(
                  'Incluir productos, nutrientes '
                  'y fotografías locales.',
                ),
              ),
            ),
          ],
        );
      },
    );

    if (format == null || !mounted) return;

    setState(() {
      _isTransferring = true;
    });

    try {
      final service = CatalogBackupService(ref.read(appDatabaseProvider));

      final backup = format == 'csv'
          ? await service.exportProductsCsv()
          : await service.exportArchive();

      if (!mounted) return;

      await SharePlus.instance.share(
        ShareParams(
          title: 'Exportación de PetFood Catálogo',
          files: [
            XFile(
              backup.path,
              mimeType: format == 'csv' ? 'text/csv' : 'application/zip',
            ),
          ],
        ),
      );
    } on FormatException catch (error) {
      _showMessage(error.message);
    } catch (error) {
      _showMessage('No se pudo exportar el catálogo: $error');
    } finally {
      if (mounted) {
        setState(() {
          _isTransferring = false;
        });
      }
    }
  }

  // ==========================================================
  // IMPORTAR CATÁLOGO
  // ==========================================================

  Future<void> _importCatalog() async {
    if (_isTransferring || _isSigningOut) return;

    try {
      final picked = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['zip', 'csv'],
        dialogTitle: 'Seleccionar archivo de PetFood Catálogo',
      );

      if (picked == null || !mounted) return;

      final isCsv = picked.name.toLowerCase().endsWith('.csv');

      // Confirmar la importación.
      final approved = await showDialog<bool>(
        context: context,
        builder: (dialogContext) {
          return AlertDialog(
            title: Text(isCsv ? 'Importar CSV' : 'Importar respaldo completo'),
            content: Text(
              'Se agregarán los productos nuevos. '
              'Los existentes no se editarán ni eliminarán.\n\n'
              'Los productos con el mismo nombre, '
              'categoría y presentación se omitirán.\n\n'
              '${isCsv ? 'El CSV incluye datos principales y URLs.' : 'El ZIP incluye nutrientes y fotografías.'}',
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(dialogContext, false);
                },
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () {
                  Navigator.pop(dialogContext, true);
                },
                child: const Text('Importar'),
              ),
            ],
          );
        },
      );

      if (approved != true || !mounted) return;

      setState(() {
        _isTransferring = true;
      });

      try {
        final service = CatalogBackupService(ref.read(appDatabaseProvider));

        final bytes = await picked.readAsBytes();

        final result = isCsv
            ? await service.importProductsCsv(bytes)
            : await service.importArchive(bytes);

        _showMessage(
          'Importación terminada: '
          '${result.added} agregados, '
          '${result.skipped} omitidos.',
        );
      } on FormatException catch (error) {
        _showMessage('El archivo no es válido: ${error.message}');
      } catch (error) {
        _showMessage('No se pudo importar el catálogo: $error');
      } finally {
        if (mounted) {
          setState(() {
            _isTransferring = false;
          });
        }
      }
    } catch (error) {
      _showMessage('No se pudo seleccionar el archivo: $error');
    }
  }

  // ==========================================================
  // INFORMACIÓN DE LA CUENTA
  // ==========================================================

  void _accountInfo(User? user) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Información de la cuenta'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Nombre: ${user?.displayName ?? 'No disponible'}'),

              const SizedBox(height: 10),

              Text('Correo: ${user?.email ?? 'No disponible'}'),

              const SizedBox(height: 10),

              const Text('Acceso: Google'),

              const SizedBox(height: 10),

              const Text(
                'Los productos se almacenan localmente '
                'en este dispositivo mediante SQLite. '
                'No se sincronizan con Google.',
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext);
              },
              child: const Text('Cerrar'),
            ),
          ],
        );
      },
    );
  }

  // ==========================================================
  // NAVEGACIÓN A INFORMACIÓN LEGAL
  // ==========================================================

  void _openLegalPage() {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const LegalPage()));
  }

  // ==========================================================
  // CONSTRUIR PANTALLA
  // ==========================================================

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;

    final productsState = ref.watch(productsProvider);

    // Cantidad real de productos en SQLite.
    final productCount = productsState.when(
      data: (items) => '${items.length}',
      loading: () => '...',
      error: (_, _) => '—',
    );

    final busy = _isSigningOut || _isTransferring;

    return Scaffold(
      backgroundColor: AppColors.background,

      // ======================================================
      // BARRA SUPERIOR
      // ======================================================
      appBar: AppBar(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 0,

        leading: IconButton(
          tooltip: 'Volver al catálogo',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/home');
            }
          },
        ),

        title: const Text(
          'Perfil de usuario',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
      ),

      // ======================================================
      // CONTENIDO
      // ======================================================
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 26),

          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),

              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // ==========================================
                  // TARJETA DE USUARIO
                  // ==========================================

                  Card(
                    color: AppColors.surface,
                    surfaceTintColor: Colors.transparent,
                    elevation: 0,

                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(22),
                      side: const BorderSide(color: Color(0xFFE7EBE6)),
                    ),

                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 26, 16, 18),

                      child: Column(
                        children: [
                          // FOTO DE GOOGLE
                          _UserAvatar(photoUrl: user?.photoURL),

                          const SizedBox(height: 14),

                          // NOMBRE
                          Text(
                            user?.displayName?.trim().isNotEmpty == true
                                ? user!.displayName!
                                : 'Usuario',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),

                          const SizedBox(height: 4),

                          // CORREO ELECTRÓNICO
                          Text(
                            user?.email ?? 'Sin correo disponible',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppColors.textSecondary,
                            ),
                          ),

                          const SizedBox(height: 12),

                          // GOOGLE VINCULADO
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 7,
                            ),

                            decoration: BoxDecoration(
                              color: const Color(0xFFDCF7E8),
                              borderRadius: BorderRadius.circular(20),
                            ),

                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.verified_user_outlined,
                                  size: 16,
                                  color: AppColors.primary,
                                ),

                                SizedBox(width: 5),

                                Text(
                                  'Cuenta Google vinculada',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 20),

                          // ==================================
                          // CONTADOR DE PRODUCTOS
                          // ==================================
                          Container(
                            width: double.infinity,

                            padding: const EdgeInsets.symmetric(
                              horizontal: 15,
                              vertical: 15,
                            ),

                            decoration: BoxDecoration(
                              color: const Color(0xFFF6F6F2),
                              borderRadius: BorderRadius.circular(14),
                            ),

                            child: Row(
                              children: [
                                const Icon(
                                  Icons.inventory_2_outlined,
                                  color: AppColors.primary,
                                ),

                                const SizedBox(width: 12),

                                const Expanded(
                                  child: Text(
                                    'Productos registrados',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ),

                                Text(
                                  productCount,
                                  style: const TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 22),

                  // ==========================================
                  // CONFIGURACIÓN Y DATOS
                  // ==========================================
                  const Text(
                    'Configuración y datos',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),

                  const SizedBox(height: 9),

                  Container(
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: const Color(0xFFE7EBE6)),
                    ),

                    child: Column(
                      children: [
                        // ==================================
                        // INFORMACIÓN DE LA CUENTA
                        // ==================================

                        _ProfileActionTile(
                          icon: Icons.manage_accounts_outlined,
                          title: 'Información de la cuenta',
                          subtitle: 'Nombre, correo y seguridad de acceso',
                          onTap: () => _accountInfo(user),
                        ),

                        const Divider(height: 1, indent: 66, endIndent: 15),

                        // ==================================
                        // EXPORTAR CATÁLOGO
                        // ==================================
                        _ProfileActionTile(
                          icon: Icons.file_upload_outlined,
                          title: 'Exportar catálogo',
                          subtitle: 'CSV para Excel o respaldo completo ZIP',
                          onTap: busy ? null : _exportCatalog,
                        ),

                        const Divider(height: 1, indent: 66, endIndent: 15),

                        // ==================================
                        // IMPORTAR CATÁLOGO
                        // ==================================
                        _ProfileActionTile(
                          icon: Icons.file_download_outlined,
                          title: 'Importar catálogo',
                          subtitle: 'Recuperar productos desde CSV o ZIP',
                          onTap: busy ? null : _importCatalog,
                        ),

                        const Divider(height: 1, indent: 66, endIndent: 15),

                        // ==================================
                        // INFORMACIÓN LEGAL Y PRIVACIDAD
                        // ==================================
                        _ProfileActionTile(
                          icon: Icons.gavel_rounded,
                          title: 'Información legal y privacidad',
                          subtitle:
                              'Derechos, privacidad, términos y licencias',
                          onTap: _openLegalPage,
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 22),

                  // ==========================================
                  // CERRAR SESIÓN
                  // ==========================================
                  Container(
                    padding: const EdgeInsets.all(15),

                    decoration: BoxDecoration(
                      color: const Color(0xFFFCEBE9),
                      borderRadius: BorderRadius.circular(18),
                    ),

                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Row(
                          children: [
                            Icon(
                              Icons.logout_rounded,
                              color: Color(0xFFB42318),
                            ),

                            SizedBox(width: 10),

                            Text(
                              'Cerrar sesión',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 6),

                        const Text(
                          'La sesión de Google se cerrará. '
                          'Tu catálogo local se conservará.',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),

                        const SizedBox(height: 12),

                        OutlinedButton.icon(
                          onPressed: busy ? null : _signOut,

                          icon: _isSigningOut
                              ? const SizedBox(
                                  height: 16,
                                  width: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.power_settings_new_rounded),

                          label: Text(
                            _isSigningOut
                                ? 'Cerrando sesión...'
                                : 'Desconectar cuenta',
                          ),

                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFFB42318),
                            backgroundColor: Colors.white,

                            side: const BorderSide(color: Color(0xFFF4AAAA)),

                            minimumSize: const Size.fromHeight(46),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // ==========================================
                  // PROCESO DE TRANSFERENCIA
                  // ==========================================
                  if (_isTransferring) ...[
                    const SizedBox(height: 15),

                    const Center(child: CircularProgressIndicator()),

                    const SizedBox(height: 8),

                    const Text(
                      'Procesando catálogo local...',
                      textAlign: TextAlign.center,
                    ),
                  ],

                  const SizedBox(height: 22),

                  // ==========================================
                  // PIE DE PÁGINA
                  // ==========================================
                  const Text(
                    'PetFood Catálogo · Datos guardados localmente',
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
// COMPONENTE: OPCIONES DEL PERFIL
// ============================================================

class _ProfileActionTile extends StatelessWidget {
  const _ProfileActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      enabled: onTap != null,

      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),

      leading: CircleAvatar(
        backgroundColor: const Color(0xFFF2F3EF),
        child: Icon(icon, color: AppColors.primary, size: 21),
      ),

      title: Text(
        title,
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
      ),

      subtitle: Text(
        subtitle,
        style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
      ),

      trailing: const Icon(Icons.chevron_right_rounded, size: 20),

      onTap: onTap,
    );
  }
}

// ============================================================
// COMPONENTE: AVATAR DEL USUARIO
// ============================================================

class _UserAvatar extends StatelessWidget {
  const _UserAvatar({this.photoUrl});

  final String? photoUrl;

  @override
  Widget build(BuildContext context) {
    final hasPhoto = photoUrl?.isNotEmpty == true;

    return Container(
      width: 102,
      height: 102,

      padding: const EdgeInsets.all(4),

      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0xFFE5E8E3), width: 3),
      ),

      child: ClipOval(
        child: hasPhoto
            ? Image.network(
                photoUrl!,
                fit: BoxFit.cover,

                errorBuilder: (context, error, stackTrace) {
                  return const _FallbackAvatar();
                },
              )
            : const _FallbackAvatar(),
      ),
    );
  }
}

// ============================================================
// COMPONENTE: AVATAR DE RESPALDO
// ============================================================

class _FallbackAvatar extends StatelessWidget {
  const _FallbackAvatar();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: AppColors.beige,

      child: Icon(Icons.person_rounded, size: 46, color: AppColors.primary),
    );
  }
}
