import 'dart:convert';

import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../../config/database.dart';
import '../../utils/http_responses.dart';

const Set<String> _allowedSexo = {'M', 'F'};
const Set<String> _allowedStatus = {
  'ATIVO',
  'COTADO_DESCARTE',
  'DESCARTADO',
};

/// Registra as rotas do módulo `/animais` no [Router] principal.
void registerAnimaisRoutes(Router router) {
  router
    ..get('/animais', _listarAnimais)
    ..post('/animais', _cadastrarAnimal)
    ..put('/animais/<id>', _atualizarAnimal)
    ..delete('/animais/<id>', _excluirAnimal);
}

Map<String, dynamic> _serializeAnimal(ResultRow row) {
  final map = serializeRow(row);
  return {
    'id': map['id'],
    'brinco': map['brinco'],
    'nome': map['nome'],
    'sexo': map['sexo'],
    'categoria': map['categoria'],
    'raca': map['raca'],
    'data_nascimento': map['data_nascimento'],
    'status': map['status'],
  };
}

class _ValidatedAnimalInput {
  final String brinco;
  final String? nome;
  final String sexo;
  final String categoria;
  final String raca;
  final DateTime? dataNascimento;
  final String status;

  const _ValidatedAnimalInput({
    required this.brinco,
    required this.nome,
    required this.sexo,
    required this.categoria,
    required this.raca,
    required this.dataNascimento,
    required this.status,
  });

  Map<String, dynamic> toSqlParameters({int? id}) => {
        if (id != null) 'id': id,
        'brinco': brinco,
        'nome': nome,
        'sexo': sexo,
        'categoria': categoria,
        'raca': raca,
        'data_nascimento': dataNascimento,
        'status': status,
      };
}

/// Faz o parse e validação completa do payload JSON de animal (POST/PUT).
/// Retorna `(_ValidatedAnimalInput, null)` em caso de sucesso, ou
/// `(null, Response)` com `400 Bad Request` em caso de erro de validação.
Future<(_ValidatedAnimalInput?, Response?)> _parseAndValidateAnimal(
  Request request,
) async {
  final payload = await request.readAsString();
  if (payload.trim().isEmpty) {
    return (
      null,
      badRequest(
        'Corpo da requisição vazio',
        'Envie um objeto JSON válido com os dados do animal.',
      ),
    );
  }

  final dynamic decoded;
  try {
    decoded = jsonDecode(payload);
  } on FormatException catch (e) {
    return (null, badRequest('JSON inválido', e.message));
  }

  if (decoded is! Map<String, dynamic>) {
    return (
      null,
      badRequest(
        'Formato de payload inválido',
        'O corpo da requisição deve ser um objeto JSON.',
      ),
    );
  }

  final brinco = _readRequiredString(decoded, 'brinco');
  if (brinco == null) {
    return (
      null,
      badRequest(
        'Campo obrigatório ausente ou vazio: brinco',
        'O campo "brinco" deve ser uma string não vazia.',
      ),
    );
  }

  final categoria = _readRequiredString(decoded, 'categoria');
  if (categoria == null) {
    return (
      null,
      badRequest(
        'Campo obrigatório ausente ou vazio: categoria',
        'O campo "categoria" deve ser uma string não vazia.',
      ),
    );
  }

  final raca = _readRequiredString(decoded, 'raca');
  if (raca == null) {
    return (
      null,
      badRequest(
        'Campo obrigatório ausente ou vazio: raca',
        'O campo "raca" deve ser uma string não vazia.',
      ),
    );
  }

  final rawSexo = decoded['sexo'];
  final sexo = rawSexo is String ? rawSexo.trim() : null;
  if (sexo == null || !_allowedSexo.contains(sexo)) {
    return (
      null,
      badRequest(
        'Valor inválido para o campo "sexo"',
        'Valores aceitos: M ou F.',
      ),
    );
  }

  final rawNome = decoded['nome'];
  if (rawNome != null && rawNome is! String) {
    return (
      null,
      badRequest(
        'Formato inválido para o campo "nome"',
        'O campo "nome" deve ser uma string ou nulo.',
      ),
    );
  }
  final String? nome =
      rawNome is String && rawNome.trim().isNotEmpty ? rawNome.trim() : null;

  final rawDataNascimento = decoded['data_nascimento'];
  DateTime? dataNascimento;
  if (rawDataNascimento != null) {
    if (rawDataNascimento is! String) {
      return (
        null,
        badRequest(
          'Formato inválido para o campo "data_nascimento"',
          'Envie uma data no formato ISO-8601 (ex: YYYY-MM-DD) ou nulo.',
        ),
      );
    }
    final trimmedDate = rawDataNascimento.trim();
    if (trimmedDate.isNotEmpty) {
      dataNascimento = DateTime.tryParse(trimmedDate);
      if (dataNascimento == null) {
        return (
          null,
          badRequest(
            'Data de nascimento inválida',
            'Use o formato ISO-8601 (ex: YYYY-MM-DD).',
          ),
        );
      }
    }
  }

  final rawStatus = decoded['status'];
  String status = 'ATIVO';
  if (rawStatus != null) {
    if (rawStatus is! String) {
      return (
        null,
        badRequest(
          'Formato inválido para o campo "status"',
          'Valores aceitos: ATIVO, COTADO_DESCARTE, DESCARTADO.',
        ),
      );
    }
    final trimmedStatus = rawStatus.trim();
    if (trimmedStatus.isNotEmpty) {
      if (!_allowedStatus.contains(trimmedStatus)) {
        return (
          null,
          badRequest(
            'Valor inválido para o campo "status"',
            'Valores aceitos: ATIVO, COTADO_DESCARTE, DESCARTADO.',
          ),
        );
      }
      status = trimmedStatus;
    }
  }

  return (
    _ValidatedAnimalInput(
      brinco: brinco,
      nome: nome,
      sexo: sexo,
      categoria: categoria,
      raca: raca,
      dataNascimento: dataNascimento,
      status: status,
    ),
    null,
  );
}

