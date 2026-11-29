import 'package:flutter/material.dart';

import '../../helpers/auth_helper.dart';
import '../../models/assinatura.dart';
import '../../services/assinatura_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text_styles.dart';
import '../../widgets/checkout_widgets.dart';
import '../../widgets/rodape_button.dart';
import '../../widgets/rodape_notification.dart';
import '../../widgets/section_label.dart';
import 'checkout_args.dart';

/// 01 · Assinatura — escolha do plano.
///
/// Aparece no lugar da Home sempre que a pessoa não tem teste nem
/// assinatura em dia (ver `AssinaturaGate`). Também pode ser aberta a
/// partir de "Minha assinatura" para assinar de novo ([podeVoltar]).
class AssinaturaScreen extends StatefulWidget {
  const AssinaturaScreen({super.key, this.podeVoltar = false});

  final bool podeVoltar;

  @override
  State<AssinaturaScreen> createState() => _AssinaturaScreenState();
}

class _AssinaturaScreenState extends State<AssinaturaScreen> {
  PlanoAssinatura _plano = PlanoAssinatura.mensal;
  bool _verificando = false;

  bool get _comTeste => AssinaturaService.testeDisponivel;

  DateTime get _fimTeste =>
      DateTime.now().add(Duration(days: _plano.diasTeste));

  /// O que o acesso libera — uma lombada de cor por item.
  static const _beneficios = [
    (AppColors.spineMustard, 'Cadastre os livros da sua estante'),
    (AppColors.spineMustard, 'Peça exemplares de leitores perto de você'),
    (AppColors.spineMustard, 'Ganhe crédito a cada livro que entregar'),
    (AppColors.spineMustard, 'Veja por quantas mãos cada livro passou'),
  ];

  void _continuar() {
    Navigator.of(context).pushNamed(
      CheckoutRoutes.pagamento,
      arguments: CheckoutArgs(plano: _plano),
    );
  }

  Future<void> _verificar() async {
    setState(() => _verificando = true);
    try {
      await AssinaturaService.sincronizar();
      if (!mounted) return;

      if (AssinaturaService.acessoLiberado) {
        Navigator.of(context).pushNamedAndRemoveUntil('/home', (_) => false);
      } else {
        RodapeNotification.show(
          context,
          'Nenhuma assinatura ativa nesta conta.',
          tipo: RodapeNotificationType.aviso,
        );
      }
    } catch (e) {
      if (!mounted) return;
      RodapeNotification.show(
        context,
        e is PagamentoException
            ? e.mensagem
            : 'Não foi possível verificar agora. Tente de novo.',
        tipo: RodapeNotificationType.erro,
      );
    } finally {
      if (mounted) setState(() => _verificando = false);
    }
  }

