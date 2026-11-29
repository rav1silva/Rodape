import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:rodape/models/exemplar.dart';
import 'package:rodape/models/exemplar_status.dart';
import 'package:rodape/services/exemplar_service.dart';
import 'package:rodape/services/livro_service.dart';
import 'package:rodape/services/auth_service.dart';
import 'package:rodape/services/net_service.dart';
import 'package:rodape/services/pedido_service.dart';
import 'package:rodape/services/profile_service.dart';
import 'package:rodape/services/desejo_service.dart';
import 'package:rodape/extensions/datetime_extensions.dart';

import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../widgets/book_row.dart';
import '../widgets/filter_chip_pill.dart';
import '../widgets/rodape_button.dart';
import '../widgets/rodape_notification.dart';

class NearbyScreen extends StatefulWidget {
  const NearbyScreen({super.key});

  @override
  NearbyScreenState createState() => NearbyScreenState();
}

class NearbyScreenState extends State<NearbyScreen> {
  late Future<List<Exemplar>> _obterExemplaresFuture;

  final Map<String, String> _nomesDonos = {};

  // Mantém em cache as consultas das fotos de cada exemplar.
  final Map<String, Future<List<Map<String, dynamic>>>> _fotosFutures = {};

  bool _soMinhaLista = true;
  bool _ate3Km = false;
  bool _bomOuMelhor = false;
  bool _freteAte25 = false;

  @override
  void initState() {
    super.initState();
    _obterExemplaresFuture = _obterExemplares();
  }

  /// Recarrega a lista; se [soMinhaLista] vier, ajusta esse filtro antes.
  void atualizarAoRetornar({bool? soMinhaLista}) {
    if (soMinhaLista != null) _soMinhaLista = soMinhaLista;
    _atualizarFiltros();
  }

  Future<List<Exemplar>> _obterExemplares() async {
    final user = AuthService.loggedUser;

    final todos = await ExemplarService.obterFiltrado(
      freteMaximo: _freteAte25 ? user?.freteMaximo : null,
    );

    final desejos = user != null ? await DesejoService.obterDesejos(user) : [];

    final livrosDesejados = desejos.map((d) => d.livroId).toSet();

    var exemplares = todos.where((e) {
      return e.status == ExemplarStatus.disponivel && e.donoId != user?.id;
    }).toList();

    if (_soMinhaLista) {
      exemplares = exemplares
          .where((e) => livrosDesejados.contains(e.livroId))
          .toList();
    }

    if (_ate3Km) {
      exemplares = exemplares
          .where((e) => e.distancia != null && e.distancia! <= 3)
          .toList();
    }

    if (_bomOuMelhor) {
      exemplares = exemplares.where((e) {
        final estado = e.estadoDeConservacao.toLowerCase();

        return estado.contains('bom') ||
            estado.contains('excelente') ||
            estado.contains('novo');
      }).toList();
    }

    _nomesDonos.clear();
    final nomesPorDono = <String, String>{};

    for (final exemplar in exemplares) {
      exemplar.livro = await LivroService.obterById(exemplar.livroId);

      if (!nomesPorDono.containsKey(exemplar.donoId)) {
        final dono = await ProfileService.obterUsuarioPorId(exemplar.donoId);
        nomesPorDono[exemplar.donoId] =
            dono?.nome ?? 'Proprietário não identificado';
      }

      _nomesDonos[exemplar.id] = nomesPorDono[exemplar.donoId]!;
    }

    return exemplares;
  }

  Future<List<Map<String, dynamic>>> _obterFotos(String exemplarId) {
    return _fotosFutures.putIfAbsent(
      exemplarId,
      () => ExemplarService.obterFotosExemplar(exemplarId),
    );
  }

  void _atualizarFiltros() {
    setState(() {
      _obterExemplaresFuture = _obterExemplares();
    });
  }

