# Offline fonts for the first nine languages

15 November 2026. Requirement: render English, Hindi, Malayalam, Tamil, Kannada, Assamese, Bengali, Gujarati and Urdu without changing saved names, identifiers or document pixels. Translation completeness and readable glyphs are separate gates.

Use bundled Noto TrueType fallbacks, preserving the established primary `sans-serif` theme. No hosted font-loader dependency. Arabic includes Urdu; Bengali includes Assamese, including ৰ and ৱ. Urdu sample rows use RTL direction. Actual translations, directional layouts and native platform messages still need separate validation before a locale is enabled.

| Languages | Bundled family |
| --- | --- |
| Hindi | Noto Sans Devanagari |
| Malayalam | Noto Sans Malayalam |
| Tamil | Noto Sans Tamil |
| Kannada | Noto Sans Kannada |
| Assamese, Bengali | Noto Sans Bengali |
| Gujarati | Noto Sans Gujarati |
| Urdu | Noto Sans Arabic |

Assets are unmodified font binaries from official Google Fonts commit `cc39c4c2c304bc368c9b7c311ea2bcc6013299fe`. Local filenames omit variable-axis brackets; binary SHA256 hashes, exact source URLs, sizes and licenses are recorded in `apps/docorg/assets/fonts/manifest.json`. All seven hashes and license files were checked. Total raw font bytes: **4,109,436 (3.92 MiB)**. This is not a measured APK-size increase. Fonts cover saved names as well as UI; files/photos are not rewritten or translated.

SIL Open Font License 1.1 files are bundled and registered with Flutter's license registry. Original copyright/metadata files remain in the source tree. Recheck license and glyph/shaping/size evidence when replacing a font, adding a script, changing Flutter's renderer or adjusting caption size.

Primary evidence: Flutter supports [bundled TrueType/OpenType fonts](https://docs.flutter.dev/cookbook/design/fonts); official [Bengali metadata](https://raw.githubusercontent.com/google/fonts/cc39c4c2c304bc368c9b7c311ea2bcc6013299fe/ofl/notosansbengali/METADATA.pb) declares Assamese/Bengali, [Arabic metadata](https://raw.githubusercontent.com/google/fonts/cc39c4c2c304bc368c9b7c311ea2bcc6013299fe/ofl/notosansarabic/METADATA.pb) declares Urdu, and the [font license](https://raw.githubusercontent.com/google/fonts/cc39c4c2c304bc368c9b7c311ea2bcc6013299fe/ofl/notosansdevanagari/OFL.txt) permits bundling with its conditions. Sources checked 15 November. Local verification loads actual assets and renders nine representative script samples at body and action-caption sizes; passing that check does not establish complete translation or native-device acceptance.
