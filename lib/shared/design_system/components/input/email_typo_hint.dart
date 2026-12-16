import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:givt_app/l10n/l10n.dart';
import 'package:givt_app/shared/design_system/theme/fun_theme.dart';

/// Non-blocking inline banner suggesting a common-provider email correction.
class EmailTypoHint extends StatelessWidget {
  const EmailTypoHint({
    required this.suggestion,
    required this.onAccept,
    required this.onDismiss,
    super.key,
  });

  final String suggestion;
  final VoidCallback onAccept;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = FunTheme.of(context);
    final baseStyle = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: theme.info30,
    );
    final linkStyle = baseStyle?.copyWith(
      color: theme.info30,
      fontWeight: theme.fontWeightStrong,
      decoration: TextDecoration.underline,
      decorationColor: theme.info30,
    );
    final message = context.l10n.emailTypoSuggestion(suggestion);
    final emailIndex = message.indexOf(suggestion);

    return Material(
      color: theme.info95,
      borderRadius: BorderRadius.circular(8),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              identifier: 'email-typo-suggestion',
              button: true,
              child: InkWell(
                key: const Key('email-typo-suggestion'),
                onTap: onAccept,
                borderRadius: const BorderRadius.horizontal(
                  left: Radius.circular(8),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: FaIcon(
                          FontAwesomeIcons.circleInfo,
                          size: 16,
                          color: theme.info40,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text.rich(
                          _suggestionSpan(
                            message: message,
                            emailIndex: emailIndex,
                            baseStyle: baseStyle,
                            linkStyle: linkStyle,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Semantics(
            identifier: 'email-typo-dismiss',
            label: context.l10n.emailTypoDismiss,
            button: true,
            child: InkWell(
              key: const Key('email-typo-dismiss'),
              onTap: onDismiss,
              borderRadius: const BorderRadius.horizontal(
                right: Radius.circular(8),
              ),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: FaIcon(
                  FontAwesomeIcons.xmark,
                  size: 16,
                  color: theme.info40,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  TextSpan _suggestionSpan({
    required String message,
    required int emailIndex,
    required TextStyle? baseStyle,
    required TextStyle? linkStyle,
  }) {
    if (emailIndex < 0) {
      return TextSpan(text: message, style: baseStyle);
    }
    return TextSpan(
      style: baseStyle,
      children: [
        TextSpan(text: message.substring(0, emailIndex)),
        TextSpan(text: suggestion, style: linkStyle),
        TextSpan(text: message.substring(emailIndex + suggestion.length)),
      ],
    );
  }
}
