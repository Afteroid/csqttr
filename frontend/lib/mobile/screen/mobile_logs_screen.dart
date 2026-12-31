// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/app_locale.dart';
import '../../service/logs.dart';
import '../modals/v2_dialog_container.dart';
import '../widgets/v2_buttons.dart';
import '../widgets/v2_card.dart';
import '../widgets/v2_tokens.dart';
import '../widgets/v2_top_bar.dart';

class MobileLogsScreen extends StatefulWidget {
  const MobileLogsScreen({
    super.key,
    required this.version,
    required this.onSettings,
    required this.onVersionClick,
  });

  final String version;
  final VoidCallback onSettings;
  final VoidCallback onVersionClick;

  @override
  State<MobileLogsScreen> createState() => _MobileLogsScreenState();
}

class _MobileLogsScreenState extends State<MobileLogsScreen> {
  final ScrollController _scrollCtrl = ScrollController();
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  bool _followLogs = true;
  bool _searchFocused = false;
  int _readCount = 0;
  int _lastVersion = -1;
  String _query = '';
  List<String>? _cachedFiltered;
  List<String>? _cachedSource;
  int? _cachedVersion;
  String? _cachedQuery;

  @override
  void initState() {
    super.initState();
    _lastVersion = LogService().version;
    _readCount = _filteredLines.length;
    LogService().addListener(_onLogsChanged);
    _scrollCtrl.addListener(_onScroll);
    _searchFocus.addListener(_onSearchFocusChanged);
    _searchCtrl.addListener(_onSearchChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _jumpToBottom());
  }

  @override
  void dispose() {
    LogService().removeListener(_onLogsChanged);
    _scrollCtrl.removeListener(_onScroll);
    _searchFocus.removeListener(_onSearchFocusChanged);
    _searchCtrl.removeListener(_onSearchChanged);
    _scrollCtrl.dispose();
    _searchFocus.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  List<String> get _filteredLines {
    final logs = LogService();
    final all = logs.lines;
    final ver = logs.version;
    if (!identical(all, _cachedSource) ||
        ver != _cachedVersion ||
        _query != _cachedQuery) {
      _cachedSource = all;
      _cachedVersion = ver;
      _cachedQuery = _query;
      _cachedFiltered = _query.isEmpty
          ? all
          : all
                .where((line) => line.toLowerCase().contains(_query))
                .toList(growable: false);
    }
    return _cachedFiltered!;
  }

  void _onSearchFocusChanged() {
    final focused = _searchFocus.hasFocus;
    if (focused == _searchFocused) return;
    if (mounted) setState(() => _searchFocused = focused);
  }

  void _onSearchChanged() {
    final next = _searchCtrl.text.trim().toLowerCase();
    final changed = next != _query;
    _query = next;
    if (changed && _followLogs) {
      _readCount = _filteredLines.length;
      WidgetsBinding.instance.addPostFrameCallback((_) => _jumpToBottom());
    }
    if (mounted) setState(() {});
  }

  void _onLogsChanged() {
    final ver = LogService().version;
    if (ver == _lastVersion) return;
    _lastVersion = ver;
    if (_followLogs) {
      _readCount = _filteredLines.length;
      WidgetsBinding.instance.addPostFrameCallback((_) => _jumpToBottom());
    }
    if (mounted) setState(() {});
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    final atBottom = pos.pixels >= pos.maxScrollExtent - 24;
    if (atBottom != _followLogs) {
      setState(() {
        _followLogs = atBottom;
        if (atBottom) _readCount = _filteredLines.length;
      });
    }
  }

  void _jumpToBottom() {
    if (!_scrollCtrl.hasClients) return;
    _scrollCtrl.jumpTo(_scrollCtrl.position.maxScrollExtent);
  }

  Future<void> _copyLogs() async {
    final lines = _filteredLines;
    if (lines.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: lines.join('\n')));
    if (mounted) showMobileToast(context, S.mobLogsCopied);
  }

