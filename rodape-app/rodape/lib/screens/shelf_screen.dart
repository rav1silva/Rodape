
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

import 'package:rodape/models/exemplar_status.dart';
import 'package:rodape/models/livro.dart';
import 'package:rodape/models/exemplar.dart';
import 'package:rodape/models/pedido.dart';
import 'package:rodape/services/exemplar_service.dart';
import 'package:rodape/services/livro_service.dart';
import 'package:rodape/services/pedido_service.dart';
import 'package:rodape/services/auth_service.dart';

import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../widgets/book_cover.dart';
import '../widgets/filter_chip_pill.dart';
import '../widgets/rodape_button.dart';
import '../widgets/rodape_header.dart';

import 'isbn_scanner_screen.dart';
import 'pedidos_recebidos_screen.dart';
import 'exemplar_details_screen.dart';
import 'meus_pedidos_screen.dart';

/// Cor de cada filtro/estado na estante, seguindo a ordem das lombadas do
/// logo: laranja, mostarda, oliva, petróleo e vinho ("Todos", por último).
Color _corDoStatus(ExemplarStatus status) => switch (status) {
      ExemplarStatus.disponivel => AppColors.spineOrange,
      ExemplarStatus.reservado => AppColors.spineMustard,
      ExemplarStatus.caminho => AppColors.spineOlive,
      ExemplarStatus.entregue => AppColors.spineTeal,
    };

const _corTodos = AppColors.spineWine;

IconData _iconeDoStatus(ExemplarStatus status) => switch (status) {
      ExemplarStatus.disponivel => Icons.check_circle_outline,
      ExemplarStatus.reservado => Icons.schedule,
      ExemplarStatus.caminho => Icons.local_shipping_outlined,
      ExemplarStatus.entregue => Icons.done_all,
    };

Color _textoSobre(Color fundo) =>
    ThemeData.estimateBrightnessForColor(fundo) == Brightness.dark
        ? AppColors.paper050
        : AppColors.ink900;

String _formatarData(DateTime data) {
  final dia = data.day.toString().padLeft(2, '0');
  final mes = data.month.toString().padLeft(2, '0');
  return '$dia/$mes';
}

class ShelfScreen extends StatefulWidget {
  const ShelfScreen({super.key});

  @override
  State<ShelfScreen> createState() => ShelfScreenState();
}

class ShelfScreenState extends State<ShelfScreen> {
  late Future<List<Livro>> _fetchFuture;

  /// Status do pedido em andamento de cada exemplar da estante (por id).
  Map<String, PedidoStatus> _pedidoPorExemplar = {};

  /// Pedidos que o usuário fez e que já foram enviados até ele.
  List<Pedido> _chegando = [];

  /// `null` = "Todos".
  ExemplarStatus? _filtro;

  /// Status exibido na estante, do ponto de vista do dono: quem já enviou o
  /// livro o vê como entregue; quem ainda tem pedido para atender, reservado.
  ExemplarStatus _statusNaEstante(Exemplar exemplar) {
    final pedido = _pedidoPorExemplar[exemplar.id];
    if (pedido == PedidoStatus.aCaminho) return ExemplarStatus.entregue;
    if (pedido == PedidoStatus.pendente || pedido == PedidoStatus.aceito) {
      return ExemplarStatus.reservado;
    }
    if (exemplar.status == ExemplarStatus.caminho) {
      return ExemplarStatus.entregue;
    }
    return exemplar.status;
  }

