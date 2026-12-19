import 'dart:convert';

import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../../config/database.dart';
import '../../utils/http_responses.dart';

const Set<String> _allowedCategorias = {
  'MEDICAMENTO',
  'VACINA',
  'MATERIAL DE APLICACAO',
  'RACAO',
  'SUPLEMENTO',
};

void registerInsumosRoutes(Router router) {
  router
    ..get('/insumos', _listarInsumos)
    ..post('/insumos', _criarInsumo)
    ..put('/insumos/<id>', _atualizarInsumo)
    ..delete('/insumos/<id>', _excluirInsumo);
}

Map<String, dynamic> _serializeInsumo(ResultRow row) {
  final map = serializeRow(row);
  return {
    'id': map['id'],
    'nome': map['nome'],
    'categoria': map['categoria'],
    'quantidade': map['quantidade'],
    'unidade': map['unidade'],
    'validade': map['validade'],
  };
}

class _ValidatedInsumoInput {
  final String nome;
  final String categoria;
  final double quantidade;
  final String unidade;
  final DateTime validade;

  const _ValidatedInsumoInput({
    required this.nome,
    required this.categoria,
    required this.quantidade,
    required this.unidade,
    required this.validade,
  });

  Map<String, dynamic> toSqlParameters({int? id}) => {
    if (id != null) 'id': id,
    'nome': nome,
    'categoria': categoria,
    'quantidade': quantidade,
    'unidade': unidade,
    'validade': validade,
  };
}

String? _normalizarCategoria(dynamic rawCategoria) {
  if (rawCategoria is! String) return null;
  final upper = rawCategoria.trim().toUpperCase();
  if (upper.isEmpty) return null;
  if (upper == 'RAÇÃO') return 'RACAO';
  if (upper == 'MATERIAIS DE APLICACAO') return 'MATERIAL DE APLICACAO';
  return upper;
}

Future<(_ValidatedInsumoInput?, Response?)> _parseAndValidateInsumo(
    Request request,
    ) async {
  final payload = await request.readAsString();
  if (payload.trim().isEmpty) {
    return (
    null,
    badRequest(
      'Corpo da requisição vazio',
      'Envie um objeto JSON válido com os dados do insumo.',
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

  final rawNome = decoded['nome'];
  final nome = rawNome is String ? rawNome.trim() : null;
  if (nome == null || nome.isEmpty) {
    return (
    null,
    badRequest(
      'Campo obrigatório ausente ou vazio: nome',
      'O campo "nome" deve ser uma string não vazia.',
    ),
    );
  }

  final categoria = _normalizarCategoria(decoded['categoria']);
  if (categoria == null || !_allowedCategorias.contains(categoria)) {
    return (
    null,
    badRequest(
      'Valor inválido para o campo "categoria"',
      'Valores aceitos: MEDICAMENTO, VACINA, MATERIAL DE APLICACAO, RACAO ou SUPLEMENTO.',
    ),
    );
  }

  final rawQtd = decoded['quantidade'];
  final double? quantidade = rawQtd is num
      ? rawQtd.toDouble()
      : (rawQtd is String ? double.tryParse(rawQtd.trim()) : null);
  if (quantidade == null || quantidade <= 0) {
    return (
    null,
    badRequest(
      'Valor inválido para o campo "quantidade"',
      'Informe uma quantidade numérica maior que zero.',
    ),
    );
  }

  final rawUnidade = decoded['unidade'];
  final unidade = rawUnidade is String ? rawUnidade.trim() : null;
  if (unidade == null || unidade.isEmpty) {
    return (
    null,
    badRequest(
      'Campo obrigatório ausente ou vazio: unidade',
      'O campo "unidade" deve ser uma string não vazia.',
    ),
    );
  }

  final rawValidade = decoded['validade'];
  if (rawValidade is! String || rawValidade.trim().isEmpty) {
    return (
    null,
    badRequest(
      'Campo obrigatório ausente ou vazio: validade',
      'Envie a data de validade no formato YYYY-MM-DD.',
    ),
    );
  }
  final validade = DateTime.tryParse(rawValidade.trim());
  if (validade == null) {
    return (
    null,
    badRequest(
      'Data de validade inválida',
      'Use o formato YYYY-MM-DD.',
    ),
    );
  }

  return (
  _ValidatedInsumoInput(
    nome: nome,
    categoria: categoria,
    quantidade: quantidade,
    unidade: unidade,
    validade: validade,
  ),
  null,
  );
}

int? _parseRouteId(String id) {
  final parsed = int.tryParse(id);
  if (parsed == null || parsed <= 0) return null;
  return parsed;
}

Future<Response> _listarInsumos(Request request) async {
  Connection? conn;
  try {
    conn = await getDbConnection();
    final result = await conn.execute('SELECT * FROM insumos ORDER BY id DESC;');
    return jsonOk(result.map(_serializeInsumo).toList());
  } catch (e) {
    return handleException(e);
  } finally {
    await conn?.close();
  }
}

Future<Response> _criarInsumo(Request request) async {
  final (input, validationError) = await _parseAndValidateInsumo(request);
  if (validationError != null) return validationError;

  Connection? conn;
  try {
    conn = await getDbConnection();
    final result = await conn.execute(
      Sql.named('''
        INSERT INTO insumos (nome, categoria, quantidade, unidade, validade)
        VALUES (@nome, @categoria, @quantidade, @unidade, @validade)
        RETURNING *;
      '''),
      parameters: input!.toSqlParameters(),
    );
    return jsonCreated(_serializeInsumo(result.first));
  } catch (e) {
    return handleException(e);
  } finally {
    await conn?.close();
  }
}

Future<Response> _atualizarInsumo(Request request, String id) async {
  final insumoId = _parseRouteId(id);
  if (insumoId == null) {
    return badRequest(
      'ID inválido',
      'O parâmetro "id" na rota deve ser um número inteiro positivo.',
    );
  }

  final (input, validationError) = await _parseAndValidateInsumo(request);
  if (validationError != null) return validationError;

  Connection? conn;
  try {
    conn = await getDbConnection();
    final result = await conn.execute(
      Sql.named('''
        UPDATE insumos
        SET nome = @nome,
            categoria = @categoria,
            quantidade = @quantidade,
            unidade = @unidade,
            validade = @validade
        WHERE id = @id
        RETURNING *;
      '''),
      parameters: input!.toSqlParameters(id: insumoId),
    );

    if (result.isEmpty) {
      return notFound(
        'Insumo não encontrado',
        'Nenhum insumo encontrado com o ID $insumoId.',
      );
    }

    return jsonOk(_serializeInsumo(result.first));
  } catch (e) {
    return handleException(e);
  } finally {
    await conn?.close();
  }
}

Future<Response> _excluirInsumo(Request request, String id) async {
  final insumoId = _parseRouteId(id);
  if (insumoId == null) {
    return badRequest(
      'ID inválido',
      'O parâmetro "id" na rota deve ser um número inteiro positivo.',
    );
  }

  Connection? conn;
  try {
    conn = await getDbConnection();
    final result = await conn.execute(
      Sql.named('DELETE FROM insumos WHERE id = @id RETURNING id;'),
      parameters: {'id': insumoId},
    );

    if (result.isEmpty) {
      return notFound(
        'Insumo não encontrado',
        'Nenhum insumo encontrado com o ID $insumoId.',
      );
    }

    return jsonOk({'mensagem': 'Insumo excluído com sucesso!'});
  } catch (e) {
    return handleException(e);
  } finally {
    await conn?.close();
  }
}