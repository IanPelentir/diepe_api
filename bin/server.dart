import 'dart:io';

import 'package:diepe_api/middleware/cors_middleware.dart';
import 'package:diepe_api/routes/api_router.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart';

void main(List<String> args) async {
  final ip = InternetAddress.anyIPv4;
  final router = buildApiRouter();

  final handler = Pipeline()
      .addMiddleware(logRequests())
      .addMiddleware(corsMiddleware())
      .addHandler(router.call);

  final port = int.parse(Platform.environment['PORT'] ?? '8080');
  final server = await serve(handler, ip, port);
  print('Servidor rodando em http://${server.address.host}:${server.port}');
}
