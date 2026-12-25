// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../l10n/app_locale.dart';
import '../../service/deploy_service.dart';
import '../../service/server_media_cache.dart';
import 'v2_card.dart';
import 'v2_tokens.dart';

/// Карточка сервера по макетам `Group 687.svg` / `Group 688.svg` (`Unbounded`).
class V2ServerCard extends StatelessWidget {
  const V2ServerCard({
    super.key,
    required this.server,
    this.nameOverride,
    this.hostOverride,
    this.onTap,
    this.onMediaTap,
    this.showMediaEditBadge = false,
    this.showChevron = true,
  });

  final DeployServerConfig server;
  final String? nameOverride;
  final String? hostOverride;
  final VoidCallback? onTap;
  final VoidCallback? onMediaTap;
  final bool showMediaEditBadge;
  final bool showChevron;

  static const String _chevronSvg = '''
<svg viewBox="1140 46 28 45" fill="none" xmlns="http://www.w3.org/2000/svg">
  <path d="M1145.12 50.75L1162.87 68.5L1145.12 86.25" stroke="#FFFFFF" stroke-width="6" stroke-linecap="round" stroke-linejoin="round"/>
</svg>''';

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final isDark = V2ThemeScope.isDarkOf(context);
    final rawName = (nameOverride ?? server.name).trim();
    final rawHost = (hostOverride ?? server.host).trim();
    final title = rawName.isNotEmpty ? rawName : S.mobDeployDefaultServerName;
    final ip = rawHost.isNotEmpty ? rawHost : S.mobDeployIpNotSet;

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 360.0;
        final s = (maxW / 1214.0).clamp(0.22, 0.42);
        final cardHeight = 348.0 * s;
        final radius = 30.0 * s;
        final thumbSize = 320.0 * s;
        final padLeft = 13.0 * s;
        final padVert = 14.0 * s;
        final padRight = 51.0 * s;
        final gap = 33.0 * s;
        final textTop = (40.0 - 14.0) * s;

        Widget thumb = V2ServerThumb(
          server: server,
          size: thumbSize,
          radius: radius,
          iconSize: (116.0 * s).clamp(28.0, 44.0),
          showEditBadge: showMediaEditBadge,
        );

