import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_tones.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../domain/owner_models.dart';
import '../state/owner_providers.dart';
import 'owner_widgets.dart';

const _portalUrl = 'https://portal.pey.mx';
const _apiKeyDocsUrl = 'https://docs.pey.mx/docs/tutorials/getting-started/create-an-api-key/';
const _webhookDocsUrl = 'https://docs.pey.mx/docs/tutorials/getting-started/set-up-webhooks/';

/// Cuenta de prueba pública de pey (se activa al instante; el dinero que recibe NO se devuelve). Ponla en `false` en producción.
const _showTestAccount = true;

/// Guía para que el dueño active CoDi en pey, con los enlaces y un botón que comprueba si ya quedó.
class CodiGuidePage extends ConsumerStatefulWidget {
  const CodiGuidePage({super.key});

  @override
  ConsumerState<CodiGuidePage> createState() => _CodiGuidePageState();
}

class _CodiGuidePageState extends ConsumerState<CodiGuidePage> {
  CodiCheck? _result;
  bool _busy = false;

  Future<void> _check() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final r = await ref.read(ownerRepositoryProvider).codiCheck();
      if (mounted) setState(() => _result = r);
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return PageScaffold(
      title: 'Activar CoDi',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Para cobrar con dinero real, tu llave de pey tiene que estar ligada a una cuenta CoDi activa. Sigue estos pasos y al final comprueba.',
            style: text.bodyMedium?.copyWith(color: context.palette.muted),
          ),
          const SizedBox(height: 16),
          const _Step(
            number: 1,
            title: 'Crea tu cuenta en pey',
            body: 'Entra al portal de pey y regístrate. Si ya tienes cuenta, pasa al paso 2.',
            linkLabel: 'Abrir portal de pey',
            url: _portalUrl,
          ),
          const _Step(
            number: 2,
            title: 'Registra tu cuenta bancaria CoDi',
            body: 'En Finanzas, crea una cuenta bancaria: alias, tipo de entidad (persona o negocio), nombre y CLABE de 18 dígitos. '
                'Banxico tarda hasta 5 días hábiles en activarla; hasta entonces no podrás cobrar.',
          ),
          const _Step(
            number: 3,
            title: 'Crea tu llave (API Key)',
            body: 'En Desarrollador toca "Crear API Key", ponle un nombre y en "Cuenta CoDi" elige la cuenta del paso 2. '
                'Copia la llave en cuanto aparezca: pey la muestra una sola vez.',
            linkLabel: 'Ver cómo crear la llave',
            url: _apiKeyDocsUrl,
          ),
          const _Step(
            number: 4,
            title: 'Pega la llave en ABORDO',
            body: 'Vuelve a Ajustes, entra a "Datos de cobro" y escribe tu CLABE; luego entra a "Conexión con pey", pega la llave y guarda. '
                'Hazlo con el botón de modo en DINERO REAL.',
          ),
          const _Step(
            number: 5,
            title: 'Aviso de pagos (opcional)',
            body: 'Con un aviso (webhook) el pago se confirma al instante. Sin él, ABORDO consulta a pey y también lo confirma, solo que unos segundos después.',
            linkLabel: 'Ver cómo configurar el aviso',
            url: _webhookDocsUrl,
          ),
          if (_showTestAccount) ...[
            const SizedBox(height: 4),
            const _TestAccountCard(),
            const SizedBox(height: 12),
          ],
          _Step(
            number: 6,
            title: 'Comprueba que CoDi quedó activo',
            body: 'En dinero real crearemos un cobro de prueba de \$1 que no se paga y vence solo. No te cuesta nada.',
            last: true,
          ),
          InkButton(label: _result == null ? 'Comprobar ahora' : 'Comprobar otra vez', icon: AppIcons.refresh, loading: _busy, onPressed: _check),
          if (_result != null) ...[
            const SizedBox(height: 14),
            _ResultCard(result: _result!),
          ],
        ],
      ),
    );
  }
}

Future<void> _open(BuildContext context, String url) async {
  final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) showMessage(context, 'No pudimos abrir el enlace. Cópialo y ábrelo en tu navegador: $url', error: true);
}

class _Step extends StatelessWidget {
  const _Step({required this.number, required this.title, required this.body, this.linkLabel, this.url, this.last = false});
  final int number;
  final String title;
  final String body;
  final String? linkLabel;
  final String? url;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final link = linkLabel;
    final target = url;
    return Padding(
      padding: EdgeInsets.only(bottom: last ? 14 : 12),
      child: Semantics(
        container: true,
        label: 'Paso $number. $title. $body',
        child: AppCard(
          shadow: false,
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: CircleAvatar(
                  radius: 14,
                  backgroundColor: context.buttonBg,
                  child: Text('$number', style: text.labelLarge?.copyWith(color: context.buttonFg)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: text.titleMedium),
                    const SizedBox(height: 4),
                    Text(body, style: text.bodyMedium?.copyWith(color: p.muted)),
                    if (link != null && target != null) ...[
                      const SizedBox(height: 10),
                      InkOutlineButton(label: link, icon: AppIcons.arrowRight, onPressed: () => _open(context, target)),
                    ],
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

class _TestAccountCard extends StatelessWidget {
  const _TestAccountCard();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AppCard(
      shadow: false,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(AppIcons.info, size: 20),
            const SizedBox(width: 8),
            Expanded(child: Text('¿Solo estás probando?', style: text.titleMedium)),
          ]),
          const SizedBox(height: 6),
          Text(
            'Mientras Banxico activa tu cuenta, en el paso 2 puedes registrar la cuenta de prueba de pey, que se activa al instante:',
            style: text.bodyMedium,
          ),
          const SizedBox(height: 6),
          SelectableText('CLABE 012180015826225713\nNombre: Ramón Orraca Lascurain', style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text('Ojo: es una cuenta real de otra persona. El dinero que le pagues no se devuelve, así que prueba con montos pequeños.',
              style: text.bodyMedium?.copyWith(color: context.palette.danger)),
        ],
      ),
    );
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.result});
  final CodiCheck result;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final color = result.ready ? p.success : (result.neutral ? p.muted : p.danger);
    final title = result.ready ? 'CoDi activo' : (result.neutral ? 'Sin resultado' : 'Todavía no puedes cobrar con CoDi');
    return Semantics(
      liveRegion: true,
      container: true,
      label: '$title. ${result.message}',
      child: AppCard(
        shadow: false,
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(child: Icon(result.ready ? AppIcons.checkCircle : AppIcons.warningCircle, color: color, size: 26)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: text.titleMedium?.copyWith(color: color)),
                  const SizedBox(height: 4),
                  Text(result.message, style: text.bodyMedium),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
