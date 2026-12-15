import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'dart:math' as math;

import '../services/app_auth_service.dart';
import '../services/pending_signup.dart';
import 'citizen_id_verification_screen.dart';
import 'package:first_project/l10n/app_language.dart';

import 'package:first_project/theme/app_theme.dart';
class Splash extends StatefulWidget {
  const Splash({super.key});

  @override
  State<Splash> createState() => _SplashState();
}

class _SplashState extends State<Splash> {
  @override
  void initState() {
    super.initState();
    _continueToApp();
  }

  Future<void> _continueToApp() async {
    await Future<void>.delayed(const Duration(seconds: 2));
    final route = await AppAuthService.instance.destinationForCurrentSession();
    if (!mounted) return;
    // Android may have closed the app while the citizen was on the ID card
    // step of sign-up. Bring them back to that step, not to the login screen.
    if (route == 'onboarding' || route == 'login') {
      final pending = await PendingSignup.instance.load();
      if (!mounted) return;
      if (pending != null) {
        Navigator.pushNamedAndRemoveUntil(context, 'login', (_) => false);
        Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => CitizenIdVerificationScreen(draft: pending),
          ),
        );
        return;
      }
    }
    Navigator.pushNamedAndRemoveUntil(context, route, (_) => false);
  }

  @override
  Widget build(BuildContext context) => const SplashView();
}

/// What the splash shows while the session is restored: the mark in its
/// rings, the name, and a bar that fills while it waits.
class SplashView extends StatelessWidget {
  const SplashView({super.key});

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: Scaffold(
        body: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [bg(Color(0xfffbfeff)), bg(Colors.white), bg(Color(0xfffcf8ff))],
            ),
          ),
          child: SafeArea(
            child: Center(
              child: LayoutBuilder(
                builder: (context, bounds) {
                  final scale = math.min(
                    bounds.maxWidth / 393,
                    bounds.maxHeight / 786,
                  );
                  return SizedBox(
                    width: 393 * scale,
                    height: 786 * scale,
                    child: FittedBox(
                      child: SizedBox(
                        width: 393,
                        height: 786,
                        child: Stack(
                          alignment: Alignment.topCenter,
                          children: [
                            // Soft light behind the mark.
                            Positioned(
                              top: 105,
                              child: Container(
                                width: 380,
                                height: 380,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: RadialGradient(
                                    colors: [
                                      bg(Color(0xffdff1fd)),
                                      bg(Color(0xfff2f9ff)),
                                      bg(Color(0x00ffffff)),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            // Outer ring.
                            Positioned(
                              top: 199,
                              child: Container(
                                key: const ValueKey('splash-ring'),
                                width: 192,
                                height: 192,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: bg(Color(0xffeef8ff)),
                                  border: Border.all(color: bd(Color(0xffcde8f8)), width: 1.2),
                                ),
                              ),
                            ),
                            // Raised white disc.
                            Positioned(
                              top: 215,
                              child: Container(
                                width: 160,
                                height: 160,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: bg(Colors.white),
                                  boxShadow: const [
                                    BoxShadow(color: Color(0x0D000000), blurRadius: 5, offset: Offset(-1, -2)),
                                    BoxShadow(color: Color(0x222196F3), blurRadius: 10, offset: Offset(0, 4)),
                                  ],
                                ),
                              ),
                            ),
                            // The mark inside its own circle.
                            Positioned(
                              top: 232,
                              child: Container(
                                width: 126,
                                height: 126,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: bg(Colors.white),
                                  border: Border.all(color: bd(Color(0xffd6ecfa))),
                                ),
                                child: SvgPicture.asset(
                                  'assets/images/logo_mark.svg',
                                  width: 120,
                                  semanticsLabel: 'DAWROK',
                                ),
                              ),
                            ),
                            Positioned(
                              top: 462,
                              child: Directionality(
                                textDirection: TextDirection.ltr,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Text(
                                      'DAWROK',
                                      style: TextStyle(
                                        fontFamily: 'Inter',
                                        fontSize: 25,
                                        fontWeight: FontWeight.w700,
                                        color: fg(Color(0xff1e293b)),
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 10),
                                      child: Container(width: 2, height: 24, color: ac(Color(0xff0ea5f0))),
                                    ),
                                    Text(
                                      'دَوْرُك',
                                      style: TextStyle(
                                        fontFamily: 'IBMPlexSansArabic',
                                        fontSize: 27,
                                        fontWeight: FontWeight.w700,
                                        color: ac(Color(0xff0ea5f0)),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            Positioned(
                              top: 553,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    tr('VERIFYING SECURE CIVIL IDENTITY...'),
                                    style: TextStyle(
                                      fontSize: 11,
                                      letterSpacing: .6,
                                      color: fg(Color(0xff64748b)),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Icon(
                                    Icons.sync,
                                    size: 15,
                                    color: ac(Color(0xff0ea5f0)),
                                  ),
                                ],
                              ),
                            ),
                            // Fills over the time the splash stays up.
                            Positioned(
                              top: 655,
                              child: TweenAnimationBuilder<double>(
                                tween: Tween(begin: 0.08, end: 1),
                                duration: const Duration(milliseconds: 2200),
                                curve: Curves.easeInOut,
                                builder: (context, v, _) => Container(
                                  key: const ValueKey('splash-progress'),
                                  width: 192,
                                  height: 8,
                                  padding: const EdgeInsets.all(1),
                                  decoration: BoxDecoration(
                                    color: bg(Color(0xffe2e7fb)),
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(color: bd(Color(0xff8792a2)), width: .8),
                                  ),
                                  alignment: AlignmentDirectional.centerStart,
                                  child: FractionallySizedBox(
                                    widthFactor: v,
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: ac(Color(0xff4dabf5)),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
