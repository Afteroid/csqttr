// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'package:flutter/material.dart';

import '../../l10n/app_locale.dart';
import '../../models/server_profile.dart';
import '../widgets/v2_buttons.dart';
import '../widgets/v2_tokens.dart';
import 'v2_dialog_container.dart';

class DeepLinkImportModal extends StatelessWidget {
  const DeepLinkImportModal({
    super.key,
    required this.profile,
    required this.hasHashes,
    required this.isDuplicate,
  });

  final ServerProfile profile;
  final bool hasHashes;
  final bool isDuplicate;

  static Future<bool> show(
    BuildContext context, {
    required ServerProfile profile,
    required bool hasHashes,
    required bool isDuplicate,
  }) async {
    final result = await showV2Dialog<bool>(
      context: context,
      builder: (_) => DeepLinkImportModal(
        profile: profile,
        hasHashes: hasHashes,
        isDuplicate: isDuplicate,
      ),
    );
    return result ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);

    return V2DialogContainer(
      title: S.importProfileTitle,
      subtitle: S.confirmImportTitle,
      actions: Row(
        children: [
          Expanded(
            child: V2PillButton(
              text: S.cancelButton,
              style: V2PillStyle.outline,
              onPressed: () => Navigator.of(context).pop(false),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: V2PillButton(
              text: S.importButton,
              style: V2PillStyle.primary,
              onPressed: () => Navigator.of(context).pop(true),
            ),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            S.confirmImportDesc,
            style: TextStyle(color: c.textSecondary, fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: c.field,
              borderRadius: BorderRadius.circular(V2Radii.row),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Icon(Icons.dns_outlined, size: 16, color: c.textSecondary),
                    const SizedBox(width: 8),
                    Text(
                      S.address,
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    Flexible(
                      child: Text(
                        profile.ip ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(
                      Icons.numbers_rounded,
                      size: 16,
                      color: c.textSecondary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      S.port,
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${profile.port ?? ''}',
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (hasHashes) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(Icons.vpn_key_outlined, size: 16, color: c.success),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    S.hashesWillUpdate,
                    style: TextStyle(
                      color: c.success,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (isDuplicate) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(Icons.warning_amber_rounded, size: 16, color: c.warning),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    S.duplicateWarning,
                    style: TextStyle(
                      color: c.warning,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