  Future<void> _abrirScanner() async {
    if (defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.windows) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'O escaneamento precisa ser testado em um dispositivo com câmera compatível.',
          ),
        ),
      );
      return;
    }

    final resultado = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => const IsbnScannerScreen(),
      ),
    );

    if (resultado == true && mounted) {
      setState(() {
        _fetchFuture = _obterLivrosDisponiveis();
      });
    }
  }

  Future<List<Livro>> _obterLivrosDisponiveis() async {
    final usuario = AuthService.loggedUser;

    if (usuario == null || usuario.id == null) {
      return [];
    }

    final livros = await LivroService.obterLivros();

    for (final livro in livros) {
      final exemplares = await ExemplarService.obterExemplaresLivro(
        livro,
        donoId: usuario.id!,
      );

      livro.exemplares = exemplares;
    }

    final daEstante =
        livros.where((livro) => livro.exemplaresCount > 0).toList();

    final ids = [
      for (final livro in daEstante)
        for (final exemplar in livro.exemplares ?? <Exemplar>[]) exemplar.id,
    ];
    _pedidoPorExemplar = await PedidoService.statusPedidosAtivos(ids);

    final meusPedidos = await PedidoService.meusPedidos(usuario);
    _chegando = meusPedidos
        .where(
          (p) => p.status == PedidoStatus.aCaminho && p.livro != null,
        )
        .toList();

    return daEstante;
  }

  @override
  void initState() {
    super.initState();
    _fetchFuture = _obterLivrosDisponiveis();
  }

  void _recarregar() {
    setState(() {
      _fetchFuture = _obterLivrosDisponiveis();
    });
  }

  /// Chamado pelo RootShell ao voltar para a aba da estante.
  void atualizarAoRetornar() => _recarregar();

  Widget _botaoEscanear() {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 12,
      ),
      decoration: const BoxDecoration(
        color: AppColors.surfaceCard,
        border: Border(
          top: BorderSide(color: AppColors.borderHairline),
        ),
      ),
      child: RodapeButton(
        label: 'Escanear livro',
        icon: Icons.qr_code_scanner,
        onPressed: _abrirScanner,
      ),
    );
  }

  Future<void> _abrirPedidosRecebidos() async {
    if (AuthService.loggedUser == null) return;

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const PedidosRecebidosScreen(),
      ),
    );

    // Aceitar/enviar lá muda o status dos exemplares aqui.
    if (mounted) _recarregar();
  }

  Future<void> _abrirMeusPedidos() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const MeusPedidosScreen(),
      ),
    );

    if (mounted) _recarregar();
  }

  Future<void> _abrirDetalhes(
    Livro livro,
    Exemplar exemplar,
  ) async {
    final atualizado = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ExemplarDetailsScreen(
          book: livro,
          exemplar: exemplar,
        ),
      ),
    );

    if (atualizado == true && mounted) _recarregar();
  }

  /// Monta a lista única da estante: exemplares do usuário e livros vindo até
  /// ele, agrupados na mesma ordem dos filtros.
  List<_ShelfItem> _montarItens(List<Livro> livros) {
    final meus = [
      for (final livro in livros)
        for (final exemplar in livro.exemplares ?? <Exemplar>[])
          _ShelfItem(
            book: livro,
            exemplar: exemplar,
            status: _statusNaEstante(exemplar),
            pedidoDono: _pedidoPorExemplar[exemplar.id],
          ),
    ];

    final chegando = [
      for (final pedido in _chegando)
        _ShelfItem(
          book: pedido.livro!,
          exemplar: pedido.exemplar,
          status: ExemplarStatus.caminho,
          chegando: pedido,
        ),
    ];

    return [
      for (final status in ExemplarStatus.values)
        ...[...meus, ...chegando].where((item) => item.status == status),
    ];
  }

  String _mensagemVazia() => switch (_filtro) {
        ExemplarStatus.disponivel => 'Nenhum exemplar disponível.',
        ExemplarStatus.reservado => 'Nenhum exemplar reservado.',
        ExemplarStatus.caminho => 'Nenhum livro vindo até você agora.',
        ExemplarStatus.entregue => 'Você ainda não entregou nenhum exemplar.',
        null => 'Sua estante está vazia.',
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.paper100,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: FutureBuilder<List<Livro>>(
                future: _fetchFuture,
                builder: (ctx, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(
                      child: CircularProgressIndicator(),
                    );
                  }

                  if (snapshot.hasError) {
                    return Center(
                      child: Text(
                        'Não foi possível carregar sua estante.',
                        style: AppTextStyles.sans(
                          fontSize: 14,
                          color: AppColors.ink700,
                        ),
                      ),
                    );
                  }

                  final data = snapshot.data ?? [];

                  if (data.isEmpty && _chegando.isEmpty) {
                    return const _EmptyShelf();
                  }

                  final itens = _montarItens(data);

                  final exemplares =
                      itens.where((item) => item.chegando == null).length;

                  // Só conta o que ainda depende do dono: aceitar ou enviar.
                  // Depois de "Marcar como enviado" o exemplar sai do aviso.
                  final pedidos = _pedidoPorExemplar.values
                      .where(
                        (s) =>
                            s == PedidoStatus.pendente ||
                            s == PedidoStatus.aceito,
                      )
                      .length;

                  final itensFiltrados = _filtro == null
                      ? itens
                      : itens.where((item) => item.status == _filtro).toList();

                  return Column(
                    children: [
                      RodapeHeader(
                        title: 'Minha estante',
                        eyebrow: '$exemplares exemplares · $pedidos pedidos',
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                        child: SizedBox(
                          height: 30,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            children: [
                              for (final status in ExemplarStatus.values) ...[
                                FilterChipPill(
                                  label: status.label,
                                  color: _corDoStatus(status),
                                  count: itens
                                      .where((item) => item.status == status)
                                      .length,
                                  active: _filtro == status,
                                  onTap: () {
                                    setState(() => _filtro = status);
                                  },
                                ),
                                const SizedBox(width: 6),
                              ],
                              FilterChipPill(
                                label: 'Todos',
                                color: _corTodos,
                                count: itens.length,
                                active: _filtro == null,
                                onTap: () {
                                  setState(() => _filtro = null);
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (pedidos > 0)
                        _AvisoPedidos(
                          pedidos: pedidos,
                          onTap: _abrirPedidosRecebidos,
                        ),
                      Expanded(
                        child: itensFiltrados.isEmpty
                            ? Center(
                                child: Text(
                                  _mensagemVazia(),
                                  style: AppTextStyles.sans(
                                    fontSize: 14,
                                    color: AppColors.ink700,
                                  ),
                                ),
                              )
                            : GridView.builder(
                                padding:
                                    const EdgeInsets.fromLTRB(16, 0, 16, 12),
                                gridDelegate:
                                    const SliverGridDelegateWithMaxCrossAxisExtent(
                                  maxCrossAxisExtent: 190,
                                  mainAxisSpacing: 12,
                                  crossAxisSpacing: 10,
                                  childAspectRatio: 171 / 290,
                                ),
                                itemCount: itensFiltrados.length,
                                itemBuilder: (context, index) {
                                  final item = itensFiltrados[index];

                                  return _ShelfTile(
                                    item: item,
                                    onTap: () {
                                      if (item.chegando != null) {
                                        _abrirMeusPedidos();
                                      } else if (item.exemplar != null) {
                                        _abrirDetalhes(
                                          item.book,
                                          item.exemplar!,
                                        );
                                      }
                                    },
                                  );
                                },
                              ),
                      ),
                    ],
                  );
                },
              ),
            ),

            // O botão fica fora do FutureBuilder e aparece sempre.
            _botaoEscanear(),
          ],
        ),
      ),
    );
  }
}

