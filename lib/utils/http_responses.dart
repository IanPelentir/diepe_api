import 'dart:convert';

import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';

const Map<String, String> jsonHeaders = {
  'Content-Type': 'application/json',
};

/// Serializa uma linha do PostgreSQL para JSON, convertendo DateTime para ISO-8601.
Map<String, dynamic> serializeRow(ResultRow row) {
  final map = row.toColumnMap();
  map.updateAll((key, value) {
    if (value is DateTime) {
      return value.toIso8601String();
    }
    return value;
  });
  return map;
}

Response jsonOk(Object? data) {
  return Response.ok(
    jsonEncode(data),
    headers: jsonHeaders,
  );
}

Response jsonCreated(Object? data) {
  return Response(
    201,
    body: jsonEncode(data),
    headers: jsonHeaders,
  );
}

Response jsonError(int statusCode, String error, [String? details]) {
  final body = <String, dynamic>{
    'error': error,
    if (details != null && details.isNotEmpty) 'details': details,
  };
  return Response(
    statusCode,
    body: jsonEncode(body),
    headers: jsonHeaders,
  );
}

Response badRequest(String error, [String? details]) =>
    jsonError(400, error, details);

Response notFound(String error, [String? details]) =>
    jsonError(404, error, details);

Response conflict(String error, [String? details]) =>
    jsonError(409, error, details);

Response internalError(String error, [String? details]) =>
    jsonError(500, error, details);

/// Mapeia exceções do PostgreSQL e genéricas para respostas HTTP padronizadas.
Response handleException(Object error) {
  if (error is ServerException) {
    final detailText = (error.detail != null && error.detail!.isNotEmpty)
        ? error.detail!
        : error.message;

    switch (error.code) {
      case '23505': // unique_violation
        return conflict('Registro duplicado no banco de dados', detailText);
      case '23503': // foreign_key_violation
      case '23502': // not_null_violation
      case '23514': // check_violation
      case '22P02': // invalid_text_representation
        return badRequest('Violação de integridade nos dados enviados', detailText);
      default:
        return internalError('Erro ao processar operação no banco de dados', error.message);
    }
  }

  return internalError('Erro interno do servidor', error.toString());
}
