// Bounded mechanical migration: only literal interface branches are wrapped.
// Never wrap arbitrary identifiers, document fields, saved names or photos.
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

bool interfaceOnly(Expression expression) {
  if (expression is SimpleStringLiteral) {
    return !{
      'DocSafe',
      'Google',
      'Apple',
      'Jordan (sample)',
      'self',
    }.contains(expression.value);
  }
  if (expression is ParenthesizedExpression)
    return interfaceOnly(expression.expression);
  if (expression is ConditionalExpression)
    return interfaceOnly(expression.thenExpression) &&
        interfaceOnly(expression.elseExpression);
  // These private state variables are app-owned status/error messages. Do not
  // generalize this rule to other identifiers or user-input fallbacks.
  if (expression is BinaryExpression && expression.operator.lexeme == '??') {
    return {
          '_guidance',
          '_downloadGuidance',
          '_inputGuidance',
        }.contains(expression.leftOperand.toSource()) &&
        interfaceOnly(expression.rightOperand);
  }
  return false;
}

class _Wrap extends RecursiveAstVisitor<void> {
  final edits = <(int, int)>[];
  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.target == null &&
        node.methodName.name == 'Text' &&
        node.argumentList.arguments.isNotEmpty &&
        interfaceOnly(node.argumentList.arguments.first))
      edits.add((node.methodName.offset, node.methodName.length));
    super.visitMethodInvocation(node);
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    if (node.constructorName.toSource() == 'Text' &&
        node.argumentList.arguments.isNotEmpty &&
        interfaceOnly(node.argumentList.arguments.first))
      edits.add((node.constructorName.offset, node.constructorName.length));
    super.visitInstanceCreationExpression(node);
  }
}

void main(List<String> arguments) {
  // Regression boundary for this source migration, not a runtime app test.
  const fixture =
      "void sample() { Text('Save'); Text(current ? 'Edit document' : 'Wallet locked'); Text(document.name); Text(name ?? 'Myself'); Text('DocSafe'); Text(person.name.isEmpty ? '?' : person.name); }";
  final boundary = _Wrap();
  parseString(content: fixture).unit.accept(boundary);
  if (boundary.edits.length != 2)
    throw StateError('Saved-data migration boundary failed');
  if (arguments.isNotEmpty &&
      (arguments.length != 1 || arguments.single != '--apply'))
    throw ArgumentError('Use --apply or no arguments');
  var count = 0;
  for (final file in Directory(
    'apps/docorg/lib',
  ).listSync(recursive: true).whereType<File>()) {
    if (!file.path.endsWith('.dart') ||
        file.path.contains('/l10n/') ||
        file.path.endsWith('_probe_main.dart') ||
        file.path.endsWith('/probe_main.dart'))
      continue;
    var source = file.readAsStringSync();
    final visitor = _Wrap();
    parseString(content: source).unit.accept(visitor);
    if (visitor.edits.isEmpty) continue;
    count += visitor.edits.length;
    print(
      '${file.path}: ${visitor.edits.length} literal interface expressions',
    );
    if (arguments.isEmpty) continue;
    for (final edit in visitor.edits..sort((a, b) => b.$1.compareTo(a.$1))) {
      source = source.replaceRange(edit.$1, edit.$1 + edit.$2, 'DocSafeText');
    }
    final relative =
        file.path.contains('/dev/') || file.path.contains('/widgets/')
        ? '../l10n/interface_text.dart'
        : 'l10n/interface_text.dart';
    if (!source.contains("import '$relative';"))
      source = "import '$relative';\n$source";
    file.writeAsStringSync(source);
  }
  print(
    '$count interface expressions ${arguments.isEmpty ? 'identified; no changes' : 'wrapped'}. Saved data expressions untouched.',
  );
}
