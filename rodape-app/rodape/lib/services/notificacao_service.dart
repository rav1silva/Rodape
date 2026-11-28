
import 'package:rodape/models/notificacao.dart';
import 'package:rodape/models/profile.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class NotificacaoService {
  static final _supabase = Supabase.instance.client;

  static Future<List<Notificacao>> obterNotificacoes(
    Profile user,
  ) async {
    if (user.id == null) {
      return [];
    }

    final result = await _supabase
        .from('notificacoes')
        .select()
        .eq('user_id', user.id!)
        .order('created_at', ascending: false);

    return result.map(Notificacao.fromMap).toList();
  }

  static Future<void> marcarTodasComoLidas(String userId) async {
    await _supabase
        .from('notificacoes')
        .update({'lida': true})
        .eq('user_id', userId)
        .eq('lida', false);
  }
}
