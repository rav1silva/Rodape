import 'package:flutter/material.dart';

import '../../models/assinatura.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text_styles.dart';
import '../../widgets/checkout_widgets.dart';
import '../../widgets/field_row.dart';
import '../../widgets/rodape_button.dart';

/// 06 · Confirmação.
class AssinaturaConfirmadaScreen extends StatelessWidget {
  const AssinaturaConfirmadaScreen({super.key, required this.assinatura});

  final Assinatura assinatura;

  String get _eyebrow => switch (assinatura.forma) {
    FormaPagamento.pix => 'Pix autorizado',
    FormaPagamento.cartao => 'Cartão aprovado',
  };

  String get _forma => switch (assinatura.forma) {
    FormaPagamento.cartao when assinatura.cartaoFinal != null =>
      'Cartão •••• ${assinatura.cartaoFinal}',
    _ => assinatura.forma.rotulo,
  };

  String get _valorCobranca => formatarReais(assinatura.plano.valor);

  @override
  Widget build(BuildContext context) {
    final emTeste = assinatura.emTeste;

    return Scaffold(
      backgroundColor: AppColors.paper100,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 72, 16, 24),
                children: [
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: FaixaLombadas(),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    _eyebrow.toUpperCase(),
                    style: AppTextStyles.eyebrow(color: AppColors.stampGreen600),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'ASSINATURA ATIVA',
                    style: AppTextStyles.display(fontSize: 40, height: .96),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    emTeste
                        ? 'O app já está liberado. Você só paga a partir de ${formatarDiaMes(assinatura.fimTeste)}.'
                        : 'O app já está liberado até ${formatarData(assinatura.acessoAte)}.',
                    style: AppTextStyles.sans(
                      fontSize: 15,
                      color: AppColors.ink600,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 24),
                  CartaoFicha(
                    sombra: true,
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        FieldRow(
                          label: 'Plano',
                          value: assinatura.plano.anual ? 'Anual' : 'Mensal',
                          valueColor: AppColors.ink900,
                        ),
                        if (emTeste)
                          FieldRow(
                            label: 'Teste até',
                            value: formatarData(assinatura.fimTeste),
                            valueColor: AppColors.ink900,
                          ),
                        FieldRow(
                          label: emTeste ? '1ª cobrança' : 'Próxima cobrança',
                          value:
                              '$_valorCobranca · ${formatarDiaMes(assinatura.proximaCobranca)}',
                          valueColor: AppColors.ink900,
                        ),
                        FieldRow(
                          label: 'Forma',
                          value: _forma,
                          valueColor: AppColors.ink900,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'Cancele quando quiser em Configurações › Assinatura.',
                    style: AppTextStyles.sans(fontSize: 13, color: AppColors.textMuted),
                  ),
                ],
              ),
            ),
            BarraAcaoInferior(
              children: [
                RodapeButton(
                  label: 'Ir para o início',
                  size: RodapeButtonSize.lg,
                  onPressed: () => Navigator.of(context)
                      .pushNamedAndRemoveUntil('/home', (_) => false),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