  Future<void> _confirmClear() async {
    final confirmed = await showV2Dialog<bool>(
      context: context,
      builder: (ctx) => V2DialogContainer(
        title: S.mobLogsClearTitle,
        subtitle: S.mobLogsClearSubtitle,
        icon: Icons.delete_rounded,
        actions: Row(
          children: [
            Expanded(
              child: V2PillButton(
                text: S.cancelButton,
                style: V2PillStyle.outline,
                height: 50,
                onPressed: () => Navigator.of(ctx).pop(false),
              ),
            ),
            const SizedBox(width: V2Spacing.sm),
            Expanded(
              child: V2PillButton(
                text: S.mobLogsClearAction,
                style: V2PillStyle.contrast,
                height: 50,
                onPressed: () => Navigator.of(ctx).pop(true),
              ),
            ),
          ],
        ),
        child: const SizedBox.shrink(),
      ),
    );
    if (confirmed == true) {
      LogService().clear();
      setState(() {
        _followLogs = true;
        _readCount = 0;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final allLines = LogService().lines;
    final lines = _filteredLines;
    final unread = _followLogs ? 0 : (lines.length - _readCount).clamp(0, 999);
    final rawQuery = _searchCtrl.text.trim();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: V2Sizes.screenPadding),
      child: Column(
        children: [
          V2TopBar(
            version: widget.version,
            title: S.mobTabLogs,
            onSettings: widget.onSettings,
            onVersionClick: widget.onVersionClick,
          ),
          const SizedBox(height: 6),
          Container(
            height: 42,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: c.bottomSurface,
              borderRadius: BorderRadius.circular(V2Radii.field),
              border: Border.all(
                color: _searchFocused
                    ? c.textPrimary.withValues(alpha: 0.35)
                    : c.outline,
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.search_rounded, size: 17, color: c.textSecondary),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    key: const ValueKey('v2_logs_search_field'),
                    controller: _searchCtrl,
                    focusNode: _searchFocus,
                    style: TextStyle(color: c.textPrimary, fontSize: 13),
                    cursorColor: c.textPrimary,
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: S.searchLogs,
                      hintStyle: TextStyle(color: c.textMuted, fontSize: 13),
                    ),
                  ),
                ),
                if (_searchCtrl.text.isNotEmpty)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _searchCtrl.clear,
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(
                        Icons.close_rounded,
                        size: 16,
                        color: c.textSecondary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: V2Card(
                color: c.bottomSurface,
                borderRadius: V2Radii.terminal,
                padding: EdgeInsets.zero,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(V2Radii.terminal),
                  child: Stack(
                    children: [
                      if (allLines.isEmpty)
                        Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.terminal_rounded,
                                  size: 38,
                                  color: c.terminalMuted,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  S.mobLogsEmpty,
                                  style: TextStyle(
                                    color: c.textPrimary,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  S.mobLogsEmptyHint,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: c.terminalMuted,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      else if (lines.isEmpty)
                        Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              S.mobLogsNothingFound(rawQuery),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: c.terminalMuted,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        )
                      else
                        ListView.builder(
                          controller: _scrollCtrl,
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 72),
                          itemCount: lines.length,
                          itemBuilder: (context, index) => _LogLineRow(
                            raw: lines[index],
                            textColor: c.textPrimary,
                            mutedColor: c.terminalMuted,
                          ),
                        ),
                      if (!_followLogs && lines.isNotEmpty)
                        Align(
                          alignment: Alignment.bottomCenter,
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: Material(
                              color: V2Colors.inkDarkElevated,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(
                                  V2Radii.pill,
                                ),
                                side: const BorderSide(
                                  color: V2Colors.onInkDarkSubtle,
                                ),
                              ),
                              elevation: 6,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(
                                  V2Radii.pill,
                                ),
                                onTap: () {
                                  setState(() {
                                    _followLogs = true;
                                    _readCount = lines.length;
                                  });
                                  _jumpToBottom();
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 9,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.keyboard_arrow_down_rounded,
                                        size: 18,
                                        color: V2Colors.onInkDark,
                                      ),
                                      if (unread > 0) ...[
                                        const SizedBox(width: 6),
                                        Text(
                                          unread > 99 ? '99+' : '$unread',
                                          style: const TextStyle(
                                            color: V2Colors.onInkDark,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            fontFamily: V2Fonts.mono,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (allLines.isNotEmpty)
                        Align(
                          alignment: Alignment.bottomRight,
                          child: Padding(
                            padding: const EdgeInsets.only(
                              right: 12,
                              bottom: 10,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: 44,
                                  height: 44,
                                  child: IconButton(
                                    onPressed: _confirmClear,
                                    icon: Icon(
                                      Icons.delete_rounded,
                                      color: c.textPrimary,
                                      size: 24,
                                    ),
                                  ),
                                ),
                                if (lines.isNotEmpty) ...[
                                  const SizedBox(width: 2),
                                  SizedBox(
                                    width: 44,
                                    height: 44,
                                    child: IconButton(
                                      onPressed: _copyLogs,
                                      icon: Icon(
                                        Icons.content_copy_rounded,
                                        color: c.textPrimary,
                                        size: 24,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LogLineRow extends StatelessWidget {
  const _LogLineRow({
    required this.raw,
    required this.textColor,
    required this.mutedColor,
  });

  final String raw;
  final Color textColor;
  final Color mutedColor;

  static final RegExp _tsRegex = RegExp(r'^\[(\d{2}:\d{2}:\d{2})\]\s*');
  static final RegExp _tagRegex = RegExp(r'^\[([A-Za-z0-9_\-]+)\]\s*');
  static final RegExp _countRegex = RegExp(r'\s*[\(\[]x(\d+)[\)\]]\s*$');

  @override
  Widget build(BuildContext context) {
    var rest = raw.trim();
    var time = '';
    final tsMatch = _tsRegex.firstMatch(rest);
    if (tsMatch != null) {
      time = tsMatch.group(1) ?? '';
      rest = rest.substring(tsMatch.end);
    }

    var count = 1;
    final countMatch = _countRegex.firstMatch(rest);
    if (countMatch != null) {
      count = int.tryParse(countMatch.group(1)!) ?? 1;
      rest = rest.substring(0, countMatch.start).trimRight();
    }

    var tag = 'INFO';
    final tagMatch = _tagRegex.firstMatch(rest);
    if (tagMatch != null) {
      tag = tagMatch.group(1)!.toUpperCase();
      rest = rest.substring(tagMatch.end);
    }

    final isErr = LogService.isErrorLine(raw);
    final isSuccess =
        !isErr &&
        (raw.contains('\u2713') ||
            tag == 'OK' ||
            rest.toLowerCase().contains('ready') ||
            rest.toLowerCase().contains('connected'));

    final Color badgeBg;
    final Color badgeText;
    if (isErr) {
      badgeBg = V2Colors.tagErrorBg;
      badgeText = V2Colors.tagErrorText;
    } else if (isSuccess) {
      badgeBg = V2Colors.tagSuccessBg;
      badgeText = V2Colors.tagSuccessText;
    } else {
      badgeBg = V2Colors.tagInfoBg;
      badgeText = V2Colors.tagInfoText;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (time.isNotEmpty) ...[
            SizedBox(
              width: 56,
              child: Text(
                time,
                style: TextStyle(
                  color: mutedColor,
                  fontSize: 11,
                  height: 1.45,
                  fontFamily: V2Fonts.mono,
                ),
              ),
            ),
            const SizedBox(width: 6),
          ],
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: badgeBg,
              borderRadius: BorderRadius.circular(V2Radii.pill),
            ),
            child: Text(
              tag,
              style: TextStyle(
                color: badgeText,
                fontSize: 10,
                fontWeight: FontWeight.w700,
                fontFamily: V2Fonts.mono,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              rest,
              style: TextStyle(
                color: textColor,
                fontSize: 12,
                height: 1.4,
                fontFamily: V2Fonts.mono,
                fontWeight: isErr ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
          if (count > 1) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: V2Colors.tagCountBg,
                borderRadius: BorderRadius.circular(V2Radii.pill),
              ),
              child: Text(
                'x$count',
                style: const TextStyle(
                  color: V2Colors.tagCountText,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  fontFamily: V2Fonts.mono,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
