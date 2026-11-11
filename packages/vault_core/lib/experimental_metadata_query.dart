/// Portable query semantics shared by the reference index and future adapters.
/// This is neither SQL nor an authorization or persistent snapshot token.
library;

import 'experimental_document_draft.dart';

final class ExperimentalMetadataQuery {
  static const semanticsVersion = 1;
  ExperimentalMetadataQuery({
    String text = '',
    this.personId,
    this.kind,
    this.newestFirst = true,
    this.limit = 50,
    this.scanBudget = 1024,
  }) : text = text.trim().toLowerCase() {
    if (text.length > 256 ||
        limit < 1 ||
        limit > 200 ||
        scanBudget < 1 ||
        scanBudget > 4096) {
      throw ArgumentError('Invalid search bounds');
    }
  }

  /// Literal substring, including percent/underscore/backslash. Normalization
  /// uses Dart trim/toLowerCase, not platform SQL collation or wildcard rules.
  final String text;
  final String? personId;
  final ExperimentalDocumentKind? kind;
  final bool newestFirst;
  final int limit, scanBudget;
}
