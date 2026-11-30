import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

import '../../models/assinatura.dart';
import 'mercado_pago_gateway.dart';
import 'mock_pagamento_gateway.dart';

/// Contrato do checkout de assinatura.
///
/// Modelado sobre o Mercado Pago:
/// - cartão: tokenização no aparelho (`POST /v1/card_tokens`, chave
///   pública) e depois criação de um preapproval com `card_token_id` e
///   `auto_recurring.free_trial`;
/// - Pix Automático: o backend cria a autorização recorrente e devolve o
///   `qr_code` / `qr_code_base64`; a confirmação chega por webhook, e o app
///   só reconsulta [obterAssinatura].
///
/// O Access Token do Mercado Pago **nunca** fica no app: tudo que exige
/// token privado passa pelo backend de assinaturas.
abstract class PagamentoGateway {
  /// Gateway escolhido pelo `.env`:
  /// `MP_MODO=api` + `MP_PUBLIC_KEY` + `ASSINATURA_API_URL` → Mercado Pago;
  /// qualquer outra coisa → simulado.
  static final PagamentoGateway instancia = _criar();

  static PagamentoGateway _criar() {
    String? env(String chave) {
      try {
        final v = dotenv.maybeGet(chave)?.trim();
        return (v == null || v.isEmpty) ? null : v;
      } catch (_) {
        return null; // .env ainda não carregado (ex.: testes)
      }
    }

    final modo = env('MP_MODO');
    final publicKey = env('MP_PUBLIC_KEY');
    final apiUrl = env('ASSINATURA_API_URL');

    if (modo == 'api' && publicKey != null && apiUrl != null) {
      debugPrint('[PAGAMENTO] Usando Mercado Pago ($apiUrl)');
      return MercadoPagoGateway(publicKey: publicKey, apiUrl: apiUrl);
    }

    debugPrint('[PAGAMENTO] Usando gateway simulado');
    return MockPagamentoGateway();
  }

  /// Assinatura atual da pessoa (qualquer status), ou `null` se nunca
  /// assinou.
  Future<Assinatura?> obterAssinatura(String usuarioId);

  /// Se a pessoa já usou o mês grátis (só um teste por conta).
  Future<bool> testeJaUtilizado(String usuarioId);

  /// Troca os dados do cartão por um token de uso único.
  Future<TokenCartao> tokenizarCartao(DadosCartao dados);

  Future<Assinatura> assinarComCartao({
    required String usuarioId,
    required String email,
    required PlanoAssinatura plano,
    required TokenCartao token,
    required bool comTeste,
  });

  /// Gera a autorização de Pix Automático. A assinatura fica
  /// [StatusAssinatura.pendente] até o banco confirmar.
  Future<AutorizacaoPix> iniciarPixAutomatico({
    required String usuarioId,
    required String email,
    required PlanoAssinatura plano,
    required bool comTeste,
  });

  /// A pessoa disse que já autorizou o Pix no banco ("Já autorizei no
  /// banco"). Devolve a assinatura como está depois disso: ativa se a
  /// autorização foi confirmada, ou ainda [StatusAssinatura.pendente].
  Future<Assinatura?> confirmarPix({
    required String usuarioId,
    required String assinaturaId,
  });

  /// Cancela a renovação. O acesso segue até o fim do período vigente.
  Future<Assinatura?> cancelar({
    required String usuarioId,
    required String assinaturaId,
  });
}