String? _readRequiredString(Map<String, dynamic> data, String key) {
  final value = data[key];
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

int? _parseRouteId(String id) {
  final parsed = int.tryParse(id);
  if (parsed == null || parsed <= 0) return null;
  return parsed;
}

// 1. GET /animais: Buscar todos os animais do banco
Future<Response> _listarAnimais(Request request) async {
  Connection? conn;
  try {
    conn = await getDbConnection();
    final result = await conn.execute('SELECT * FROM animais ORDER BY id DESC;');
    final animais = result.map(_serializeAnimal).toList();
    return jsonOk(animais);
  } catch (e) {
    return handleException(e);
  } finally {
    await conn?.close();
  }
}

// 2. POST /animais: Cadastrar um novo animal no banco
Future<Response> _cadastrarAnimal(Request request) async {
  final (input, validationError) = await _parseAndValidateAnimal(request);
  if (validationError != null) {
    return validationError;
  }

  Connection? conn;
  try {
    conn = await getDbConnection();
    final result = await conn.execute(
      Sql.named('''
        INSERT INTO animais (brinco, nome, sexo, categoria, raca, data_nascimento, status)
        VALUES (@brinco, @nome, @sexo, @categoria, @raca, @data_nascimento, @status)
        RETURNING *;
      '''),
      parameters: input!.toSqlParameters(),
    );

    return jsonCreated(_serializeAnimal(result.first));
  } catch (e) {
    return handleException(e);
  } finally {
    await conn?.close();
  }
}

// 3. PUT /animais/<id>: Atualizar um animal existente pelo ID
Future<Response> _atualizarAnimal(Request request, String id) async {
  final animalId = _parseRouteId(id);
  if (animalId == null) {
    return badRequest(
      'ID inválido',
      'O parâmetro "id" na rota deve ser um número inteiro positivo.',
    );
  }

  final (input, validationError) = await _parseAndValidateAnimal(request);
  if (validationError != null) {
    return validationError;
  }

  Connection? conn;
  try {
    conn = await getDbConnection();
    final result = await conn.execute(
      Sql.named('''
        UPDATE animais
        SET brinco = @brinco,
            nome = @nome,
            sexo = @sexo,
            categoria = @categoria,
            raca = @raca,
            data_nascimento = @data_nascimento,
            status = @status
        WHERE id = @id
        RETURNING *;
      '''),
      parameters: input!.toSqlParameters(id: animalId),
    );

    if (result.isEmpty) {
      return notFound(
        'Animal não encontrado',
        'Nenhum animal encontrado com o ID $animalId.',
      );
    }

    return jsonOk(_serializeAnimal(result.first));
  } catch (e) {
    return handleException(e);
  } finally {
    await conn?.close();
  }
}

// 4. DELETE /animais/<id>: Excluir um animal pelo ID
Future<Response> _excluirAnimal(Request request, String id) async {
  final animalId = _parseRouteId(id);
  if (animalId == null) {
    return badRequest(
      'ID inválido',
      'O parâmetro "id" na rota deve ser um número inteiro positivo.',
    );
  }

  Connection? conn;
  try {
    conn = await getDbConnection();
    final result = await conn.execute(
      Sql.named('DELETE FROM animais WHERE id = @id RETURNING id;'),
      parameters: {'id': animalId},
    );

    if (result.isEmpty) {
      return notFound(
        'Animal não encontrado',
        'Nenhum animal encontrado com o ID $animalId.',
      );
    }

    return jsonOk({'mensagem': 'Animal excluído com sucesso!'});
  } catch (e) {
    return handleException(e);
  } finally {
    await conn?.close();
  }
}
