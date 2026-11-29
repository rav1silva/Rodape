import 'package:geolocator/geolocator.dart';
import 'package:flutter/foundation.dart';

class LocationService {
  static Future<Position> obterLocalizacaoAtual() async {
    final servicoAtivo = await Geolocator.isLocationServiceEnabled();

    if (!servicoAtivo) {
      throw Exception('Ative a localização do aparelho para continuar.');
    }

    LocationPermission permissao = await Geolocator.checkPermission();

    if (permissao == LocationPermission.denied) {
      permissao = await Geolocator.requestPermission();
    }

    if (permissao == LocationPermission.denied ||
        permissao == LocationPermission.deniedForever) {
      throw Exception('Permissão de localização não concedida.');
    }

    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 20),
      ),
    );

    // Registra os dados para diagnóstico.
    // A precisão é expressa em metros.
    debugPrint('[GPS] Latitude: ${position.latitude}');
    debugPrint('[GPS] Longitude: ${position.longitude}');
    debugPrint('[GPS] Precisão: ${position.accuracy} metros');

    if (position.accuracy > 100) {
      throw Exception(
        'Sua localização está imprecisa. '
        'Tente novamente em um local com melhor sinal GPS.',
      );
    }

    return position;
  }
}
