import 'package:flutter_test/flutter_test.dart';
import 'package:rodape/helpers/input_formatters.dart';
import 'package:rodape/models/assinatura.dart';
import 'package:rodape/services/pagamento/mock_pagamento_gateway.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _cartaoVisaTeste = DadosCartao(
  numero: '4235647728025682', // cartão de teste do Mercado Pago
  nomeImpresso: 'APRO',
  mesValidade: 11,
  anoValidade: 2030,
  cvv: '123',
  cpf: '12345678909',
);

void main() {
  group('ValidadoresCartao', () {
    test('Luhn aceita cartões de teste do MP e recusa dígito trocado', () {
      expect(ValidadoresCartao.numeroValido('4235 6477 2802 5682'), isTrue);
      expect(ValidadoresCartao.numeroValido('5031 4332 1540 6351'), isTrue);
      expect(ValidadoresCartao.numeroValido('5031 4332 1540 6352'), isFalse);
      expect(ValidadoresCartao.numeroValido('4111'), isFalse);
    });

    test('validade aceita mês corrente e recusa vencida/inválida', () {
      final agora = DateTime(2026, 11, 29);
      expect(ValidadoresCartao.validade('11/26', agora), (11, 2026));
      expect(ValidadoresCartao.validade('10/26', agora), isNull);
      expect(ValidadoresCartao.validade('13/30', agora), isNull);
      expect(ValidadoresCartao.validade('1/3', agora), isNull);
    });

    test('CPF confere dígitos verificadores', () {
      expect(ValidadoresCartao.cpfValido('123.456.789-09'), isTrue);
      expect(ValidadoresCartao.cpfValido('123.456.789-00'), isFalse);
      expect(ValidadoresCartao.cpfValido('111.111.111-11'), isFalse);
    });

    test('bandeira pelo número', () {
      expect(bandeiraDoNumero('4235'), 'visa');
      expect(bandeiraDoNumero('5031'), 'master');
      expect(bandeiraDoNumero('636368'), 'elo');
      expect(bandeiraDoNumero('3714'), 'amex');
    });
  });

  group('Assinatura.acessoLiberado', () {
    Assinatura com(StatusAssinatura status, DateTime? ate) => Assinatura(
      id: 'x',
      plano: PlanoAssinatura.mensal,
      status: status,
      forma: FormaPagamento.pix,
      criadaEm: DateTime(2026, 11, 1),
      acessoAte: ate,
    );

    final agora = DateTime(2026, 11, 29);
    final futuro = DateTime(2026, 12, 29);
    final passado = DateTime(2026, 11, 28);

    test('teste/ativa/cancelada liberam só dentro do prazo', () {
      for (final s in [
        StatusAssinatura.teste,
        StatusAssinatura.ativa,
        StatusAssinatura.cancelada,
      ]) {
        expect(com(s, futuro).acessoLiberado(agora), isTrue, reason: s.name);
        expect(com(s, passado).acessoLiberado(agora), isFalse, reason: s.name);
      }
    });

    test('pendente, pausada e expirada nunca liberam', () {
      for (final s in [
        StatusAssinatura.pendente,
        StatusAssinatura.pausada,
        StatusAssinatura.expirada,
      ]) {
        expect(com(s, futuro).acessoLiberado(agora), isFalse, reason: s.name);
      }
    });

    test('status do preapproval do Mercado Pago', () {
      expect(StatusAssinatura.fromMercadoPago('authorized', emTeste: true), StatusAssinatura.teste);
      expect(StatusAssinatura.fromMercadoPago('authorized'), StatusAssinatura.ativa);
      expect(StatusAssinatura.fromMercadoPago('paused'), StatusAssinatura.pausada);
      expect(StatusAssinatura.fromMercadoPago('cancelled'), StatusAssinatura.cancelada);
      expect(StatusAssinatura.fromMercadoPago('pending'), StatusAssinatura.pendente);
    });
  });

  group('MockPagamentoGateway', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('cartão com teste libera 30 dias e consome o teste', () async {
      final gw = MockPagamentoGateway();
      final token = await gw.tokenizarCartao(_cartaoVisaTeste);
      final a = await gw.assinarComCartao(
        usuarioId: 'u1',
        email: 'a@b.c',
        plano: PlanoAssinatura.mensal,
        token: token,
        comTeste: true,
      );

      expect(a.status, StatusAssinatura.teste);
      expect(a.cartaoFinal, '5682');
      expect(a.acessoLiberado(), isTrue);
      expect(a.acessoAte!.difference(DateTime.now()).inDays, inInclusiveRange(29, 30));
      expect(await gw.testeJaUtilizado('u1'), isTrue);
      expect((await gw.obterAssinatura('u1'))!.id, a.id);
    });

    test('titular OTHE é recusado como no Mercado Pago', () async {
      final gw = MockPagamentoGateway();
      final token = await gw.tokenizarCartao(
        const DadosCartao(
          numero: '4235647728025682',
          nomeImpresso: 'OTHE',
          mesValidade: 11,
          anoValidade: 2030,
          cvv: '123',
          cpf: '12345678909',
        ),
      );

      expect(
        () => gw.assinarComCartao(
          usuarioId: 'u1',
          email: 'a@b.c',
          plano: PlanoAssinatura.mensal,
          token: token,
          comTeste: true,
        ),
        throwsA(isA<PagamentoException>()),
      );
    });

    test('Pix pendente não tira o acesso de assinatura vigente', () async {
      final gw = MockPagamentoGateway();
      final token = await gw.tokenizarCartao(_cartaoVisaTeste);
      final vigente = await gw.assinarComCartao(
        usuarioId: 'u1',
        email: 'a@b.c',
        plano: PlanoAssinatura.mensal,
        token: token,
        comTeste: true,
      );
      await gw.cancelar(usuarioId: 'u1', assinaturaId: vigente.id);

      await gw.iniciarPixAutomatico(
        usuarioId: 'u1',
        email: 'a@b.c',
        plano: PlanoAssinatura.anualPlano,
        comTeste: false,
      );

      final atual = (await gw.obterAssinatura('u1'))!;
      expect(atual.id, vigente.id);
      expect(atual.status, StatusAssinatura.cancelada);
      expect(atual.acessoLiberado(), isTrue);
    });

    test('Pix só ativa ao confirmar "Já autorizei no banco"', () async {
      final gw = MockPagamentoGateway();
      final pix = await gw.iniciarPixAutomatico(
        usuarioId: 'u1',
        email: 'a@b.c',
        plano: PlanoAssinatura.mensal,
        comTeste: true,
      );

      final antes = (await gw.obterAssinatura('u1'))!;
      expect(antes.status, StatusAssinatura.pendente);
      expect(antes.acessoLiberado(), isFalse);

      final ativa = (await gw.confirmarPix(
        usuarioId: 'u1',
        assinaturaId: pix.assinaturaId,
      ))!;
      expect(ativa.id, pix.assinaturaId);
      expect(ativa.status, StatusAssinatura.teste);
      expect(ativa.acessoLiberado(), isTrue);
      expect(await gw.testeJaUtilizado('u1'), isTrue);
      expect((await gw.obterAssinatura('u1'))!.id, pix.assinaturaId);
    });

    test('confirmar Pix antigo após gerar outro é recusado', () async {
      final gw = MockPagamentoGateway();
      final antigo = await gw.iniciarPixAutomatico(
        usuarioId: 'u1',
        email: 'a@b.c',
        plano: PlanoAssinatura.mensal,
        comTeste: true,
      );
      await gw.iniciarPixAutomatico(
        usuarioId: 'u1',
        email: 'a@b.c',
        plano: PlanoAssinatura.mensal,
        comTeste: true,
      );

      expect(
        () => gw.confirmarPix(usuarioId: 'u1', assinaturaId: antigo.assinaturaId),
        throwsA(isA<PagamentoException>()),
      );
    });

    test('cancelar mantém acesso e remove próxima cobrança', () async {
      final gw = MockPagamentoGateway();
      final token = await gw.tokenizarCartao(_cartaoVisaTeste);
      final a = await gw.assinarComCartao(
        usuarioId: 'u1',
        email: 'a@b.c',
        plano: PlanoAssinatura.mensal,
        token: token,
        comTeste: true,
      );
      final c = (await gw.cancelar(usuarioId: 'u1', assinaturaId: a.id))!;

      expect(c.status, StatusAssinatura.cancelada);
      expect(c.proximaCobranca, isNull);
      expect(c.acessoAte, a.acessoAte);
      expect(c.acessoLiberado(), isTrue);
    });
  });
}
