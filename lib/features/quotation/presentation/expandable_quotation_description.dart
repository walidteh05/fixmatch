import 'package:flutter/material.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_text_styles.dart';

class ExpandableQuotationDescription extends StatelessWidget {
  const ExpandableQuotationDescription({
    required this.description,
    required this.messageId,
    required this.expanded,
    required this.onToggle,
    this.textStyle,
    super.key,
  });

  final String description;
  final String messageId;
  final bool expanded;
  final VoidCallback onToggle;
  final TextStyle? textStyle;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final style =
          textStyle ??
          AppTextStyles.bodyMedium.copyWith(color: AppColors.textPrimary);
      final painter = TextPainter(
        text: TextSpan(text: description, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 4,
      )..layout(maxWidth: constraints.maxWidth);
      final hasMore = painter.didExceedMaxLines;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            alignment: Alignment.topCenter,
            curve: Curves.easeInOut,
            child: Text(
              description,
              key: ValueKey('quotationDescription:$messageId'),
              softWrap: true,
              maxLines: expanded ? null : 4,
              overflow: expanded ? TextOverflow.visible : TextOverflow.ellipsis,
              style: style,
            ),
          ),
          if (hasMore)
            TextButton(
              key: ValueKey('quotationDescriptionToggle:$messageId'),
              onPressed: onToggle,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 3),
                minimumSize: const Size(0, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                alignment: Alignment.centerLeft,
              ),
              child: Text(
                expanded ? 'แสดงน้อยลง' : 'อ่านเพิ่มเติม',
                style: const TextStyle(
                  color: AppColors.brand,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      );
    },
  );
}
