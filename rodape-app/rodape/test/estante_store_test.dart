import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:rodape/models/pedido.dart';
import 'package:rodape/services/estante_service.dart';

// ---------- dados de exemplo ----------

Map<String, dynamic> _exemplar(String id, {String titulo = 'Livro'}) => {
      'id': id,
      'livro_id': 'l-$id',
      'dono_id': 'u1',
      'estado_conservacao': 'bom',
      'status': 'disponivel',
      'maos': 1,
      'creditos': 1,
      'livros': {'id': 'l-$id', 'titulo': titulo, 'autor': 'Autor'},
    };

Map<String, dynamic> _raw({
  List<Map<String, dynamic>> exemplares = const [],
  List<Map<String, dynamic>> ativos = const [],
}) =>
    {
      'exemplares': [...exemplares],
      'ativos': [...ativos],
      'chegando': <Map<String, dynamic>>[],
    };

// ---------- dublês ----------

class _CacheFalso implements CacheEstante {
  final Map<String, Map<String, dynamic>> dados = {};

  @override
  Future<Map<String, dynamic>?> ler(String userId) async => dados[userId];

  @override
  Future<void> salvar(String userId, Map<String, dynamic> raw) async =>
      dados[userId] = raw;

  @override
  Future<void> apagarTudo() async => dados.clear();
}

/// Servidor falso: cada chamada fica pendente até o teste responder.
class _Remoto {
  final chamadas = <Completer<Map<String, dynamic>>>[];

  Future<Map<String, dynamic>> buscar(String userId) {
    final c = Completer<Map<String, dynamic>>();
    chamadas.add(c);
    return c.future;
  }

  void responder(Map<String, dynamic> raw, {int i = -1}) =>
      (i < 0 ? chamadas.last : chamadas[i]).complete(raw);

  void falhar(Object erro) => chamadas.last.completeError(erro);
}

EstanteStore _store(
  _Remoto remoto, {
  _CacheFalso? cache,
  Duration validade = const Duration(seconds: 30),
  Duration limite = const Duration(seconds: 5),
}) =>
    EstanteStore(
      buscarRemota: remoto.buscar,
      cache: cache ?? _CacheFalso(),
      assinar: (_, _) => () {},
      validade: validade,
      limite: limite,
    );

Future<void> _drenar() => Future<void>.delayed(Duration.zero);

