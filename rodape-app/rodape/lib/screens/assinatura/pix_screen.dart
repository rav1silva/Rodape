import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/assinatura.dart';
import '../../services/assinatura_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text_styles.dart';
import '../../widgets/checkout_widgets.dart';
import '../../widgets/dashed_divider.dart';
import '../../widgets/rodape_button.dart';
import '../../widgets/rodape_header.dart';
import '../../widgets/rodape_notification.dart';
import '../../widgets/section_label.dart';
import 'checkout_args.dart';

/// 03 · Pix Automático.
///
/// Gera a autorização ao abrir e reconsulta a assinatura a cada
/// [_intervaloConsulta] — no Mercado Pago real a confirmação chega ao
/// backend por webhook; o app só precisa perguntar de novo.
class PixScreen extends StatefulWidget {
  const PixScreen({super.key, required this.args});

  final CheckoutArgs args;

  @override
  State<PixScreen> createState() => _PixScreenState();
}

class _PixScreenState extends State<PixScreen> with WidgetsBindingObserver {
  static const _intervaloConsulta = Duration(seconds: 4);

  AutorizacaoPix? _pix;
  String? _erro;
  bool _gerando = true;
  bool _consultando = false;
  bool _confirmando = false;
  bool _concluido = false;

  Timer? _relogio;
  Timer? _consulta;
  Duration _restante = Duration.zero;

