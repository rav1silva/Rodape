import 'package:flutter/material.dart';

import '../../helpers/input_formatters.dart';
import '../../models/assinatura.dart';
import '../../services/assinatura_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text_styles.dart';
import '../../widgets/checkout_widgets.dart';
import '../../widgets/field_row.dart';
import '../../widgets/rodape_button.dart';
import '../../widgets/rodape_header.dart';
import '../../widgets/rodape_text_field.dart';
import 'checkout_args.dart';

/// 04 · Cartão de crédito.
///
/// Os dados digitados viram um `card_token` (ver
/// `PagamentoGateway.tokenizarCartao`) e não são guardados.
class CartaoScreen extends StatefulWidget {
  const CartaoScreen({super.key, required this.args});

  final CheckoutArgs args;

  @override
  State<CartaoScreen> createState() => _CartaoScreenState();
}

class _CartaoScreenState extends State<CartaoScreen> {
  final _numero = TextEditingController();
  final _nome = TextEditingController();
  final _validade = TextEditingController();
  final _cvv = TextEditingController();
  final _cpf = TextEditingController();

  final _erros = <String, String?>{};
  String? _erroGeral;
  bool _enviando = false;
  String? _bandeira;

  PlanoAssinatura get _plano => widget.args.plano;

  @override
  void dispose() {
    for (final c in [_numero, _nome, _validade, _cvv, _cpf]) {
      c.dispose();
    }
    super.dispose();
  }

  void _limparErro(String campo) {
    if (_erros[campo] != null || _erroGeral != null) {
      setState(() {
        _erros[campo] = null;
        _erroGeral = null;
      });
    }
  }

  DadosCartao? _validar() {
    final numero = ValidadoresCartao.digitos(_numero.text);
    final cvv = ValidadoresCartao.digitos(_cvv.text);
    final cpf = ValidadoresCartao.digitos(_cpf.text);
    final validade = ValidadoresCartao.validade(_validade.text);
    final cvvEsperado = _bandeira == 'amex' ? 4 : 3;

    _erros
      ..clear()
      ..['numero'] = ValidadoresCartao.numeroValido(numero)
          ? null
          : 'Número do cartão incorreto. Confira os dígitos.'
      ..['nome'] = _nome.text.trim().length < 2
          ? 'Escreva o nome como está no cartão.'
          : null
      ..['validade'] = validade == null ? 'Use MM/AA de um cartão no prazo.' : null
      ..['cvv'] = cvv.length == cvvEsperado ? null : '$cvvEsperado dígitos do verso.'
      ..['cpf'] = ValidadoresCartao.cpfValido(cpf)
          ? null
          : 'CPF do titular incorreto. Confira os 11 dígitos.';

    if (_erros.values.any((e) => e != null)) return null;

    return DadosCartao(
      numero: numero,
      nomeImpresso: _nome.text.trim().toUpperCase(),
      mesValidade: validade!.$1,
      anoValidade: validade.$2,
      cvv: cvv,
      cpf: cpf,
    );
  }