  Future<void> _mostrarGaleria(
    List<Map<String, dynamic>> fotos,
    int indiceInicial,
  ) async {
    if (fotos.isEmpty) return;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return Dialog(
          backgroundColor: AppColors.ink900,
          insetPadding: const EdgeInsets.all(12),
          child: SizedBox(
            height: MediaQuery.of(dialogContext).size.height * 0.75,
            width: double.infinity,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Fotos deste exemplar',
                          style: TextStyle(
                            color: AppColors.paper050,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(dialogContext),
                        icon: const Icon(
                          Icons.close,
                          color: AppColors.paper050,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: PageView.builder(
                    controller: PageController(initialPage: indiceInicial),
                    itemCount: fotos.length,
                    itemBuilder: (context, index) {
                      final url = fotos[index]['url']?.toString() ?? '';

                      return Padding(
                        padding: const EdgeInsets.all(8),
                        child: InteractiveViewer(
                          minScale: 0.8,
                          maxScale: 4,
                          child: Image.network(
                            url,
                            fit: BoxFit.contain,
                            width: double.infinity,
                            errorBuilder: (context, error, stackTrace) {
                              return const Center(
                                child: Icon(
                                  Icons.broken_image_outlined,
                                  color: Colors.white70,
                                  size: 48,
                                ),
                              );
                            },
                          ),
                        ),
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    '${indiceInicial + 1} de ${fotos.length} fotos',
                    style: const TextStyle(
                      color: AppColors.paper100,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _construirFotos(Exemplar exemplar) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _obterFotos(exemplar.id),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(
              child: SizedBox(
                height: 20,
                width: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }

        if (snapshot.hasError) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'Não foi possível carregar as fotos deste exemplar.',
              style: TextStyle(color: AppColors.paperGray600, fontSize: 12),
            ),
          );
        }

        final fotos = (snapshot.data ?? []).where((foto) {
          final url = foto['url']?.toString() ?? '';
          return url.isNotEmpty;
        }).toList();

        if (fotos.isEmpty) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Icon(
                  Icons.photo_camera_outlined,
                  size: 16,
                  color: AppColors.paperGray600,
                ),
                SizedBox(width: 6),
                Text(
                  'Este exemplar não tem fotos.',
                  style: TextStyle(color: AppColors.paperGray600, fontSize: 12),
                ),
              ],
            ),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Divider(color: AppColors.paper300, height: 20),
            Row(
              children: [
                const Icon(
                  Icons.photo_library_outlined,
                  color: AppColors.spineTeal,
                  size: 18,
                ),
                const SizedBox(width: 7),
                Text(
                  'Fotos reais deste exemplar (${fotos.length})',
                  style: const TextStyle(
                    color: AppColors.ink800,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 92,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: fotos.length,
                separatorBuilder: (context, index) => const SizedBox(width: 9),
                itemBuilder: (context, index) {
                  final url = fotos[index]['url'].toString();

                  return InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _mostrarGaleria(fotos, index),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        width: 88,
                        decoration: BoxDecoration(
                          color: AppColors.paper200,
                          border: Border.all(color: AppColors.paper300),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Image.network(
                          url,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) {
                            return const Icon(
                              Icons.broken_image_outlined,
                              color: AppColors.paperGray600,
                            );
                          },
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Toque em uma foto para ampliar.',
                style: TextStyle(color: AppColors.paperGray600, fontSize: 11),
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _resgatar(Exemplar e) async {
    final user = AuthService.loggedUser;

    if (user == null || e.livro == null) return;

    if (user.saldoCredito < e.creditos) {
      RodapeNotification.show(
        context,
        'Saldo de créditos insuficiente.',
        tipo: RodapeNotificationType.aviso,
      );
      return;
    }

    final dono = await ProfileService.obterUsuarioPorId(e.donoId);

    if (!mounted) return;

    if (dono == null) {
      RodapeNotification.show(
        context,
        'Não foi possível consultar as opções de entrega do proprietário.',
        tipo: RodapeNotificationType.aviso,
      );
      return;
    }

    final modalidades = <String>[];

    if (dono.aceitaUber) {
      modalidades.add('uber');
    }

    if (dono.aceitaTransportadora) {
      modalidades.add('transportadora');
    }

    if (modalidades.isEmpty) {
      RodapeNotification.show(
        context,
        'Este proprietário não aceita nenhuma modalidade de entrega no momento.',
        tipo: RodapeNotificationType.aviso,
      );
      return;
    }

    final modalidade = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: AppColors.paper050,
          title: const Text('Escolha a entrega'),
          content: RadioGroup<String>(
            groupValue: null,
            onChanged: (valor) {
              if (valor != null) {
                Navigator.pop(dialogContext, valor);
              }
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (dono.aceitaUber)
                  const RadioListTile<String>(
                    value: 'uber',
                    title: Text('Uber / Uber Flash'),
                    subtitle: Text('Entrega por aplicativo'),
                  ),
                if (dono.aceitaTransportadora)
                  const RadioListTile<String>(
                    value: 'transportadora',
                    title: Text('Transportadora'),
                    subtitle: Text('Ex.: Loggi'),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancelar'),
            ),
          ],
        );
      },
    );

    if (modalidade == null || !mounted) return;

    final frete = (e.frete ?? 0).toStringAsFixed(2).replaceAll('.', ',');

    final previsao = DateTime.now().add(const Duration(days: 3));

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.paper050,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: AppColors.paper300, width: 1),
        ),
        titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
        contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
        actionsPadding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        title: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.paper100,
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.paper300),
              ),
              child: const Icon(
                Icons.menu_book_rounded,
                size: 34,
                color: AppColors.wood700,
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Confirmar pedido?',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppColors.ink900,
                fontSize: 21,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Confira os detalhes antes de continuar.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppColors.paperGray600,
                fontSize: 13,
                fontWeight: FontWeight.normal,
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.paper100,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.paper300),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'LIVRO SELECIONADO',
                    style: TextStyle(
                      color: AppColors.wood600,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    e.livro!.titulo,
                    style: const TextStyle(
                      color: AppColors.ink900,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Divider(color: AppColors.paper300),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Icon(
                        Icons.toll_rounded,
                        color: AppColors.spineMustard,
                        size: 21,
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Créditos',
                          style: TextStyle(color: AppColors.ink700),
                        ),
                      ),
                      Text(
                        '${e.creditos}',
                        style: const TextStyle(
                          color: AppColors.wood800,
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const Icon(
                        Icons.local_shipping_outlined,
                        color: AppColors.spineTeal,
                        size: 21,
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Frete',
                          style: TextStyle(color: AppColors.ink700),
                        ),
                      ),
                      Text(
                        'R\$ $frete',
                        style: const TextStyle(
                          color: AppColors.ink900,
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const Icon(
                        Icons.calendar_month_outlined,
                        color: AppColors.wood600,
                        size: 21,
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Previsão de chegada',
                          style: TextStyle(color: AppColors.ink700),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Padding(
                    padding: const EdgeInsets.only(left: 31),
                    child: Text(
                      previsao.toSimplifiedDate(),
                      style: const TextStyle(
                        color: AppColors.ink900,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Ao confirmar, os créditos serão reservados para este pedido.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.paperGray600, fontSize: 12),
            ),
          ],
        ),
        actions: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.wood700,
                    side: const BorderSide(color: AppColors.wood600),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('Cancelar'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.wood700,
                    foregroundColor: AppColors.paper050,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('Confirmar'),
                ),
              ),
            ],
          ),
        ],
      ),
    );

    if (ok != true || !mounted) return;

    try {
      await PedidoService.criar(e, user, modalidade);

      final novo = await ProfileService.obterUsuarioPorId(user.id!);

      if (novo != null) {
        AuthService.loggedUser = novo;
      }

      if (!mounted) return;

      RodapeNotification.show(
        context,
        'Pedido criado! Acompanhe em Perfil > Meus pedidos.',
        tipo: RodapeNotificationType.sucesso,
      );

      setState(() {
        _obterExemplaresFuture = _obterExemplares();
      });
    } on PostgrestException catch (err) {
      if (!mounted) return;

      RodapeNotification.show(
        context,
        err.message,
        tipo: RodapeNotificationType.erro,
        duracao: const Duration(seconds: 5),
      );
    } catch (_) {
      if (!mounted) return;

      RodapeNotification.show(
        context,
        'Sem conexão. Tente de novo quando a internet voltar.',
        tipo: RodapeNotificationType.aviso,
      );
    }
  }

  Widget _construirFiltros() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      child: SizedBox(
        height: 30,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            FilterChipPill(
              label: 'Só minha lista',
              color: AppColors.spineOrange,
              active: _soMinhaLista,
              onTap: () {
                _soMinhaLista = !_soMinhaLista;
                _atualizarFiltros();
              },
            ),
            const SizedBox(width: 6),
            FilterChipPill(
              label: 'Até 3 km',
              color: AppColors.spineMustard,
              active: _ate3Km,
              onTap: () {
                _ate3Km = !_ate3Km;
                _atualizarFiltros();
              },
            ),
            const SizedBox(width: 6),
            FilterChipPill(
              label: 'Bom ou melhor',
              color: AppColors.spineOlive,
              active: _bomOuMelhor,
              onTap: () {
                _bomOuMelhor = !_bomOuMelhor;
                _atualizarFiltros();
              },
            ),
            const SizedBox(width: 6),
            FilterChipPill(
              label:
                  'Frete até R\$ ${(AuthService.loggedUser?.freteMaximo ?? 25).toStringAsFixed(2).replaceAll('.', ',')}',
              color: AppColors.spineTeal,
              active: _freteAte25,
              onTap: () {
                _freteAte25 = !_freteAte25;
                _atualizarFiltros();
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _construirLivro(Exemplar exemplar) {
    final livro = exemplar.livro!;
    final nomeDono =
        _nomesDonos[exemplar.id] ?? 'Proprietário não identificado';

    final distancia = exemplar.distancia != null
        ? '${exemplar.distancia} km'
        : 'Distância indisponível';

    final frete = exemplar.frete != null
        ? exemplar.frete!.toStringAsFixed(2).replaceAll('.', ',')
        : '--';

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceCard,
        border: Border.all(color: AppColors.wood800),
        borderRadius: BorderRadius.circular(5),
        boxShadow: const [
          BoxShadow(color: AppColors.shadowStamped, offset: Offset(2, 2)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BookRow(
            book: livro,
            coverWidth: 112,
            crossAxisAlignment: CrossAxisAlignment.start,
            subtitle:
                'Dono: $nomeDono\n${livro.autor}\nEstado: ${exemplar.estadoDeConservacao}',
            metaLine: '$distancia\n${exemplar.creditos} CRÉDITO + R\$ $frete',
            footer: ListenableBuilder(
              listenable: Net.i,
              builder: (context, _) => RodapeButton(
                label: 'Resgatar com crédito',
                icon: Icons.paid_outlined,
                size: RodapeButtonSize.sm,
                variant: RodapeButtonVariant.accent,
                onPressed: Net.i.online ? () => _resgatar(exemplar) : null,
              ),
            ),
          ),
          _construirFotos(exemplar),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.paper100,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Container(
              width: double.infinity,
              color: AppColors.wood800,
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Perto de você',
                          style: AppTextStyles.display(
                            fontSize: 26,
                            color: AppColors.paper050,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () {},
                    icon: const Icon(
                      Icons.map_outlined,
                      color: AppColors.paper100,
                    ),
                  ),
                ],
              ),
            ),
            _construirFiltros(),
            const Divider(height: 1, color: AppColors.borderHairline),
            Expanded(
              child: FutureBuilder<List<Exemplar>>(
                future: _obterExemplaresFuture,
                builder: (ctx, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }

                  if (snapshot.hasError) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          'Erro ao carregar exemplares:\n'
                          '${snapshot.error}',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    );
                  }

                  final data = snapshot.data ?? [];

                  if (data.isEmpty) {
                    return const Center(
                      child: Padding(
                        padding: EdgeInsets.all(20),
                        child: Text(
                          'Nenhum exemplar encontrado.\n'
                          'Tente desativar alguns filtros.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    );
                  }

                  return ListView(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                    children: [
                      for (final exemplar in data) ...[
                        if (exemplar.livro != null) _construirLivro(exemplar),
                        const SizedBox(height: 16),
                      ],
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
