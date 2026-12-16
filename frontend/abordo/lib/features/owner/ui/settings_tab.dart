import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/dark_mode_row.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/labeled_field.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../../core/widgets/ajolote_pattern.dart';
import '../../../core/widgets/settings_page.dart';
import '../../../core/widgets/settings_row.dart';
import '../../../core/widgets/submit_mixin.dart';
import '../../../core/theme/app_tones.dart';
import '../../auth/state/session_controller.dart';
import '../../auth/ui/logout_button.dart';
import '../../auth/ui/profile_header.dart';
import '../domain/owner_models.dart';
import '../state/owner_providers.dart';
import 'codi_guide_page.dart';
import 'owner_widgets.dart';

void _open(BuildContext context, Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

/// Ajustes del dueño: una lista simple (perfil arriba y una fila por tema). Cada fila abre su propia
/// pantalla con los campos; aquí solo se ve el estado de cada cosa en una línea.
class SettingsTab extends ConsumerWidget {
  const SettingsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionProvider).valueOrNull?.user;
    final async = ref.watch(settingsProvider);
    final s = async.valueOrNull;
    return SettingsPage(
      variant: AjoloteVariant.dueno,
      header: user == null
          ? null
          : ProfileHeader(
              title: 'Ajustes',
              name: user.name,
              login: user.login,
              roleLabel: 'Dueño',
              variant: AjoloteVariant.dueno,
            ),
      children: [
        // Con todo en orden, el aviso va como barra pegada a los bordes de la ventana; si no, la fila de estado normal.
        if (s != null && s.ready)
          const SettingsFullBleed(child: _ReadyBanner(title: 'Todo listo', subtitle: 'Tus unidades ya pueden cobrar con CoDi.'))
        else
          _StatusRow(async: async, onRetry: () => ref.invalidate(settingsProvider)),
        SettingsRow(
          icon: AppIcons.bank,
          title: 'Datos de cobro',
          subtitle: s == null ? 'Nombre de tu negocio y cuenta CLABE' : _billingLine(s),
          onTap: () => _open(context, const _BillingPage()),
        ),
        SettingsRow(
          icon: AppIcons.key,
          title: 'Conexión con pey',
          subtitle: s == null ? 'Tus llaves de pey' : _peyLine(s),
          onTap: () => _open(context, const _PeyPage()),
        ),
        SettingsRow(
          icon: AppIcons.checklist,
          title: 'Activar CoDi',
          subtitle: 'Pasos, enlaces y comprobación de tu cuenta',
          onTap: () => _open(context, const CodiGuidePage()),
        ),
        const DarkModeRow(),
        const LogoutRow(),
      ],
    );
  }
}

String _billingLine(OwnerSettings s) {
  final name = s.businessName.trim();
  final clabe = s.clabe.length >= 4 ? 'CLABE …${s.clabe.substring(s.clabe.length - 4)}' : 'Falta tu cuenta CLABE';
  return name.isEmpty ? clabe : '$name, $clabe';
}

String _peyLine(OwnerSettings s) {
  if (!s.peyConfigured) return 'Falta conectar tus llaves';
  return s.peyKeyHint.isEmpty ? 'Llaves guardadas' : 'Llaves guardadas ${s.peyKeyHint}';
}

/// ¿Ya se puede cobrar? Una sola fila: palomita verde si todo está listo; si no, lo que falta
/// o el estado de la verificación de pey. Al tocarla lleva a la pantalla donde se arregla.
class _StatusRow extends StatelessWidget {
  const _StatusRow({required this.async, required this.onRetry});
  final AsyncValue<OwnerSettings> async;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final s = async.valueOrNull;
    if (s == null) {
      if (async.hasError) {
        return SettingsRow(icon: AppIcons.wifiSlash, title: 'No pudimos cargar tus datos', subtitle: 'Toca para reintentar', onTap: onRetry);
      }
      return const SettingsRow(icon: AppIcons.hourglass, title: 'Estado de cobro', subtitle: 'Cargando…');
    }

    if (s.ready) {
      // Es un aviso, no una opción: va en una cinta de color, sin icono de fila, para no confundirlo con los ajustes.
      return const _ReadyBanner(title: 'Todo listo', subtitle: 'Tus unidades ya pueden cobrar con CoDi.');
    }

    if (s.missing.isNotEmpty) {
      final n = s.missing.length;
      return SettingsRow(
        icon: AppIcons.flag,
        title: n == 1 ? 'Falta un paso' : 'Faltan $n pasos',
        subtitle: s.missing.join(' y '),
        onTap: () => _open(context, s.clabe.isEmpty ? const _BillingPage() : const _PeyPage()),
      );
    }

    // Datos completos pero sin verificar: en revisión, pey no respondió o hay algo que corregir.
    final v = s.verification;
    final title = v.suspended ? 'Cuenta suspendida' : (v.rejected ? 'Revisa tus datos de cobro' : 'Verificando tu cuenta');
    final detail = v.message ?? 'Estamos verificando tus datos con pey. Esto es automático.';
    return SettingsRow(icon: AppIcons.flag, title: title, subtitle: detail, onTap: v.rejected ? () => _open(context, const _BillingPage()) : null);
  }
}