/// Um card da estante: um exemplar do usuário ou um livro vindo até ele.
class _ShelfItem {
  const _ShelfItem({
    required this.book,
    required this.exemplar,
    required this.status,
    this.pedidoDono,
    this.chegando,
  });

  final Livro book;
  final Exemplar? exemplar;

  /// Status já do ponto de vista do usuário.
  final ExemplarStatus status;

  /// Pedido em andamento sobre este exemplar do usuário, se houver.
  final PedidoStatus? pedidoDono;

  /// Preenchido quando o livro está vindo de outra pessoa até o usuário.
  final Pedido? chegando;

  /// Linha de contexto abaixo da conservação, conforme o momento do livro.
  String? get detalhe {
    if (chegando != null) {
      final previsao = chegando!.previsaoEntrega;
      return previsao == null
          ? 'Previsão a confirmar'
          : 'Chega em ${_formatarData(previsao)}';
    }
    return switch (pedidoDono) {
      PedidoStatus.pendente => 'Aguardando seu aceite',
      PedidoStatus.aceito => 'Falta enviar',
      PedidoStatus.aCaminho => 'Enviado por você',
      _ => status == ExemplarStatus.entregue ? 'Saiu da sua estante' : null,
    };
  }
}

class _AvisoPedidos extends StatelessWidget {
  const _AvisoPedidos({required this.pedidos, required this.onTap});

