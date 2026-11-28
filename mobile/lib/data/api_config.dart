import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

class ApiConfig {
  static const _rawUrl = String.fromEnvironment(
    'API_URL',
    defaultValue: 'https://financontrol-api.onrender.com',
  );
  static Duration get requestTimeout =>
      baseUri.host == 'financontrol-api.onrender.com'
          ? const Duration(seconds: 90)
          : const Duration(seconds: 15);

  static Uri get baseUri {
    final uri = Uri.tryParse(_rawUrl);
    if (uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw StateError(
        'Configura API_URL con la dirección HTTPS del backend.',
      );
    }

    if (uri.scheme != 'https' && !(kDebugMode && uri.scheme == 'http')) {
      throw StateError('La API debe usar HTTPS.');
    }
    if (kReleaseMode &&
        (_isPrivateHost(uri.host) ||
            InternetAddress.tryParse(uri.host) != null)) {
      throw StateError('La versión de producción requiere un dominio público.');
    }
    return uri.replace(path: uri.path.replaceFirst(RegExp(r'/$'), ''));
  }

  static Uri endpoint(String path) {
    final base = baseUri;
    return base.replace(path: '${base.path}$path');
  }

  static bool _isPrivateHost(String host) {
    final normalized = host.toLowerCase();
    if (normalized == 'localhost' ||
        normalized == '::1' ||
        normalized.endsWith('.local')) {
      return true;
    }

    final octets = normalized.split('.');
    if (octets.length != 4) return false;
    final values = octets.map(int.tryParse).toList();
    if (values.any((value) => value == null || value < 0 || value > 255)) {
      return false;
    }
    final first = values[0]!;
    final second = values[1]!;
    return first == 10 ||
        first == 127 ||
        (first == 192 && second == 168) ||
        (first == 172 && second >= 16 && second <= 31) ||
        (first == 169 && second == 254);
  }
}

String apiErrorMessage(Object error) {
  if (error is TimeoutException) {
    return ApiConfig.baseUri.host == 'financontrol-api.onrender.com'
        ? 'El servidor gratuito de Render puede estar iniciando. Espera un '
            'momento y vuelve a intentar.'
        : 'La solicitud al servidor agotó el tiempo de espera.';
  }
  if (error is SocketException) {
    return 'No hay conexión con el servidor. Revisa internet y vuelve a '
        'intentar.';
  }
  return error.toString();
}
