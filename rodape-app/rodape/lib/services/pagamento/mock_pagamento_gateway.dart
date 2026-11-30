import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/input_formatters.dart' show bandeiraDoNumero;
import '../../models/assinatura.dart';
import 'pagamento_gateway.dart';

/// Gateway simulado: faz o papel do Mercado Pago + backend de assinaturas,
/// guardando o "estado do servidor" no SharedPreferences do aparelho.
///
/// Regras de teste (espelham os titulares de teste do Mercado Pago):
/// - nome impresso `OTHE` → cartão recusado;
/// - nome impresso `FUND` → saldo insuficiente;
/// - nome impresso `CALL` → banco pede autorização;
/// - qualquer outro nome → aprovado.
/// O Pix Automático fica pendente até a pessoa tocar em "Já autorizei no
/// banco" ([confirmarPix]), que simula a confirmação do banco.
class MockPagamentoGateway implements PagamentoGateway {
  static const _latencia = Duration(milliseconds: 900);
  static const _validadePix = Duration(minutes: 30);

  static String _chaveAssinatura(String uid) => 'mock_mp_assinatura_$uid';
  static String _chaveTesteUsado(String uid) => 'mock_mp_teste_usado_$uid';

  /// Pix gerado e ainda não autorizado fica separado da assinatura atual:
  /// abandonar o Pix não pode tirar o acesso de quem ainda tem dias pagos.
  static String _chavePixPendente(String uid) => 'mock_mp_pix_pendente_$uid';

  final _random = Random();

  String _id(String prefixo) {
    final n = List.generate(12, (_) => _random.nextInt(16).toRadixString(16));
    return '$prefixo-${n.join()}';
  }

  // ---------------------------------------------------------------------
  // "Servidor"
  // ---------------------------------------------------------------------

