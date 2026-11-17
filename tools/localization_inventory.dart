// Run with the pinned Flutter-tools analyzer package configuration. Inventory
// only: it never rewrites user-facing data or enables an incomplete language.
import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

class _Literals extends RecursiveAstVisitor<void> {
  final values = <String>{};
  bool interpolation = false;
  @override
  void visitSimpleStringLiteral(SimpleStringLiteral node) {
    if (node.value.trim().isNotEmpty) values.add(node.value);
  }

  @override
  void visitStringInterpolation(StringInterpolation node) {
    interpolation = true;
  }
}

class _Inventory extends RecursiveAstVisitor<void> {
  _Inventory(this.path, this.rows);
  final String path;
  final List<Map<String, Object?>> rows;
  // These are app-owned presentation messages, never saved names/content.
  static const messageFields = {
    'error',
    '_message',
    'progress',
    '_creationGuidance',
  };
  void record(String role, Expression expression) {
    final visitor = _Literals();
    expression.accept(visitor);
    rows.add({
      'file': path,
      'offset': expression.offset,
      'role': role,
      'strings': visitor.values.toList()..sort(),
      'interpolation': visitor.interpolation,
      'expression': expression.toSource(),
    });
  }

  void arguments(String name, ArgumentList arguments) {
    if (arguments.arguments.isEmpty) return;
    if (name == 'DocSafeText') record('explicit', arguments.arguments.first);
    if (name == 'Text') record('text-review', arguments.arguments.first);
    if (name == 'interfaceMessage' && arguments.arguments.length > 1)
      record('explicit', arguments.arguments[1]);
    if (name == '_action' &&
        arguments.arguments.length > 1 &&
        path.endsWith('/recovery_page.dart')) {
      record('explicit', arguments.arguments[1]);
    }
    for (final argument in arguments.arguments.whereType<NamedExpression>()) {
      final label = argument.name.label.name;
      if ((name == 'DocSafeIconAction' &&
              {'label', 'tooltip'}.contains(label)) ||
          (name == 'InputDecoration' &&
              {
                'labelText',
                'hintText',
                'helperText',
                'errorText',
              }.contains(label)) ||
          (name == 'Tooltip' && label == 'message') ||
          (name == 'Semantics' && label == 'label')) {
        record('interface-review', argument.expression);
      }
    }
  }

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    if (messageFields.contains(node.leftHandSide.toSource())) {
      record('explicit', node.rightHandSide);
    }
    super.visitAssignmentExpression(node);
  }

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    if (messageFields.contains(node.name.lexeme) && node.initializer != null) {
      record('explicit', node.initializer!);
    }
    super.visitVariableDeclaration(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.target == null) arguments(node.methodName.name, node.argumentList);
    super.visitMethodInvocation(node);
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    arguments(node.constructorName.toSource(), node.argumentList);
    super.visitInstanceCreationExpression(node);
  }
}

void main(List<String> arguments) {
  if (arguments.length != 1) throw ArgumentError('Output JSON path required');
  final rows = <Map<String, Object?>>[];
  for (final file in Directory(
    'apps/docorg/lib',
  ).listSync(recursive: true).whereType<File>()) {
    if (!file.path.endsWith('.dart') ||
        file.path.contains('/l10n/') ||
        file.path.endsWith('_probe_main.dart'))
      continue;
    parseString(content: file.readAsStringSync()).unit
        .accept(_Inventory(file.path, rows));
  }
  File(arguments.single)
      .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(rows));
  final explicit = rows
      .where((row) => row['role'] == 'explicit')
      .expand((row) => (row['strings'] as List<String>))
      .toSet();
  print(
    '${explicit.length} explicit interface strings; ${rows.length} source expressions inventoried. Review candidates manually; saved/user data must remain unchanged.',
  );
}
