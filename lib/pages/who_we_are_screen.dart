import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:first_project/l10n/app_language.dart';

import 'package:first_project/theme/app_theme.dart';
Color get _blue => ac(Color(0xFF008FD4));
Color get _ink => fg(Color(0xFF182235));
Color get _body => fg(Color(0xFF52627B));
Color get _border => bd(Color(0xFFE3EBF4));

/// Public product information, shared by every account role.
class WhoWeAreScreen extends StatelessWidget {
  const WhoWeAreScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: bg(Colors.white),
    appBar: AppBar(
      backgroundColor: bg(Colors.white),
      surfaceTintColor: bg(Colors.white),
      centerTitle: true,
      leading: IconButton(
        tooltip: tr('Back'),
        onPressed: () => Navigator.maybePop(context),
        icon: Icon(
          Icons.arrow_back_ios_new,
          color: fg(Colors.black),
          size: 24,
        ),
      ),
      title: Text(
        tr('Who are we?'),
        style: TextStyle(
          color: fg(Color(0xFF64B9FA)),
          fontSize: 22,
          fontWeight: FontWeight.w400,
        ),
      ),
    ),
    body: SafeArea(
      top: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: ListView(
            padding: const EdgeInsetsDirectional.fromSTEB(24, 9, 24, 32),
            children: [
              Center(
                child: SvgPicture.asset(
                  'assets/images/about_logo.svg',
                  width: 240,
                  semanticsLabel: tr('DAWROK smart queue logo'),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                tr('DAWROK • Smart Queue'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: fg(Color(0xFF7C7D8B)),
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 5),
              _PurposeCard(
                title: tr('OUR MISSION'),
                subtitle: tr('Fair queues and dignified service'),
                icon: Icons.my_location_outlined,
                highlighted: true,
                body: tr('DAWROK turns crowded waiting lines into organized digital queues for any facility: banks, clinics, service centers and distribution points. Everyone gets a clear turn, a fair order and a dignified wait.'),
              ),
              const SizedBox(height: 16),
              _PurposeCard(
                title: tr('OUR VISION'),
                subtitle: tr('A turn for everyone, everywhere'),
                icon: Icons.visibility_outlined,
                body: tr('A connected service network where people book from their phone, arrive on time and are served at the right window, while facilities run their queues transparently.'),
              ),
              const SizedBox(height: 17),
              Text(
                tr('Core Values & Principles'),
                style: TextStyle(
                  color: _ink,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 17),
              LayoutBuilder(
                builder: (context, constraints) {
                  // Keep the three reference cards together on phones; allow large text
                  // to wrap into full-width cards rather than clipping their labels.
                  final stacked =
                      MediaQuery.textScalerOf(context).scale(13) > 19 ||
                      constraints.maxWidth < 290;
                  final  cards = [
                    _ValueCard(
                      label: tr('Transparency'),
                      icon: Icons.shield_outlined,
                    ),
                    _ValueCard(
                      label: tr('Dignity'),
                      icon: Icons.favorite_border,
                      color: bg(Color(0xFF00A884)),
                      background: bg(Color(0xFFD0FBE9)),
                    ),
                    _ValueCard(label: tr('Speed'), icon: Icons.bolt_outlined),
                  ];
                  if (stacked) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final card in cards)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: card,
                          ),
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: cards[0]),
                      const SizedBox(width: 8),
                      Expanded(child: cards[1]),
                      const SizedBox(width: 8),
                      Expanded(child: cards[2]),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _PurposeCard extends StatelessWidget {
  final String title, subtitle, body;
  final IconData icon;
  final bool highlighted;
  const _PurposeCard({
    required this.title,
    required this.subtitle,
    required this.body,
    required this.icon,
    this.highlighted = false,
  });
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: bg(Colors.white),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(
        color: highlighted ? bd(Color(0xFFDDF2FF)) : _border,
      ),
      boxShadow: const [
        BoxShadow(
          color: Color(0x062196F3),
          blurRadius: 10,
          offset: Offset(0, 4),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: bg(Color(0xFFF0FAFF)),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: bd(Color(0xFFDDF2FF))),
              ),
              child: Icon(icon, size: 20, color: _blue),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr(title),
                    style: TextStyle(
                      color: _ink,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    tr(subtitle),
                    style: TextStyle(
                      color: _blue,
                      fontSize: 11,
                      height: 1.3,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          tr(body),
          style: TextStyle(
            color: _body,
            fontSize: 12,
            height: 1.5,
            letterSpacing: .1,
          ),
        ),
      ],
    ),
  );
}

class _ValueCard extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color, background;
  _ValueCard({
    required this.label,
    required this.icon,
    Color? color,
    Color? background,
  }) : color = color ?? _blue,
       background = background ?? bg(const Color(0xFFE0F3FF));
  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 63),
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 8),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: _border),
      gradient: LinearGradient(
        begin: AlignmentDirectional.topStart,
        end: AlignmentDirectional.bottomEnd,
        colors: [bg(Colors.white), bg(Color(0xFFF7FAFD))],
      ),
      boxShadow: const [
        BoxShadow(
          color: Color(0x0D182235),
          blurRadius: 2,
          offset: Offset(0, 2),
        ),
      ],
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        CircleAvatar(
          radius: 12,
          backgroundColor: background,
          child: Icon(icon, size: 17, color: color),
        ),
        const SizedBox(height: 5),
        Text(
          tr(label),
          textAlign: TextAlign.center,
          style: TextStyle(
            color: _ink,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}