  PlanoAssinatura get _plano => widget.args.plano;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _gerar();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _relogio?.cancel();
    _consulta?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Voltou do app do banco: confere na hora.
    if (state == AppLifecycleState.resumed) _consultar();
  }

  Future<void> _gerar() async {
    _relogio?.cancel();
    _consulta?.cancel();
    setState(() {
      _gerando = true;
      _erro = null;
    });

    try {
      final pix = await AssinaturaService.iniciarPix(_plano);
      if (!mounted) return;
      setState(() {
        _pix = pix;
        _gerando = false;
        _restante = pix.expiraEm.difference(DateTime.now());
      });
      _relogio = Timer.periodic(const Duration(seconds: 1), (_) => _tique());
      _consulta = Timer.periodic(_intervaloConsulta, (_) => _consultar());
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _gerando = false;
        _erro = e is PagamentoException
            ? e.mensagem
            : 'Não foi possível gerar o código Pix. Tente de novo.';
      });
    }
  }

  void _tique() {
    final pix = _pix;
    if (pix == null) return;
    final restante = pix.expiraEm.difference(DateTime.now());
    setState(() => _restante = restante.isNegative ? Duration.zero : restante);
    if (restante <= Duration.zero) {
      _relogio?.cancel();
      _consulta?.cancel();
    }
  }

  bool get _expirado => _pix != null && _restante <= Duration.zero;

  /// Devolve `true` se a autorização já foi confirmada.
  Future<bool> _consultar() async {
    final pix = _pix;
    if (pix == null || _consultando || _concluido) return false;
    _consultando = true;
    try {
      final assinatura = await AssinaturaService.sincronizar();
      if (!mounted) return false;
      if (assinatura != null &&
          assinatura.id == pix.assinaturaId &&
          assinatura.acessoLiberado()) {
        _concluir(assinatura);
        return true;
      }
    } catch (e) {
      debugPrint('[PIX] Falha ao consultar autorização: $e');
    } finally {
      _consultando = false;
    }
    return false;
  }

  void _concluir(Assinatura assinatura) {
    if (_concluido) return;
    _concluido = true;
    _relogio?.cancel();
    _consulta?.cancel();
    Navigator.of(context).pushNamedAndRemoveUntil(
      CheckoutRoutes.confirmada,
      (_) => false,
      arguments: assinatura,
    );
  }

  Future<void> _copiar() async {
    final pix = _pix;
    if (pix == null) return;
    await Clipboard.setData(ClipboardData(text: pix.copiaECola));
    if (!mounted) return;
    RodapeNotification.show(
      context,
      'Código Pix copiado. Cole no app do seu banco.',
      tipo: RodapeNotificationType.informacao,
    );
  }

  /// Confirma a autorização do Pix e, se aceita, ativa a assinatura.
  Future<void> _jaAutorizei() async {
    final pix = _pix;
    if (pix == null || _confirmando || _concluido) return;
    setState(() => _confirmando = true);
    try {
      final assinatura = await AssinaturaService.confirmarPix(pix.assinaturaId);
      if (!mounted) return;
      if (assinatura != null &&
          assinatura.id == pix.assinaturaId &&
          assinatura.acessoLiberado()) {
        _concluir(assinatura);
        return;
      }
      RodapeNotification.show(
        context,
        'O banco ainda não confirmou. Esta tela atualiza sozinha.',
        tipo: RodapeNotificationType.aviso,
      );
    } catch (e) {
      if (!mounted) return;
      RodapeNotification.show(
        context,
        e is PagamentoException
            ? e.mensagem
            : 'Não foi possível confirmar agora. Tente de novo.',
        tipo: RodapeNotificationType.erro,
      );
    } finally {
      if (mounted && !_concluido) setState(() => _confirmando = false);
    }
  }

  String _formatarRestante(Duration d) {
    String dois(int n) => n.toString().padLeft(2, '0');
    return '${d.inDays}d ${dois(d.inHours % 24)}:${dois(d.inMinutes % 60)}:${dois(d.inSeconds % 60)}';
  }

  @override
  Widget build(BuildContext context) {
    final comTeste = AssinaturaService.testeDisponivel;
    final primeiraCobranca = comTeste
        ? DateTime.now().add(Duration(days: _plano.diasTeste))
        : DateTime.now();

    final passos = [
      'Abra o app do seu banco e escaneie ou cole o código.',
      'Autorize cobranças de até ${formatarReais(_plano.valor)} por ${sufixoCiclo(_plano)}.',
      comTeste
          ? 'Hoje não há cobrança. A primeira é em ${formatarDiaMes(primeiraCobranca)}.'
          : 'A primeira cobrança é feita na autorização.',
    ];

    return Scaffold(
      backgroundColor: AppColors.paper100,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            RodapeHeader(
              eyebrow: 'Pagamento',
              title: 'Autorizar Pix',
              onBack: () => Navigator.of(context).maybePop(),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                children: [
                  if (_erro != null) ...[
                    AvisoErro(_erro!),
                    const SizedBox(height: 16),
                  ],
                  CartaoFicha(
                    sombra: true,
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        _QrCode(
                          base64: _pix?.qrCodeBase64,
                          carregando: _gerando,
                          expirado: _expirado,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          _expirado ? 'CÓDIGO EXPIRADO' : 'EXPIRA EM',
                          style: AppTextStyles.eyebrow(),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _pix == null ? '—' : _formatarRestante(_restante),
                          style: AppTextStyles.mono(
                            fontSize: 22,
                            fontWeight: FontWeight.w600,
                            color: AppColors.stampRed600,
                            letterSpacing: 0,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  const SectionLabel(label: 'Pix copia e cola'),
                  const SizedBox(height: 8),
                  InkWell(
                    onTap: _pix == null || _expirado ? null : _copiar,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceCard,
                        border: Border.all(color: AppColors.borderHairline),
                        borderRadius: BorderRadius.circular(2),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              _pix?.copiaECola ?? 'Gerando código…',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.mono(
                                fontSize: 13,
                                color: AppColors.stampBlue600,
                                letterSpacing: 0,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Icon(Icons.copy, size: 17, color: AppColors.stampBlue600),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Container(
                    decoration: const BoxDecoration(
                      border: Border(top: BorderSide(color: AppColors.borderHairline)),
                    ),
                    child: Column(
                      children: [
                        for (var i = 0; i < passos.length; i++) ...[
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  (i + 1).toString().padLeft(2, '0'),
                                  style: AppTextStyles.mono(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.spineTeal,
                                    letterSpacing: 0,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    passos[i],
                                    style: AppTextStyles.sans(fontSize: 14, height: 1.4),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const DashedDivider(),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            BarraAcaoInferior(
              children: [
                if (_expirado || (_pix == null && !_gerando))
                  RodapeButton(
                    label: 'Gerar novo código',
                    size: RodapeButtonSize.lg,
                    icon: Icons.refresh,
                    onPressed: _gerar,
                  )
                else ...[
                  RodapeButton(
                    label: 'Copiar código Pix',
                    size: RodapeButtonSize.lg,
                    icon: Icons.copy,
                    onPressed: _pix == null ? null : _copiar,
                  ),
                  const SizedBox(height: 8),
                  RodapeButton(
                    label: _confirmando ? 'Confirmando…' : 'Já autorizei no banco',
                    variant: RodapeButtonVariant.quiet,
                    onPressed: _pix == null || _confirmando ? null : _jaAutorizei,
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _QrCode extends StatelessWidget {
  const _QrCode({
    required this.base64,
    required this.carregando,
    required this.expirado,
  });

  final String? base64;
  final bool carregando;
  final bool expirado;

  @override
  Widget build(BuildContext context) {
    Widget conteudo;
    if (carregando) {
      conteudo = const SizedBox(
        width: 22,
        height: 22,
        child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.ink700),
      );
    } else if (base64 != null && base64!.isNotEmpty) {
      conteudo = Image.memory(
        base64Decode(base64!),
        width: 200,
        height: 200,
        gaplessPlayback: true,
        semanticLabel: 'QR code Pix',
      );
    } else {
      conteudo = Text('QR CODE PIX', style: AppTextStyles.eyebrow());
    }

    return Opacity(
      opacity: expirado ? .35 : 1,
      child: Container(
        width: 220,
        height: 220,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AppColors.paper100,
          border: Border.all(color: AppColors.paperGray500),
        ),
        child: conteudo,
      ),
    );
  }
}
