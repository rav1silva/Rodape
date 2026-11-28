class Notificacao {
  Notificacao({
    required this.id,
    required this.userId,
    this.tipo,
    required this.titulo,
    required this.mensagem,
    required this.urgente,
    required this.lida,
    required this.icone,
    required this.cor,
    required this.createdAt,
  });

  final String id;
  final String userId;
  final String? tipo;
  final String titulo;
  final String mensagem;
  final bool urgente;
  final bool lida;
  final String icone;
  final String cor;
  final DateTime createdAt;

  factory Notificacao.fromMap(Map<String, dynamic> map) {
    return Notificacao(
      id: map['id'].toString(),
      userId: map['user_id'].toString(),
      tipo: map['tipo']?.toString(),
      titulo: map['titulo']?.toString() ?? '',
      mensagem: map['mensagem']?.toString() ?? '',
      urgente: map['urgente'] == true,
      lida: map['lida'] == true,
      icone: map['icone']?.toString() ?? '',
      cor: map['cor']?.toString() ?? '4282346319',
      createdAt: DateTime.parse(map['created_at'].toString()),
    );
  }
}