  Future<void> _sair() async {
    await AuthHelper.logout();
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true)
        .pushNamedAndRemoveUntil('/', (_) => false);
  }

  /// Quanto o anual economiza frente a 12 mensalidades.
  int get _descontoAnual {
    const anual = PlanoAssinatura.anualPlano;
    final dozeMeses = PlanoAssinatura.mensal.valor * 12;
    return ((1 - anual.valor / dozeMeses) * 100).round();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.paper100,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(16, widget.podeVoltar ? 4 : 24, 16, 20),
                children: [
                  if (widget.podeVoltar)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: IconButton(
                        tooltip: 'Voltar',
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Icons.arrow_back, color: AppColors.ink900),
                      ),
                    ),
                  const _Logo(),
                  const SizedBox(height: 20),
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: FaixaLombadas(),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    (_comTeste ? 'Rodapé assinante' : 'Seu acesso terminou')
                        .toUpperCase(),
                    style: AppTextStyles.eyebrow(
                      color: _comTeste
                          ? AppColors.stampGreen600
                          : AppColors.stampRed600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _comTeste ? '1 MÊS SEM CUSTO' : 'ASSINE O RODAPÉ',
                    style: AppTextStyles.display(fontSize: 40, height: .96),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _comTeste
                        ? 'Você testa por ${_plano.diasTeste} dias. Se cancelar antes de ${formatarDiaMes(_fimTeste)}, nada é cobrado.'
                        : 'O mês grátis desta conta já foi usado. Assine para voltar à sua estante e às rodas.',
                    style: AppTextStyles.sans(
                      fontSize: 15,
                      color: AppColors.ink600,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 20),
                  for (final (cor, texto) in _beneficios) _Beneficio(cor: cor, texto: texto),
                  const SizedBox(height: 24),
                  const SectionLabel(label: 'Escolha o plano'),
                  const SizedBox(height: 8),
                  for (final plano in PlanoAssinatura.todos) ...[
                    _CartaoPlano(
                      plano: plano,
                      cor: plano.anual ? AppColors.spineOrange : AppColors.spineTeal,
                      selo: plano.anual ? '−$_descontoAnual%' : null,
                      selecionado: plano.id == _plano.id,
                      subtitulo: plano.anual
                          ? 'equivale a ${formatarReais(plano.valorMensalEquivalente)}/mês'
                          : _comTeste
                          ? 'a partir de ${formatarDiaMes(DateTime.now().add(Duration(days: plano.diasTeste)))}'
                          : 'cobrado hoje',
                      onTap: () => setState(() => _plano = plano),
                    ),
                    const SizedBox(height: 8),
                  ],
                ],
              ),
            ),
            BarraAcaoInferior(
              children: [
                RodapeButton(
                  label: _comTeste ? 'Começar teste grátis' : 'Assinar',
                  variant: RodapeButtonVariant.accent,
                  size: RodapeButtonSize.lg,
                  onPressed: _verificando ? null : _continuar,
                ),
                if (!widget.podeVoltar) ...[
                  const SizedBox(height: 6),
                  
                  TextButton(
                    onPressed: _verificando ? null : _sair,
                    child: Text(
                      'SAIR DA CONTA',
                      style: AppTextStyles.mono(
                        fontSize: 11,
                        color: AppColors.textMuted,
                        letterSpacing: 1,
                      ),
                    ),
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

/// Logo (lombadas) recortado nas bordas transparentes do PNG.
class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: ClipRect(
        child: Align(
          widthFactor: .64,
          heightFactor: .48,

        ),
      ),
    );
  }
}

class _Beneficio extends StatelessWidget {
  const _Beneficio({required this.cor, required this.texto});

  final Color cor;
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Container(width: 6, height: 20, color: cor),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              texto,
              style: AppTextStyles.sans(fontSize: 14, color: AppColors.ink800),
            ),
          ),
        ],
      ),
    );
  }
}

class _CartaoPlano extends StatelessWidget {
  const _CartaoPlano({
    required this.plano,
    required this.cor,
    required this.selecionado,
    required this.subtitulo,
    required this.onTap,
    this.selo,
  });

  final PlanoAssinatura plano;
  final Color cor;
  final bool selecionado;
  final String subtitulo;
  final String? selo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selecionado,
      child: CartaoFicha(
        destacado: selecionado,
        padding: EdgeInsets.zero,
        onTap: onTap,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Lombada do plano.
              Container(width: 8, color: cor),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    plano.nome.toUpperCase(),
                                    style: AppTextStyles.display(fontSize: 18, height: 1),
                                  ),
                                ),
                                if (selo != null) ...[
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.spineMustard,
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                    child: Text(
                                      selo!,
                                      style: AppTextStyles.mono(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.ink900,
                                        letterSpacing: .4,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              subtitulo,
                              style: AppTextStyles.mono(
                                fontSize: 12,
                                letterSpacing: 0,
                                color: plano.anual
                                    ? AppColors.stampGreen600
                                    : AppColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${formatarReais(plano.valor)}/${plano.anual ? 'ano' : 'mês'}',
                        style: AppTextStyles.mono(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
