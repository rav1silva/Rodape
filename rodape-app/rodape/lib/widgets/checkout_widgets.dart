import 'package:flutter/material.dart';

import '../extensions/datetime_extensions.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';

/// Peças compartilhadas pelas telas de assinatura/checkout.

/// `R$ 14,90`.
String formatarReais(double valor) {
  final partes = valor.toStringAsFixed(2).split('.');
  final inteiro = partes[0].replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => '.',
  );
  return 'R\$ $inteiro,${partes[1]}';
}

String formatarData(DateTime? d) => d == null ? '—' : d.toDate();

String formatarDiaMes(DateTime? d) => d == null ? '—' : d.toSimplifiedDate();

/// Barra de ação inferior: papel claro com traço contínuo no topo.
class BarraAcaoInferior extends StatelessWidget {
  const BarraAcaoInferior({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        color: AppColors.surfaceCard,
        border: Border(top: BorderSide(color: AppColors.borderHairline)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    );
  }
}

/// Card de papel. [destacado] = traço de tinta 2px + deslocamento sólido
/// (usado no item escolhido / card principal da tela).
class CartaoFicha extends StatelessWidget {
  const CartaoFicha({
    super.key,
    required this.child,
    this.destacado = false,
    this.sombra = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    this.onTap,
  });

  final Widget child;
  final bool destacado;
  final bool sombra;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final card = AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      curve: const Cubic(.2, .7, .3, 1),
      padding: padding,
      decoration: BoxDecoration(
        color: AppColors.surfaceCard,
        borderRadius: BorderRadius.circular(3),
        border: Border.all(
          color: destacado ? AppColors.ink900 : AppColors.borderHairline,
          width: destacado ? 2 : 1,
        ),
        boxShadow: destacado || sombra
            ? const [
                BoxShadow(color: AppColors.shadowStamped, offset: Offset(2, 2)),
              ]
            : null,
      ),
      child: child,
    );

    if (onTap == null) return card;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: card,
    );
  }
}

/// Opção de forma de pagamento (tela 02).
class OpcaoPagamento extends StatelessWidget {
  const OpcaoPagamento({
    super.key,
    required this.icone,
    required this.corIcone,
    required this.corFundoIcone,
    required this.titulo,
    required this.descricao,
    required this.selecionada,
    required this.onTap,
    this.habilitada = true,
  });

  final IconData icone;
  final Color corIcone;
  final Color corFundoIcone;
  final String titulo;
  final String descricao;
  final bool selecionada;
  final bool habilitada;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selecionada,
      enabled: habilitada,
      child: Opacity(
        opacity: habilitada ? 1 : 0.55,
        child: CartaoFicha(
          destacado: selecionada,
          padding: const EdgeInsets.all(14),
          onTap: habilitada ? onTap : null,
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: corFundoIcone,
                  borderRadius: BorderRadius.circular(2),
                ),
                child: Icon(icone, size: 20, color: corIcone),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      titulo.toUpperCase(),
                      style: AppTextStyles.display(fontSize: 18, height: 1),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      descricao,
                      style: AppTextStyles.sans(
                        fontSize: 13,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                selecionada
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                size: 20,
                color: selecionada ? AppColors.ink900 : AppColors.paperGray400,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Faixa de lombadas (tela de confirmação).
class FaixaLombadas extends StatelessWidget {
  const FaixaLombadas({super.key, this.largura = 160});

  final double largura;

  @override
  Widget build(BuildContext context) {
    const pesos = [3, 2, 2, 2, 2];
    const cores = [
      AppColors.spineWine,
      AppColors.spineTeal,
      AppColors.spineOlive,
      AppColors.spineMustard,
      AppColors.spineOrange,
    ];
    return SizedBox(
      width: largura,
      height: 10,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < pesos.length; i++)
            Expanded(flex: pesos[i], child: ColoredBox(color: cores[i])),
        ],
      ),
    );
  }
}

/// Mensagem de erro inline (papel vermelho claro).
class AvisoErro extends StatelessWidget {
  const AvisoErro(this.mensagem, {super.key});

  final String mensagem;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.stampRed100,
        borderRadius: BorderRadius.circular(2),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline, size: 16, color: AppColors.stampRed600),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              mensagem,
              style: AppTextStyles.sans(fontSize: 13, color: AppColors.stampRed700),
            ),
          ),
        ],
      ),
    );
  }
}

/// Nota de rodapé com ícone de informação.
class NotaInfo extends StatelessWidget {
  const NotaInfo(this.texto, {super.key});

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 1),
          child: Icon(Icons.info_outline, size: 16, color: AppColors.textMuted),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            texto,
            style: AppTextStyles.sans(fontSize: 13, color: AppColors.textMuted),
          ),
        ),
      ],
    );
  }
}
