import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/bank_logo.dart';
import '../../../core/widgets/dark_mode_row.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/labeled_field.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../../core/widgets/ajolote_pattern.dart';
import '../../../core/widgets/settings_page.dart';
import '../../../core/widgets/settings_row.dart';
import '../../../core/widgets/submit_mixin.dart';
import '../../auth/state/session_controller.dart';
import '../../auth/ui/logout_button.dart';
import '../../auth/ui/profile_header.dart';
import '../../owner/ui/owner_widgets.dart';
import '../domain/passenger_models.dart';
import '../state/passenger_providers.dart';
import '../../../core/theme/app_tones.dart';

const _banks = ['BBVA', 'Banorte', 'Santander', 'Banamex', 'HSBC', 'Scotiabank', 'Nu', 'Mercado Pago', 'Otro'];

/// Cuenta del pasajero: una lista simple (perfil arriba y una fila por tema). La cuenta del banco
/// que vincula para pagar con CoDi se ve en una línea y se edita en su propia pantalla.
class PassengerAccountTab extends ConsumerWidget {
  const PassengerAccountTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionProvider).valueOrNull?.user;
    final async = ref.watch(passengerProfileProvider);
    final profile = async.valueOrNull;

    Widget accountRow() {
      if (profile == null) {
        if (async.hasError) {
          return SettingsRow(icon: AppIcons.wifiSlash, title: 'No pudimos cargar tu cuenta', subtitle: 'Toca para reintentar', onTap: () => ref.invalidate(passengerProfileProvider));
        }
        return const SettingsRow(icon: AppIcons.bank, title: 'Cuenta para pagar', subtitle: 'Cargando…');
      }
      final account = profile.account;
      return SettingsRow(
        icon: AppIcons.bank,
        title: 'Cuenta para pagar',
        subtitle: account == null ? 'Vincula el celular de tu banco para pagar con CoDi' : '${account.bank} ${account.phoneHint}',
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const _AccountPage())),
      );
    }

    return SettingsPage(
      variant: AjoloteVariant.pasajero,
      header: user == null
          ? null
          : ProfileHeader(
              title: 'Cuenta',
              name: user.name,
              login: user.login,
              roleLabel: 'Pasajero',
              variant: AjoloteVariant.pasajero,
            ),
      children: [
        accountRow(),
        const DarkModeRow(),
        const LogoutRow(),
      ],
    );
  }
}

/// Pantalla de la cuenta vinculada: el banco y el celular de CoDi, o el formulario para vincularlos.
class _AccountPage extends ConsumerWidget {
  const _AccountPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PageScaffold(
      title: 'Cuenta para pagar',
      child: OwnerAsync<PassengerProfile>(
        value: ref.watch(passengerProfileProvider),
        onRetry: () => ref.invalidate(passengerProfileProvider),
        data: (profile) => _AccountSection(profile: profile, key: ValueKey('${profile.account?.phone}${profile.account?.bank}')),
      ),
    );
  }
}

/// Si ya hay cuenta vinculada la muestra con sus acciones; si no (o al cambiarla), el formulario.
class _AccountSection extends ConsumerStatefulWidget {
  const _AccountSection({super.key, required this.profile});
  final PassengerProfile profile;

  @override
  ConsumerState<_AccountSection> createState() => _AccountSectionState();
}

class _AccountSectionState extends ConsumerState<_AccountSection> with SubmitMixin<_AccountSection> {
  late final _holder = TextEditingController(text: widget.profile.account?.holder ?? widget.profile.name);
  final _phone = TextEditingController();
  late String _bank = widget.profile.account?.bank ?? '';
  late bool _editing = !widget.profile.linked;

