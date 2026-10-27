import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:url_launcher/url_launcher.dart';

import '../theme.dart';
import 'toast.dart';

/// Renders model output as GitHub-flavoured Markdown: headings, emphasis,
/// lists, links, block quotes, scrollable tables, and code blocks with a copy
/// button.
class MarkdownMessage extends StatelessWidget {
  const MarkdownMessage({super.key, required this.data});

  final String data;

  static const _monoFallback = [
    'Menlo',
    'Consolas',
    'Roboto Mono',
    'monospace',
  ];

  @override
  Widget build(BuildContext context) {
    return SelectionArea(
      child: MarkdownBody(
        data: data,
        // Models often use single newlines as line breaks.
        softLineBreak: true,
        extensionSet: md.ExtensionSet.gitHubWeb,
        styleSheet: _styleSheet(Theme.of(context)),
        builders: {'pre': _CodeBlockBuilder()},
        onTapLink: (text, href, title) => openExternalLink(context, href),
      ),
    );
  }

  static MarkdownStyleSheet _styleSheet(ThemeData theme) {
    final scheme = theme.colorScheme;
    final text = theme.textTheme;
    final body = text.bodyMedium!.copyWith(height: 1.5);
    final border = BorderSide(color: scheme.outlineVariant);
    return MarkdownStyleSheet.fromTheme(theme).copyWith(
      p: body,
      pPadding: EdgeInsets.zero,
      blockSpacing: 12,
      h1: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      h2: text.titleMedium?.copyWith(fontWeight: FontWeight.w700, fontSize: 18),
      h3: text.titleSmall?.copyWith(fontWeight: FontWeight.w700, fontSize: 16),
      h4: text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
      h1Padding: const EdgeInsets.only(top: 6),
      h2Padding: const EdgeInsets.only(top: 6),
      h3Padding: const EdgeInsets.only(top: 4),
      strong: const TextStyle(fontWeight: FontWeight.w700),
      em: const TextStyle(fontStyle: FontStyle.italic),
      del: const TextStyle(decoration: TextDecoration.lineThrough),
      a: const TextStyle(
        color: AppTheme.signal,
        decoration: TextDecoration.underline,
        decorationColor: AppTheme.signal,
      ),
      code: body.copyWith(
        fontFamily: 'monospace',
        fontFamilyFallback: _monoFallback,
        fontSize: (body.fontSize ?? 14) * 0.92,
        color: const Color(0xFFFFE27A),
        backgroundColor: scheme.surfaceContainerHighest,
      ),
      listBullet: body.copyWith(color: AppTheme.signal),
      listIndent: 22,
      listBulletPadding: const EdgeInsets.only(right: 6),
      blockquote: body.copyWith(color: scheme.onSurfaceVariant),
      blockquotePadding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
      blockquoteDecoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(8),
        border: const Border(
          left: BorderSide(color: AppTheme.signal, width: 3),
        ),
      ),
      horizontalRuleDecoration: BoxDecoration(border: Border(top: border)),
      tableHead: body.copyWith(fontWeight: FontWeight.w700),
      tableBody: body,
      tableHeadAlign: TextAlign.left,
      tableBorder: TableBorder.all(
        color: scheme.outlineVariant,
        borderRadius: BorderRadius.circular(10),
      ),
      tableColumnWidth: const _CappedIntrinsicColumnWidth(maxWidth: 260),
      tableCellsPadding: const EdgeInsets.symmetric(
        horizontal: 12,
        vertical: 8,
      ),
      tableHeadCellsPadding: const EdgeInsets.symmetric(
        horizontal: 12,
        vertical: 10,
      ),
      tableHeadCellsDecoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
      ),
      tableVerticalAlignment: TableCellVerticalAlignment.middle,
      tableScrollbarThumbVisibility:
          kIsWeb ||
          defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux,
      checkbox: body.copyWith(color: AppTheme.signal),
    );
  }
}

/// Sizes each column to its content but never wider than [maxWidth], so long
/// cells wrap. Extends [IntrinsicColumnWidth] because the markdown renderer
/// only makes tables horizontally scrollable for that type.
class _CappedIntrinsicColumnWidth extends IntrinsicColumnWidth {
  const _CappedIntrinsicColumnWidth({required this.maxWidth});

  final double maxWidth;

  @override
  double minIntrinsicWidth(Iterable<RenderBox> cells, double containerWidth) =>
      math.min(super.minIntrinsicWidth(cells, containerWidth), maxWidth);

  @override
  double maxIntrinsicWidth(Iterable<RenderBox> cells, double containerWidth) =>
      math.min(super.maxIntrinsicWidth(cells, containerWidth), maxWidth);
}

/// Fenced code: language label, copy button, horizontal scrolling.
class _CodeBlockBuilder extends MarkdownElementBuilder {
  @override
  bool isBlockElement() => true;

  @override
  Widget? visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    var code = element.textContent;
    if (code.endsWith('\n')) code = code.substring(0, code.length - 1);
    String? language;
    final first = element.children?.whereType<md.Element>().firstOrNull;
    final cls = first?.attributes['class'];
    if (cls != null && cls.startsWith('language-')) {
      language = cls.substring('language-'.length);
    }
    return _CodeBlock(code: code, language: language);
  }
}

class _CodeBlock extends StatelessWidget {
  const _CodeBlock({required this.code, this.language});

  final String code;
  final String? language;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(12, 2, 2, 2),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(12),
              ),
            ),
            child: Row(
              children: [
                Text(
                  language ?? 'code',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Copy code',
                  visualDensity: VisualDensity.compact,
                  iconSize: 16,
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: code));
                    if (!context.mounted) return;
                    showToast(
                      context,
                      'Code copied',
                      duration: const Duration(seconds: 1),
                    );
                  },
                  icon: const Icon(Icons.copy_rounded),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(12),
            child: Text(
              code,
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily: 'monospace',
                fontFamilyFallback: MarkdownMessage._monoFallback,
                height: 1.45,
                color: const Color(0xFFE6E6E6),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Opens an http(s) link in the browser; shows a toast if that fails.
Future<void> openExternalLink(BuildContext context, String? href) async {
  final uri = href == null ? null : Uri.tryParse(href);
  if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
    return;
  }
  final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!opened && context.mounted) {
    showToast(context, 'Could not open $href');
  }
}