        if (onMediaTap != null) {
          thumb = GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onMediaTap,
            child: thumb,
          );
        }

        return V2Card(
          onTap: onTap,
          color: c.bottomSurface,
          borderRadius: radius,
          padding: EdgeInsets.fromLTRB(padLeft, padVert, padRight, padVert),
          child: SizedBox(
            height: cardHeight - padVert * 2,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                thumb,
                SizedBox(width: gap),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(top: textTop),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: V2Fonts.unbounded,
                                  color: c.textPrimary,
                                  fontSize: (52.0 * s).clamp(14.0, 20.0),
                                  height: 1.25,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (showChevron) ...[
                              SizedBox(width: 16.0 * s),
                              SvgPicture.string(
                                _chevronSvg,
                                width: (28.0 * s).clamp(8.0, 14.0),
                                height: (45.0 * s).clamp(13.0, 22.0),
                                colorFilter: ColorFilter.mode(
                                  c.textPrimary,
                                  BlendMode.srcIn,
                                ),
                              ),
                            ],
                          ],
                        ),
                        SizedBox(height: 10.0 * s),
                        Text(
                          ip,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: V2Fonts.unbounded,
                            color: isDark
                                ? const Color(0xFF919191)
                                : c.textSecondary,
                            fontSize: (34.0 * s).clamp(11.0, 15.0),
                            height: 1.2,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class V2ServerThumb extends StatelessWidget {
  const V2ServerThumb({
    super.key,
    required this.server,
    required this.size,
    required this.radius,
    required this.iconSize,
    this.showEditBadge = false,
  });

  final DeployServerConfig server;
  final double size;
  final double radius;
  final double iconSize;
  final bool showEditBadge;

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final mediaPath = server.mediaPath.trim();
    final mediaExists = mediaPath.isNotEmpty && File(mediaPath).existsSync();
    final isVideo = server.mediaType == 'video';

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: c.field,
        borderRadius: BorderRadius.circular(radius),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (mediaExists && isVideo && Platform.isAndroid)
            _LoopingVideoThumb(
              path: mediaPath,
              fallbackColor: server.deployed ? c.textPrimary : c.textSecondary,
              iconSize: iconSize,
            )
          else if (mediaExists)
            Image.file(
              File(mediaPath),
              fit: BoxFit.cover,
              cacheWidth: 280,
              gaplessPlayback: true,
              errorBuilder: (ctx, error, stack) => Center(
                child: Icon(
                  Icons.dns_rounded,
                  size: iconSize,
                  color: server.deployed ? c.textPrimary : c.textSecondary,
                ),
              ),
            )
          else
            Center(
              child: Icon(
                Icons.dns_rounded,
                size: iconSize,
                color: server.deployed ? c.textPrimary : c.textSecondary,
              ),
            ),
          if (showEditBadge)
            Positioned(
              right: 6,
              bottom: 6,
              child: Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.62),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.2),
                    width: 0.8,
                  ),
                ),
                alignment: Alignment.center,
                child: const Icon(
                  Icons.edit_rounded,
                  size: 13,
                  color: Colors.white,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _LoopingVideoThumb extends StatefulWidget {
  const _LoopingVideoThumb({
    required this.path,
    required this.fallbackColor,
    required this.iconSize,
  });

  final String path;
  final Color fallbackColor;
  final double iconSize;

  @override
  State<_LoopingVideoThumb> createState() => _LoopingVideoThumbState();
}

class _LoopingVideoThumbState extends State<_LoopingVideoThumb> {
  final ServerMediaCache _cache = ServerMediaCache.instance;

  ServerVideoEntry? _entry;
  int _generation = 0;
  bool _tickerEnabled = false;
  bool _playingSent = false;
  int? _playingTextureId;

  @override
  void initState() {
    super.initState();
    _mountPath(widget.path);
  }

  void _mountPath(String path) {
    final cached = _cache.getCached(path);
    _entry = cached;
    if (cached == null) {
      unawaited(_ensurePrepared(path));
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.valuesOf(context).enabled;
    final modalVisible = ModalRoute.of(context)?.isCurrent ?? true;
    final shouldPlay = enabled && modalVisible;
    if (shouldPlay != _tickerEnabled) {
      _tickerEnabled = shouldPlay;
      _syncPlayback();
    }
  }

  @override
  void didUpdateWidget(covariant _LoopingVideoThumb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _generation++;
      _stopPlaying();
      _mountPath(widget.path);
      _syncPlayback();
    }
  }

  Future<void> _ensurePrepared(String path) async {
    final gen = ++_generation;
    final entry = await _cache.ensurePrepared(path);
    if (!mounted ||
        gen != _generation ||
        path != widget.path ||
        entry == null) {
      return;
    }
    if (_entry?.textureId != entry.textureId ||
        _entry?.width != entry.width ||
        _entry?.height != entry.height) {
      setState(() => _entry = entry);
    }
    _syncPlayback();
  }

  void _syncPlayback() {
    final entry = _entry;
    if (entry == null) return;
    if (_tickerEnabled) {
      if (!_playingSent || _playingTextureId != entry.textureId) {
        _stopPlaying();
        _playingSent = true;
        _playingTextureId = entry.textureId;
        unawaited(_cache.setPlaying(entry.textureId, true));
      }
    } else {
      _stopPlaying();
    }
  }

  void _stopPlaying() {
    final id = _playingTextureId;
    if (_playingSent && id != null) {
      _playingSent = false;
      _playingTextureId = null;
      unawaited(_cache.setPlaying(id, false));
    }
  }

  @override
  void dispose() {
    _generation++;
    _stopPlaying();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final entry = _entry;
    if (entry == null) {
      return Center(
        child: Icon(
          Icons.videocam_rounded,
          size: widget.iconSize,
          color: widget.fallbackColor,
        ),
      );
    }
    return RepaintBoundary(
      child: SizedBox.expand(
        child: FittedBox(
          fit: BoxFit.cover,
          clipBehavior: Clip.hardEdge,
          child: SizedBox(
            width: entry.width,
            height: entry.height,
            child: Texture(textureId: entry.textureId),
          ),
        ),
      ),
    );
  }
}
