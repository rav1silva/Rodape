import 'package:flutter/material.dart';

import '../../models/assinatura.dart';
import '../../services/assinatura_service.dart';
import '../../theme/app_colors.dart';
import '../../widgets/checkout_widgets.dart';
import '../../widgets/field_row.dart';
import '../../widgets/rodape_button.dart';
import '../../widgets/rodape_header.dart';
import '../../widgets/section_label.dart';
import 'checkout_args.dart';

/// 02 · Forma de pagamento.
class FormaPagamentoScreen extends StatefulWidget {
  const FormaPagamentoScreen({super.key, required this.args});

  final CheckoutArgs args;

  @override
  State<FormaPagamentoScreen> createState() => _FormaPagamentoScreenState();
}

class _FormaPagamentoScreenState extends State<FormaPagamentoScreen> {
  FormaPagamento _forma = FormaPagamento.pix;

  PlanoAssinatura get _plano => widget.args.plano;
  bool get _comTeste => AssinaturaService.testeDisponivel;

  DateTime get _fimTeste =>
      DateTime.now().add(Duration(days: _plano.diasTeste));

  void _continuar() {
    Navigator.of(context).pushNamed(
      _forma == FormaPagamento.pix ? CheckoutRoutes.pix : CheckoutRoutes.cartao,
      arguments: CheckoutArgs(plano: _plano),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ciclo = sufixoCiclo(_plano);

    return Scaffold(
      backgroundColor: AppColors.paper100,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            RodapeHeader(
              eyebrow: _plano.nome,
              title: 'Pagamento',
              onBack: () => Navigator.of(context).maybePop(),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                children: [
                  CartaoFicha(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    child: Column(
                      children: [
                        FieldRow(
                          label: 'Hoje',
                          value: formatarReais(_comTeste ? 0 : _plano.valor),
                          valueColor: AppColors.ink900,
                        ),
                        if (_comTeste)
                          FieldRow(
                            label: 'Teste até',
                            value: formatarData(_fimTeste),
                            valueColor: AppColors.ink900,
                          ),
                        FieldRow(
                          label: 'Depois',
                          value: '${formatarReais(_plano.valor)}/$ciclo',
                          valueColor: AppColors.ink900,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  const SectionLabel(label: 'Como você vai pagar'),
                  const SizedBox(height: 8),
                  OpcaoPagamento(
                    icone: Icons.qr_code_2,
                    corFundoIcone: AppColors.spineTeal,
                    corIcone: AppColors.paper100,
                    titulo: 'Pix Automático',
                    descricao: _plano.anual
                        ? 'Autoriza uma vez no banco. Cobra uma vez por ano.'
                        : 'Autoriza uma vez no banco. Cobra todo dia ${(_comTeste ? _fimTeste : DateTime.now()).day}.',
                    selecionada: _forma == FormaPagamento.pix,
                    onTap: () => setState(() => _forma = FormaPagamento.pix),
                  ),
                  const SizedBox(height: 8),
                  OpcaoPagamento(
                    icone: Icons.credit_card,
                    corFundoIcone: AppColors.spineMustard,
                    corIcone: AppColors.ink900,
                    titulo: 'Cartão de crédito',
                    descricao: 'Visa, Mastercard, Elo.',
                    selecionada: _forma == FormaPagamento.cartao,
                    onTap: () => setState(() => _forma = FormaPagamento.cartao),
                  ),
                  const SizedBox(height: 24),
                  const NotaInfo(
                    'Cancele em Configurações › Assinatura. O acesso segue até o fim do período pago.',
                  ),
                ],
              ),
            ),
            BarraAcaoInferior(
              children: [
                RodapeButton(
                  label: _forma == FormaPagamento.pix
                      ? 'Continuar com Pix'
                      : 'Continuar com cartão',
                  size: RodapeButtonSize.lg,
                  icon: Icons.arrow_forward,
                  onPressed: _continuar,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
