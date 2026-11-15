import 'package:flutter/material.dart';

import 'generated/app_localizations.dart';
import 'message_lookup.dart';

/// Use only for app-owned interface messages, never saved names or file content.
String interfaceMessage(BuildContext context, String message) =>
    translatedMessage(
      Localizations.of<AppLocalizations>(context, AppLocalizations) ??
          lookupAppLocalizations(const Locale('en')),
      message,
    );

/// Const-friendly interface text; saved/user-authored text stays a normal Text.
class DocSafeText extends StatelessWidget {
  const DocSafeText(
    this.message, {
    super.key,
    this.style,
    this.textAlign,
    this.maxLines,
    this.overflow,
    this.softWrap,
    this.semanticsLabel,
  });
  final String message;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;
  final bool? softWrap;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) => Text(
    interfaceMessage(context, message),
    style: style,
    textAlign: textAlign,
    maxLines: maxLines,
    overflow: overflow,
    softWrap: softWrap,
    semanticsLabel: semanticsLabel == null
        ? null
        : interfaceMessage(context, semanticsLabel!),
  );
}

/// App-scoped rather than global: locale changes keep Navigator and vault alive.
class DocSafeLocaleController extends ValueNotifier<Locale> {
  DocSafeLocaleController() : super(const Locale('en'));
  int revision = 0;

  void select(String languageCode) {
    final locale = Locale(languageCode);
    if (!AppLocalizations.supportedLocales.contains(locale)) {
      throw ArgumentError.value(
        languageCode,
        'languageCode',
        'Unavailable translation',
      );
    }
    revision++;
    value = locale;
  }
}

class DocSafeLocaleScope extends InheritedNotifier<DocSafeLocaleController> {
  const DocSafeLocaleScope({
    super.key,
    required DocSafeLocaleController controller,
    required super.child,
  }) : super(notifier: controller);

  static DocSafeLocaleController? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<DocSafeLocaleScope>()
      ?.notifier;
}