  Future<void> _assinar() async {
    FocusScope.of(context).unfocus();
    final dados = _validar();
    setState(() => _erroGeral = null);
    if (dados == null) return;

    setState(() => _enviando = true);
    try {
      final assinatura = await AssinaturaService.assinarComCartao(
        plano: _plano,
        dados: dados,
      );
      if (!mounted) return;
      Navigator.of(context).pushNamedAndRemoveUntil(
        CheckoutRoutes.confirmada,
        (_) => false,
        arguments: assinatura,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _erroGeral = e is PagamentoException
            ? e.mensagem
            : 'Não foi possível concluir o pagamento. Tente de novo.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final comTeste = AssinaturaService.testeDisponivel;
    final inicio = DateTime.now().add(Duration(days: _plano.diasTeste));
    final resumo = comTeste
        ? 'Hoje ${formatarReais(0)} · a partir de ${formatarDiaMes(inicio)}'
        : 'Cobrado hoje';

    return Scaffold(
      backgroundColor: AppColors.paper100,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            RodapeHeader(
              eyebrow: 'Pagamento',
              title: 'Cartão de crédito',
              onBack: _enviando ? null : () => Navigator.of(context).maybePop(),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                children: [
                  RodapeTextField(
                    label: 'Número do cartão',
                    hintText: '0000 0000 0000 0000',
                    controller: _numero,
                    mono: true,
                    enabled: !_enviando,
                    keyboardType: TextInputType.number,
                    inputFormatters: [MaskedDigitsFormatter.cartao],
                    errorText: _erros['numero'],
                    suffixIcon: _IconeBandeira(_bandeira),
                    onChanged: (v) {
                      final b = bandeiraDoNumero(ValidadoresCartao.digitos(v));
                      if (b != _bandeira) setState(() => _bandeira = b);
                      _limparErro('numero');
                    },
                  ),
                  const SizedBox(height: 14),
                  RodapeTextField(
                    label: 'Nome impresso',
                    hintText: 'Como está no cartão',
                    controller: _nome,
                    enabled: !_enviando,
                    textCapitalization: TextCapitalization.characters,
                    errorText: _erros['nome'],
                    onChanged: (_) => _limparErro('nome'),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: RodapeTextField(
                          label: 'Validade',
                          hintText: 'MM/AA',
                          controller: _validade,
                          mono: true,
                          enabled: !_enviando,
                          keyboardType: TextInputType.number,
                          inputFormatters: [MaskedDigitsFormatter.validade],
                          errorText: _erros['validade'],
                          onChanged: (_) => _limparErro('validade'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: RodapeTextField(
                          label: 'CVV',
                          hintText: _bandeira == 'amex' ? '0000' : '000',
                          controller: _cvv,
                          mono: true,
                          enabled: !_enviando,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            DigitsOnlyFormatter(maxLength: _bandeira == 'amex' ? 4 : 3),
                          ],
                          errorText: _erros['cvv'],
                          onChanged: (_) => _limparErro('cvv'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  RodapeTextField(
                    label: 'CPF do titular',
                    hintText: '000.000.000-00',
                    controller: _cpf,
                    mono: true,
                    enabled: !_enviando,
                    keyboardType: TextInputType.number,
                    inputFormatters: [MaskedDigitsFormatter.cpf],
                    errorText: _erros['cpf'],
                    onChanged: (_) => _limparErro('cpf'),
                  ),
                  if (_erroGeral != null) ...[
                    const SizedBox(height: 16),
                    AvisoErro(_erroGeral!),
                  ],
                  const SizedBox(height: 20),
                  const NotaInfo(
                    'Os dados do cartão vão direto para o Mercado Pago e não ficam salvos no Rodapé.',
                  ),
                ],
              ),
            ),
            BarraAcaoInferior(
              children: [
                FieldRow(
                  label: resumo,
                  value: '${formatarReais(_plano.valor)}/${sufixoCiclo(_plano)}',
                  valueColor: AppColors.ink900,
                ),
                const SizedBox(height: 8),
                RodapeButton(
                  label: _enviando ? 'Processando…' : 'Assinar com cartão',
                  size: RodapeButtonSize.lg,
                  onPressed: _enviando ? null : _assinar,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _IconeBandeira extends StatelessWidget {
  const _IconeBandeira(this.bandeira);

  final String? bandeira;

  @override
  Widget build(BuildContext context) {
    final rotulo = switch (bandeira) {
      'visa' => 'VISA',
      'master' => 'MASTER',
      'elo' => 'ELO',
      'amex' => 'AMEX',
      _ => null,
    };

    return Padding(
      padding: const EdgeInsets.only(right: 12),
      child: rotulo == null
          ? const Icon(Icons.credit_card, size: 20, color: AppColors.paperGray500)
          : Center(
              widthFactor: 1,
              child: Text(
                rotulo,
                style: AppTextStyles.mono(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppColors.stampBlue600,
                  letterSpacing: 1,
                ),
              ),
            ),
    );
  }
}
