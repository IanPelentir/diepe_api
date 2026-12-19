import 'dart:convert';

import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../../config/database.dart';
import '../../utils/http_responses.dart';

const Set<String> _allowedStatusGestacao = {
  'AGUARDANDO',
  'PRENHE',
  'FALHOU',
};

void registerInseminacoesRoutes(Router router) {
  router
    ..get('/inseminacoes', _listarInseminacoes)
    ..post('/inseminacoes', _criarInseminacao)
    ..put('/inseminacoes/<id>', _atualizarInseminacao)
    ..delete('/inseminacoes/<id>', _excluirInseminacao);
}

Map<String, dynamic> _serializeInseminacao(ResultRow row) {
  final map = serializeRow(row);
  return {
    'id': map['id'],
    'brinco_vaca': map['brinco_vaca'],
    'data_inseminacao': map['data_inseminacao'],
    'identificacao_semen': map['identificacao_semen'],
    'status_gestacao': map['status_gestacao'],
  };
}

class _ValidatedInseminacaoInput {
  final String brincoVaca;
  final DateTime dataInseminacao;
  final String identificacaoSemen;
  final String statusGestacao;

  const _ValidatedInseminacaoInput({
    required this.brincoVaca,
    required this.dataInseminacao,
    required this.identificacaoSemen,
    required this.statusGestacao,
  });

  Map<String, dynamic> toSqlParameters({int? id}) => {
    if (id != null) 'id': id,
    'brinco_vaca': brincoVaca,
    'data_inseminacao': dataInseminacao,
    'identificacao_semen': identificacaoSemen,
    'status_gestacao': statusGestacao,
  };
}

Future<(_ValidatedInseminacaoInput?, Response?)> _parseAndValidateInseminacao(
    Request request,
    ) async {
  final payload = await request.readAsString();
  if (payload.trim().isEmpty) {
    return (
    null,
    badRequest(
      'Corpo da requisição vazio',
      'Envie um objeto JSON válido com os dados da inseminação.',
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

  final rawData = decoded['data_inseminacao'];
  if (rawData is! String || rawData.trim().isEmpty) {
    return (
    null,
    badRequest(
      'Campo obrigatório ausente ou vazio: data_inseminacao',
      'Envie uma data no formato ISO-8601.',
    ),
    );
  }
  final dataInseminacao = DateTime.tryParse(rawData.trim());
  if (dataInseminacao == null) {
    return (
    null,
    badRequest(
      'Data de inseminação inválida',
      'Use o formato ISO-8601 válido.',
    ),
    );
  }

  final rawSemen = decoded['identificacao_semen'];
  final identificacaoSemen = rawSemen is String ? rawSemen.trim() : null;
  if (identificacaoSemen == null || identificacaoSemen.isEmpty) {
    return (
    null,
    badRequest(
      'Campo obrigatório ausente ou vazio: identificacao_semen',
      'O campo "identificacao_semen" deve ser uma string não vazia.',
    ),
    );
  }

  final rawStatus = decoded['status_gestacao'];
  String statusGestacao = 'AGUARDANDO';
  if (rawStatus != null) {
    if (rawStatus is! String) {
      return (
      null,
      badRequest(
        'Formato inválido para o campo "status_gestacao"',
        'Valores aceitos: AGUARDANDO, PRENHE ou FALHOU.',
      ),
      );
    }
    final trimmed = rawStatus.trim().toUpperCase();
    if (trimmed.isNotEmpty) {
      if (!_allowedStatusGestacao.contains(trimmed)) {
        return (
        null,
        badRequest(
          'Valor inválido para o campo "status_gestacao"',
          'Valores aceitos: AGUARDANDO, PRENHE ou FALHOU.',
        ),
        );
      }
      statusGestacao = trimmed;
    }
  }

  return (
  _ValidatedInseminacaoInput(
    brincoVaca: brincoVaca,
    dataInseminacao: dataInseminacao,
    identificacaoSemen: identificacaoSemen,
    statusGestacao: statusGestacao,
  ),
  null,
  );
}

int? _parseRouteId(String id) {
  final parsed = int.tryParse(id);
  if (parsed == null || parsed <= 0) return null;
  return parsed;
}

Future<Response> _listarInseminacoes(Request request) async {
  Connection? conn;
  try {
    conn = await getDbConnection();
    final result =
    await conn.execute('SELECT * FROM inseminacoes ORDER BY id DESC;');
    return jsonOk(result.map(_serializeInseminacao).toList());
  } catch (e) {
    return handleException(e);
  } finally {
    await conn?.close();
  }
}

Future<Response> _criarInseminacao(Request request) async {
  final (input, validationError) = await _parseAndValidateInseminacao(request);
  if (validationError != null) return validationError;

  Connection? conn;
  try {
    conn = await getDbConnection();
    final result = await conn.execute(
      Sql.named('''
        INSERT INTO inseminacoes (brinco_vaca, data_inseminacao, identificacao_semen, status_gestacao)
        VALUES (@brinco_vaca, @data_inseminacao, @identificacao_semen, @status_gestacao)
        RETURNING *;
      '''),
      parameters: input!.toSqlParameters(),
    );
    return jsonCreated(_serializeInseminacao(result.first));
  } catch (e) {
    return handleException(e);
  } finally {
    await conn?.close();
  }
}

Future<Response> _atualizarInseminacao(Request request, String id) async {
  final registroId = _parseRouteId(id);
  if (registroId == null) {
    return badRequest(
      'ID inválido',
      'O parâmetro "id" na rota deve ser um número inteiro positivo.',
    );
  }

  final (input, validationError) = await _parseAndValidateInseminacao(request);
  if (validationError != null) return validationError;

  Connection? conn;
  try {
    conn = await getDbConnection();
    final result = await conn.execute(
      Sql.named('''
        UPDATE inseminacoes
        SET brinco_vaca = @brinco_vaca,
            data_inseminacao = @data_inseminacao,
            identificacao_semen = @identificacao_semen,
            status_gestacao = @status_gestacao
        WHERE id = @id
        RETURNING *;
      '''),
      parameters: input!.toSqlParameters(id: registroId),
    );

    if (result.isEmpty) {
      return notFound(
        'Inseminação não encontrada',
        'Nenhuma inseminação encontrada com o ID $registroId.',
      );
    }

    return jsonOk(_serializeInseminacao(result.first));
  } catch (e) {
    return handleException(e);
  } finally {
    await conn?.close();
  }
}

Future<Response> _excluirInseminacao(Request request, String id) async {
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
      Sql.named('DELETE FROM inseminacoes WHERE id = @id RETURNING id;'),
      parameters: {'id': registroId},
    );

    if (result.isEmpty) {
      return notFound(
        'Inseminação não encontrada',
        'Nenhuma inseminação encontrada com o ID $registroId.',
      );
    }

    return jsonOk({'mensagem': 'Inseminação excluída com sucesso!'});
  } catch (e) {
    return handleException(e);
  } finally {
    await conn?.close();
  }
}