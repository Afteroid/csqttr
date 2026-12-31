// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'v2_tokens.dart';

class V2TextField extends StatefulWidget {
  const V2TextField({
    super.key,
    required this.controller,
    this.label,
    this.hint,
    this.errorText,
    this.isError = false,
    this.obscureText = false,
    this.enabled = true,
    this.keyboardType,
    this.inputFormatters,
    this.maxLines = 1,
    this.minLines,
    this.onChanged,
    this.leading,
    this.trailing,
  });

  final TextEditingController controller;
  final String? label;
  final String? hint;
  final String? errorText;
  final bool isError;
  final bool obscureText;
  final bool enabled;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final int maxLines;
  final int? minLines;
  final ValueChanged<String>? onChanged;
  final Widget? leading;
  final Widget? trailing;

  @override
  State<V2TextField> createState() => _V2TextFieldState();
}

class _V2TextFieldState extends State<V2TextField> {
  late bool _obscured;

  @override
  void initState() {
    super.initState();
    _obscured = widget.obscureText;
  }

  @override
  void didUpdateWidget(covariant V2TextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.obscureText != widget.obscureText) {
      _obscured = widget.obscureText;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final singleLine = widget.maxLines == 1 && !widget.obscureText
        ? true
        : widget.obscureText;
    final placeholder = widget.hint ?? widget.label ?? '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.label != null &&
            widget.label!.isNotEmpty &&
            widget.hint != null &&
            widget.hint != widget.label) ...[
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 6),
            child: Text(
              widget.label!,
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
        Container(
          constraints: const BoxConstraints(minHeight: V2Sizes.fieldHeight),
          decoration: BoxDecoration(
            color: c.field,
            borderRadius: BorderRadius.circular(V2Radii.field),
            border: widget.isError
                ? Border.all(color: c.error, width: 1.2)
                : null,
          ),
          padding: EdgeInsets.symmetric(
            horizontal: 16,
            vertical: singleLine ? 0 : 12,
          ),
          child: Row(
            crossAxisAlignment: singleLine
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: [
              if (widget.leading != null) ...[
                Padding(
                  padding: EdgeInsets.only(top: singleLine ? 0 : 2, right: 10),
                  child: widget.leading!,
                ),
              ],
              Expanded(
                child: TextField(
                  controller: widget.controller,
                  enabled: widget.enabled,
                  obscureText: _obscured,
                  keyboardType: widget.keyboardType,
                  inputFormatters: widget.inputFormatters,
                  maxLines: widget.obscureText ? 1 : widget.maxLines,
                  minLines: widget.minLines,
                  onChanged: widget.onChanged,
                  cursorColor: c.textPrimary,
                  style: TextStyle(
                    color: widget.enabled ? c.textPrimary : c.textMuted,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                  decoration: InputDecoration(
                    hintText: placeholder,
                    hintStyle: TextStyle(
                      color: c.textMuted,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      vertical: singleLine ? 16 : 2,
                    ),
                  ),
                ),
              ),
              if (widget.obscureText && widget.trailing == null)
                IconButton(
                  onPressed: () => setState(() => _obscured = !_obscured),
                  icon: Icon(
                    _obscured
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 18,
                    color: c.textSecondary,
                  ),
                ),
              if (widget.trailing != null) widget.trailing!,
            ],
          ),
        ),
        if (widget.errorText != null && widget.errorText!.isNotEmpty) ...[
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Text(
              widget.errorText!,
              style: TextStyle(
                color: c.error,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