  final int pedidos;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: Material(
        color: AppColors.spineMustard,
        borderRadius: BorderRadius.circular(5),
        child: InkWell(
          borderRadius: BorderRadius.circular(5),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: Row(
              children: [
                const Icon(
                  Icons.group_outlined,
                  size: 17,
                  color: AppColors.wood800,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    pedidos == 1
                        ? '1 exemplar seu foi pedido. Entregar gera crédito.'
                        : '$pedidos exemplares seus foram pedidos. Entregar gera crédito.',
                    style: AppTextStyles.sans(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.wood800,
                    ),
                  ),
                ),
                const Icon(
                  Icons.arrow_forward,
                  size: 17,
                  color: AppColors.wood800,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ShelfTile extends StatelessWidget {
  const _ShelfTile({required this.item, required this.onTap});

  final _ShelfItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cor = _corDoStatus(item.status);
    final entregue = item.status == ExemplarStatus.entregue;
    final detalhe = item.detalhe;

    return Material(
      color: AppColors.surfaceCard,
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(color: AppColors.borderHairline),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Capa + faixa de status colada na base, como uma etiqueta.
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Padding(
                        // Margem para o carimbo, que vaza no canto da capa.
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                        child: Opacity(
                          // O que já saiu da estante fica esmaecido.
                          opacity: entregue ? 0.55 : 1,
                          child: LayoutBuilder(
                            builder: (context, constraints) => BookCover(
                              book: item.book,
                              width: constraints.maxWidth,
                              height: constraints.maxHeight,
                              // Livro vindo até o usuário ainda não tem a
                              // contagem de mãos carregada.
                              showStamp: item.chegando == null,
                            ),
                          ),
                        ),
                      ),
                    ),
                    _FaixaStatus(status: item.status, cor: cor),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.book.titulo,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.sans(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 7),
                    _Conservacao(
                      estado: item.exemplar?.estadoDeConservacao,
                    ),
                    const SizedBox(height: 5),
                    Text(
                      detalhe ?? ' ',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.sans(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Faixa colorida na base da capa com ícone + estado.
class _FaixaStatus extends StatelessWidget {
  const _FaixaStatus({required this.status, required this.cor});

  final ExemplarStatus status;
  final Color cor;

  @override
  Widget build(BuildContext context) {
    final texto = _textoSobre(cor);

    return Container(
      color: cor,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Row(
        children: [
          Icon(_iconeDoStatus(status), size: 14, color: texto),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              status.label.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.mono(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: texto,
                letterSpacing: 0.9,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Estado de conservação como as barras crescentes do logo: quanto melhor o
/// estado, mais barras preenchidas (ruim = 1 … novo = 5).
class _Conservacao extends StatelessWidget {
  const _Conservacao({required this.estado});

  final String? estado;

  static const _niveis = {
    'ruim': 1,
    'regular': 2,
    'bom': 3,
    'muito bom': 4,
    'novo': 5,
  };

  @override
  Widget build(BuildContext context) {
    final chave = estado?.trim().toLowerCase();
    final nivel = _niveis[chave] ?? 0;
    final rotulo = chave == null || chave.isEmpty
        ? 'Estado não informado'
        : '${chave[0].toUpperCase()}${chave.substring(1)}';

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < 5; i++) ...[
          Container(
            width: 4,
            height: 5.0 + i * 1.6,
            decoration: BoxDecoration(
              color: i < nivel ? AppColors.ink700 : AppColors.paper300,
              borderRadius: BorderRadius.circular(1),
            ),
          ),
          if (i < 4) const SizedBox(width: 2),
        ],
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            rotulo,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.sans(
              fontSize: 11.5,
              color: AppColors.ink700,
            ),
          ),
        ),
      ],
    );
  }
}

class _EmptyShelf extends StatelessWidget {
  const _EmptyShelf();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 26, 16, 16),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < AppColors.spines.length; i++)
                Container(
                  width: 26,
                  height: 82.0 + (i * 8 % 40),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: BoxDecoration(
                    color: AppColors.spines[i],
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 20),
          Text(
            'Sua estante é a\nmoeda da roda',
            textAlign: TextAlign.center,
            style: AppTextStyles.display(fontSize: 28),
          ),
          const SizedBox(height: 14),
          Text(
            'Escaneie o código de barras de um livro que você já leu. Ele entra na '
            'rede na mesma hora e passa a valer crédito quando alguém pedir o título.',
            textAlign: TextAlign.center,
            style: AppTextStyles.sans(
              fontSize: 15,
              color: AppColors.ink700,
            ),
          ),
        ],
      ),
    );
  }
}
