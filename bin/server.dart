import 'dart:convert';
import 'dart:io';

import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart';
import 'package:shelf_router/shelf_router.dart';

// Configuração de conexão com o PostgreSQL
Future<Connection> getDbConnection() async {
  return await Connection.open(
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

// Middleware para liberar acesso do Flutter Web (CORS)
Middleware corsHeaders() {
  return createMiddleware(
    requestHandler: (Request request) {
      if (request.method == 'OPTIONS') {
        return Response.ok('', headers: _headers);
      }
      return null;
    },
    responseHandler: (Response response) {
      return response.change(headers: _headers);
    },
  );
}

const _headers = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, PUT, DELETE, OPTIONS',
  'Access-Control-Allow-Headers': 'Origin, Content-Type',
};

// Definição das Rotas da API
final _router = Router()
  ..get('/', (Request req) => Response.ok('API Diepe Register rodando com sucesso!'))
  ..get('/animais', _listarAnimais)
  ..post('/animais', _cadastrarAnimal)
  ..put('/animais/<id>', _atualizarAnimal)
  ..delete('/animais/<id>', _excluirAnimal);

// 1. Rota GET: Buscar todos os animais do banco
Future<Response> _listarAnimais(Request request) async {
  try {
    final conn = await getDbConnection();
    final result = await conn.execute('SELECT * FROM animais ORDER BY id DESC;');
    await conn.close();

    final animais = result.map((row) {
      final map = row.toColumnMap();
      map.updateAll((key, value) {
        if (value is DateTime) {
          return value.toIso8601String();
        }
        return value;
      });
      return map;
    }).toList();

    return Response.ok(
      jsonEncode(animais),
      headers: {'Content-Type': 'application/json'},
    );
  } catch (e) {
    return Response.internalServerError(
      body: jsonEncode({'erro': e.toString()}),
      headers: {'Content-Type': 'application/json'},
    );
  }
}

// 2. Rota POST: Cadastrar um novo animal no banco
Future<Response> _cadastrarAnimal(Request request) async {
  try {
    final payload = await request.readAsString();
    final data = jsonDecode(payload);

    final conn = await getDbConnection();
    await conn.execute(
      Sql.named('''
        INSERT INTO animais (brinco, nome, categoria, raca, sexo, data_nascimento, status)
        VALUES (@brinco, @nome, @categoria, @raca, @sexo, @data_nascimento, @status)
      '''),
      parameters: {
        'brinco': data['brinco'],
        'nome': data['nome'],
        'categoria': data['categoria'],
        'raca': data['raca'],
        'sexo': data['sexo'],
        'data_nascimento': data['data_nascimento'],
        'status': data['status'] ?? 'Ativo',
      },
    );
    await conn.close();

    return Response(
      201,
      body: jsonEncode({'mensagem': 'Animal cadastrado com sucesso!'}),
      headers: {'Content-Type': 'application/json'},
    );
  } catch (e) {
    return Response.internalServerError(
      body: jsonEncode({'erro': e.toString()}),
      headers: {'Content-Type': 'application/json'},
    );
  }
}

// 3. Rota PUT: Atualizar um animal existente pelo ID
Future<Response> _atualizarAnimal(Request request, String id) async {
  try {
    final animalId = int.tryParse(id);
    if (animalId == null) {
      return Response(
        400,
        body: jsonEncode({'erro': 'ID inválido'}),
        headers: {'Content-Type': 'application/json'},
      );
    }

    final payload = await request.readAsString();
    final data = jsonDecode(payload);

    final conn = await getDbConnection();
    final result = await conn.execute(
      Sql.named('''
        UPDATE animais
        SET brinco = @brinco,
            nome = @nome,
            categoria = @categoria,
            raca = @raca,
            sexo = @sexo,
            data_nascimento = @data_nascimento,
            status = @status
        WHERE id = @id
        RETURNING id;
      '''),
      parameters: {
        'id': animalId,
        'brinco': data['brinco'],
        'nome': data['nome'],
        'categoria': data['categoria'],
        'raca': data['raca'],
        'sexo': data['sexo'],
        'data_nascimento': data['data_nascimento'],
        'status': data['status'] ?? 'Ativo',
      },
    );
    await conn.close();

    if (result.isEmpty) {
      return Response.notFound(
        jsonEncode({'erro': 'Animal não encontrado'}),
        headers: {'Content-Type': 'application/json'},
      );
    }

    return Response.ok(
      jsonEncode({'mensagem': 'Animal atualizado com sucesso!'}),
      headers: {'Content-Type': 'application/json'},
    );
  } catch (e) {
    return Response.internalServerError(
      body: jsonEncode({'erro': e.toString()}),
      headers: {'Content-Type': 'application/json'},
    );
  }
}

// 4. Rota DELETE: Excluir um animal pelo ID
Future<Response> _excluirAnimal(Request request, String id) async {
  try {
    final animalId = int.tryParse(id);
    if (animalId == null) {
      return Response(
        400,
        body: jsonEncode({'erro': 'ID inválido'}),
        headers: {'Content-Type': 'application/json'},
      );
    }

    final conn = await getDbConnection();
    final result = await conn.execute(
      Sql.named('DELETE FROM animais WHERE id = @id RETURNING id;'),
      parameters: {'id': animalId},
    );
    await conn.close();

    if (result.isEmpty) {
      return Response.notFound(
        jsonEncode({'erro': 'Animal não encontrado'}),
        headers: {'Content-Type': 'application/json'},
      );
    }

    return Response.ok(
      jsonEncode({'mensagem': 'Animal excluído com sucesso!'}),
      headers: {'Content-Type': 'application/json'},
    );
  } catch (e) {
    return Response.internalServerError(
      body: jsonEncode({'erro': e.toString()}),
      headers: {'Content-Type': 'application/json'},
    );
  }
}

void main(List<String> args) async {
  final ip = InternetAddress.anyIPv4;
  final handler = Pipeline()
      .addMiddleware(logRequests())
      .addMiddleware(corsHeaders())
      .addHandler(_router.call);

  final port = int.parse(Platform.environment['PORT'] ?? '8080');
  final server = await serve(handler, ip, port);
  print('Servidor rodando em http://${server.address.host}:${server.port}');
}