/// Aviso de "todo en orden": una barra lisa de color (sin borde, sin contorno, sin esquinas redondeadas y sin margen
/// por fuera). No es tocable ni se parece a una fila de ajustes, así que no se toma por una opción más.
class _ReadyBanner extends StatelessWidget {
  const _ReadyBanner({required this.title, required this.subtitle});
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    return Semantics(
      liveRegion: true,
      label: '$title. $subtitle',
      excludeSemantics: true,
      child: ColoredBox(
        color: p.successSoft,
        child: Padding(
          // Mismo margen interior que las filas, para que la palomita quede alineada con sus iconos.
          padding: const EdgeInsets.symmetric(horizontal: Dimens.pagePadding, vertical: 12),
          child: Row(
            children: [
              Icon(Icons.check_rounded, size: 24, color: p.success),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: text.titleMedium?.copyWith(color: p.text, fontWeight: FontWeight.w800)),
                    Text(subtitle, style: text.bodyMedium?.copyWith(color: p.text)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Pantallas de cada tema
// ---------------------------------------------------------------------------------------------

class _BillingPage extends ConsumerWidget {
  const _BillingPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PageScaffold(
      title: 'Datos de cobro',
      child: OwnerAsync<OwnerSettings>(
        value: ref.watch(settingsProvider),
        onRetry: () => ref.invalidate(settingsProvider),
        data: (s) => _BillingForm(settings: s, key: ValueKey('${s.clabe}${s.businessName}')),
      ),
    );
  }
}

class _BillingForm extends ConsumerStatefulWidget {
  const _BillingForm({super.key, required this.settings});
  final OwnerSettings settings;

  @override
  ConsumerState<_BillingForm> createState() => _BillingFormState();
}

class _BillingFormState extends ConsumerState<_BillingForm> with SubmitMixin<_BillingForm> {
  late final _business = TextEditingController(text: widget.settings.businessName);
  late final _clabe = TextEditingController(text: widget.settings.clabe);

  @override
  void dispose() {
    _business.dispose();
    _clabe.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    // Lo que se deja vacío no se modifica (las llaves de pey no se tocan desde aquí).
    final ok = await submit(() => ref.read(ownerRepositoryProvider).saveSettings(businessName: _business.text, clabe: _clabe.text));
    if (ok && mounted) {
      ref.invalidate(settingsProvider);
      showMessage(context, 'Guardamos tus datos.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final v = widget.settings.verification;
    final showNote = widget.settings.missing.isEmpty && !widget.settings.ready;
    return Theme(
      data: Theme.of(context).copyWith(inputDecorationTheme: ownerInputTheme(context)),
      child: Form(
        key: formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showNote) ...[
              Text(v.message ?? 'Estamos verificando tus datos con pey. Esto es automático.', style: text.bodyMedium?.copyWith(color: context.palette.muted)),
              if (v.rejected) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Corrige tus datos abajo y guarda.', style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600))),
              const SizedBox(height: 20),
            ],
            LabeledField(compact: true, label: 'Nombre de tu negocio', icon: AppIcons.storefront, controller: _business),
            LabeledField(
              compact: true,
              label: 'Tu cuenta CLABE',
              helper: 'Aquí caen los pasajes. Son 18 números.',
              icon: AppIcons.bank,
              controller: _clabe,
              digitsOnly: true,
              maxLength: 18,
              textInputAction: TextInputAction.done,
              validator: Validators.optional(Validators.digits(18, 18, 'La CLABE')),
            ),
            const SizedBox(height: 14),
            InkButton(label: 'Guardar cambios', icon: AppIcons.check, loading: busy, onPressed: _save),
          ],
        ),
      ),
    );
  }
}

class _PeyPage extends ConsumerWidget {
  const _PeyPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PageScaffold(
      title: 'Conexión con pey',
      child: OwnerAsync<OwnerSettings>(
        value: ref.watch(settingsProvider),
        onRetry: () => ref.invalidate(settingsProvider),
        data: (s) => _PeyForm(settings: s, key: ValueKey('${s.peyKeyHint}${s.peyConfigured}')),
      ),
    );
  }
}

class _PeyForm extends ConsumerStatefulWidget {
  const _PeyForm({super.key, required this.settings});
  final OwnerSettings settings;

  @override
  ConsumerState<_PeyForm> createState() => _PeyFormState();
}

class _PeyFormState extends ConsumerState<_PeyForm> with SubmitMixin<_PeyForm> {
  final _key = TextEditingController();
  final _secret = TextEditingController();

  @override
  void dispose() {
    _key.dispose();
    _secret.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final ok = await submit(() => ref.read(ownerRepositoryProvider).saveSettings(peyApiKey: _key.text, peyApiSecret: _secret.text));
    if (ok && mounted) {
      _key.clear();
      _secret.clear();
      ref.invalidate(settingsProvider);
      showMessage(context, 'Guardamos tus datos.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final hint = widget.settings.peyConfigured ? 'Ya guardada ${widget.settings.peyKeyHint}. Escribe otra solo para cambiarla.' : 'Cópiala de tu cuenta de pey.';
    return Theme(
      data: Theme.of(context).copyWith(inputDecorationTheme: ownerInputTheme(context)),
      child: Form(
        key: formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Las llaves se guardan cifradas.', style: text.bodyMedium?.copyWith(color: context.palette.muted)),
            const SizedBox(height: 20),
            LabeledField(
              compact: true,
              label: 'Llave de pey',
              helper: hint,
              icon: AppIcons.key,
              controller: _key,
              obscure: true,
              validator: Validators.optional(Validators.minLength(8, 'La llave')),
            ),
            LabeledField(
              compact: true,
              label: 'Secreto del aviso de pagos (opcional)',
              helper: 'Empieza con whsec_. Solo si registras el aviso de pagos en pey. Se guarda cifrado.',
              icon: AppIcons.lock,
              controller: _secret,
              obscure: true,
              textInputAction: TextInputAction.done,
              validator: Validators.optional(Validators.minLength(8, 'El secreto')),
            ),
            const SizedBox(height: 14),
            InkButton(label: 'Guardar cambios', icon: AppIcons.check, loading: busy, onPressed: _save),
          ],
        ),
      ),
    );
  }
}
