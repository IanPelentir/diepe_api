import 'dart:io';
import 'package:postgres/postgres.dart';

/// Configuração de conexão com o PostgreSQL (suporta DATABASE_URL / Neon ou variáveis/padrão local).
Future<Connection> getDbConnection() async {
  final env = Platform.environment;
  final databaseUrl = env['DATABASE_URL'];

  if (databaseUrl != null && databaseUrl.trim().isNotEmpty) {
    final uri = Uri.parse(databaseUrl.trim());
    final userInfo = uri.userInfo.split(':');
    final username = userInfo.isNotEmpty ? Uri.decodeComponent(userInfo[0]) : '';
    final password = userInfo.length > 1
        ? Uri.decodeComponent(userInfo.sublist(1).join(':'))
        : '';
    final database = uri.pathSegments.isNotEmpty && uri.pathSegments.first.isNotEmpty
        ? uri.pathSegments.first
        : 'neondb';
    final port = uri.hasPort ? uri.port : 5432;

    final sslModeParam = uri.queryParameters['sslmode']?.toLowerCase();
    final sslMode = _resolveSslMode(
      explicitSslMode: env['DB_SSL_MODE'],
      querySslMode: sslModeParam,
      host: uri.host,
    );

    return Connection.open(
      Endpoint(
        host: uri.host,
        port: port,
        database: database,
        username: username,
        password: password,
      ),
      settings: ConnectionSettings(sslMode: sslMode),
    );
  }

  final host = env['DB_HOST'] ?? 'localhost';
  final port = int.tryParse(env['DB_PORT'] ?? '') ?? 5432;
  final database = env['DB_NAME'] ?? 'diepe_db';
  final username = env['DB_USER'] ?? 'postgres';
  final password = env['DB_PASSWORD'] ?? 'aluno123';

  final sslMode = _resolveSslMode(
    explicitSslMode: env['DB_SSL_MODE'],
    querySslMode: null,
    host: host,
  );

  return Connection.open(
    Endpoint(
      host: host,
      port: port,
      database: database,
      username: username,
      password: password,
    ),
    settings: ConnectionSettings(sslMode: sslMode),
  );
}

SslMode _resolveSslMode({
  required String? explicitSslMode,
  required String? querySslMode,
  required String host,
}) {
  final raw = (explicitSslMode ?? querySslMode)?.toLowerCase();
  if (raw == 'disable' || raw == 'false') {
    return SslMode.disable;
  }
  if (raw == 'require' || raw == 'true') {
    return SslMode.require;
  }
  // Em hosts locais assume disable; fora de localhost/127.0.0.1 exige SSL (ex.: Neon)
  final isLocal = host == 'localhost' || host == '127.0.0.1' || host == '::1';
  return isLocal ? SslMode.disable : SslMode.require;
}