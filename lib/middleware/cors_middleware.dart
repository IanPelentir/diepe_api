import 'dart:convert';

import 'package:shelf/shelf.dart';

const Map<String, String> corsHeadersMap = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, PUT, DELETE, OPTIONS',
  'Access-Control-Allow-Headers': 'Origin, Content-Type, Accept, Authorization',
};

/// Middleware para liberar acesso do Flutter Web (CORS) em todas as respostas,
/// incluindo preflight OPTIONS (204) e respostas de erro 4xx/5xx.
Middleware corsMiddleware() {
  return createMiddleware(
    requestHandler: (Request request) {
      if (request.method == 'OPTIONS') {
        return Response(204, headers: corsHeadersMap);
      }
      return null;
    },
    responseHandler: (Response response) {
      return response.change(headers: corsHeadersMap);
    },
    errorHandler: (Object error, StackTrace stackTrace) {
      if (error is HijackException) {
        throw error;
      }
      return Response.internalServerError(
        body: jsonEncode({
          'error': 'Erro interno do servidor',
          'details': error.toString(),
        }),
        headers: {
          'Content-Type': 'application/json',
          ...corsHeadersMap,
        },
      );
    },
  );
}
