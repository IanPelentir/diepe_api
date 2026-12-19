import 'dart:convert';

import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../../config/database.dart';
import '../../utils/http_responses.dart';

const Set<String> _allowedTurnos = {'MANHA', 'TARDE'};

void registerProducaoLeiteRoutes(Router router) {
  router
    ..get('/producao-leite', _listarProducaoLeite)
    ..post('/producao-leite', _criarProducaoLeite)
    ..put('/producao-leite/<id>', _atualizarProducaoLeite)
    ..delete('/producao-leite/<id>', _excluirProducaoLeite);
}

Map<String, dynamic> _serializeProducaoLeite(ResultRow row) {
  final map = serializeRow(row);
  return {
    'id': map['id'],
    'brinco_vaca': map['brinco_vaca'],
    'data_ordenha': map['data_ordenha'],
    'turno': map['turno'],
    'quantidade_litros': map['quantidade_litros'],
  };
}

class _ValidatedProducaoInput {
  final String brincoVaca;
  final DateTime dataOrdenha;
  final String turno;
  final double quantidadeLitros;

  const _ValidatedProducaoInput({
    required this.brincoVaca,
    required this.dataOrdenha,
    required this.turno,
    required this.quantidadeLitros,
  });

  Map<String, dynamic> toSqlParameters({int? id}) => {
    if (id != null) 'id': id,
    'brinco_vaca': brincoVaca,
    'data_ordenha': dataOrdenha,
    'turno': turno,
    'quantidade_litros': quantidadeLitros,
  };
}

Future<(_ValidatedProducaoInput?, Response?)> _parseAndValidateProducao(
    Request request,
    ) async {
  final payload = await request.readAsString();
  if (payload.trim().isEmpty) {
    return (
    null,
    badRequest(
      'Corpo da requisição vazio',
      'Envie um objeto JSON válido com os dados da produção de leite.',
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

  final rawBrinco = decoded['brinco_vaca'];
  final brincoVaca = rawBrinco is String ? rawBrinco.trim() : null;
  if (brincoVaca == null || brincoVaca.isEmpty) {
    return (
    null,
    badRequest(
      'Campo obrigatório ausente ou vazio: brinco_vaca',
      'O campo "brinco_vaca" deve ser uma string não vazia.',
    ),
    );
  }

  final rawData = decoded['data_ordenha'];
  if (rawData is! String || rawData.trim().isEmpty) {
    return (
    null,
    badRequest(
      'Campo obrigatório ausente ou vazio: data_ordenha',
      'Envie uma data no formato ISO-8601.',
    ),
    );
  }
  final dataOrdenha = DateTime.tryParse(rawData.trim());
  if (dataOrdenha == null) {
    return (
    null,
    badRequest(
      'Data de ordenha inválida',
      'Use o formato ISO-8601 válido.',
    ),
    );
  }

  final rawTurno = decoded['turno'];
  final turno = rawTurno is String ? rawTurno.trim().toUpperCase() : null;
  if (turno == null || !_allowedTurnos.contains(turno)) {
    return (
    null,
    badRequest(
      'Valor inválido para o campo "turno"',
      'Valores aceitos: MANHA ou TARDE.',
    ),
    );
  }

  final rawLitros = decoded['quantidade_litros'];
  final double? litros = rawLitros is num
      ? rawLitros.toDouble()
      : (rawLitros is String ? double.tryParse(rawLitros.trim()) : null);
  if (litros == null || litros <= 0) {
    return (
    null,
    badRequest(
      'Valor inválido para o campo "quantidade_litros"',
      'Informe uma quantidade numérica maior que zero.',
    ),
    );
  }

  return (
  _ValidatedProducaoInput(
    brincoVaca: brincoVaca,
    dataOrdenha: dataOrdenha,
    turno: turno,
    quantidadeLitros: litros,
  ),
  null,
  );
}

int? _parseRouteId(String id) {
  final parsed = int.tryParse(id);
  if (parsed == null || parsed <= 0) return null;
  return parsed;
}

Future<Response> _listarProducaoLeite(Request request) async {
  Connection? conn;
  try {
    conn = await getDbConnection();
    final result = await conn.execute(
      'SELECT * FROM producao_leite ORDER BY id DESC;',
    );
    return jsonOk(result.map(_serializeProducaoLeite).toList());
  } catch (e) {
    return handleException(e);
  } finally {
    await conn?.close();
  }
}

Future<Response> _criarProducaoLeite(Request request) async {
  final (input, validationError) = await _parseAndValidateProducao(request);
  if (validationError != null) return validationError;

  Connection? conn;
  try {
    conn = await getDbConnection();
    final result = await conn.execute(
      Sql.named('''
        INSERT INTO producao_leite (brinco_vaca, data_ordenha, turno, quantidade_litros)
        VALUES (@brinco_vaca, @data_ordenha, @turno, @quantidade_litros)
        RETURNING *;
      '''),
      parameters: input!.toSqlParameters(),
    );
    return jsonCreated(_serializeProducaoLeite(result.first));
  } catch (e) {
    return handleException(e);
  } finally {
    await conn?.close();
  }
}

Future<Response> _atualizarProducaoLeite(Request request, String id) async {
  final registroId = _parseRouteId(id);
  if (registroId == null) {
    return badRequest(
      'ID inválido',
      'O parâmetro "id" na rota deve ser um número inteiro positivo.',
    );
  }

  final (input, validationError) = await _parseAndValidateProducao(request);
  if (validationError != null) return validationError;

  Connection? conn;
  try {
    conn = await getDbConnection();
    final result = await conn.execute(
      Sql.named('''
        UPDATE producao_leite
        SET brinco_vaca = @brinco_vaca,
            data_ordenha = @data_ordenha,
            turno = @turno,
            quantidade_litros = @quantidade_litros
        WHERE id = @id
        RETURNING *;
      '''),
      parameters: input!.toSqlParameters(id: registroId),
    );

    if (result.isEmpty) {
      return notFound(
        'Registro não encontrado',
        'Nenhuma produção de leite encontrada com o ID $registroId.',
      );
    }

    return jsonOk(_serializeProducaoLeite(result.first));
  } catch (e) {
    return handleException(e);
  } finally {
    await conn?.close();
  }
}

Future<Response> _excluirProducaoLeite(Request request, String id) async {
  final registroId = _parseRouteId(id);
  if (registroId == null) {
    return badRequest(
      'ID inválido',
      'O parâmetro "id" na rota deve ser um número inteiro positivo.',
    );
  }

  Connection? conn;
  try {
    conn = await getDbConnection();
    final result = await conn.execute(
      Sql.named('DELETE FROM producao_leite WHERE id = @id RETURNING id;'),
      parameters: {'id': registroId},
    );

    if (result.isEmpty) {
      return notFound(
        'Registro não encontrado',
        'Nenhuma produção de leite encontrada com o ID $registroId.',
      );
    }

    return jsonOk({'mensagem': 'Registro de produção excluído com sucesso!'});
  } catch (e) {
    return handleException(e);
  } finally {
    await conn?.close();
  }
}