  @override
  void dispose() {
    _holder.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_bank.isEmpty) {
      showMessage(context, 'Elige tu banco.', error: true);
      return;
    }
    final ok = await submit(
      () => ref.read(passengerRepositoryProvider).linkAccount(holder: _holder.text.trim(), phone: _phone.text.trim(), bank: _bank),
    );
    if (ok && mounted) {
      ref.invalidate(passengerProfileProvider);
      showMessage(context, 'Vinculamos tu cuenta.');
    }
  }

  Future<void> _unlink() async {
    final yes = await confirm(
      context,
      title: '¿Quitar tu cuenta?',
      message: 'Ya no pagaremos con este celular. Tu historial se conserva.',
      confirmLabel: 'Sí, quitar',
      danger: true,
      icon: AppIcons.trash,
    );
    if (!yes || !mounted) return;
    try {
      await ref.read(passengerRepositoryProvider).unlinkAccount();
      if (mounted) {
        ref.invalidate(passengerProfileProvider);
        showMessage(context, 'Quitamos tu cuenta.');
      }
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = context.palette.muted;
    final account = widget.profile.account;

    /// Círculo con el banco: rosa con icono en el formulario; blanco con el logo del banco ya vinculado.
    Widget bankBadge({double size = 40, String? bank}) => Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(shape: BoxShape.circle, color: bank == null ? AppColors.rose : Colors.white, border: bank == null ? null : Border.all(color: context.inkAt(.2), width: 1)),
          child: ExcludeSemantics(child: bank == null ? Icon(AppIcons.bank, size: size * .5, color: AppColors.ink) : BankLogo(bank: bank, size: size * .62)),
        );

    /// Botón redondo chico, negro, para acciones rápidas (cambiar, quitar).
    Widget roundAction(IconData icon, String tip, VoidCallback onTap) => Semantics(
          button: true,
          label: tip,
          excludeSemantics: true,
          child: Material(
            color: context.buttonBg,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(onTap: onTap, child: SizedBox(width: 42, height: 42, child: Icon(icon, size: 20, color: context.buttonFg))),
          ),
        );

    /// Ya está dentro de su propia pantalla: sin contorno ni caja.
    Widget outlined(Widget child) => child;

    if (account != null && !_editing) {
      final last4 = account.phone.length >= 4 ? account.phone.substring(account.phone.length - 4) : '';
      return outlined(
        Row(
          children: [
            Semantics(
              container: true,
              label: 'Cuenta vinculada. ${account.bank}, celular terminado en $last4, a nombre de ${account.holder}.',
              child: ExcludeSemantics(
                child: Row(children: [bankBadge(size: 44, bank: account.bank)]),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ExcludeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(child: Text('Cuenta vinculada', style: text.titleMedium?.copyWith(fontWeight: FontWeight.w800), maxLines: 1, overflow: TextOverflow.ellipsis)),
                        const SizedBox(width: 6),
                        Icon(AppIcons.checkCircle, size: 18, color: AppColors.success),
                      ],
                    ),
                    Text('${account.bank} ${account.phoneHint}', style: text.bodyMedium?.copyWith(color: muted), maxLines: 1, overflow: TextOverflow.ellipsis),
                    if (account.holder.isNotEmpty) Text(account.holder, style: text.bodySmall?.copyWith(color: muted), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            roundAction(AppIcons.pencil, 'Cambiar cuenta', () => setState(() => _editing = true)),
            const SizedBox(width: 8),
            roundAction(AppIcons.trash, 'Quitar cuenta', _unlink),
          ],
        ),
      );
    }

    return Theme(
      data: Theme.of(context).copyWith(inputDecorationTheme: ownerInputTheme(context)),
      child: Form(
        key: formKey,
        child: outlined(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  bankBadge(),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(header: true, child: Text('Vincula tu cuenta', style: text.titleMedium?.copyWith(fontWeight: FontWeight.w800))),
                        Text('El celular de tu banco para CoDi.', style: text.bodySmall?.copyWith(color: muted)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              LabeledField(compact: true, label: 'Nombre del titular', icon: AppIcons.user, controller: _holder, validator: Validators.minLength(2, 'El nombre')),
              LabeledField(
                compact: true,
                label: 'Tu celular',
                helper: 'El de tu app del banco. Son 10 números.',
                icon: AppIcons.phone,
                controller: _phone,
                digitsOnly: true,
                maxLength: 10,
                textInputAction: TextInputAction.done,
                validator: Validators.digits(10, 10, 'El celular'),
              ),
              Text('Tu banco', style: text.titleSmall),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [for (final b in _banks) _BankChip(label: b, selected: _bank == b, onTap: () => setState(() => _bank = b))],
              ),
              const SizedBox(height: 16),
              InkButton(label: 'Vincular cuenta', icon: AppIcons.check, loading: busy, onPressed: _save),
              if (account != null) ...[
                const SizedBox(height: 10),
                InkOutlineButton(label: 'Cancelar', onPressed: () => setState(() => _editing = false)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Banco como píldora: de contorno, y rosa sólido cuando está elegido.
class _BankChip extends StatelessWidget {
  const _BankChip({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: selected ? AppColors.rose : Colors.transparent,
        shape: StadiumBorder(side: selected ? BorderSide.none : BorderSide(color: context.inkAt(.32), width: 1)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 38),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 14, 0),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  BankLogo(bank: label, size: 22),
                  const SizedBox(width: 8),
                  Text(
                    label,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(color: selected ? AppColors.ink : context.inkColor, fontWeight: selected ? FontWeight.w800 : FontWeight.w600),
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
