import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/ajolote_pattern.dart';
import '../../../core/widgets/dialogs.dart';
import '../state/avatar_provider.dart';
import 'avatar_editor.dart';
import '../state/session_controller.dart';
import '../../../core/theme/app_tones.dart';

/// Cabecera de perfil compartida por pasajero, dueño y chofer: foto, nombre y usuario con el rol,
/// todo sobre la trama de ajolotes (de orilla a orilla, desde arriba de la pantalla).
class ProfileHeader extends StatelessWidget {
  const ProfileHeader({super.key, required this.title, required this.name, required this.login, required this.roleLabel, this.variant = AjoloteVariant.pasajero});

  /// Título de la pantalla: va dentro de la trama, en lugar del AppBar.
  final String title;
  final String name;
  final String login;
  final String roleLabel;

  /// Cara de ajolote de la trama: sin nada (pasajero), con gorra (chofer) o con lentes y bigote (dueño).
  final AjoloteVariant variant;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AjolotePattern(
          variant: variant,
          child: Padding(
            padding: EdgeInsets.fromLTRB(Dimens.pagePadding, MediaQuery.paddingOf(context).top, Dimens.pagePadding, 24),
            child: Column(
              children: [
                // Barra con el título (y regreso si se puede), sobre la misma trama.
                SizedBox(
                  height: 60,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      if (Navigator.of(context).canPop())
                        Align(
                          alignment: Alignment.centerLeft,
                          child: IconButton(
                            tooltip: 'Regresar',
                            onPressed: () => Navigator.of(context).maybePop(),
                            style: IconButton.styleFrom(backgroundColor: Colors.transparent, foregroundColor: context.inkColor),
                            icon: const Icon(AppIcons.back, size: 24),
                          ),
                        ),
                      Semantics(header: true, child: Text(title, style: text.headlineSmall)),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // Foto a la izquierda y, al lado, el nombre y el usuario.
                Row(
                  children: [
                    const ProfileAvatar(size: 88),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Semantics(
                        container: true,
                        label: '$name, usuario $login, $roleLabel',
                        child: ExcludeSemantics(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(name, style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800), maxLines: 2, overflow: TextOverflow.ellipsis),
                              const SizedBox(height: 2),
                              Text('@$login', style: text.bodyMedium?.copyWith(color: context.palette.muted), maxLines: 1, overflow: TextOverflow.ellipsis),
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                decoration: BoxDecoration(color: context.buttonBg, borderRadius: BorderRadius.circular(99)),
                                child: Text(roleLabel, style: text.labelMedium?.copyWith(color: context.buttonFg)),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
  }
}

enum _PhotoAction { gallery, camera, remove }

/// Foto de perfil como en WhatsApp:
/// * Tocar la foto la abre en grande (acercar con los dedos); sin foto, abre las opciones directo.
/// * El botón de cámara (o "Editar" en la vista grande) abre las opciones: galería, cámara o quitar.
/// * Al elegir una imagen se abre el ajuste: mover, acercar y girar dentro de una guía circular antes de guardar.
/// Sin foto muestra la imagen predeterminada (silueta de persona). La foto se guarda en el servidor.
class ProfileAvatar extends ConsumerStatefulWidget {
  const ProfileAvatar({super.key, this.size = 76});
  final double size;

  @override
  ConsumerState<ProfileAvatar> createState() => _ProfileAvatarState();
}

class _ProfileAvatarState extends ConsumerState<ProfileAvatar> {
  bool _busy = false;

  /// Tocar la foto: verla en grande (o elegir una si aún no hay).
  Future<void> _open(Uint8List? photo) async {
    if (photo == null) return _choose(false);
    final name = ref.read(sessionProvider).valueOrNull?.user.name ?? 'Mi foto';
    final result = await Navigator.of(context).push<PhotoViewerResult>(ProfilePhotoViewer.route(photo: photo, title: name));
    if (result == null || !mounted) return;
    await _apply(switch (result) {
      PhotoViewerResult.gallery => _PhotoAction.gallery,
      PhotoViewerResult.camera => _PhotoAction.camera,
      PhotoViewerResult.remove => _PhotoAction.remove,
    });
  }

  Future<void> _choose(bool hasPhoto) async {
    final action = await showFormSheet<_PhotoAction>(
      context,
      title: 'Foto de perfil',
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SheetRow(icon: AppIcons.image, label: 'Elegir de la galería', onTap: () => Navigator.of(ctx).pop(_PhotoAction.gallery)),
          _SheetRow(icon: AppIcons.camera, label: 'Tomar una foto', onTap: () => Navigator.of(ctx).pop(_PhotoAction.camera)),
          if (hasPhoto) _SheetRow(icon: AppIcons.trash, label: 'Quitar mi foto', danger: true, onTap: () => Navigator.of(ctx).pop(_PhotoAction.remove)),
        ],
      ),
    );
    if (action == null || !mounted) return;
    await _apply(action);
  }

  /// Hace lo elegido: quitar la foto, o tomar/elegir una imagen, ajustarla y guardarla.
  Future<void> _apply(_PhotoAction action) async {
    if (action == _PhotoAction.remove) {
      final ok = await confirm(
        context,
        title: '¿Quitar tu foto?',
        message: 'Volverás a ver la imagen predeterminada.',
        confirmLabel: 'Quitar foto',
        danger: true,
      );
      if (!ok || !mounted) return;
      await _run(() => ref.read(authRepositoryProvider).clearAvatar(), removed: true);
      return;
    }

    XFile? file;
    try {
      // Se pide grande (hasta 2048 px) para poder acercar y ajustar; el recorte final es el que se reduce y se guarda.
      file = await ImagePicker().pickImage(
        source: action == _PhotoAction.camera ? ImageSource.camera : ImageSource.gallery,
        maxWidth: 2048,
        maxHeight: 2048,
        imageQuality: 92,
      );
    } catch (_) {
      if (mounted) showMessage(context, 'No pudimos abrir la foto. Revisa los permisos e intenta de nuevo.', error: true);
      return;
    }
    if (file == null || !mounted) return; // cerró el selector sin elegir nada
    final raw = await file.readAsBytes();
    if (!mounted) return;
    final cropped = await Navigator.of(context).push<Uint8List>(AvatarCropPage.route(raw));
    if (cropped == null || !mounted) return; // canceló el ajuste
    await _run(() => ref.read(authRepositoryProvider).setAvatar('data:image/png;base64,${base64Encode(cropped)}'), removed: false);
  }

  Future<void> _run(Future<void> Function() job, {required bool removed}) async {
    setState(() => _busy = true);
    try {
      await job();
      ref.invalidate(avatarProvider);
      if (mounted) showMessage(context, removed ? 'Quitamos tu foto.' : 'Listo, guardamos tu foto.');
    } catch (e) {
      if (mounted) showMessage(context, e is ApiException ? e.message : 'No pudimos guardar tu foto. Revisa tu conexión e intenta de nuevo.', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final photo = ref.watch(avatarProvider).valueOrNull;
    final p = context.palette;
    final size = widget.size;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Semantics(
            button: true,
            label: photo == null ? 'Agregar foto de perfil' : 'Ver foto de perfil',
            excludeSemantics: true,
            child: GestureDetector(
              onTap: _busy ? null : () => _open(photo),
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(shape: BoxShape.circle, color: p.field, border: Border.all(color: context.inkAt(.32), width: 1)),
                child: ClipOval(
                  child: photo != null ? Image.memory(photo, fit: BoxFit.cover, gaplessPlayback: true) : _DefaultAvatar(size: size),
                ),
              ),
            ),
          ),
          if (_busy)
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black.withOpacity(.35)),
                child: const Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))),
              ),
            ),
          // Botón de cámara: abre las opciones para cambiar la foto (zona táctil más grande que el círculo).
          Positioned(
            right: 0,
            bottom: 0,
            child: Semantics(
              button: true,
              label: 'Cambiar foto de perfil',
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _busy ? null : () => _choose(photo != null),
                child: SizedBox(
                  width: 40,
                  height: 40,
                  child: Align(
                    alignment: Alignment.bottomRight,
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: context.buttonBg, border: Border.all(color: p.background, width: 2)),
                      child: Icon(AppIcons.camera, size: 15, color: context.buttonFg),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Imagen predeterminada: cabeza y hombros de una silueta, sin foto.
class _DefaultAvatar extends StatelessWidget {
  const _DefaultAvatar({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.inkAt(.35);
    return CustomPaint(size: Size.square(size), painter: _SilhouettePainter(c));
  }
}

class _SilhouettePainter extends CustomPainter {
  const _SilhouettePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final w = size.width;
    final h = size.height;
    canvas.drawCircle(Offset(w / 2, h * .38), w * .19, paint);
    canvas.drawOval(Rect.fromCenter(center: Offset(w / 2, h * .98), width: w * .74, height: h * .6), paint);
  }

  @override
  bool shouldRepaint(_SilhouettePainter old) => old.color != color;
}

class _SheetRow extends StatelessWidget {
  const _SheetRow({required this.icon, required this.label, required this.onTap, this.danger = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final color = danger ? context.palette.danger : context.inkColor;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Dimens.rMd),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Row(
          children: [
            Icon(icon, size: 22, color: color),
            const SizedBox(width: 14),
            Expanded(child: Text(label, style: Theme.of(context).textTheme.titleMedium?.copyWith(color: color))),
          ],
        ),
      ),
    );
  }
}
