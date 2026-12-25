// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'package:flutter/material.dart';

import '../modals/v2_dialog_container.dart';
import 'v2_buttons.dart';
import 'v2_card.dart';
import 'v2_tokens.dart';

class V2SettingsSection extends StatelessWidget {
  const V2SettingsSection(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 4, top: 6),
      child: Text(
        title.toUpperCase(),
        style: TextStyle(
          color: c.textMuted,
          fontSize: 12,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.0,
        ),
      ),
    );
  }
}

class V2SettingRow extends StatelessWidget {
  const V2SettingRow({
    super.key,
    required this.title,
    this.subtitle,
    this.onTap,
    this.enabled = true,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final bool enabled;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final inModal = V2ModalScope.of(context);
    return V2Card(
      color: inModal ? c.field : c.bottomSurface,
      borderRadius: V2Radii.row,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      onTap: enabled ? onTap : null,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: enabled ? c.textPrimary : c.textMuted,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: c.textSecondary, fontSize: 12),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 10), trailing!],
          ],
        ),
      ),
    );
  }
}

/// Матовый переключатель 48x28dp без рамки (1-to-1 с `V2Switch` из V2SettingRow.kt).
class V2Switch extends StatelessWidget {
  const V2Switch({
    super.key,
    required this.checked,
    required this.onChanged,
    this.enabled = true,
  });

  final bool checked;
  final ValueChanged<bool> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final trackColor = !enabled
        ? c.field
        : checked
        ? c.contrast
        : c.field;
    final thumbColor = !enabled
        ? c.textMuted
        : checked
        ? c.onContrast
        : c.textSecondary;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: enabled ? () => onChanged(!checked) : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        width: 48,
        height: 28,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: trackColor,
          borderRadius: BorderRadius.circular(V2Radii.pill),
        ),
        child: AnimatedAlign(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          alignment: checked ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              color: thumbColor,
              shape: BoxShape.circle,
            ),
          ),
        ),
      ),
    );
  }
}

class V2InfoHelpButton extends StatelessWidget {
  const V2InfoHelpButton({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: 30,
        height: 30,
        child: Center(
          child: Icon(Icons.help_outline_rounded, size: 16, color: c.textMuted),
        ),
      ),
    );
  }
}

class V2SwitchSetting extends StatelessWidget {
  const V2SwitchSetting({
    super.key,
    required this.title,
    required this.checked,
    required this.onChanged,
    this.enabled = true,
    this.subtitle,
    this.onInfoClick,
  });

  final String title;
  final bool checked;
  final ValueChanged<bool> onChanged;
  final bool enabled;
  final String? subtitle;
  final VoidCallback? onInfoClick;

  @override
  Widget build(BuildContext context) {
    return V2SettingRow(
      title: title,
      subtitle: subtitle,
      enabled: enabled,
      onTap: enabled ? () => onChanged(!checked) : null,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (onInfoClick != null) ...[
            V2InfoHelpButton(onTap: onInfoClick!),
            const SizedBox(width: 6),
          ],
          V2Switch(checked: checked, onChanged: onChanged, enabled: enabled),
        ],
      ),
    );
  }
}

class V2ActionSetting extends StatelessWidget {
  const V2ActionSetting({
    super.key,
    required this.title,
    required this.action,
    required this.onTap,
    this.subtitle,
    this.enabled = true,
    this.onInfoClick,
  });

  final String title;
  final String action;
  final VoidCallback onTap;
  final String? subtitle;
  final bool enabled;
  final VoidCallback? onInfoClick;

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    return V2SettingRow(
      title: title,
      subtitle: subtitle,
      enabled: enabled,
      onTap: onTap,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (onInfoClick != null) ...[
            V2InfoHelpButton(onTap: onInfoClick!),
            const SizedBox(width: 4),
          ],
          Text(
            action,
            style: TextStyle(
              color: c.textSecondary,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 4),
          const V2Chevron(),
        ],
      ),
    );
  }
}

class V2DropdownPill extends StatelessWidget {
  const V2DropdownPill({
    super.key,
    required this.value,
    required this.options,
    required this.onSelected,
    this.enabled = true,
    this.optionLabel,
    this.onOptionInfo,
  });

  final String value;
  final List<String> options;
  final ValueChanged<String> onSelected;
  final bool enabled;
  final String Function(String)? optionLabel;
  final ValueChanged<String>? onOptionInfo;

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final inModal = V2ModalScope.of(context);
    final display = optionLabel?.call(value) ?? value;

    return Theme(
      data: Theme.of(context).copyWith(
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
      ),
      child: PopupMenuButton<String>(
        enabled: enabled,
        color: c.bottomSurface,
        elevation: 16,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: c.outline.withValues(alpha: 0.7)),
        ),
        padding: EdgeInsets.zero,
        menuPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        onSelected: onSelected,
        itemBuilder: (ctx) => [
          for (final opt in options)
            PopupMenuItem<String>(
              value: opt,
              height: 44,
              padding: EdgeInsets.zero,
              child: Container(
                margin: const EdgeInsets.symmetric(vertical: 2),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: opt == value ? c.field : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        optionLabel?.call(opt) ?? opt,
                        style: TextStyle(
                          color: opt == value ? c.textPrimary : c.textSecondary,
                          fontSize: 13,
                          fontWeight: opt == value
                              ? FontWeight.w800
                              : FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    if (opt == value)
                      Icon(Icons.check_rounded, size: 16, color: c.textPrimary),
                    if (onOptionInfo != null) ...[
                      const SizedBox(width: 6),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          Navigator.of(ctx).pop();
                          onOptionInfo!(opt);
                        },
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(
                            Icons.help_outline_rounded,
                            size: 16,
                            color: c.textMuted,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: inModal ? c.bottomSurface : c.field,
            borderRadius: BorderRadius.circular(V2Radii.button),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                display,
                style: TextStyle(
                  color: enabled ? c.textPrimary : c.textMuted,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: V2Sizes.iconSmall,
                color: enabled ? c.textPrimary : c.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class V2DropdownSetting extends StatelessWidget {
  const V2DropdownSetting({
    super.key,
    required this.title,
    required this.value,
    required this.options,
    required this.onSelected,
    this.enabled = true,
    this.optionLabel,
    this.onTitleInfo,
    this.onOptionInfo,
  });

  final String title;
  final String value;
  final List<String> options;
  final ValueChanged<String> onSelected;
  final bool enabled;
  final String Function(String)? optionLabel;
  final VoidCallback? onTitleInfo;
  final ValueChanged<String>? onOptionInfo;

  @override
  Widget build(BuildContext context) {
    return V2SettingRow(
      title: title,
      enabled: enabled,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (onTitleInfo != null) ...[
            V2InfoHelpButton(onTap: onTitleInfo!),
            const SizedBox(width: 8),
          ],
          V2DropdownPill(
            value: value,
            options: options,
            onSelected: onSelected,
            enabled: enabled,
            optionLabel: optionLabel,
            onOptionInfo: onOptionInfo,
          ),
        ],
      ),
    );
  }
}