  Future<Map<String, dynamic>?> _lerJson(String chave) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(chave);
    if (raw == null) return null;
    try {
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return null;
    }
  }

  Future<void> _salvar(String uid, Assinatura assinatura) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_chaveAssinatura(uid), jsonEncode(assinatura.toMap()));
  }

  Future<void> _removerPixPendente(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_chavePixPendente(uid));
  }

  Future<void> _marcarTesteUsado(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_chaveTesteUsado(uid), true);
  }

  DateTime _somarMeses(DateTime d, int meses) =>
      DateTime(d.year, d.month + meses, d.day, d.hour, d.minute);

  /// Monta uma assinatura já autorizada: com teste, o acesso vai até o fim
  /// do teste e a 1ª cobrança é nesse dia; sem teste, cobra hoje e libera
  /// um ciclo.
  Assinatura _autorizada({
    required String id,
    required PlanoAssinatura plano,
    required FormaPagamento forma,
    required bool comTeste,
    String? cartaoFinal,
    String? cartaoBandeira,
  }) {
    final agora = DateTime.now();
    final fimTeste = comTeste ? agora.add(Duration(days: plano.diasTeste)) : null;
    final acessoAte = fimTeste ?? _somarMeses(agora, plano.frequenciaMeses);

    return Assinatura(
      id: id,
      plano: plano,
      status: comTeste ? StatusAssinatura.teste : StatusAssinatura.ativa,
      forma: forma,
      criadaEm: agora,
      fimTeste: fimTeste,
      proximaCobranca: acessoAte,
      acessoAte: acessoAte,
      cartaoFinal: cartaoFinal,
      cartaoBandeira: cartaoBandeira,
    );
  }

  // ---------------------------------------------------------------------
  // PagamentoGateway
  // ---------------------------------------------------------------------

  @override
  Future<Assinatura?> obterAssinatura(String usuarioId) async {
    final mapa = await _lerJson(_chaveAssinatura(usuarioId));
    var assinatura = mapa == null ? null : Assinatura.fromMap(mapa);
    final agora = DateTime.now();

    // Pix aguardando o banco: só é autorizado por [confirmarPix].
    final pix = await _lerJson(_chavePixPendente(usuarioId));
    Assinatura? pendente;
    if (pix != null) {
      pendente = Assinatura.fromMap(
        Map<String, dynamic>.from(pix['assinatura'] as Map),
      );
      final expiraEm = DateTime.tryParse(pix['expira_em'].toString());

      if (expiraEm != null && agora.isAfter(expiraEm)) {
        await _removerPixPendente(usuarioId);
        pendente = null;
      }
    }

    // Fim do período: renova (cobrança aprovada) ou expira (cancelada).
    final fim = assinatura?.acessoAte;
    if (assinatura != null && fim != null && agora.isAfter(fim)) {
      if (assinatura.status == StatusAssinatura.cancelada) {
        assinatura = assinatura.copyWith(status: StatusAssinatura.expirada);
      } else if (assinatura.status == StatusAssinatura.teste ||
          assinatura.status == StatusAssinatura.ativa) {
        var novoFim = fim;
        while (!novoFim.isAfter(agora)) {
          novoFim = _somarMeses(novoFim, assinatura.plano.frequenciaMeses);
        }
        assinatura = assinatura.copyWith(
          status: StatusAssinatura.ativa,
          acessoAte: novoFim,
          proximaCobranca: novoFim,
        );
        debugPrint('[MOCK MP] Cobrança recorrente aprovada até $novoFim');
      }
      await _salvar(usuarioId, assinatura);
    }

    // Quem ainda tem acesso continua vendo a assinatura vigente; o Pix
    // pendente só aparece quando não há outra liberando o app.
    if (assinatura != null && (assinatura.acessoLiberado() || pendente == null)) {
      return assinatura;
    }
    return pendente ?? assinatura;
  }

  @override
  Future<bool> testeJaUtilizado(String usuarioId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_chaveTesteUsado(usuarioId)) ?? false;
  }

  @override
  Future<TokenCartao> tokenizarCartao(DadosCartao dados) async {
    await Future<void>.delayed(_latencia);

    final id = _id('card_token');
    _titularPorToken[id] = dados.nomeImpresso;

    return TokenCartao(
      id: id,
      paymentMethodId: bandeiraDoNumero(dados.numero) ?? 'master',
      final4: dados.final4,
    );
  }

  @override
  Future<Assinatura> assinarComCartao({
    required String usuarioId,
    required String email,
    required PlanoAssinatura plano,
    required TokenCartao token,
    required bool comTeste,
  }) async {
    await Future<void>.delayed(_latencia);

    final recusa = _recusaDeTeste(_titularPorToken.remove(token.id) ?? '');
    if (recusa != null) throw recusa;

    final assinatura = _autorizada(
      id: _id('preapproval'),
      plano: plano,
      forma: FormaPagamento.cartao,
      comTeste: comTeste,
      cartaoFinal: token.final4,
      cartaoBandeira: token.paymentMethodId,
    );

    if (comTeste) await _marcarTesteUsado(usuarioId);
    await _salvar(usuarioId, assinatura);
    await _removerPixPendente(usuarioId);
    debugPrint('[MOCK MP] Preapproval com cartão criado: ${assinatura.id}');
    return assinatura;
  }

  /// Nome impresso informado em cada token (no MP real ele fica no token).
  final _titularPorToken = <String, String>{};

  /// Regras de titular de teste do Mercado Pago.
  PagamentoException? _recusaDeTeste(String nomeImpresso) {
    return switch (nomeImpresso.trim().toUpperCase()) {
      'OTHE' => const PagamentoException(
        'Cartão recusado pelo banco. Use outro cartão ou pague com Pix.',
        codigo: 'cc_rejected_other_reason',
      ),
      'FUND' => const PagamentoException(
        'Limite insuficiente neste cartão. Use outro cartão ou pague com Pix.',
        codigo: 'cc_rejected_insufficient_amount',
      ),
      'CALL' => const PagamentoException(
        'O banco pediu para você autorizar esta assinatura. Ligue para a central do cartão e tente de novo.',
        codigo: 'cc_rejected_call_for_authorize',
      ),
      _ => null,
    };
  }

  @override
  Future<AutorizacaoPix> iniciarPixAutomatico({
    required String usuarioId,
    required String email,
    required PlanoAssinatura plano,
    required bool comTeste,
  }) async {
    await Future<void>.delayed(_latencia);

    final agora = DateTime.now();
    final id = _id('preapproval');
    final pendente = Assinatura(
      id: id,
      plano: plano,
      status: StatusAssinatura.pendente,
      forma: FormaPagamento.pix,
      criadaEm: agora,
    );

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _chavePixPendente(usuarioId),
      jsonEncode({
        'assinatura': pendente.toMap(),
        'com_teste': comTeste,
        'expira_em': agora.add(_validadePix).toIso8601String(),
      }),
    );

    final valor = plano.valor.toStringAsFixed(2);
    final txid = id.replaceAll('-', '').toUpperCase();
    final copiaECola =
        '00020101021226930014br.gov.bcb.pix2571pix.mercadopago.com/qr/v2/$txid'
        '5204000053039865406${valor.length.toString().padLeft(2, '0')}$valor'
        '5802BR5907RODAPE6009SAO PAULO62070503***6304${_random.nextInt(0xFFFF).toRadixString(16).toUpperCase().padLeft(4, '0')}';

    debugPrint('[MOCK MP] Pix Automático gerado: $id (aguardando "Já autorizei no banco")');

    return AutorizacaoPix(
      assinaturaId: id,
      copiaECola: copiaECola,
      expiraEm: agora.add(_validadePix),
    );
  }

  @override
  Future<Assinatura?> confirmarPix({
    required String usuarioId,
    required String assinaturaId,
  }) async {
    await Future<void>.delayed(_latencia);

    final pix = await _lerJson(_chavePixPendente(usuarioId));
    if (pix == null) {
      // Já confirmado antes (ou expirado): devolve o estado atual.
      return obterAssinatura(usuarioId);
    }

    final pendente = Assinatura.fromMap(
      Map<String, dynamic>.from(pix['assinatura'] as Map),
    );
    final expiraEm = DateTime.tryParse(pix['expira_em'].toString());
    if (pendente.id != assinaturaId) {
      throw const PagamentoException(
        'Este código Pix foi substituído. Use o código mais recente.',
      );
    }
    if (expiraEm != null && DateTime.now().isAfter(expiraEm)) {
      await _removerPixPendente(usuarioId);
      throw const PagamentoException(
        'O código Pix expirou. Gere um novo código.',
        codigo: 'pix_expirado',
      );
    }

    final comTeste = pix['com_teste'] == true;
    final assinatura = _autorizada(
      id: pendente.id,
      plano: pendente.plano,
      forma: FormaPagamento.pix,
      comTeste: comTeste,
    );
    if (comTeste) await _marcarTesteUsado(usuarioId);
    await _salvar(usuarioId, assinatura);
    await _removerPixPendente(usuarioId);
    debugPrint('[MOCK MP] Pix Automático autorizado: ${assinatura.id}');
    return assinatura;
  }

  @override
  Future<Assinatura?> cancelar({
    required String usuarioId,
    required String assinaturaId,
  }) async {
    await Future<void>.delayed(_latencia);

    final atual = await obterAssinatura(usuarioId);
    if (atual == null || atual.id != assinaturaId) {
      throw const PagamentoException('Assinatura não encontrada.');
    }

    await _removerPixPendente(usuarioId);
    if (atual.status == StatusAssinatura.pendente) return null;

    final cancelada = atual.copyWith(
      status: StatusAssinatura.cancelada,
      limparProximaCobranca: true,
    );
    await _salvar(usuarioId, cancelada);
    return cancelada;
  }
}
