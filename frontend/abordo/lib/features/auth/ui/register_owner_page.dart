import 'package:flutter/material.dart';
import '../../../core/theme/app_tones.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/bottom_action_bar.dart';
import '../../../core/widgets/labeled_field.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../../core/widgets/submit_mixin.dart';
import '../state/session_controller.dart';
import '../../../core/theme/app_icons.dart';

class RegisterOwnerPage extends ConsumerStatefulWidget {
  const RegisterOwnerPage({super.key});

  @override
  ConsumerState<RegisterOwnerPage> createState() => _RegisterOwnerPageState();
}

class _RegisterOwnerPageState extends ConsumerState<RegisterOwnerPage> with SubmitMixin<RegisterOwnerPage> {
  final _name = TextEditingController();
  final _login = TextEditingController();
  final _secret = TextEditingController();
  final _confirm = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _login.dispose();
    _secret.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() => submit(
        () => ref.read(sessionProvider.notifier).registerOwner(name: _name.text, login: _login.text, secret: _secret.text),
      );

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return PageScaffold(
      title: 'Crear mi cuenta',
      bottomBar: BottomActionBar(children: [
        AppButton(label: 'Crear cuenta', icon: AppIcons.check, loading: busy, onPressed: _submit),
      ]),
      hero: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Cobra el pasaje\ncon CoDi', style: text.headlineMedium?.copyWith(color: context.inkColor)),
          const SizedBox(height: 6),
          Text('Registra tus unidades y ve tu cuadre del día.', style: text.bodyLarge?.copyWith(color: context.palette.muted)),
        ],
      ),
      child: Form(
        key: formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppCard(
              radius: 28,
              padding: const EdgeInsets.fromLTRB(18, 22, 18, 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
            LabeledField(label: 'Tu nombre', icon: AppIcons.badge, controller: _name, autofocus: true, validator: Validators.minLength(2, 'El nombre')),
            LabeledField(
              label: 'Tu usuario',
              helper: 'Con este usuario entrarás después, tal como lo escribas.',
              icon: AppIcons.user,
              controller: _login,
              validator: Validators.minLength(3, 'El usuario'),
            ),
            LabeledField(
              label: 'Tu contraseña',
              helper: 'Mínimo 8 caracteres.',
              icon: AppIcons.lock,
              controller: _secret,
              obscure: true,
              validator: Validators.all([Validators.minLength(8, 'La contraseña'), Validators.newPassword(() => _login.text)]),
            ),
            LabeledField(
              label: 'Confirma tu contraseña',
              icon: AppIcons.lock,
              controller: _confirm,
              obscure: true,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              validator: Validators.matches(() => _secret.text),
            ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Para empezar a cobrar verificaremos tu cuenta de pey. Es automático: lo haces desde Ajustes al entrar.',
              style: text.bodyMedium?.copyWith(color: context.palette.muted),
            ),
          ],
        ),
      ),
    );
  }
}
