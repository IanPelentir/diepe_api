import 'package:postgres/postgres.dart';

/// Configuração de conexão com o PostgreSQL.
Future<Connection> getDbConnection() async {
  return Connection.open(
    Endpoint(
      host: 'localhost',
      port: 5432,
      database: 'diepe_db',
      username: 'postgres',
      password: 'aluno123',
    ),
    settings: const ConnectionSettings(sslMode: SslMode.disable),
  );
}
