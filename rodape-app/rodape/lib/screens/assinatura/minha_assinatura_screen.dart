import 'package:flutter/material.dart';

import '../../models/assinatura.dart';
import '../../services/assinatura_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text_styles.dart';
import '../../widgets/checkout_widgets.dart';
import '../../widgets/field_row.dart';
import '../../widgets/rodape_button.dart';
import '../../widgets/rodape_header.dart';
import '../../widgets/rodape_notification.dart';
import 'checkout_args.dart';

/// Configurações › Assinatura: situação, próxima cobrança e cancelamento.
class MinhaAssinaturaScreen extends StatefulWidget {
  const MinhaAssinaturaScreen({super.key});

  @override
  State<MinhaAssinaturaScreen> createState() => _MinhaAssinaturaScreenState();
}

class _MinhaAssinaturaScreenState extends State<MinhaAssinaturaScreen> {
  bool _carregando = false;
  bool _cancelando = false;

  @override
  void initState() {
    super.initState();
    _atualizar();
  }

  Future<void> _atualizar() async {
    setState(() => _carregando = true);
    try {
      await AssinaturaService.sincronizar();
    } catch (e) {
      debugPrint('[ASSINATURA] Falha ao atualizar: $e');
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  Future<void> _cancelar(Assinatura assinatura) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancelar assinatura?'),
        content: Text(
          'Nada mais será cobrado. O acesso segue até ${formatarData(assinatura.acessoAte)}; depois disso o app fica bloqueado até você assinar de novo.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Manter'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.stampRed600),
            child: const Text('Cancelar assinatura'),
          ),
        ],
      ),
    );
    if (confirmar != true || !mounted) return;

    setState(() => _cancelando = true);
    try {
      await AssinaturaService.cancelar();
      if (!mounted) return;
      RodapeNotification.show(
        context,
        'Assinatura cancelada. Acesso até ${formatarData(assinatura.acessoAte)}.',
        tipo: RodapeNotificationType.informacao,
      );
    } catch (e) {
      if (!mounted) return;
      RodapeNotification.show(
        context,
        e is PagamentoException
            ? e.mensagem
            : 'Não foi possível cancelar agora. Tente de novo.',
        tipo: RodapeNotificationType.erro,
      );
    } finally {
      if (mounted) setState(() => _cancelando = false);
    }
  }

  void _assinarDeNovo() {
    Navigator.of(context).pushNamed(CheckoutRoutes.assinatura, arguments: true);
  }

  (String, Color, Color) _situacao(Assinatura a) => switch (a.status) {
    StatusAssinatura.teste => ('Em teste', AppColors.stateCaminho, AppColors.stateCaminhoBg),
    StatusAssinatura.ativa => ('Ativa', AppColors.stateDisponivel, AppColors.stateDisponivelBg),
    StatusAssinatura.pendente => ('Aguardando pagamento', AppColors.stateReservado, AppColors.stateReservadoBg),
    StatusAssinatura.cancelada => ('Cancelada', AppColors.stampRed600, AppColors.stampRed100),
    StatusAssinatura.pausada => ('Pagamento recusado', AppColors.stampRed600, AppColors.stampRed100),
    StatusAssinatura.expirada => ('Encerrada', AppColors.stateEntregue, AppColors.stateEntregueBg),
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.paper100,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            RodapeHeader(
              eyebrow: 'Conta',
              title: 'Assinatura',
              onBack: () => Navigator.of(context).maybePop(),
            ),
            Expanded(
              child: ValueListenableBuilder<Assinatura?>(
                valueListenable: AssinaturaService.notifier,
                builder: (context, assinatura, _) {
                  if (assinatura == null) {
                    return Center(
                      child: _carregando
                          ? const CircularProgressIndicator(color: AppColors.ink700)
                          : Text(
                              'Nenhuma assinatura nesta conta.',
                              style: AppTextStyles.sans(color: AppColors.textMuted),
                            ),
                    );
                  }
                  return _conteudo(assinatura);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _conteudo(Assinatura a) {
    final (rotulo, cor, fundo) = _situacao(a);
    final podeCancelar =
        a.status == StatusAssinatura.teste || a.status == StatusAssinatura.ativa;
    final forma = a.forma == FormaPagamento.cartao && a.cartaoFinal != null
        ? 'Cartão •••• ${a.cartaoFinal}'
        : a.forma.rotulo;
    final valor = '${formatarReais(a.plano.valor)}/${sufixoCiclo(a.plano)}';

    return Column(
      children: [
        Expanded(
          child: RefreshIndicator(
            color: AppColors.ink900,
            onRefresh: _atualizar,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: fundo,
                      borderRadius: BorderRadius.circular(2),
                    ),
                    child: Text(
                      rotulo.toUpperCase(),
                      style: AppTextStyles.mono(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: cor,
                        letterSpacing: 1.4,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  a.plano.nome.toUpperCase(),
                  style: AppTextStyles.display(fontSize: 30),
                ),
                const SizedBox(height: 16),
                CartaoFicha(
                  sombra: true,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      FieldRow(label: 'Valor', value: valor, valueColor: AppColors.ink900),
                      if (a.fimTeste != null)
                        FieldRow(
                          label: 'Teste até',
                          value: formatarData(a.fimTeste),
                          valueColor: AppColors.ink900,
                        ),
                      FieldRow(
                        label: 'Acesso até',
                        value: formatarData(a.acessoAte),
                        valueColor: AppColors.ink900,
                      ),
                      FieldRow(
                        label: 'Próxima cobrança',
                        value: a.proximaCobranca == null
                            ? 'nenhuma'
                            : formatarData(a.proximaCobranca),
                        valueColor: AppColors.ink900,
                      ),
                      FieldRow(label: 'Forma', value: forma, valueColor: AppColors.ink900),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                NotaInfo(
                  podeCancelar
                      ? 'Ao cancelar, nada mais é cobrado e o acesso segue até o fim do período atual.'
                      : a.status == StatusAssinatura.cancelada
                      ? 'Sem renovação. O app fica bloqueado depois de ${formatarData(a.acessoAte)}.'
                      : 'Assine de novo para voltar a usar o app.',
                ),
              ],
            ),
          ),
        ),
        BarraAcaoInferior(
          children: [
            if (podeCancelar)
              RodapeButton(
                label: _cancelando ? 'Cancelando…' : 'Cancelar assinatura',
                variant: RodapeButtonVariant.quiet,
                onPressed: _cancelando ? null : () => _cancelar(a),
              )
            else
              RodapeButton(
                label: 'Assinar de novo',
                variant: RodapeButtonVariant.accent,
                size: RodapeButtonSize.lg,
                onPressed: _assinarDeNovo,
              ),
          ],
        ),
      ],
    );
  }
}
