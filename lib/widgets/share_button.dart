import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

/// Opens the phone's share sheet: WhatsApp, SMS, email and whatever else is installed.
Future<void> shareText(BuildContext context, String text, {String? subject}) async {
  final messenger = ScaffoldMessenger.of(context);
  // iPads need to know where to point the sheet.
  final box = context.findRenderObject() as RenderBox?;
  try {
    await SharePlus.instance.share(ShareParams(
      text: text,
      subject: subject,
      sharePositionOrigin: box != null && box.hasSize ? box.localToGlobal(Offset.zero) & box.size : null,
    ));
  } catch (e) {
    debugPrint('Could not share: $e');
    messenger.showSnackBar(const SnackBar(content: Text('Could not open sharing. Please try again.')));
  }
}

/// Amen, Share and Note side by side, close together. On a narrow phone they shrink a little instead of wrapping.
class ActionRow extends StatelessWidget {
  const ActionRow({super.key, required this.children, this.spacing = 0, this.alignment = Alignment.centerLeft});

  final List<Widget> children;
  final double spacing;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    const compact = ButtonStyle(
      padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 8)),
      minimumSize: WidgetStatePropertyAll(Size(48, 48)),
    );
    return TextButtonTheme(
      data: TextButtonThemeData(style: compact.merge(TextButtonTheme.of(context).style)),
      child: Align(
        alignment: alignment,
        child: FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisSize: MainAxisSize.min, spacing: spacing, children: children)),
      ),
    );
  }
}

/// Shares text through WhatsApp or any other app.
class ShareButton extends StatelessWidget {
  const ShareButton({super.key, required this.text, this.subject, this.style});

  final String text;
  final String? subject;

  /// Set on dark cards, where the button is outlined.
  final ButtonStyle? style;

  @override
  Widget build(BuildContext context) {
    const icon = Icon(Icons.share_outlined, size: 18);
    const label = Text('Share');
    void share() => shareText(context, text, subject: subject);
    return style == null
        ? TextButton.icon(onPressed: share, icon: icon, label: label)
        : OutlinedButton.icon(style: style, onPressed: share, icon: icon, label: label);
  }
}
