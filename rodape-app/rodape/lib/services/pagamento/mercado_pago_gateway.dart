import 'package:dio/dio.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../models/assinatura.dart';
import 'pagamento_gateway.dart';

/// Gateway real: Mercado Pago + backend de assinaturas do Rodapé.
///
/// Ativado com no `.env`:
/// ```
/// MP_MODO=api
/// MP_PUBLIC_KEY=APP_USR-...        # chave PÚBLICA (pode ir no app)
/// ASSINATURA_API_URL=https://<projeto>.supabase.co/functions/v1/assinaturas
/// ```
///
/// O app fala direto com o Mercado Pago só para tokenizar o cartão (é o que
/// os SDKs oficiais fazem, com a chave pública). Todo o resto vai para o
/// backend, que guarda o Access Token, cria o preapproval, recebe os
/// webhooks (`subscription_preapproval`, `payment`) e responde no formato
/// de [Assinatura.toMap]. Contrato esperado do backend:
///
/// | Método | Caminho                | Corpo                                              | Resposta                          |
/// |--------|------------------------|----------------------------------------------------|-----------------------------------|
/// | GET    | `/atual`               | —                                                  | `{assinatura: {...} \| null, teste_utilizado: bool}` |
/// | POST   | `/cartao`              | `plano_id, card_token_id, payment_method_id, payer_email, com_teste` | `{assinatura: {...}}` ou `{erro, status_detail}` |
/// | POST   | `/pix`                 | `plano_id, payer_email, com_teste`                 | `{assinatura_id, qr_code, qr_code_base64, expira_em}` |
/// | POST   | `/{id}/cancelar`       | —                                                  | `{assinatura: {...} \| null}`     |
///
/// Todas as chamadas levam o JWT do Supabase em `Authorization`; o backend
/// identifica a pessoa por ele (o `usuarioId` recebido aqui não é enviado
/// como prova de identidade).
class MercadoPagoGateway implements PagamentoGateway {
  MercadoPagoGateway({required this.publicKey, required String apiUrl})
    : _api = Dio(
        BaseOptions(
          baseUrl: apiUrl.endsWith('/') ? apiUrl : '$apiUrl/',
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 20),
          headers: {'Content-Type': 'application/json'},
        ),
      ) {
    _api.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final token = Supabase.instance.client.auth.currentSession?.accessToken;
          if (token != null) options.headers['Authorization'] = 'Bearer $token';
          handler.next(options);
        },
      ),
    );
  }

  final String publicKey;
  final Dio _api;

  final Dio _mp = Dio(
    BaseOptions(
      baseUrl: 'https://api.mercadopago.com/',
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 20),
      headers: {'Content-Type': 'application/json'},
    ),
  );

  /// Cache da última leitura de `/atual`, para [testeJaUtilizado] não
  /// fazer outra chamada logo depois de [obterAssinatura].
  bool? _testeUtilizado;

  // ---------------------------------------------------------------------

  @override
  Future<Assinatura?> obterAssinatura(String usuarioId) async {
    final dados = await _chamar(() => _api.get<Map<String, dynamic>>('atual'));
    _testeUtilizado = dados['teste_utilizado'] as bool?;
    return _assinaturaDe(dados);
  }

  @override
  Future<bool> testeJaUtilizado(String usuarioId) async {
    if (_testeUtilizado == null) await obterAssinatura(usuarioId);
    return _testeUtilizado ?? false;
  }

  @override
  Future<TokenCartao> tokenizarCartao(DadosCartao dados) async {
    // 1) Bandeira pelo BIN.
    final bin = dados.numero.substring(0, 6);
    final metodos = await _chamar(
      () => _mp.get<Map<String, dynamic>>(
        'v1/payment_methods/search',
        queryParameters: {
          'public_key': publicKey,
          'bins': bin,
          'marketplace': 'NONE',
          'status': 'active',
        },
      ),
    );
    final resultados = (metodos['results'] as List?) ?? const [];
    final credito = resultados.cast<Map>().where(
      (m) => m['payment_type_id'] == 'credit_card',
    );
    if (credito.isEmpty) {
      throw const PagamentoException(
        'Este cartão não é aceito. Use um cartão de crédito Visa, Mastercard ou Elo.',
      );
    }
    final paymentMethodId = credito.first['id'].toString();

    // 2) Token de uso único.
    final token = await _chamar(
      () => _mp.post<Map<String, dynamic>>(
        'v1/card_tokens',
        queryParameters: {'public_key': publicKey},
        data: {
          'card_number': dados.numero,
          'expiration_month': dados.mesValidade,
          'expiration_year': dados.anoValidade,
          'security_code': dados.cvv,
          'cardholder': {
            'name': dados.nomeImpresso,
            'identification': {'type': 'CPF', 'number': dados.cpf},
          },
        },
      ),
    );

    return TokenCartao(
      id: token['id'].toString(),
      paymentMethodId: paymentMethodId,
      final4: token['last_four_digits']?.toString() ?? dados.final4,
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
    final dados = await _chamar(
      () => _api.post<Map<String, dynamic>>(
        'cartao',
        data: {
          'plano_id': plano.id,
          'card_token_id': token.id,
          'payment_method_id': token.paymentMethodId,
          'payer_email': email,
          'com_teste': comTeste,
        },
      ),
    );
    return _exigirAssinatura(dados);
  }

  @override
  Future<AutorizacaoPix> iniciarPixAutomatico({
    required String usuarioId,
    required String email,
    required PlanoAssinatura plano,
    required bool comTeste,
  }) async {
    final dados = await _chamar(
      () => _api.post<Map<String, dynamic>>(
        'pix',
        data: {
          'plano_id': plano.id,
          'payer_email': email,
          'com_teste': comTeste,
        },
      ),
    );

    return AutorizacaoPix(
      assinaturaId: dados['assinatura_id'].toString(),
      copiaECola: dados['qr_code'].toString(),
      qrCodeBase64: dados['qr_code_base64']?.toString(),
      expiraEm:
          DateTime.tryParse(dados['expira_em']?.toString() ?? '') ??
          DateTime.now().add(const Duration(minutes: 30)),
    );
  }

  /// No Mercado Pago quem confirma é o banco (webhook no backend); aqui o
  /// botão só reconsulta o status.
  @override
  Future<Assinatura?> confirmarPix({
    required String usuarioId,
    required String assinaturaId,
  }) {
    return obterAssinatura(usuarioId);
  }

  @override
  Future<Assinatura?> cancelar({
    required String usuarioId,
    required String assinaturaId,
  }) async {
    final dados = await _chamar(
      () => _api.post<Map<String, dynamic>>(
        '${Uri.encodeComponent(assinaturaId)}/cancelar',
      ),
    );
    return _assinaturaDe(dados);
  }

  // ---------------------------------------------------------------------

  Assinatura? _assinaturaDe(Map<String, dynamic> dados) {
    final mapa = dados['assinatura'];
    if (mapa is! Map) return null;
    return Assinatura.fromMap(Map<String, dynamic>.from(mapa));
  }

  Assinatura _exigirAssinatura(Map<String, dynamic> dados) {
    final assinatura = _assinaturaDe(dados);
    if (assinatura == null) {
      throw const PagamentoException('Resposta inesperada do servidor de pagamento.');
    }
    return assinatura;
  }

  Future<Map<String, dynamic>> _chamar(
    Future<Response<Map<String, dynamic>>> Function() req,
  ) async {
    try {
      final resp = await req();
      return resp.data ?? const {};
    } on DioException catch (e) {
      final corpo = e.response?.data;
      if (corpo is Map) {
        final detalhe = corpo['status_detail']?.toString();
        final erro = corpo['erro'] ?? corpo['message'];
        throw PagamentoException(
          _mensagemPorDetalhe(detalhe) ??
              erro?.toString() ??
              'Não foi possível concluir o pagamento.',
          codigo: detalhe,
        );
      }
      if (e.type == DioExceptionType.connectionError ||
          e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout) {
        throw const PagamentoException(
          'Sem conexão com o servidor de pagamento. Confira a internet e tente de novo.',
        );
      }
      throw const PagamentoException('Não foi possível concluir o pagamento.');
    }
  }

  /// Textos para os `status_detail` mais comuns do Mercado Pago.
  static String? _mensagemPorDetalhe(String? detalhe) => switch (detalhe) {
    'cc_rejected_bad_filled_card_number' => 'Número do cartão incorreto. Confira os dígitos.',
    'cc_rejected_bad_filled_date' => 'Validade incorreta. Confira mês e ano.',
    'cc_rejected_bad_filled_security_code' => 'CVV incorreto. Confira os 3 dígitos do verso.',
    'cc_rejected_insufficient_amount' => 'Limite insuficiente neste cartão. Use outro cartão ou pague com Pix.',
    'cc_rejected_call_for_authorize' => 'O banco pediu para você autorizar esta assinatura. Ligue para a central do cartão e tente de novo.',
    'cc_rejected_card_disabled' => 'Cartão bloqueado. Ative-o com o banco ou use outro.',
    'cc_rejected_high_risk' || 'cc_rejected_other_reason' => 'Cartão recusado pelo banco. Use outro cartão ou pague com Pix.',
    _ => null,
  };
}