void main() {
  test('abre com o cache do aparelho e depois troca pela versão do servidor',
      () async {
    final remoto = _Remoto();
    final cache = _CacheFalso()
      ..dados['u1'] = _raw(exemplares: [_exemplar('e1', titulo: 'Antigo')]);
    final store = _store(remoto, cache: cache);

    final abrindo = store.abrir('u1');
    await _drenar();

    expect(store.estante!.livros.single.titulo, 'Antigo');
    expect(store.atualizando, isTrue);

    remoto.responder(_raw(exemplares: [_exemplar('e2', titulo: 'Novo')]));
    await abrindo;

    expect(store.estante!.livros.single.titulo, 'Novo');
    expect(store.atualizando, isFalse);
    expect(cache.dados['u1']!['exemplares'], hasLength(1));
  });

  test('puxar para atualizar SEMPRE termina, mesmo com o servidor travado',
      () async {
    final remoto = _Remoto();
    final store =
        _store(remoto, limite: const Duration(milliseconds: 50));

    // Servidor nunca responde. O .timeout(2 s) do teste falharia se o
    // Future pendurasse.
    await store.abrir('u1').timeout(const Duration(seconds: 2));
    expect(store.atualizando, isFalse);
    expect(store.erro, isA<TimeoutException>());

    // E puxar de novo (servidor ainda travado) também termina.
    await store
        .atualizar(forcar: true)
        .timeout(const Duration(seconds: 2));
    expect(remoto.chamadas, hasLength(2));
    expect(store.atualizando, isFalse);
  });

  test('erro do servidor mantém o que já estava na tela', () async {
    final remoto = _Remoto();
    final store = _store(remoto);

    final f1 = store.abrir('u1');
    await _drenar();
    remoto.responder(_raw(exemplares: [_exemplar('e1')]));
    await f1;

    final f2 = store.atualizar(forcar: true);
    await _drenar();
    remoto.falhar(Exception('sem rede'));
    await f2;

    expect(store.estante!.livros, hasLength(1));
    expect(store.erro, isNotNull);
    expect(store.atualizando, isFalse);
  });

  test('dado fresco não vai ao servidor; forçar vai', () async {
    final remoto = _Remoto();
    final store = _store(remoto);

    final f = store.abrir('u1');
    await _drenar();
    remoto.responder(_raw());
    await f;
    expect(remoto.chamadas, hasLength(1));

    await store.atualizar(); // troca de aba logo em seguida
    expect(remoto.chamadas, hasLength(1));

    final forcada = store.atualizar(forcar: true); // puxar a lista
    await _drenar();
    expect(remoto.chamadas, hasLength(2));
    remoto.responder(_raw());
    await forcada;
  });

  test('chamadas simultâneas compartilham a mesma busca', () async {
    final remoto = _Remoto();
    final store = _store(remoto);

    final a = store.abrir('u1');
    await _drenar();
    final b = store.atualizar();
    final c = store.atualizar();
    await _drenar();

    expect(remoto.chamadas, hasLength(1));
    remoto.responder(_raw());
    await Future.wait([a, b, c]);
    expect(remoto.chamadas, hasLength(1));
  });

  test('mudança durante a busca garante mais uma volta (nada se perde)',
      () async {
    final remoto = _Remoto();
    final store = _store(remoto);

    final f = store.abrir('u1');
    await _drenar();
    // Enquanto busca, o usuário envia um livro (ou chega um realtime).
    store.marcarDesatualizada();
    final forcada = store.atualizar(forcar: true);

    remoto.responder(_raw(exemplares: [_exemplar('e1')]), i: 0);
    await _drenar();
    expect(remoto.chamadas, hasLength(2), reason: 'deve buscar de novo');

    remoto.responder(_raw(exemplares: [_exemplar('e1'), _exemplar('e2')]));
    await Future.wait([f, forcada]);

    expect(store.estante!.livros, hasLength(2));
    expect(store.atualizando, isFalse);
  });

  test('marcar como desatualizada com a tela aberta já atualiza', () async {
    final remoto = _Remoto();
    final store = _store(remoto);
    store.addListener(() {});

    final f = store.abrir('u1');
    await _drenar();
    remoto.responder(_raw());
    await f;

    store.marcarDesatualizada(); // ex.: PedidoService.avancar
    await _drenar();
    expect(remoto.chamadas, hasLength(2));
    remoto.responder(_raw());
  });

  test('resposta de um usuário anterior é descartada', () async {
    final remoto = _Remoto();
    final store = _store(remoto);

    store.abrir('u1');
    await _drenar();
    final f2 = store.abrir('u2');
    await _drenar();

    remoto.responder(_raw(exemplares: [_exemplar('de-u1')]), i: 0);
    remoto.responder(_raw(exemplares: [_exemplar('de-u2')]), i: 1);
    await f2;
    await _drenar();

    expect(store.estante!.livros.single.exemplares!.single.id, 'de-u2');
  });

  test('falha síncrona do servidor não deixa a busca presa', () async {
    var n = 0;
    final store = EstanteStore(
      buscarRemota: (_) {
        n++;
        if (n == 1) throw StateError('falhou na hora');
        return Future.value(_raw());
      },
      cache: _CacheFalso(),
      assinar: (_, _) => () {},
    );

    await store.abrir('u1');
    expect(store.erro, isA<StateError>());

    await store.atualizar(forcar: true);
    expect(n, 2);
    expect(store.erro, isNull);
    expect(store.atualizando, isFalse);
  });

  test('pedidos: só conta os meus exemplares e guarda o status mais avançado',
      () {
    final estante = Estante.fromRaw(_raw(
      exemplares: [_exemplar('e1')],
      ativos: [
        {'exemplar_id': 'e1', 'status': 'pendente'},
        {'exemplar_id': 'e1', 'status': 'a_caminho'},
        {'exemplar_id': 'de-outra-pessoa', 'status': 'pendente'},
      ],
    ));

    expect(estante.pedidoPorExemplar, {'e1': PedidoStatus.aCaminho});
  });

  test('logout apaga memória e aparelho', () async {
    final remoto = _Remoto();
    final cache = _CacheFalso();
    final store = _store(remoto, cache: cache);

    final f = store.abrir('u1');
    await _drenar();
    remoto.responder(_raw(exemplares: [_exemplar('e1')]));
    await f;
    await _drenar();
    expect(cache.dados, isNotEmpty);

    await store.limpar();
    expect(store.estante, isNull);
    expect(cache.dados, isEmpty);
  });
}
